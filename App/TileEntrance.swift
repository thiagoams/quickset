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

// MARK: - Glass entrance

/// Rises out of a blur and settles on a soft spring, with a slight liquid squash.
struct GlassEntranceModifier: ViewModifier {
    let delay: Double
    var rise: CGFloat = 28
    var startScale: CGFloat = 0.92
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var settled = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 14)
            .scaleEffect(
                x: settled ? 1 : startScale,
                y: settled ? 1 : startScale + (1 - startScale) * 0.4,
                anchor: .bottom
            )
            .offset(y: settled ? 0 : rise)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    settled = true
                    withAnimation(.easeOut(duration: 0.25).delay(delay)) { shown = true }
                    return
                }
                withAnimation(.smooth(duration: 0.45).delay(delay)) { shown = true }
                withAnimation(.spring(duration: 0.75, bounce: 0.34).delay(delay)) { settled = true }
            }
    }
}

/// Exit for content swapped in place: blurs out and sinks back a touch.
struct GlassExitTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity ? 0 : 12)
            .scaleEffect(phase.isIdentity ? 1 : 0.95)
    }
}

extension View {
    /// Windows Phone-style entrance: 3D flip vindo da esquerda.
    func tileEntrance(delay: Double = 0) -> some View {
        modifier(TileEntranceModifier(delay: delay))
    }

    func glassEntrance(delay: Double = 0, rise: CGFloat = 28, startScale: CGFloat = 0.92) -> some View {
        modifier(GlassEntranceModifier(delay: delay, rise: rise, startScale: startScale))
    }

    @ViewBuilder
    func homeTileEntrance(glass: Bool, delay: Double) -> some View {
        if glass {
            glassEntrance(delay: delay)
        } else {
            tileEntrance(delay: delay)
        }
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

