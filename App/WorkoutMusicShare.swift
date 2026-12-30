import ImageIO
import LinkPresentation
import MusicKit
import SwiftUI
import UIKit


struct WorkoutHeardTrack: Identifiable, Equatable {
  var id: String
  var title: String
  var artist: String
  var playedAt: Date?
  var artworkURL: URL?

  static func fetch(stats: WorkoutFinishStats) async -> [WorkoutHeardTrack] {
    let status = await MusicAuthorization.request()
    guard status == .authorized else { return [] }
    do {
      var request = MusicRecentlyPlayedRequest<Song>()
      request.limit = 30
      let response = try await request.response()
      let end = stats.endedAt ?? Date()
      let start = stats.startedAt ?? end.addingTimeInterval(-max(stats.duration, 60))
      let windowStart = start.addingTimeInterval(-3600)
      let windowEnd = end.addingTimeInterval(3600)
      let nilDates = response.items.filter { $0.lastPlayedDate == nil }.count
      let sample = response.items.prefix(5).map { song in
        let played = song.lastPlayedDate?.timeIntervalSince1970 ?? -1
        return "\(song.title) | \(song.artistName) | \(played)"
      }.joined(separator: " ;; ")
      let recent = response.items.map { song in
        WorkoutHeardTrack(
          id: song.id.rawValue,
          title: song.title,
          artist: song.artistName,
          playedAt: song.lastPlayedDate,
          artworkURL: song.artwork?.url(width: 600, height: 600)
        )
      }
      let duringWorkout = recent.filter { track in
        guard let playedAt = track.playedAt else { return true }
        return playedAt >= windowStart && playedAt <= windowEnd
      }
      return duringWorkout
    } catch {
      return []
    }
  }

  /// The cover as a real picture. The one the list already showed comes from the cache.
  static func cover(at url: URL?) async -> UIImage? {
    guard let url, url.scheme == "https" else { return nil }
    let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
    for _ in 0..<2 {
      if let (data, _) = try? await URLSession.shared.data(for: request), let image = UIImage(data: data) {
        return image
      }
    }
    return nil
  }

  /// Looks a song up in Apple Music. Never asks for permission, and wants both names to
  /// match: no cover is better than somebody else's.
  static func cover(title: String, artist: String) async -> UIImage? {
    guard MusicAuthorization.currentStatus == .authorized, !title.isEmpty, !artist.isEmpty else { return nil }
    var request = MusicCatalogSearchRequest(term: "\(title) \(artist)", types: [Song.self])
    request.limit = 5
    guard let songs = try? await request.response().songs else { return nil }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    let match = songs.first {
      $0.title.compare(title, options: options) == .orderedSame && $0.artistName.range(of: artist, options: options) != nil
    }
    return await cover(at: match?.artwork?.url(width: 600, height: 600))
  }
}

struct WorkoutShareCard: View {
  var title: String
  var artist: String
  var phrase: String
  var stats: WorkoutFinishStats

  var body: some View {
    VStack(spacing: 18) {
      WorkoutFinishFiscalNote(
        stats: stats,
        settled: true,
        songTitle: title,
        songArtist: artist,
        phrase: phrase
      )

      HStack(alignment: .center, spacing: 10) {
        Image("ShareAppIcon")
          .resizable()
          .frame(width: 36, height: 36)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text("QuickSet")
          .font(.system(size: 22, weight: .black, design: .rounded))
          .foregroundStyle(.white)
        Spacer(minLength: 8)
        WorkoutShareAppStoreBadge()
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 18)
    .background(Color.black)
  }
}

private struct WorkoutShareAppStoreBadge: View {
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "apple.logo")
        .font(.system(size: 16, weight: .regular))
      VStack(alignment: .leading, spacing: 0) {
        Text("Download on the")
          .font(.system(size: 7, weight: .medium))
        Text("App Store")
          .font(.system(size: 13, weight: .semibold))
      }
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .background(Color.black, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .strokeBorder(.white, lineWidth: 1)
    }
  }
}

private enum WorkoutSharePoster {
  static let image: Image? = {
    let name = CharacterArt.celebrateAsset
    guard let url = Bundle.main.url(forResource: name, withExtension: "gif"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
      return nil
    }
    return Image(decorative: frame, scale: 1, orientation: .up)
  }()
}

final class WorkoutSongDraft {
  var title: String
  var artist: String

