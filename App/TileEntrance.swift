import SwiftUI

// MARK: - Windows Phone-style tile entrance

struct TileEntranceModifier: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    
    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .rotation3DEffect(
                .degrees(appeared ? 0 : -120),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.6
            )
            .onAppear {
                if reduceMotion {
                    appeared = true
                } else {
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.8).delay(delay)) {
                        appeared = true
                    }
                }
            }
    }
}

extension View {
    /// Windows Phone-style entrance: 3D flip vindo da esquerda.
    func tileEntrance(delay: Double = 0) -> some View {
        modifier(TileEntranceModifier(delay: delay))
    }

    func reportWorkoutCardFrame(id: UUID) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: WorkoutCardFrameKey.self,
                    value: [id: geo.frame(in: .global)]
                )
            }
        }
    }
}

enum WorkoutCardFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

