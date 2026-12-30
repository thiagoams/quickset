import SwiftUI

// What a workout's card looks like, kept with the workout, and the ways to share it. Used by the
// end of a workout and by its page in History.

/// One card, ready to draw.
struct NewsPiece {
  var kind: NewsCardKind
  var state: NewsState
}

/// The choices behind a card, without its pictures.
struct NewsLook: Codable, Equatable {
  var kind: NewsCardKind
  var name: String
  var figure: NewsBody
  var marketLine: Int
  var musicLine: Int
  var story: NewsStory.Kind

  init(kind: NewsCardKind, state: NewsState) {
    self.kind = kind
    name = state.name
    figure = state.figure
    marketLine = state.marketLine
    musicLine = state.musicLine
    story = state.story
  }

  /// For a workout nobody dressed. Looks random, but it is always the same for the same workout.
  static func shuffled(for id: UUID, state: NewsState) -> NewsLook {
    let dice = withUnsafeBytes(of: id.uuid) { $0.map(Int.init) }
    var look = NewsLook(kind: NewsCardKind.allCases[dice[0] % NewsCardKind.allCases.count], state: state)
    look.figure = NewsBody.allCases[dice[1] % NewsBody.allCases.count]
    look.marketLine = dice[2] % max(1, look.figure.headlines(name: state.name, facts: state.facts).count)
    look.musicLine = dice[3] % NewsPhrase.lines.count
    look.story = state.stories[dice[4] % state.stories.count].id
    return look
  }

  func dress(_ state: inout NewsState) {
    state.name = name
    state.figure = figure
    state.marketLine = marketLine
    state.musicLine = musicLine
    state.story = story
  }

  static func kept(of id: UUID) -> NewsLook? {
    SessionMedia.look(of: id).flatMap { try? JSONDecoder().decode(NewsLook.self, from: $0) }
  }

  func keep(of id: UUID) {
    guard let data = try? JSONEncoder().encode(self) else { return }
    SessionMedia.keep(look: data, of: id)
  }
}

extension NewsPiece {
  /// The card of a finished workout: as it was left, or a shuffled one.
  init(session: WorkoutSession, history: [WorkoutSession], stats: WorkoutFinishStats, breakdown: HeartRateZoneBreakdown?) {
    var state = NewsState(session: session, history: history, stats: stats, breakdown: breakdown, isFinishing: false)
    state.restorePictures(of: session.id)
    let look = NewsLook.kept(of: session.id) ?? .shuffled(for: session.id, state: state)
    look.dress(&state)
    self.init(kind: look.kind, state: state)
  }
}

extension Array where Element == WorkoutSession {
  /// A record is only news against what came before it.
  func before(_ session: WorkoutSession) -> [WorkoutSession] {
    filter { $0.id != session.id && $0.startDate < session.startDate }
  }
}

extension NewsSong {
  /// Asks Apple Music for a cover this workout does not have, and keeps it.
  func lookUpCover(for id: UUID) async -> UIImage? {
    guard let cover = await WorkoutHeardTrack.cover(title: title, artist: artist) else { return nil }
    SessionMedia.keep(cover: cover, of: id, title: title, artist: artist)
    return cover
  }
}

extension NewsState {
  static let nameLimit = 12

  init(
    session: WorkoutSession,
    history: [WorkoutSession],
    stats: WorkoutFinishStats,
    breakdown: HeartRateZoneBreakdown?,
    isFinishing: Bool
  ) {
    let saved = UserDefaults.standard.string(forKey: "qs.newsName") ?? ""
    self.init(
      facts: Self.facts(session: session, history: history, stats: stats, breakdown: breakdown, isFinishing: isFinishing),
      name: saved.isEmpty ? Self.characterName : saved
    )
    if let title = session.songTitle, !title.isEmpty {
      song = NewsSong(title: title, artist: session.songArtist ?? "")
    }
  }

  mutating func restorePictures(of id: UUID) {
    face = SessionMedia.face(of: id)
    if let song { self.song?.artwork = SessionMedia.cover(of: id, title: song.title, artist: song.artist) }
  }

  static var characterName: String {
    let name = (UserDefaults.standard.string(forKey: AppPreferenceKey.characterName) ?? CharacterDefaults.name)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return String((name.isEmpty ? CharacterDefaults.name : name).prefix(nameLimit))
  }

  static func facts(
    session: WorkoutSession,
    history: [WorkoutSession],
    stats: WorkoutFinishStats,
    breakdown: HeartRateZoneBreakdown?,
    isFinishing: Bool
  ) -> NewsFacts {
    let defaults = UserDefaults.standard
    var facts = NewsFacts(
      session: session,
      history: history,
      stats: stats,
      breakdown: breakdown,
      system: defaults.string(forKey: AppPreferenceKey.measurementSystem).flatMap(MeasurementSystem.init) ?? .metric,
      countsSweat: defaults.object(forKey: AppPreferenceKey.characterEnabled) as? Bool ?? true
    )
    facts.isRerun = !isFinishing && !Calendar.current.isDateInToday(facts.finishedAt)
    return facts
  }