  init(title: String = "", artist: String = "") {
    self.title = title
    self.artist = artist
  }
}

private struct WorkoutShareTear: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    let count = 22
    let width = rect.width / CGFloat(count)
    path.move(to: CGPoint(x: 0, y: 0))
    for index in 0..<count {
      let leading = CGFloat(index) * width
      path.addLine(to: CGPoint(x: leading + width * 0.5, y: rect.height))
      path.addLine(to: CGPoint(x: leading + width, y: 0))
    }
    path.closeSubpath()
    return path
  }
}

struct WorkoutMusicShareSection: View {
  var stats: WorkoutFinishStats
  var songTitle: String = ""
  var songArtist: String = ""
  var showsCard: Bool = true
  var onSongChange: (String, String) -> Void = { _, _ in }
  var draft: WorkoutSongDraft = WorkoutSongDraft()

  @FocusState private var focusedField: Field?
  @State private var tracks: [WorkoutHeardTrack] = []
  @State private var selectedID: String?
  @State private var typedTitle: String
  @State private var typedArtist: String

  @State private var cardTitle: String
  @State private var cardArtist: String

  init(
    stats: WorkoutFinishStats,
    songTitle: String = "",
    songArtist: String = "",
    showsCard: Bool = true,
    onSongChange: @escaping (String, String) -> Void = { _, _ in },
    draft: WorkoutSongDraft = WorkoutSongDraft()
  ) {
    self.stats = stats
    self.songTitle = songTitle
    self.songArtist = songArtist
    self.showsCard = showsCard
    self.onSongChange = onSongChange
    self.draft = draft
    _typedTitle = State(initialValue: songTitle)
    _typedArtist = State(initialValue: songArtist)
    _cardTitle = State(initialValue: songTitle)
    _cardArtist = State(initialValue: songArtist)
  }
  @State private var loading = false
  @State private var statusNote: String?

  private var selected: WorkoutHeardTrack? {
    tracks.first { $0.id == selectedID }
  }

  private var resolvedTitle: String {
    let typed = typedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    if !typed.isEmpty { return typed }
    return selected?.title ?? ""
  }

  private var resolvedArtist: String {
    let typedSong = typedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    let typed = typedArtist.trimmingCharacters(in: .whitespacesAndNewlines)
    if !typedSong.isEmpty { return typed }
    return selected?.artist ?? ""
  }

  private enum Field { case title, artist }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if showsCard, !cardTitle.isEmpty {
        WorkoutShareCard(
          title: cardTitle,
          artist: cardArtist,
          phrase: WorkoutTapePhrase.line(seed: stats.startedAt),
          stats: stats
        )
      }

