import SwiftUI
import WidgetKit

struct RestTimerEntry: TimelineEntry {
  let date: Date
  /// Absolute rest bounds. Both nil when there is no rest running.
  let startDate: Date?
  let endDate: Date?

  var isResting: Bool {
    guard let endDate else { return false }
    return endDate > date
  }

  /// Valid range for the system's auto-updating progress ring.
  var restRange: ClosedRange<Date>? {
    guard let startDate, let endDate, startDate < endDate else { return nil }
    return startDate...endDate
  }

  static let idle = RestTimerEntry(date: .now, startDate: nil, endDate: nil)
}

struct RestTimerProvider: TimelineProvider {
  func placeholder(in context: Context) -> RestTimerEntry {
    RestTimerEntry(
      date: .now,
      startDate: Date().addingTimeInterval(-45),
      endDate: Date().addingTimeInterval(45)
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (RestTimerEntry) -> Void) {
    completion(currentEntry())
  }

  /// Two entries are enough: the ring and the timer text keep themselves current,
  /// so we only need to hand over the end instant and a final idle state.
  func getTimeline(in context: Context, completion: @escaping (Timeline<RestTimerEntry>) -> Void) {
    let entry = currentEntry()

    guard entry.isResting, let end = entry.endDate else {
      completion(Timeline(entries: [RestTimerEntry.idle], policy: .never))
      return
    }

    completion(
      Timeline(
        entries: [entry, RestTimerEntry(date: end, startDate: nil, endDate: nil)],
        policy: .atEnd
      )
    )
  }

  private func currentEntry() -> RestTimerEntry {
    let snapshot = RestTimerComplicationBridge.load()
    guard snapshot.isActive,
          let end = snapshot.endDate,
          snapshot.duration > 0,
          end > Date()
    else {
      return .idle
    }
    return RestTimerEntry(
      date: .now,
      startDate: end.addingTimeInterval(-snapshot.duration),
      endDate: end
    )
  }
}

struct RestTimerWidgetView: View {
  @Environment(\.widgetRenderingMode) private var renderingMode
  var entry: RestTimerEntry

  private let brand = Color(red: 40/255, green: 81/255, blue: 247/255)

  private var isFullColor: Bool { renderingMode == .fullColor }

  var body: some View {
    if entry.isResting {
      restingRing
    } else {
      idleBadge
    }
  }

  private var restingRing: some View {
    ZStack {
      AccessoryWidgetBackground()

      if let range = entry.restRange {
        ProgressView(timerInterval: range, countsDown: true) {
          EmptyView()
        } currentValueLabel: {
          EmptyView()
        }
        .progressViewStyle(.circular)
        .tint(isFullColor ? brand : .white)

        // `showsHours: false` stops the view from reserving "0:00:00" width,
        // which left-aligns a short countdown inside that gap.
        Text(timerInterval: range, countsDown: true, showsHours: false)
          .font(.system(size: 14, weight: .black, design: .rounded))
          .monospacedDigit()
          .minimumScaleFactor(0.5)
          .lineLimit(1)
          .multilineTextAlignment(.center)
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
      }
    }
    .widgetAccentable()
  }

  /// Solid brand disc with the iPhone's start-workout glyph knocked out of it.
  private var idleBadge: some View {
    ZStack {
      Circle()
        .fill(isFullColor ? AnyShapeStyle(brand) : AnyShapeStyle(.white))

      Image(systemName: "dumbbell.fill")
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(.white)
        .blendMode(isFullColor ? .normal : .destinationOut)
    }
    .compositingGroup()
    .widgetAccentable()
  }
}

struct RestTimerWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: RestTimerComplicationBridge.kind, provider: RestTimerProvider()) { entry in
      RestTimerWidgetView(entry: entry)
        .containerBackground(.clear, for: .widget)
    }
    .configurationDisplayName("Rest Timer")
    .description("Ring that counts down your rest between sets.")
    .supportedFamilies([.accessoryCircular])
  }
}
