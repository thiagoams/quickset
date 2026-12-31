import SwiftUI
import UIKit

/// The end of a workout: three ways to break the news, in a carousel. Swipe or tap to change,
/// dress the one in front, and share it as a picture or a video.
struct WorkoutFinishScreen: View {
  var stats: WorkoutFinishStats
  /// Nothing of the workout is visible anymore.
  var onCovered: () -> Void = {}
  var onDone: () -> Void
  var onSongChange: (String, String) -> Void = { _, _ in }

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var health: HealthKitManager

  /// Frozen when the screen opens, so nothing that arrives later rewrites the news.
  @State private var session: WorkoutSession?
  /// The workout stays visible until the yellow has covered it.
  @State private var hidesWorkout = false

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
        .opacity(hidesWorkout ? 1 : 0)
      if let session {
        NewsDeck(
          session: session,
          history: store.sessions.filter { $0.id != session.id },
          stats: stats,
          health: health,
          onCovered: {
            hidesWorkout = true
            onCovered()
          },
          onDone: onDone,
          onSongChange: onSongChange
        )
      }
    }
    .preferredColorScheme(.dark)
    .persistentSystemOverlays(.visible)
    .onAppear {
      guard session == nil else { return }
      var finished = store.activeSession
        ?? WorkoutSession(routineId: UUID(), routineName: stats.workoutTitle, startDate: stats.startedAt ?? Date())
      finished.endDate = stats.endedAt ?? Date()
      session = finished
    }
  }
}

/// The same cards for a workout that is already in History.
struct WorkoutNewsScreen: View {
  var session: WorkoutSession
  var stats: WorkoutFinishStats
  var opening: NewsPiece
  var onDone: () -> Void

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var health: HealthKitManager

  var body: some View {
    NewsDeck(
      session: session,
      history: store.sessions.before(session),
      stats: stats,
      health: health,
      opening: opening,
      onDone: onDone,
      onSongChange: { store.setSessionSong(id: session.id, title: $0, artist: $1) }
    )
    .background(Color.black.ignoresSafeArea())
    .preferredColorScheme(.dark)
  }
}

private struct NewsDeck: View {
  var session: WorkoutSession
  var stats: WorkoutFinishStats
  var health: HealthKitManager
  var onCovered: () -> Void
  var onDone: () -> Void
  var onSongChange: (String, String) -> Void

  private enum Sheet: String, Identifiable {
    case song, headline
    var id: String { rawValue }
  }

  private static let count = NewsCardKind.allCases.count

  @AppStorage("qs.newsName") private var savedName = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let history: [WorkoutSession]
  private let isFinishing: Bool
  @State private var news: NewsState
  @State private var starts: [NewsCardKind: Date]
  @State private var front: NewsCardKind
  /// The carousel's place. Whole numbers are cards.
  @State private var position: Double
  @State private var deal = 0.0
  @State private var isDragging = false
  @State private var isSliding = false
  @State private var isDealt = false
  /// The DONE screen in front of the cards. Nil in History and once it has turned over.
  @State private var moment: DoneMoment.Step?
  /// The card in front is the other side of DONE: hidden until that has turned away.
  @State private var isFaceUp: Bool
  /// They are heavy to draw the first time, so they wait for DONE to be standing still.
  @State private var hasCards: Bool
  @State private var turn: Double
  @State private var skipsMoment = false
  @State private var stageFrame = CGRect.zero
  @State private var isLeaving = false
  @State private var wasTouched = false
  @State private var isRestored = false
  @State private var slides = 0

  @State private var sheet: Sheet?
  /// Picked in a sheet: the card plays the change once the sheet is out of the way.
  @State private var changedInSheet: Sheet?
  @State private var showsSelfie = false
  @State private var draftName = ""
  @State private var isNaming = false
  @FocusState private var nameFocused: Bool

  @State private var export = NewsExport()

