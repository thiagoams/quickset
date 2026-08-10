import SwiftUI

struct HistoryView: View {
  @Environment(WorkoutStore.self) private var store

  private var sessionsNewestFirst: [WorkoutSession] {
    store.sessions.sorted { $0.startDate > $1.startDate }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text("HISTORY")
          .font(.system(size: 44, weight: .black))
          .foregroundStyle(.white)
          .padding(.top, 8)
          .padding(.bottom, 20)

        if sessionsNewestFirst.isEmpty {
          emptyState
            .padding(.top, 48)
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
    .preferredColorScheme(.dark)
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
          .font(.system(size: 18, weight: .bold))
          .foregroundStyle(.white)

        Text(caloriesLabel)
          .font(.system(size: 18, weight: .bold))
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
