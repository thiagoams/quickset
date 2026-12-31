import SwiftUI

/// Creates a routine from Home, or edits one. Save writes it to the store; Close drops the draft.
struct RoutineEditorView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var name: String
  @State private var draft: RoutineDraft
  @State private var dial = BensoletaDial()
  @State private var mover = BlockMover()
  @State private var position = ScrollPosition()
  @State private var renaming: UUID?
  @State private var showPicker = false
  @State private var confirmDiscard = false
  /// Room under the list to bring a number above the keyboard. Kept until the number closes.
  @State private var typingRoom: CGFloat = 0
  @FocusState private var nameFocused: Bool
  private let routine: WorkoutRoutine
  private let createsRoutine: Bool
  /// The exercises as they came in, to tell whether closing loses anything.
  private let original: [ExerciseTemplate]

  init(routine: WorkoutRoutine = WorkoutRoutine(name: "", exercises: []), createsRoutine: Bool = false) {
    let draft = RoutineDraft(routine.exercises)
    _name = State(initialValue: routine.name)
    _draft = State(initialValue: draft)
    self.routine = routine
    self.createsRoutine = createsRoutine
    original = draft.templates
  }

  /// A new routine needs an exercise. An existing one can be emptied or just renamed.
  private var canSave: Bool { !draft.isEmpty || (!createsRoutine && hasChanges) }

  private var hasChanges: Bool {
    trimmedName != routine.name.trimmingCharacters(in: .whitespacesAndNewlines) || draft.templates != original
  }

  private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Used when the name is left empty, so a missing name never blocks saving.
  private var suggestedName: String {
    let counts = Dictionary(grouping: draft.templates.compactMap { MuscleGroup.of($0.name) }, by: \.self).mapValues(\.count)
    let top = MuscleGroup.allCases
      .filter { counts[$0] != nil }
      .sorted { counts[$0, default: 0] > counts[$1, default: 0] }
      .prefix(2)
      .map(\.title)
    return top.isEmpty ? "My workout" : top.joined(separator: " + ")
  }

  var body: some View {
    ScrollViewReader { proxy in
      content
        .onChange(of: dial.open) { before, open in
          guard let open, case let .planned(line, _) = open else {
            withAnimation(motion) { typingRoom = 0 }
            return
          }
          // The row is already open and in view.
          if let before, open.sharesRow(with: before) { return }
          nameFocused = false
          renaming = nil
          withAnimation(motion) { draft.removal = nil }
          Task {
            // The line needs a layout pass at its full height first.
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(motion) { proxy.scrollTo(line) }
          }
        }
        .onChange(of: draft.added) { _, line in
          guard let line else { return }
          Task {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(motion) { proxy.scrollTo(line) }
          }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
          guard dial.isTyping, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
          typingRoom = frame.height
          // Counted from the top of the list, so a scroll still under way changes nothing.
          let goal = mover.scrollY + dial.rowFrame.maxY + 12 - frame.minY
          guard goal > mover.scrollY else { return }
          Task {
            // The room needs a layout pass first.
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(motion) { scroll(to: goal) }
          }
        }
        // The list makes its own room for a number, so nothing jumps when the keyboard goes.
        .ignoresSafeArea(renaming == nil && !nameFocused ? .keyboard : [], edges: .bottom)
    }
  }

  private var content: some View {
    ScrollView {
      VStack(spacing: 0) {
        header
          .padding(.top, 4)
          .padding(.bottom, 14)

        if draft.isEmpty {
          addTile(isLarge: true)
            .padding(.bottom, 22)
          starters
        } else {
          cards
          addTile(isLarge: false)
            .padding(.top, 16)
        }
      }
      // The tile under the cards moves with them.
      .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: dial.open)
      .padding(.horizontal, 16)
      .padding(.bottom, 24 + typingRoom)
      .background {
        Color.clear
          .contentShape(.rect)
          .onTapGesture {
            dial.close()
            nameFocused = false
          }
      }
    }
    .scrollPosition($position)
    .scrollDismissesKeyboard(.interactively)
    .scrollIndicators(.hidden)
    .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { scroll in
      let top = -scroll.contentInsets.top
      return top...max(top, scroll.contentSize.height + scroll.contentInsets.bottom - scroll.containerSize.height)
    } action: { _, range in
      mover.scrollRange = range
    }
    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in mover.scrollY = y }
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mover.window = $0 }
    .task(id: mover.id) { await scrollWhileMoving() }
    .background(RoutinePreviewView.screenBackground.ignoresSafeArea())
    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Close", systemImage: "xmark") {
          if hasChanges { confirmDiscard = true } else { dismiss() }
        }
        .tint(.white)
        .confirmationDialog(createsRoutine ? "Discard this workout?" : "Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
          Button("Discard", role: .destructive) { dismiss() }
          Button("Keep editing", role: .cancel) {}
        }
      }
    }
    .toolbar(.hidden, for: .tabBar)
    .toolbarBackground(RoutinePreviewView.screenBackground, for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .toolbarColorScheme(.dark, for: .navigationBar)
    .preferredColorScheme(.dark)
    .dynamicTypeSize(...DynamicTypeSize.large)
    .interactiveDismissDisabled(hasChanges)
    .sheet(isPresented: $showPicker) {
      ExercisePickerSheet(alreadyAdded: Set(draft.templates.map { ExerciseMemory.key($0.name) }), memory: memory) { names in
        withAnimation(motion) { draft.add(names.map { memory.template(for: $0) }) }
      }
    }
  }

  private var memory: ExerciseMemory { ExerciseMemory(routines: store.routines) }

  // MARK: Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      TextField(
        "Workout name",
        text: $name,
        prompt: Text(draft.isEmpty ? "Name it" : suggestedName).foregroundStyle(.white.opacity(draft.isEmpty ? 0.32 : 0.6))
      )
      .font(.largeTitle.weight(.black))
      .foregroundStyle(.white)
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .focused($nameFocused)
      .frame(minHeight: 48)

      Group {
        if draft.isEmpty {
          Text("Optional. We can name it from the exercises.")
        } else {
          summary
        }
      }
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.secondary)
    }
    .padding(.horizontal, 4)
  }

  private var summary: some View {
    Text(draft.templates.totals)
      .monospacedDigit()
      .contentTransition(.numericText())
  }

  // MARK: Empty state

  private func addTile(isLarge: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: isLarge ? 28 : 20, style: .continuous)
    return Button {
      nameFocused = false
      dial.close()
      showPicker = true
    } label: {
      HStack(spacing: isLarge ? 16 : 10) {
        Image(systemName: "plus")
          .qsFont(isLarge ? 28 : 18, weight: .heavy)
        Text("ADD EXERCISES")
          .qsFont(isLarge ? 20 : 16, weight: .bold, design: .rounded)
          .tracking(1.2)
      }
      .foregroundStyle(Color.routineGreen)
      .frame(maxWidth: .infinity, minHeight: isLarge ? 112 : 56)
      .background(Color.routineGreen.opacity(0.15), in: shape)
      .overlay { shape.strokeBorder(Color.routineGreen, style: StrokeStyle(lineWidth: 2, dash: [7, 5])) }
      .contentShape(shape)
    }
    .buttonStyle(TilePressStyle())
  }

  private var starters: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Or start from a ready one")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)

      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(StarterWorkout.all) { starter in
          Button { use(starter) } label: { starterTile(starter) }
            .buttonStyle(TilePressStyle())
        }
      }
    }
  }

  private func starterTile(_ starter: StarterWorkout) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(starter.name)
        .textCase(.uppercase)
        .qsFont(20, weight: .black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(starter.lifts.prefix(2).map(\.name).joined(separator: ", ") + " +\(starter.lifts.count - 2)")
        .font(.caption.weight(.semibold))
        .opacity(0.8)
        .lineLimit(2, reservesSpace: true)
        .multilineTextAlignment(.leading)
    }
    .foregroundStyle(starter.ink)
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(starter.color, in: .rect(cornerRadius: 22, style: .continuous))
  }

  private func use(_ starter: StarterWorkout) {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    withAnimation(motion) {
      if trimmedName.isEmpty { name = starter.name }
      draft.replace(with: starter.lifts.map { lift in
        // Numbers the lifter already uses beat the starter's.
        if memory.knows(lift.name) { return memory.template(for: lift.name) }
        var exercise = memory.template(for: lift.name)
        exercise.targetSets = lift.sets
        exercise.targetReps = lift.reps
        exercise.restSeconds = lift.rest
        return exercise
      })
    }
  }

  // MARK: Cards

  private var cards: some View {
    VStack(spacing: BlockMover.spacing) {
      ForEach(draft.blocks) { block in
        let isLifted = mover.id == block.id
        RoutineEditorCard(
          block: block,
          draft: draft,
          dial: dial,
          isLifted: isLifted,
          renaming: $renaming,
          onHandle: { drag(block.id, to: $0) }
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mover.heights[block.id] = $0 }
        .offset(y: isLifted ? mover.lift : 0)
        // The others slide out of the way. This one is always under the finger.
        .transaction { if isLifted { $0.animation = nil } }
        .zIndex(isLifted ? 1 : 0)
        .transition(.opacity)
      }
    }
    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
      mover.stackTop = top
      follow()
    }
  }

  private func drag(_ id: UUID, to y: CGFloat?) {
    guard let y else {
      withAnimation(motion) { mover.drop() }
      return
    }
    if mover.id != id {
      dial.close()
      nameFocused = false
      renaming = nil
      mover.lift(id, at: y, in: draft.blocks.map(\.id))
      UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    mover.finger = y
    follow()
  }

  /// Keeps the lifted card under the finger, and trades places with the ones it passes.
  private func follow() {
    while let id = mover.id, let way = mover.step(in: draft.blocks.map(\.id)) {
      withAnimation(motion) { draft.move(id, by: way) }
      UISelectionFeedbackGenerator().selectionChanged()
    }
  }

  /// `offset` counts from under the bars, as the scroll view reports it. `scrollTo` counts from the content.
  private func scroll(to offset: CGFloat) {
    position.scrollTo(y: offset - mover.scrollRange.lowerBound)
  }

  /// Near the top or the bottom the list goes on by itself.
  private func scrollWhileMoving() async {
    while mover.id != nil, !Task.isCancelled {
      if let y = mover.nextScroll { scroll(to: y) }
      try? await Task.sleep(for: .milliseconds(16))
    }
  }

  // MARK: Save

  @ViewBuilder
  private var bottomBar: some View {
    VStack(spacing: 10) {
      if let removal = draft.removal { undoBar(removal) }
      if canSave, !nameFocused, renaming == nil {
        BensoletaMainButton(title: "Save workout", systemImage: "checkmark", action: save)
          .frame(height: BensoletaMetrics.buttonHeight)
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, 24)
    .padding(.bottom, 8)
    .background {
      LinearGradient(
        colors: [RoutinePreviewView.screenBackground.opacity(0), RoutinePreviewView.screenBackground],
        startPoint: .top,
        endPoint: .init(x: 0.5, y: 0.45)
      )
      .ignoresSafeArea()
      .allowsHitTesting(false)
    }
  }

  private func undoBar(_ removal: RoutineDraft.Removal) -> some View {
    HStack {
      Text(removal.text)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
      Spacer(minLength: 8)
      Button("Undo") { withAnimation(motion) { draft.undoRemoval() } }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.routineGreen)
        .frame(minWidth: 56, minHeight: 44)
        .contentShape(.rect)
        .buttonStyle(.plain)
    }
    .padding(.leading, 18)
    .padding(.trailing, 8)
    .frame(minHeight: 48)
    .background(BensoletaStyle.barFill, in: .capsule)
    .transition(.opacity)
    .task(id: removal.id) {
      try? await Task.sleep(for: .seconds(6))
      guard !Task.isCancelled else { return }
      withAnimation(motion) { draft.removal = nil }
    }
  }

  private func save() {
    // The stored copy may have trained or synced since this screen opened.
    var next = store.routines.first { $0.id == routine.id } ?? routine
    next.name = trimmedName.isEmpty ? suggestedName : trimmedName
    next.exercises = draft.templates
    next.exercises.normalizeSupersets()
    if createsRoutine {
      store.addRoutine(next)
    } else {
      store.updateRoutine(next)
    }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    dismiss()
  }
}