  init(
    session: WorkoutSession,
    history: [WorkoutSession],
    stats: WorkoutFinishStats,
    health: HealthKitManager,
    /// The card already on screen in History. Nil at the end of a workout.
    opening: NewsPiece? = nil,
    onCovered: @escaping () -> Void = {},
    onDone: @escaping () -> Void,
    onSongChange: @escaping (String, String) -> Void
  ) {
    self.session = session
    self.history = history
    self.stats = stats
    self.health = health
    self.isFinishing = opening == nil
    self.onCovered = onCovered
    self.onDone = onDone
    self.onSongChange = onSongChange
    var piece = opening ?? NewsPiece(
      kind: .market,
      state: NewsState(session: session, history: history, stats: stats, breakdown: nil, isFinishing: true)
    )
    if opening == nil { piece.state.musicLine = NewsPhrase.first(for: session.id) }
    _news = State(initialValue: piece.state)
    _front = State(initialValue: piece.kind)
    _position = State(initialValue: Double(piece.kind.rawValue))
    _moment = State(initialValue: opening == nil ? .covering : nil)
    _isFaceUp = State(initialValue: opening != nil)
    _hasCards = State(initialValue: opening != nil)
    _turn = State(initialValue: opening == nil ? 90 : 0)
    // Settled from the start. The opening plays on Replay and in the video.
    let start = Date().addingTimeInterval(-30)
    _starts = State(initialValue: Dictionary(uniqueKeysWithValues: NewsCardKind.allCases.map { ($0, start) }))
  }

  var body: some View {
    VStack(spacing: 12) {
      stage
      controls
        .opacity(isDealt ? 1 : 0)
        .offset(y: isDealt ? 0 : 24)
    }
    .padding(.bottom, 6)
    .accessibilityHidden(moment != nil)
    .overlay {
      if let moment {
        DoneMoment(step: moment, card: cardFrame, line: doneLine) { skipsMoment = true }
      }
    }
    .onAppear(perform: restore)
    .task { await open() }
    .task { await followHeart() }
    .onDisappear {
      export.cancel()
      if isFinishing { StatusBarAppearance.setUnderFinish(false) }
      // In History the page underneath still draws a card.
      if isFinishing { NewsArt.shared.drop() }
    }
    .onChange(of: NewsLook(kind: front, state: news)) { keepLook() }
    .sheet(item: $sheet, onDismiss: playSheetChange) { sheet in
      switch sheet {
      case .song:
        NewsSongSheet(song: news.song, stats: stats, onPick: pick(song:))
      case .headline:
        NewsHeadlineSheet(stories: news.stories, current: news.currentStory.id) { story in
          guard story != news.currentStory.id else { return }
          news.story = story
          news.storyAt = .distantPast
          changedInSheet = .headline
        }
      }
    }
    .fullScreenCover(isPresented: $showsSelfie) {
      NewsSelfieScreen(figure: news.figure) { face in
        news.face = face
        SessionMedia.keep(face: face, of: session.id)
        keepLook()
        news.marketLine = 0
        news.marketLineAt = Date()
      }
    }
    .newsExportAlert(export)
  }

  // MARK: Facts

  /// The Watch keeps sending readings to Apple Health for a while after the last set.
  private func followHeart() async {
    // In History the card arrives with its heart rate.
    guard isFinishing, let end = session.endDate ?? stats.endedAt else { return }
    var known = 0
    for wait in [0.0, 4, 12, 30] {
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled else { return }
      let breakdown = await health.heartRateZoneBreakdown(from: session.startDate, to: end, live: health.liveReadings)
      guard let breakdown, breakdown.samples.count > known, breakdown.samples.count > 1 else { continue }
      known = breakdown.samples.count
      news.facts = NewsState.facts(
        session: session, history: history, stats: stats, breakdown: breakdown, isFinishing: true
      )
    }
  }

  // MARK: Pictures

  /// What was already chosen for this workout. In History it comes with the card.
  private func restore() {
    guard !isRestored else { return }
    isRestored = true
    guard isFinishing else { return }
    news.restorePictures(of: session.id)
    if let look = NewsLook.kept(of: session.id) {
      look.dress(&news)
      front = look.kind
      position = Double(look.kind.rawValue)
    }
    findCover()
  }

  /// From here on History shows this workout exactly like this.
  private func keepLook() {
    NewsLook(kind: front, state: news).keep(of: session.id)
  }

  /// Keeps the cover of the song, after looking for it if there is none yet.
  private func findCover() {
    guard let song = news.song else { return }
    if let artwork = song.artwork {
      SessionMedia.keep(cover: artwork, of: session.id, title: song.title, artist: song.artist)
      return
    }
    Task {
      guard let artwork = await song.lookUpCover(for: session.id), news.song == song else { return }
      news.song?.artwork = artwork
    }
  }

  // MARK: Opening

