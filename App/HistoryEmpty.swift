import SwiftUI

/// A receipt for a month without workouts. Same paper as the one a finished workout prints.
struct EmptyHistoryReceipt: View {
  struct Line {
    var label: String
    var value: String
  }

  var title: String
  var lines: [Line]
  var note: String?
  /// Nil for a month that is already over.
  var onPickWorkout: (() -> Void)?

  @Environment(\.dynamicTypeSize) private var typeSize

  private static let ink = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
  private static let teeth = 16
  private static let tearHeight: CGFloat = 10

  var body: some View {
    VStack(spacing: 16) {
      paper
        // A little crooked, so it reads as a slip of paper and not as another card.
        .rotationEffect(.degrees(typeSize.isAccessibilitySize ? 0 : -1.6))

      if let onPickWorkout {
        QSGlassButton(
          title: "Pick a workout",
          systemImage: "dumbbell.fill",
          tint: Color.routineGreen,
          ink: .black,
          action: onPickWorkout
        )
      }
    }
    .frame(maxWidth: 340)
    .frame(maxWidth: .infinity)
  }

  private var paper: some View {
    // One point of overlap, or the crooked paper shows a seam at each torn edge.
    VStack(spacing: -1) {
      ReceiptTearShape(teeth: Self.teeth)
        .fill(.white)
        .frame(height: Self.tearHeight)
        .scaleEffect(y: -1)

      VStack(alignment: .leading, spacing: 12) {
        Text(title.uppercased())
          .qsFont(34, weight: .black)
          .fontWidth(.compressed)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)

        perforation

        VStack(spacing: 8) {
          ForEach(lines, id: \.label) { line in
            row(line)
          }
        }

        if let note {
          perforation

          Text(note)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Self.ink.opacity(0.62))
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .foregroundStyle(Self.ink)
      .padding(.horizontal, 20)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.white)

      ReceiptTearShape(teeth: Self.teeth)
        .fill(.white)
        .frame(height: Self.tearHeight)
    }
    .accessibilityElement(children: .combine)
  }

  /// Side by side, or stacked when the text is too large for that.
  private func row(_ line: Line) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(line.label)
        Spacer(minLength: 0)
        Text(line.value)
          .bold()
          .fontDesign(.rounded)
      }
      .lineLimit(1)

      VStack(alignment: .leading, spacing: 0) {
        Text(line.label)
        Text(line.value)
          .bold()
          .fontDesign(.rounded)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.body)
  }

  private var perforation: some View {
    HorizontalLine()
      .stroke(Self.ink.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
      .frame(height: 1.5)
      .accessibilityHidden(true)
  }
}

private struct HorizontalLine: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
    return path
  }
}

#Preview("Empty history") {
  EmptyHistoryReceipt(
    title: "Nothing to declare",
    lines: [
      .init(label: "Clean socks", value: "All of them"),
      .init(label: "Excuses", value: "Plenty"),
    ],
    note: "Finish a workout and this prints a real one.",
    onPickWorkout: {}
  )
  .padding(16)
  .frame(maxHeight: .infinity)
  .background(.black)
}