// MARK: - Reordering

/// The card on the finger. Everything is measured on the screen, so it holds while the
/// list scrolls under it.
@MainActor @Observable
final class BlockMover {
  static let spacing: CGFloat = 10

  private(set) var id: UUID?
  /// How far the card is from its place in the list.
  private(set) var lift: CGFloat = 0

  @ObservationIgnored var heights: [UUID: CGFloat] = [:]
  @ObservationIgnored var stackTop: CGFloat = 0
  @ObservationIgnored var window: CGRect = .zero
  @ObservationIgnored var scrollY: CGFloat = 0
  @ObservationIgnored var scrollRange: ClosedRange<CGFloat> = 0...0
  @ObservationIgnored var finger: CGFloat = 0
  /// From the top of the card to the finger.
  @ObservationIgnored private var grab: CGFloat = 0

  func lift(_ id: UUID, at y: CGFloat, in order: [UUID]) {
    guard let index = order.firstIndex(of: id) else { return }
    grab = y - stackTop - top(index, in: order)
    finger = y
    lift = 0
    self.id = id
  }

  func drop() {
    id = nil
    lift = 0
  }

  /// Which way the card has to go to be where the finger is. Nil when it is there.
  func step(in order: [UUID]) -> Int? {
    guard let id, let index = order.firstIndex(of: id) else { return nil }
    let wanted = finger - stackTop - grab
    lift = wanted - top(index, in: order)
    if index > 0, wanted < top(index - 1, in: order) + height(order[index - 1]) / 2 { return -1 }
    if index < order.count - 1, wanted + height(id) > top(index + 1, in: order) + height(order[index + 1]) / 2 { return 1 }
    return nil
  }

  /// Where to scroll next, with the finger near an edge.
  var nextScroll: CGFloat? {
    let edge: CGFloat = 130
    let above = window.minY + edge - finger
    let below = finger - (window.maxY - edge)
    let speed = above > 0 ? -min(above, edge) / 10 : below > 0 ? min(below, edge) / 10 : 0
    let next = min(max(scrollY + speed, scrollRange.lowerBound), scrollRange.upperBound)
    return abs(next - scrollY) < 0.5 ? nil : next
  }

  private func height(_ id: UUID) -> CGFloat { heights[id] ?? 0 }

  private func top(_ index: Int, in order: [UUID]) -> CGFloat {
    order.prefix(index).reduce(0) { $0 + height($1) + Self.spacing }
  }
}

#Preview("New") {
  NavigationStack { RoutineEditorView(createsRoutine: true) }
    .environment(WorkoutStore())
}