  func description(of kind: NewsCardKind) -> String {
        let numbers = [
      facts.highlight.map { highlight in
        "\(NewsNumber.text(highlight.value)) \(highlight.unit)" + (highlight.move.map { " on \($0)" } ?? "")
      },
      "\(WorkoutFinishStats.durationText(seconds: facts.duration))",
      facts.totalText.map { "\($0) in all" },
      facts.setsText,
    ].compactMap { $0 }.joined(separator: ", ")
    let line: String
    switch kind {
    case .market:
      let lines = figure.headlines(name: name, facts: facts)
      let headline = lines[marketLine % lines.count]
      line = "Supermarket card. \(headline.0) \(headline.1)"
    case .music:
      let phrase = NewsPhrase.lines[musicLine % NewsPhrase.lines.count].joined(separator: " ")
      line = "Music card. \(name) \(phrase), listening to \(shownSong.title)"
    case .tv:
      line = "Live TV card. \(currentStory.text)"
    }
    return "\(line). \(numbers)"
  }
}

// MARK: - Sharing

/// Makes the picture or the video of a card and hands it to the share sheet.
@MainActor
@Observable
final class NewsExport {
  /// 0 to 1 while a video is being made.
  private(set) var progress: Double?
  var hasFailed = false
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var ready: (key: String, url: URL)?

  func sharePicture(_ piece: NewsPiece) {
    do {
      WorkoutSharePresenter.present([try NewsVideo.picture(piece.kind, state: piece.state)])
    } catch {
      hasFailed = true
    }
  }

  func shareVideo(_ piece: NewsPiece) {
    let key = Self.key(of: piece)
    if let ready, ready.key == key, FileManager.default.fileExists(atPath: ready.url.path) {
      WorkoutSharePresenter.present([ready.url])
      return
    }
    progress = 0
    task = Task {
      do {
        let url = try await NewsVideo.make(piece.kind, state: piece.state) { progress = $0 }
        ready = (key, url)
        progress = nil
        WorkoutSharePresenter.present([url])
      } catch {
        progress = nil
        if !(error is CancellationError) { hasFailed = true }
      }
    }
  }

  func cancel() { task?.cancel() }

  /// Everything that changes the video. The same card twice is not made twice.
  private static func key(of piece: NewsPiece) -> String {
    let news = piece.state
    let face = news.face.map { "\(ObjectIdentifier($0).hashValue)" } ?? "his"
    let cover = news.shownSong.artwork == nil ? "drawn" : "real"
    return [
      piece.kind.title, news.name, news.figure.rawValue, "\(news.marketLine)", "\(news.musicLine)",
      news.currentStory.text, news.shownSong.title, news.shownSong.artist, cover, face,
      "\(news.facts.points.count)", "\(news.facts.highlight?.value ?? 0)",
    ].joined(separator: "|")
  }
}

/// A song is a picture. The other two can also go out as a video, with the opening.
struct NewsShareButton<Label: View>: View {
  var piece: NewsPiece
  var export: NewsExport
  var onShare: () -> Void = {}
  @ViewBuilder var label: Label

  var body: some View {
    if piece.kind == .music {
      Button(action: picture) { label }
        .disabled(export.progress != nil)
    } else {
      Menu {
        Button("Picture", systemImage: "photo", action: picture)
        Button("Video", systemImage: "video") {
          onShare()
          export.shareVideo(piece)
        }
      } label: { label }
        .disabled(export.progress != nil)
    }
  }

  private func picture() {
    onShare()
    export.sharePicture(piece)
  }
}

extension View {
  func newsExportAlert(_ export: NewsExport) -> some View {
    alert("That did not come out", isPresented: Binding(get: { export.hasFailed }, set: { export.hasFailed = $0 })) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Try again in a moment. Low storage is the usual suspect.")
    }
  }
}

// MARK: - In History

/// The card on a workout's page. Tap it, or Edit, to change it.
struct NewsPreview: View {
  var piece: NewsPiece?
  var isPaused: Bool
  var onEdit: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isVisible = true
  /// Long settled: the opening only plays in the carousel and in the video.
  @State private var start = Date().addingTimeInterval(-30)

  private static let width: CGFloat = 300
  private static let scale = width / 390

  var body: some View {
    Button(action: onEdit) {
      ZStack {
        if let piece {
          TimelineView(.animation(minimumInterval: 1 / 30, paused: isPaused || reduceMotion || !isVisible)) { context in
            NewsCard(kind: piece.kind, state: piece.state, clock: NewsClock(now: max(context.date, start), start: start))
          }
          .scaleEffect(Self.scale)
        } else {
          Color.white.opacity(0.06)
          ProgressView().tint(.white)
        }
      }
      .frame(width: Self.width, height: 693 * Self.scale)
      .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
      .contentShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
      .overlay(alignment: .topTrailing) {
        if piece != nil {
          Text("Edit")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            // Ends above the clock of the TV card. The whole card takes the tap.
            .frame(height: 36)
            .background(Color.newsButton, in: Capsule())
            .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
            .padding([.top, .trailing], 12)
        }
      }
    }
    .buttonStyle(NewsPress())
    .disabled(piece == nil)
    .frame(maxWidth: .infinity)
    .onScrollVisibilityChange(threshold: 0.02) { isVisible = $0 }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(piece.map { "Edit card. \($0.state.description(of: $0.kind))" } ?? "Loading the card")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { if piece != nil { onEdit() } }
  }
}