  private func open() async {
    if moment == nil {
      await NewsArt.warmUp()
    } else {
      await playMoment()
    }
    guard !Task.isCancelled else { return }
    if reduceMotion {
      isFaceUp = true
      turn = 0
      withAnimation(.easeOut(duration: 0.25)) { moment = nil }
      deal = 1
      isDealt = true
      return
    }
    if moment == nil {
      withAnimation(.linear(duration: 0.95)) { deal = 1 }
      try? await Task.sleep(for: .seconds(0.7))
    } else {
      await turnOver()
      guard !Task.isCancelled else { return }
    }
    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { isDealt = true }
    try? await Task.sleep(for: .seconds(0.3))
    // Leans aside once to show there is more.
    guard !wasTouched else { return }
    let place = Double(front.rawValue)
    withAnimation(.easeInOut(duration: 0.45)) { position = place + 0.15 }
    try? await Task.sleep(for: .seconds(0.45))
    guard !wasTouched else { return }
    withAnimation(.easeInOut(duration: 0.45)) { position = place }
  }

  /// Yellow over everything, then the word. The cards load behind it.
  private func playMoment() async {
    async let art: Void = NewsArt.warmUp()
    await withCheckedContinuation { covered in
      withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeIn(duration: 0.3), completionCriteria: .logicallyComplete) {
        moment = .covered
      } completion: {
        covered.resume()
      }
    }
    onCovered()
    guard !Task.isCancelled else { return }
    StatusBarAppearance.setUnderFinish(true)
    WorkoutCelebration.playFinishImpact()
    withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.56)) {
      moment = .word
    }
    try? await Task.sleep(for: .seconds(0.5))
    await art
    hasCards = true
    // A tap goes straight to the cards.
    for _ in 0..<22 where !skipsMoment && !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(50))
    }
    // At least a moment for them to be drawn, also after an early tap.
    try? await Task.sleep(for: .milliseconds(80))
    guard !Task.isCancelled else { return }
    StatusBarAppearance.setUnderFinish(false)
  }

  /// DONE shrinks into the card in front and turns over: the news is on its other side.
  private func turnOver() async {
    withAnimation(.spring(response: 0.46, dampingFraction: 0.8)) { moment = .card }
    withAnimation(.linear(duration: 0.7)) { deal = 1 }
    try? await Task.sleep(for: .seconds(0.56))
    guard !Task.isCancelled else { return }
    UISelectionFeedbackGenerator().newsTick()
    withAnimation(.easeIn(duration: 0.17)) { moment = .turned }
    try? await Task.sleep(for: .seconds(0.18))
    guard !Task.isCancelled else { return }
    moment = nil
    isFaceUp = true
    withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { turn = 0 }
    try? await Task.sleep(for: .seconds(0.15))
  }

  private var doneLine: String {
    let sets = session.entries.count { $0.kind != .warmup }
    let minutes = Int(stats.duration / 60)
    let work = "\(sets) \(sets == 1 ? "set" : "sets")"
    return minutes > 0 ? "\(work) in \(minutes) min" : work
  }

  /// The cards drop out of the way, and the Home takes over.
  private func leave() {
    guard !isLeaving else { return }
    guard isFinishing, !reduceMotion else { return onDone() }
    isLeaving = true
    withAnimation(.easeIn(duration: 0.2)) { isDealt = false }
    withAnimation(.linear(duration: 0.42), completionCriteria: .logicallyComplete) {
      deal = 0
    } completion: {
      onDone()
    }
  }

  // MARK: Stage

  private var cardScale: CGFloat {
    max(0.01, min((stageFrame.height - 16) / 693, stageFrame.width * 0.8 / 390))
  }

  private var cardFrame: CGRect {
    let size = CGSize(width: 390 * cardScale, height: 693 * cardScale)
    return CGRect(
      x: stageFrame.midX - size.width / 2, y: stageFrame.midY - size.height / 2,
      width: size.width, height: size.height
    )
  }

  private var isBusy: Bool { isDragging || isSliding || !isDealt }

  private var stage: some View {
    GeometryReader { geo in
      let scale = min((geo.size.height - 16) / 693, geo.size.width * 0.8 / 390)
      ZStack {
        ForEach(hasCards ? NewsCardKind.allCases : []) { kind in
          card(kind)
            .rotation3DEffect(.degrees(kind == front ? turn : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .opacity(kind != front || isFaceUp ? 1 : 0)
            .modifier(NewsSlot(
              position: position,
              deal: deal,
              index: kind.rawValue,
              front: front.rawValue,
              scale: scale
            ))
            .zIndex(kind == front ? 1 : 0)
        }
        if !reduceMotion {
          replayButton
            .offset(x: 195 * scale - 10, y: -346.5 * scale + 10)
            .zIndex(2)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .contentShape(Rectangle())
      .gesture(swipe(step: 300 / 0.74 * scale))
    }
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stageFrame = $0 }
    .padding(.top, 8)
  }

  private func card(_ kind: NewsCardKind) -> some View {
    let isFront = kind == front
    let start = starts[kind] ?? .distantPast
    let rests = reduceMotion || sheet != nil || showsSelfie || export.progress != nil || !(isFront || isBusy)
    return TimelineView(.animation(minimumInterval: nil, paused: rests)) { context in
      NewsCard(kind: kind, state: news, clock: NewsClock(now: max(context.date, start), start: start))
    }
    .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
    .onTapGesture { point in
      if isFront { tap(kind, at: point) } else { go(to: kind) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(news.description(of: kind))
    .accessibilityHidden(!isFront)
    .accessibilityAction(named: "Another headline") { shuffle() }
  }

  private func tap(_ kind: NewsCardKind, at point: CGPoint) {
    guard !isBusy else { return }
    switch kind {
    case .market:
      if CGRect(x: 100, y: 60, width: 190, height: 230).contains(point) { showsSelfie = true }
      if point.y > 440, point.y < 626 { shuffle() }
    case .music:
      if (215..<397).contains(point.y) { shuffle() }
      if (397..<495).contains(point.y) { sheet = .song }
    case .tv:
      if (60..<389).contains(point.y) { news.photoAt = Date() }
      if (389..<517).contains(point.y) { shuffle() }
    }
  }

  private var replayButton: some View {
    Button {
      starts[front] = Date()
      news.forgetChanges()
    } label: {
      Image(systemName: "arrow.counterclockwise")
        .font(.system(size: 17, weight: .bold))
        .frame(width: 44, height: 44)
        .background(Color.newsButton, in: Circle())
        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
    }
    .buttonStyle(NewsPress())
    .foregroundStyle(.white)
    .opacity(isBusy ? 0 : 1)
    .animation(.easeOut(duration: 0.16), value: isBusy)
    .allowsHitTesting(!isBusy)
    .accessibilityLabel("Replay")
  }

  // MARK: Swipe

  private func swipe(step: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 8)
      .onChanged { value in
        guard export.progress == nil else { return }
        wasTouched = true
        isDragging = true
        position = Double(front.rawValue) - value.translation.width / step
      }
      .onEnded { value in
        guard isDragging else { return }
        isDragging = false
        let moved = value.translation.width
        let far = moved + value.velocity.width * 0.13
        if abs(far) > step * 0.3, (far < 0) == (moved < 0) {
          slide(to: front.rawValue + (moved < 0 ? 1 : -1))
        } else {
          slide(to: front.rawValue, seconds: 0.3)
        }
      }
  }

  private func go(to kind: NewsCardKind) {
    guard kind != front, export.progress == nil else { return }
    wasTouched = true
    let ahead = (kind.rawValue - front.rawValue + Self.count) % Self.count
    slide(to: front.rawValue + (ahead == Self.count - 1 ? -1 : 1))
  }

  /// `place` may be one past either end: the carousel has no end.
  private func slide(to place: Int, seconds: Double = 0.38) {
    let landing = NewsCardKind.allCases[(place % Self.count + Self.count) % Self.count]
    if landing != front { UISelectionFeedbackGenerator().newsTick() }
    front = landing
    guard !reduceMotion else {
      position = Double(landing.rawValue)
      return
    }
    slides += 1
    let turn = slides
    isSliding = true
    withAnimation(.timingCurve(0.215, 0.61, 0.355, 1, duration: seconds), completionCriteria: .logicallyComplete) {
      position = Double(place)
    } completion: {
      guard turn == slides else { return }
      isSliding = false
      if !isDragging { position = Double(landing.rawValue) }
    }
  }

  // MARK: Controls

  private var controls: some View {
    VStack(spacing: 10) {
      if !isNaming {
        tabs
        dressing.frame(height: 52)
        HStack(spacing: 10) {
          Button(action: shuffle) {
            Image(systemName: "shuffle")
              .font(.system(size: 18, weight: .semibold))
              .frame(width: 52, height: 52)
              .background(Color.newsButton, in: Circle())
          }
          .accessibilityLabel(front == .music ? "Another phrase" : "Another headline")
          shareButton
        }
      }
      HStack(spacing: 10) {
        if isNaming { nameField } else { nameButton }
        Button(action: isNaming ? keepName : leave) {
          Text(isNaming ? "Save" : "Done")
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 92, height: 50)
            .background(Color.newsButton, in: Capsule())
        }
      }
    }
    .buttonStyle(NewsPress())
    .foregroundStyle(.white)
    .padding(.horizontal, 27)
    .frame(maxWidth: 480)
  }

  private var tabs: some View {
    HStack(spacing: 4) {
      ForEach(NewsCardKind.allCases) { kind in
        Button { go(to: kind) } label: {
          Text(kind.title)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(kind == front ? .white : Color(white: 0.64))
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(kind == front ? Color(white: 0.235) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityAddTraits(kind == front ? .isSelected : [])
      }
    }
    .animation(.easeOut(duration: 0.2), value: front)
  }

  @ViewBuilder
  private var dressing: some View {
    switch front {
    case .market:
      HStack(spacing: 8) {
        ForEach(NewsBody.allCases) { figure in
          Button { pick(figure: figure) } label: {
            thumbnail(figure)
          }
          .accessibilityLabel(figure.title)
          .accessibilityAddTraits(figure == news.figure ? .isSelected : [])
        }
        faceButton
      }
    case .music:
      Button { sheet = .song } label: {
        row(
          title: news.song?.title ?? "Add your song",
          detail: news.song?.artist ?? ""
        ) { NewsCover(song: news.shownSong, size: 40, radius: 11) }
      }
      .accessibilityLabel("Song: \(news.shownSong.title). Change it")
    case .tv:
      Button { sheet = .headline } label: {
        row(title: "Headline", detail: news.currentStory.reason) { NewsHeadlineIcon() }
      }
      .accessibilityLabel("Headline: \(news.currentStory.text). Pick another")
    }
  }

  private func thumbnail(_ figure: NewsBody) -> some View {
    Color.clear
      .overlay {
        if let image = NewsArt.shared.image("thumb-\(figure.rawValue)") {
          Image(decorative: image, scale: 1).resizable().scaledToFill()
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
      .padding(3)
      .background(
        figure == news.figure ? Color.newsGreen : .newsButton,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .frame(maxWidth: .infinity)
      .frame(height: 52)
  }

  /// With your face already on, the same button also takes it off.
  @ViewBuilder
  private var faceButton: some View {
    let label = HStack(spacing: 7) {
      Image(systemName: "camera").font(.system(size: 17, weight: .semibold))
      Text("My face").font(.system(size: 16, weight: .semibold))
    }
    .frame(width: 112, height: 52)
    .background(Color.newsButton, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    if news.face == nil {
      Button { showsSelfie = true } label: { label }
    } else {
      Menu {
        Button("New selfie", systemImage: "camera") { showsSelfie = true }
        Button("Give \(NewsState.characterName.capitalized) the head back", systemImage: "arrow.uturn.backward") {
          news.face = nil
          SessionMedia.keep(face: nil, of: session.id)
        }
      } label: { label }
    }
  }

  private func row(title: String, detail: String, @ViewBuilder icon: () -> some View) -> some View {
    HStack(spacing: 11) {
      icon()
      HStack(spacing: 5) {
        Text(title).font(.system(size: 16, weight: .semibold)).layoutPriority(1)
        Text(detail).font(.system(size: 16, weight: .medium)).foregroundStyle(Color(white: 0.68))
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "arrow.2.squarepath").font(.system(size: 16, weight: .semibold))
    }
    .padding(.leading, 6)
    .padding(.trailing, 14)
    .frame(height: 52)
    .background(Color.newsButton, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  private var shareButton: some View {
    NewsShareButton(piece: NewsPiece(kind: front, state: news), export: export, onShare: keepLook) { shareLabel }
  }

  private var shareLabel: some View {
    Group {
      if let progress = export.progress {
        Text("Going to print \(Text("\(Int(progress * 100))%").font(.system(size: 18, weight: .bold, design: .rounded)))")
          .monospacedDigit()
      } else {
        Label("Share the pain", systemImage: "square.and.arrow.up")
      }
    }
    .font(.system(size: 18, weight: .bold))
    .foregroundStyle(.black)
    .frame(maxWidth: .infinity)
    .frame(height: 52)
    .background(alignment: .leading) {
      GeometryReader { geo in
        Color.newsGreen
          .opacity(export.progress == nil ? 1 : 0.55)
        Color.newsGreen
          .frame(width: geo.size.width * (export.progress ?? 1))
      }
    }
    .clipShape(Capsule())
  }

  // MARK: Name

  private var nameButton: some View {
    Button {
      draftName = news.name
      withAnimation(.easeOut(duration: 0.25)) { isNaming = true }
      nameFocused = true
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "pencil").font(.system(size: 16, weight: .semibold))
        Text(news.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
      }
      .frame(maxWidth: .infinity)
      .frame(height: 50)
      .background(Color.newsButton, in: Capsule())
    }
    .accessibilityLabel("Name in the news: \(news.name). Change it")
  }

  private var nameField: some View {
    TextField("Name", text: $draftName)
      .font(.system(size: 17, weight: .semibold))
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .focused($nameFocused)
      .padding(.horizontal, 18)
      .frame(height: 50)
      .background(Color(white: 0.09), in: Capsule())
      .overlay { Capsule().strokeBorder(Color.newsGreen, lineWidth: 2) }
      .onSubmit(keepName)
      .onChange(of: draftName) { _, draft in
        if draft.count > NewsState.nameLimit { draftName = String(draft.prefix(NewsState.nameLimit)) }
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        news.name = name.isEmpty ? NewsState.characterName : name
      }
      .onChange(of: nameFocused) { _, focused in
        if !focused { keepName() }
      }
  }

  private func keepName() {
    guard isNaming else { return }
    savedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
    nameFocused = false
    withAnimation(.easeOut(duration: 0.25)) { isNaming = false }
  }

  // MARK: Changes

  private func shuffle() {
    switch front {
    case .market:
      news.marketLine += 1
      news.marketLineAt = Date()
    case .music:
      news.musicLine = NewsPhrase.next(after: news.musicLine)
      news.musicLineAt = Date()
    case .tv:
      let stories = news.stories
      let index = stories.firstIndex { $0.id == news.currentStory.id } ?? 0
      news.story = stories[(index + 1) % stories.count].id
      news.storyAt = Date()
    }
  }

  private func playSheetChange() {
    switch changedInSheet {
    case .song: news.songAt = Date()
    case .headline: news.storyAt = Date()
    case nil: break
    }
    changedInSheet = nil
  }

  private func pick(figure: NewsBody) {
    guard figure != news.figure else { return }
    news.figure = figure
    news.marketLine = 0
    news.figureAt = Date()
  }

  private func pick(song: NewsSong) {
    guard song != news.song else { return }
    if changedInSheet != .song { news.lastSong = news.shownSong }
    news.song = song
    if sheet == nil {
      news.songAt = Date()
    } else {
      news.songAt = .distantPast
      changedInSheet = .song
    }
    onSongChange(song.title, song.artist)
    keepLook()
    findCover()
  }

}

/// The end of the workout: yellow floods the screen from the button, DONE lands, and all of it
/// becomes the card in front, which turns over to show the news.
struct DoneMoment: View {
  enum Step: Int {
    case covering, covered, word, card, turned
  }

  var step: Step
  /// The card it becomes, in the space of the window.
  var card: CGRect
  var line: String
  var onSkip: () -> Void

  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var isCard: Bool { step.rawValue >= Step.card.rawValue && !reduceMotion }
  private var hasWord: Bool { step.rawValue >= Step.word.rawValue }

  var body: some View {
    GeometryReader { geo in
      let full = geo.size
      let size = isCard ? card.size : full
      let scale = isCard ? card.width / full.width : 1
      poster(width: full.width)
        .scaleEffect(scale)
        .frame(width: size.width, height: size.height)
        .background(HomeViewNew.homeYellow)
        .clipShape(RoundedRectangle(cornerRadius: isCard ? 40 * card.width / 390 : 0, style: .continuous))
        .rotation3DEffect(.degrees(step == .turned && !reduceMotion ? -90 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .position(isCard ? CGPoint(x: card.midX, y: card.midY) : CGPoint(x: full.width / 2, y: full.height / 2))
        .mask {
          if reduceMotion {
            Color.black.opacity(step == .covering ? 0 : 1)
          } else {
            // Grows from the button.
            let reach = 2 * hypot(full.width / 2, full.height)
            Circle()
              .frame(width: reach, height: reach)
              .scaleEffect(step == .covering ? 0.02 : 1)
              .position(x: full.width / 2, y: full.height - 90)
          }
        }
    }
    .ignoresSafeArea()
    .contentShape(.rect)
    .onTapGesture(perform: onSkip)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Done. \(line)")
    .accessibilityAddTraits(.isButton)
    .accessibilityHint("Shows the news")
  }

  /// Sized by the width of the screen, not by the text setting: it is a poster.
  private func poster(width: CGFloat) -> some View {
    VStack(spacing: 0) {
      if characterEnabled {
        CharacterHomeArt()
          .frame(width: width * 0.86, height: width * 0.86)
          .offset(y: hasWord || reduceMotion ? 0 : width * 1.1)
      }
      VStack(spacing: width * 0.03) {
        HomeCheckerStripe(square: width / 28)
          .frame(width: width, height: width / 14)
        Text("DONE")
          .font(.system(size: width * 0.5, weight: .black).width(.compressed))
          .lineLimit(1)
          .fixedSize()
          .padding(.vertical, width * -0.07)
          .scaleEffect(hasWord || reduceMotion ? 1 : 2.4)
          .rotationEffect(.degrees(hasWord || reduceMotion ? 0 : -8))
        BensoletaStyle.text(
          line,
          font: .system(size: width * 0.062, weight: .heavy),
          digits: .system(size: width * 0.062, weight: .heavy, design: .rounded)
        )
      }
      .background(HomeViewNew.homeYellow)
      .opacity(hasWord ? 1 : 0)
    }
    .foregroundStyle(.black)
    .frame(width: width)
  }
}

/// Where a card is in the endless carousel. Runs on every frame of the slide, because a card
/// that leaves by one side comes back by the other.
private struct NewsSlot: ViewModifier, Animatable {
  var position: Double
  var deal: Double
  var index: Int
  var front: Int
  var scale: CGFloat

  var animatableData: AnimatablePair<Double, Double> {
    get { AnimatablePair(position, deal) }
    set {
      position = newValue.first
      deal = newValue.second
    }
  }

  func body(content: Content) -> some View {
    let count = Double(NewsCardKind.allCases.count)
    let raw = (Double(index) - position + count / 2).truncatingRemainder(dividingBy: count)
    let away = (raw < 0 ? raw + count : raw) - count / 2
    let aside = min(1, abs(away))
    let turn = (index - front + 3) % 3
    let late = min(1, max(0, deal * 1.5 - Double(2 - turn) * 0.25))
    content
      .overlay {
        RoundedRectangle(cornerRadius: 40, style: .continuous)
          .fill(.black.opacity(0.4 * aside))
          .allowsHitTesting(false)
      }
      .scaleEffect(max(0.01, scale * (1 - 0.08 * aside)))
      .offset(x: away * 300 / 0.74 * scale, y: pow(1 - late, 3) * 860)
  }
}

/// Solid buttons that give a little under the finger.
struct NewsPress: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .opacity(configuration.isPressed ? 0.8 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

extension UISelectionFeedbackGenerator {
  /// Follows the haptics switch in Settings.
  func newsTick() {
    guard UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true else { return }
    selectionChanged()
  }
}

/// A tiny front page.
private struct NewsHeadlineIcon: View {
  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.white
      Color.newsRed.frame(height: 15)
      Color.black.frame(width: 26, height: 5).offset(x: 7, y: 20)
      Color.black.frame(width: 18, height: 5).offset(x: 7, y: 28)
    }
    .frame(width: 40, height: 40)
    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
  }
}

// MARK: - Sheets

private extension View {
  func newsSheet(_ title: String, subtitle: String = "", onConfirm: @escaping () -> Void = {}) -> some View {
    modifier(NewsSheet(title: title, subtitle: subtitle, onConfirm: onConfirm))
  }
}

/// The title and the checkmark that closes the sheet, like the other sheets of the app.
private struct NewsSheet: ViewModifier {
  var title: String
  var subtitle: String
  var onConfirm: () -> Void

  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    NavigationStack {
      content
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .navigationBarTitleDisplayMode(.inline)
        .background(SystemBarTitle())
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button(role: .confirm) {
              onConfirm()
              dismiss()
            }
            .tint(.white)
            .foregroundStyle(.black)
          }
        }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }
}

/// The app draws every bar title in black weight (see `App.init`).
/// This gives one screen the title iOS draws by default.
private struct SystemBarTitle: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> Controller { Controller() }
  func updateUIViewController(_ controller: Controller, context: Context) {}

  final class Controller: UIViewController {
    override func didMove(toParent parent: UIViewController?) {
      super.didMove(toParent: parent)
      guard let item = parent?.navigationItem else { return }
      let top = UINavigationBarAppearance()
      top.configureWithTransparentBackground()
      let scrolled = UINavigationBarAppearance()
      scrolled.configureWithDefaultBackground()
      scrolled.shadowColor = .clear
      item.scrollEdgeAppearance = top
      item.compactScrollEdgeAppearance = top
      item.standardAppearance = scrolled
      item.compactAppearance = scrolled
    }
  }
}

private struct NewsHeadlineSheet: View {
  var stories: [NewsStory]
  var current: NewsStory.Kind
  var onPick: (NewsStory.Kind) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(stories) { story in
          Button { onPick(story.id) } label: {
            HStack(spacing: 14) {
              VStack(alignment: .leading, spacing: 3) {
                NewsType.text(story.text, size: 21)
                  .multilineTextAlignment(.leading)
                  .fixedSize(horizontal: false, vertical: true)
                Text(story.reason)
                  .font(.system(size: 14, weight: .medium))
                  .foregroundStyle(.secondary)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              Circle()
                .fill(story.id == current ? Color.newsGreen : .clear)
                .frame(width: 10, height: 10)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
          }
          .buttonStyle(NewsPress())
          .accessibilityAddTraits(story.id == current ? .isSelected : [])
          Divider()
        }
      }
      .padding(.horizontal, 20)
    }
    .foregroundStyle(.white)
    .newsSheet("What's the story?", subtitle: "Written from this workout")
  }
}

private struct NewsSongSheet: View {
  var song: NewsSong?
  var stats: WorkoutFinishStats
  var onPick: (NewsSong) -> Void

  private enum Field { case title, artist }
  private enum Tracks {
    case loading, none
    case heard([WorkoutHeardTrack])
  }

  @State private var title = ""
  @State private var artist = ""
  @State private var tracks = Tracks.loading
  @State private var tapped: WorkoutHeardTrack.ID?
  @State private var picking: Task<Void, Never>?
  @Environment(\.dismiss) private var dismiss
  @FocusState private var field: Field?

  private var typedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          input("Song", text: $title, field: .title)
          input("Artist", text: $artist, field: .artist)
        }
        .padding(.top, 8)
        heard.padding(.top, 20)
      }
      .padding(.horizontal, 20)
    }
    .foregroundStyle(.white)
    .scrollDismissesKeyboard(.interactively)
    .newsSheet("What were you listening to?", onConfirm: useTyped)
    .task {
      let found = await WorkoutHeardTrack.fetch(stats: stats)
      tracks = found.isEmpty ? .none : .heard(found)
    }
  }

  private func input(_ prompt: String, text: Binding<String>, field: Field) -> some View {
    TextField(prompt, text: text)
      .font(.system(size: 17))
      .focused($field, equals: field)
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .submitLabel(field == .title ? .next : .done)
      .onSubmit {
        if field == .title, artist.isEmpty { self.field = .artist } else { confirm() }
      }
      .padding(.horizontal, 14)
      .frame(height: 48)
      .background(Color.newsButton, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
  }

  private func confirm() {
    useTyped()
    dismiss()
  }

  /// A typed song wins over the list. With nothing typed, what was tapped stays.
  private func useTyped() {
    guard !typedTitle.isEmpty else { return }
    picking?.cancel()
    onPick(NewsSong(title: typedTitle, artist: artist.trimmingCharacters(in: .whitespacesAndNewlines)))
  }

  private func isPicked(_ track: WorkoutHeardTrack) -> Bool {
    guard typedTitle.isEmpty else { return false }
    if let tapped { return track.id == tapped }
    return track.title == song?.title && track.artist == song?.artist
  }

  @ViewBuilder
  private var heard: some View {
    switch tracks {
    case .loading:
      ProgressView().frame(maxWidth: .infinity).padding(.top, 10)
    case .none:
      Text("Apple Music has nothing from this workout. Type the song and own it.")
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.secondary)
    case .heard(let list):
      Text("Played around this workout")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.bottom, 4)
      ForEach(list) { track in
        Button { use(track) } label: {
          HStack(spacing: 12) {
            AsyncImage(url: track.artworkURL) { image in
              image.resizable().scaledToFill()
            } placeholder: {
              NewsCover(song: NewsSong(title: track.title, artist: track.artist), size: 42, radius: 8)
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
              Text(track.title).font(.system(size: 17, weight: .semibold))
              Text(track.artist).font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Circle()
              .fill(isPicked(track) ? Color.newsGreen : .clear)
              .frame(width: 10, height: 10)
          }
          .frame(height: 58)
          .contentShape(Rectangle())
        }
        .buttonStyle(NewsPress())
        Divider()
      }
    }
  }

  /// The cover has to be a real picture by the time the card is shared, so it is fetched first.
  private func use(_ track: WorkoutHeardTrack) {
    title = ""
    artist = ""
    field = nil
    tapped = track.id
    picking?.cancel()
    picking = Task {
      var song = NewsSong(title: track.title, artist: track.artist)
      song.artwork = await WorkoutHeardTrack.cover(at: track.artworkURL)
      guard !Task.isCancelled else { return }
      onPick(song)
    }
  }
}