      Text("What was in the headphones")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)

      if loading {
        ProgressView()
          .tint(.white)
      } else if tracks.isEmpty {
        Button(action: loadFromAppleMusic) {
          Label("From Apple Music", systemImage: "music.note")
        }
        .buttonStyle(.glass)
      } else {
        VStack(spacing: 8) {
          ForEach(tracks) { track in
            Button {
              selectedID = track.id
              typedTitle = ""
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(track.title)
                    .foregroundStyle(.white)
                  Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                if selectedID == track.id, typedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                  Image(systemName: "checkmark")
                    .foregroundStyle(.white)
                }
              }
            }
            .buttonStyle(.plain)
          }
        }
      }

      if let statusNote {
        Text(statusNote)
          .font(.caption)
          .foregroundStyle(.white.opacity(0.7))
      }

      TextField("Or type the song", text: $typedTitle)
        .textFieldStyle(.plain)
        .focused($focusedField, equals: .title)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.white)

      TextField("Artist, if you want", text: $typedArtist)
        .textFieldStyle(.plain)
        .focused($focusedField, equals: .artist)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.white)

      Button(action: commitSong) {
        Text("Save")
      }
      .buttonStyle(.glass)
      .disabled(resolvedTitle.isEmpty)

      if !cardTitle.isEmpty || !resolvedTitle.isEmpty {
        Button(action: share) {
          Label("Share the card", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.glass)
        .frame(maxWidth: .infinity)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .clipped()
    .onChange(of: typedTitle) { _, _ in rememberDraft() }
    .onChange(of: typedArtist) { _, _ in rememberDraft() }
  }

  private func loadFromAppleMusic() {
    loading = true
    statusNote = nil
    Task {
      let status = await MusicAuthorization.request()
      guard status == .authorized else {
        await MainActor.run {
          loading = false
          statusNote = "Apple Music stayed off. Type the song instead."
        }
        return
      }
      do {
        var request = MusicRecentlyPlayedRequest<Song>()
        request.limit = 30
        let response = try await request.response()
        let end = stats.endedAt ?? Date()
        let start = stats.startedAt ?? end.addingTimeInterval(-max(stats.duration, 60))
        let windowStart = start.addingTimeInterval(-3600)
        let windowEnd = end.addingTimeInterval(3600)
        let recent = response.items.map { song in
          WorkoutHeardTrack(
            id: song.id.rawValue,
            title: song.title,
            artist: song.artistName,
            playedAt: song.lastPlayedDate
          )
        }
        let duringWorkout = recent.filter { track in
          guard let playedAt = track.playedAt else { return true }
          return playedAt >= windowStart && playedAt <= windowEnd
        }
        let heard = duringWorkout
        await MainActor.run {
          tracks = heard
          selectedID = heard.first?.id
          loading = false
          if heard.isEmpty {
            statusNote = "Nothing from this workout in Apple Music. Type it."
          }
        }
      } catch {
        await MainActor.run {
          loading = false
          statusNote = "Apple Music didn't answer. Type the song instead."
        }
      }
    }
  }

  private func rememberDraft() {
    draft.title = resolvedTitle
    draft.artist = resolvedArtist
  }

  private func commitSong() {
    focusedField = nil
    rememberDraft()
    cardTitle = draft.title
    cardArtist = draft.artist
    onSongChange(draft.title, draft.artist)
  }

  private func share() {
    let title = cardTitle.isEmpty ? resolvedTitle : cardTitle
    let artist = cardTitle.isEmpty ? resolvedArtist : cardArtist
    let phrase = WorkoutTapePhrase.line(seed: stats.startedAt)
    let card = WorkoutShareCard(
      title: title,
      artist: artist,
      phrase: phrase,
      stats: stats
    )
    .frame(width: 360)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 3
    if let image = renderer.uiImage {
      WorkoutSharePresenter.present(
        image: image,
        caption: WorkoutShareCaption.text(phrase: phrase, title: title, artist: artist)
      )
    } else {
      statusNote = "Couldn't draw the card."
    }
  }
}

enum WorkoutSharePresenter {
  static func present(image: UIImage, caption: String) {
    present([caption, WorkoutShareItem(image: image, caption: caption)])
  }

  static func present(_ items: [Any]) {
    guard let scene = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive }),
          let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scene.windows.first?.rootViewController else { return }
    var top = root
    while let presented = top.presentedViewController {
      top = presented
    }
    let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
    top.present(activity, animated: true)
  }
}

final class WorkoutShareItem: NSObject, UIActivityItemSource {
  let image: UIImage
  let caption: String

  init(image: UIImage, caption: String) {
    self.image = image
    self.caption = caption
  }

  func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
    image
  }

  func activityViewController(
    _ activityViewController: UIActivityViewController,
    itemForActivityType activityType: UIActivity.ActivityType?
  ) -> Any? {
    image
  }

  func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
    let metadata = LPLinkMetadata()
    metadata.title = caption
    metadata.imageProvider = NSItemProvider(object: image)
    return metadata
  }
}

enum WorkoutShareCaption {
  static func text(phrase: String, title: String, artist: String) -> String {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let credit = artist.isEmpty ? title : "\(artist) - \(title)"
    if credit.isEmpty { return phrase }
    return "\(phrase) \(credit)"
  }
}

struct WorkoutTapeCoupon: View {
  var stats: WorkoutFinishStats
  var songTitle: String
  var songArtist: String
  var countStart: Date? = nil
  var settled: Bool = true
  var onCommit: (String, String) -> Void
  var onPhraseChange: (String) -> Void = { _ in }

  @State private var loading = false
  @State private var tracks: [WorkoutHeardTrack] = []
  @State private var showPrompt = false
  @State private var manual = false
  @State private var phraseIndex: Int

  init(
    stats: WorkoutFinishStats,
    songTitle: String,
    songArtist: String,
    countStart: Date? = nil,
    settled: Bool = true,
    onCommit: @escaping (String, String) -> Void,
    onPhraseChange: @escaping (String) -> Void = { _ in }
  ) {
    self.stats = stats
    self.songTitle = songTitle
    self.songArtist = songArtist
    self.countStart = countStart
    self.settled = settled
    self.onCommit = onCommit
    self.onPhraseChange = onPhraseChange
    _phraseIndex = State(initialValue: WorkoutTapePhrase.index(seed: stats.startedAt))
  }

