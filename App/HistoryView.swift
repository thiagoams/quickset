import SwiftUI

struct HistoryView: View {
  @Environment(WorkoutStore.self) private var store
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
  @AppStorage(AppPreferenceKey.characterCategory) private var characterCategory = CharacterDefaults.category
  @State private var showCharacterEditor = false

  private var sessionsNewestFirst: [WorkoutSession] {
    store.sessions.sorted { $0.startDate > $1.startDate }
  }

  private var monthSessions: [WorkoutSession] {
    let cal = Calendar.current
    let now = Date()
    return store.sessions.filter { cal.isDate($0.startDate, equalTo: now, toGranularity: .month) }
  }

  private var monthSetCount: Int {
    monthSessions.reduce(0) { $0 + $1.entries.count }
  }

  private var monthDuration: TimeInterval {
    monthSessions.reduce(0) { sum, session in
      guard let end = session.endDate else { return sum }
      return sum + max(0, end.timeIntervalSince(session.startDate))
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          CharacterHistoryCard(
            name: characterName,
            catchphrase: characterCatchphrase,
            category: characterCategory,
            monthDate: Date(),
            duration: monthDuration,
            completedSets: monthSetCount,
            setGoal: CharacterDefaults.monthlySetGoal,
            onEdit: { showCharacterEditor = true }
          )
          .padding(.bottom, 28)

          if sessionsNewestFirst.isEmpty {
            emptyState
              .padding(.top, 24)
          } else {
            ForEach(Array(sessionsNewestFirst.enumerated()), id: \.element.id) { index, session in
              if index > 0 {
                Rectangle()
                  .fill(Color.white.opacity(0.12))
                  .frame(height: 1)
              }
              HistorySessionRow(session: session)
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle("History")
      .qsLargeTitle()
      .preferredColorScheme(.dark)
      .sheet(isPresented: $showCharacterEditor) {
        CharacterEditSheet(
          name: $characterName,
          catchphrase: $characterCatchphrase,
          category: $characterCategory
        )
      }
    }
  }

  private var emptyState: some View {
    VStack(spacing: 10) {
      Image(systemName: "clock")
        .font(.system(size: 36, weight: .bold))
        .foregroundStyle(.white.opacity(0.35))
      Text("NO SESSIONS YET")
        .font(.headline.bold())
        .foregroundStyle(.white)
      Text("Completed workouts show up here.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
  }
}

struct CharacterHistoryCard: View {
  var name: String
  var catchphrase: String
  var category: String
  var monthDate: Date
  var duration: TimeInterval
  var completedSets: Int
  var setGoal: Int
  var onEdit: () -> Void

  private var fraction: Double {
    guard setGoal > 0 else { return 0 }
    return min(1, max(0, Double(completedSets) / Double(setGoal)))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(displayName)
            .font(.system(size: 28, weight: .black))
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text("“\(displayCatchphrase)”")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.black)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
        Spacer(minLength: 8)
        Button(action: onEdit) {
          Image(systemName: "pencil")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 36, height: 36)
            .background(Color.white.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit character")
      }

      HStack(spacing: 8) {
        Text(monthLabel)
          .font(.system(size: 11, weight: .black))
          .foregroundStyle(.white)
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(.black, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        Spacer(minLength: 8)
        Text(displayCategory)
          .font(.system(size: 11, weight: .black))
          .foregroundStyle(.black)
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(Color.characterOrange, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
      }

      CharacterGIFArt(name: "CharacterSession0")
        .frame(maxWidth: .infinity)
        .frame(height: 188)
        .clipped()
        .overlay {
          Rectangle()
            .strokeBorder(Color.black, lineWidth: 2)
        }
        .accessibilityLabel("Character")

      Text(sweatLabel)
        .font(.system(size: 16, weight: .black))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)

      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.black)
        .frame(height: 32)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            let inset: CGFloat = 4
            let innerWidth = max(0, geo.size.width - inset * 2)
            let innerHeight = max(0, geo.size.height - inset * 2)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
              .fill(Color.characterOrange)
              .frame(
                width: max(innerHeight, innerWidth * max(0.04, fraction)),
                height: innerHeight
              )
              .padding(inset)
          }
        }

      Text("\(completedSets)/\(setGoal) SETS TO REACH THE NEXT LEVEL")
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .padding(16)
    .background(Color.brandYellow, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var displayName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
  }

  private var displayCatchphrase: String {
    let trimmed = catchphrase.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.catchphrase : trimmed).uppercased()
  }

  private var displayCategory: String {
    let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.category : trimmed).uppercased()
  }

  private var monthLabel: String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMMM yyyy"
    return df.string(from: monthDate).uppercased()
  }

  private var sweatLabel: String {
    let total = max(0, Int(duration))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    if hours > 0 {
      return "\(hours)H \(minutes)MIN OF SWEAT AND TEARS"
    }
    return "\(minutes)MIN OF SWEAT AND TEARS"
  }
}

struct CharacterEditSheet: View {
  @Binding var name: String
  @Binding var catchphrase: String
  @Binding var category: String
  @Environment(\.dismiss) private var dismiss

  @State private var draftName = ""
  @State private var draftCatchphrase = ""
  @State private var draftCategory = ""

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField(CharacterDefaults.name, text: $draftName)
            .textInputAutocapitalization(.characters)
        }
        Section("Phrase") {
          TextField(CharacterDefaults.catchphrase, text: $draftCatchphrase)
            .textInputAutocapitalization(.characters)
        }
        Section("Category") {
          TextField(CharacterDefaults.category, text: $draftCategory)
            .textInputAutocapitalization(.characters)
        }
      }
      .navigationTitle("Edit character")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
        }
      }
      .preferredColorScheme(.dark)
      .onAppear {
        draftName = name
        draftCatchphrase = catchphrase
        draftCategory = category
      }
    }
  }

  private func save() {
    name = normalized(draftName, fallback: CharacterDefaults.name)
    catchphrase = normalized(draftCatchphrase, fallback: CharacterDefaults.catchphrase)
    category = normalized(draftCategory, fallback: CharacterDefaults.category)
    dismiss()
  }

  private func normalized(_ value: String, fallback: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
  }
}

struct HistorySessionRow: View {
  let session: WorkoutSession

  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(dateLabel)
          .font(.caption.bold())
          .foregroundStyle(.secondary)

        Text(session.routineName.uppercased())
          .font(.system(size: 26, weight: .black))
          .fontWidth(.compressed)
          .foregroundStyle(.white)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
      }

      Spacer(minLength: 8)

      VStack(alignment: .trailing, spacing: 4) {
        Text(durationLabel)
          .font(.qsNumber(18))
          .foregroundStyle(.white)

        Text(caloriesLabel)
          .font(.qsNumber(18))
          .foregroundStyle(Color.routineGreen)
      }
    }
    .padding(.vertical, 18)
  }

  private var dateLabel: String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE dd-MM"
    return df.string(from: session.startDate).uppercased()
  }

  private var durationLabel: String {
    guard let end = session.endDate else { return "-- MIN" }
    let minutes = max(0, Int(end.timeIntervalSince(session.startDate) / 60))
    return "\(minutes) MIN"
  }

  private var caloriesLabel: String {
    guard let cal = session.activeCalories, cal.isFinite, cal >= 0 else { return "-- KCAL" }
    return "\(Int(min(cal, 9_999))) KCAL"
  }
}

#Preview {
  HistoryView()
    .environment(WorkoutStore())
}
