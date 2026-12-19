import SwiftUI

// Motion for the Coradex-V2 Summary (the owner's "add some sick animations", Dec 2026).
// Everything plays once as it arrives, then rests: nothing loops, so the page costs nothing
// when still. Reduce Motion shows everything in place at once.

/// A number that counts to its value: SwiftUI hands it every in-between value while it animates.
struct V2Count<Content: View>: View, Animatable {
    var value: Double
    var render: (Double) -> Content

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View { render(value) }
}

/// Counts up from zero the first time it shows, then glides to each new value.
struct V2Counter<Content: View>: View {
    var value: Double
    var delay: Double = 0
    var duration: Double = 1.1
    @ViewBuilder var render: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double?

    var body: some View {
        V2Count(value: shown ?? 0, render: render)
            .onAppear {
                guard shown == nil else { return }
                if reduceMotion { shown = value; return }
                shown = 0
                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: duration).delay(delay)) { shown = value }
            }
            .onChange(of: value) { _, v in
                withAnimation(reduceMotion ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: 0.7)) { shown = v }
            }
    }
}

/// Fades a piece in from a little way off (and optionally smaller or turned) the first time it
/// shows, with a soft spring.
struct V2Arrive: ViewModifier {
    var delay: Double = 0
    var dx: CGFloat = 0
    var dy: CGFloat = 16
    var scale: CGFloat = 1
    var rotate: Double = 0
    var anchor: UnitPoint = .center
    var response: Double = 0.7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : scale, anchor: anchor)
            .rotationEffect(.degrees(shown ? 0 : rotate), anchor: anchor)
            .offset(x: shown ? 0 : dx, y: shown ? 0 : dy)
            .onAppear {
                guard !shown else { return }
                if reduceMotion { shown = true; return }
                withAnimation(.spring(response: response, dampingFraction: 0.8).delay(delay)) { shown = true }
            }
    }
}

extension View {
    func v2Arrive(delay: Double = 0, dx: CGFloat = 0, dy: CGFloat = 16, scale: CGFloat = 1, rotate: Double = 0,
                  anchor: UnitPoint = .center, response: Double = 0.7) -> some View {
        modifier(V2Arrive(delay: delay, dx: dx, dy: dy, scale: scale, rotate: rotate, anchor: anchor, response: response))
    }
}

/// Pressed cards and rows sink a touch and spring back.
struct V2Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A 0→1 value that animates once when the view first shows (and again when `replay` changes).
struct V2Progress<Content: View>: View {
    var replay: AnyHashable = 0
    var delay: Double = 0
    var animation: Animation = .timingCurve(0.65, 0, 0.35, 1, duration: 1.2)
    @ViewBuilder var content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: Double = 0
    @State private var started = false

    var body: some View {
        content(progress)
            .onAppear {
                guard !started else { return }
                started = true
                run(delay: delay)
            }
            .onChange(of: replay) { _, _ in
                guard started else { return }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { progress = 0 }
                DispatchQueue.main.async { run(delay: 0) }
            }
    }

    private func run(delay: Double) {
        if reduceMotion { progress = 1; return }
        withAnimation(animation.delay(delay)) { progress = 1 }
    }
}