  var body: some View {
    WorkoutFinishFiscalNote(
      stats: stats,
      countStart: countStart,
      settled: settled,
      songTitle: songTitle,
      songArtist: songArtist,
      isLoadingSong: loading,
      onAddSong: loadFromAppleMusic,
      phrase: WorkoutTapePhrase.line(at: phraseIndex),
      onShuffle: shufflePhrase
    )
    .onAppear {
      onPhraseChange(WorkoutTapePhrase.line(at: phraseIndex))
    }
    .sheet(isPresented: $showPrompt) {
      WorkoutSongPrompt(
        tracks: manual ? [] : tracks,
        songTitle: songTitle,
        songArtist: songArtist
      ) { title, artist in
        onCommit(title, artist)
        showPrompt = false
      }
    }
  }

  private func shufflePhrase() {
    phraseIndex = (phraseIndex + 1) % WorkoutTapePhrase.lines.count
    onPhraseChange(WorkoutTapePhrase.line(at: phraseIndex))
  }

  private func loadFromAppleMusic() {
    loading = true
    manual = false
    Task {
      let heard = await WorkoutHeardTrack.fetch(stats: stats)
      await MainActor.run {
        tracks = heard
        manual = heard.isEmpty
        loading = false
        showPrompt = true
      }
    }
  }
}

private struct WorkoutSongPrompt: View {
  var tracks: [WorkoutHeardTrack]
  var onSave: (String, String) -> Void

  @Environment(\.dismiss) private var dismiss
  @FocusState private var focusedField: Field?
  @State private var typedTitle: String
  @State private var typedArtist: String
  @State private var typing: Bool

  init(tracks: [WorkoutHeardTrack], songTitle: String = "", songArtist: String = "", onSave: @escaping (String, String) -> Void) {
    self.tracks = tracks
    self.onSave = onSave
    let title = songTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    _typedTitle = State(initialValue: songTitle)
    _typedArtist = State(initialValue: songArtist)
    _typing = State(initialValue: !title.isEmpty)
  }

  private enum Field { case song, artist }

  private var isManual: Bool { typing || tracks.isEmpty }

  private var canSave: Bool {
    !typedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      Group {
        if !isManual {
          List {
            Section {
              ForEach(tracks) { track in
                Button {
                  onSave(track.title, track.artist)
                } label: {
                  VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                      .font(.body)
                      .foregroundStyle(.primary)
                    if !track.artist.isEmpty {
                      Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            } footer: {
              Text("Songs Apple Music marked around this workout.")
            }
          }
        } else {
          manualForm
        }
      }
      .navigationTitle(isManual ? "Add Song" : "Add Song")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          if typing, !tracks.isEmpty {
            Button {
              typing = false
            } label: {
              Image(systemName: "chevron.backward")
            }
            .accessibilityLabel("Back")
            .tint(.white)
            .foregroundStyle(.black)
          } else {
            Button(role: .cancel) { dismiss() }
              .tint(.white)
              .foregroundStyle(.black)
          }
        }
        if isManual {
          ToolbarItem(placement: .confirmationAction) {
            Button(role: .confirm) {
              onSave(typedTitle, typedArtist)
            }
            .disabled(!canSave)
            .tint(.white)
            .foregroundStyle(.black)
          }
        } else {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Type manually") { typing = true }
              .foregroundStyle(.white)
          }
        }
      }
    }
    .presentationDetents([.medium])
    .presentationDragIndicator(.visible)
    .presentationBackground(.ultraThickMaterial)
    .onChange(of: isManual) { _, manual in
      if manual { focusedField = .song }
    }
  }

  private var manualForm: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        labeledField("Song", prompt: "Song name", text: $typedTitle, field: .song)
        labeledField("Artist", prompt: "Artist", text: $typedArtist, field: .artist)
      }
      .padding(.horizontal, 20)
      .padding(.top, 12)
    }
    .scrollDismissesKeyboard(.interactively)
    .ignoresSafeArea(.keyboard, edges: .bottom)
  }

  private func labeledField(_ title: String, prompt: String, text: Binding<String>, field: Field) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.body.weight(.semibold))
      TextField(prompt, text: text)
        .focused($focusedField, equals: field)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }
}
