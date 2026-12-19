import SwiftUI
import UIKit

// Motion for the Coradex-V2 Summary (the owner's "add some sick animations", then "tons more…
// they should play on reload too", Dec 2026). Every piece plays as it arrives: when the page
// opens, again on every reload (pull to refresh, coming back to the tab, the app coming back),
// and, for pieces further down, as they scroll into view. Then it rests: the only thing that
// keeps moving is the pulse at the end of a graph line, which Core Animation runs off the
// main thread (paused under sheets and off screen). Reduce Motion shows everything in place.

// MARK: - When to play

private struct V2PlayKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// Goes up on each reload of Summary (pull to refresh, the app coming back): every piece
    /// plays its arrival again.
    var v2Play: Int {
        get { self[V2PlayKey.self] }
        set { self[V2PlayKey.self] = newValue }
    }
}

/// Calls `play` the first time the piece shows and again after each reload or return to the
/// page. A piece out of sight when that happens waits and plays as it scrolls back in.
private struct V2Cue: ViewModifier {
    var play: () -> Void
    @Environment(\.replay) private var replay
    @Environment(\.v2Play) private var reload
    @State private var played: [Int]?
    @State private var visible = false

    private var token: [Int] { [replay, reload] }

    func body(content: Content) -> some View {
        content
            .onAppear {
                visible = true
                fire()
            }
            .onDisappear { visible = false }
            .onChange(of: token) { old, new in
                // The page's own first appearance (0 → 1) isn't a return.
                if old[0] == 0, old[1] == new[1] { played = new; return }
                if visible { fire() }
            }
    }

    private func fire() {
        guard played != token else { return }
        played = token
        play()
    }
}

extension View {
    fileprivate func v2Cue(_ play: @escaping () -> Void) -> some View { modifier(V2Cue(play: play)) }
}

/// Sets state at once, with no animation.
private func v2Snap(_ change: () -> Void) {
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t, change)
}

// MARK: - Counting numbers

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

/// Counts up from zero each time it plays, then glides to each new value.
struct V2Counter<Content: View>: View {
    var value: Double
    var delay: Double = 0
    var duration: Double = 1.1
    @ViewBuilder var render: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        V2Count(value: shown, render: render)
            .v2Cue {
                if reduceMotion { shown = value; return }
                v2Snap { shown = 0 }
                let target = value
                DispatchQueue.main.async {
                    withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: duration).delay(delay)) { shown = target }
                }
            }
            .onChange(of: value) { _, v in
                withAnimation(reduceMotion ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: 0.7)) { shown = v }
            }
    }
}

// MARK: - Arriving

/// Fades a piece in from a little way off (and optionally smaller or turned), with a soft
/// spring, each time it plays.
struct V2Arrive: ViewModifier {
    var delay: Double = 0
    var dx: CGFloat = 0
    var dy: CGFloat = 16
    var scale: CGFloat = 1
    var rotate: Double = 0
    var anchor: UnitPoint = .center
    var response: Double = 0.7
    var damping: Double = 0.8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : scale, anchor: anchor)
            .rotationEffect(.degrees(shown ? 0 : rotate), anchor: anchor)
            .offset(x: shown ? 0 : dx, y: shown ? 0 : dy)
            .v2Cue {
                if reduceMotion { shown = true; return }
                v2Snap { shown = false }
                DispatchQueue.main.async {
                    withAnimation(.spring(response: response, dampingFraction: damping).delay(delay)) { shown = true }
                }
            }
    }
}

extension View {
    func v2Arrive(delay: Double = 0, dx: CGFloat = 0, dy: CGFloat = 16, scale: CGFloat = 1, rotate: Double = 0,
                  anchor: UnitPoint = .center, response: Double = 0.7, damping: Double = 0.8) -> some View {
        modifier(V2Arrive(delay: delay, dx: dx, dy: dy, scale: scale, rotate: rotate, anchor: anchor,
                          response: response, damping: damping))
    }

    /// Grows in from one edge (a rule drawing itself across, or up).
    func v2Grow(delay: Double = 0, anchor: UnitPoint = .leading, duration: Double = 0.9) -> some View {
        modifier(V2Grow(delay: delay, anchor: anchor, duration: duration))
    }

    /// Reveals left to right, like a line being drawn.
    func v2DrawIn(delay: Double = 0, duration: Double = 1.1) -> some View {
        modifier(V2DrawIn(delay: delay, duration: duration))
    }

    /// A soft band of light sweeps across once each time it plays.
    func v2Shine(delay: Double = 0, duration: Double = 1.0, strength: Double = 0.28) -> some View {
        overlay {
            V2Progress(delay: delay, animation: .easeInOut(duration: duration)) { p in
                V2ShineBand(progress: p, strength: strength)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct V2Grow: ViewModifier {
    var delay: Double
    var anchor: UnitPoint
    var duration: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    func body(content: Content) -> some View {
        let vertical = anchor == .top || anchor == .bottom
        let s: CGFloat = grown ? 1 : 0.001
        return content
            .scaleEffect(x: vertical ? 1 : s, y: vertical ? s : 1, anchor: anchor)
            .v2Cue {
                if reduceMotion { grown = true; return }
                v2Snap { grown = false }
                DispatchQueue.main.async {
                    withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: duration).delay(delay)) { grown = true }
                }
            }
    }
}

private struct V2DrawIn: ViewModifier {
    var delay: Double
    var duration: Double

    func body(content: Content) -> some View {
        V2Progress(delay: delay, animation: .easeInOut(duration: duration)) { p in
            content.mask(alignment: .leading) {
                GeometryReader { g in Rectangle().frame(width: g.size.width * p) }
            }
        }
    }
}

/// The light band: off the left at 0, off the right at 1.
private struct V2ShineBand: View, Animatable {
    var progress: Double
    var strength: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { g in
            if progress > 0, progress < 1 {
                let w: CGFloat = g.size.width
                let h: CGFloat = g.size.height
                let band: CGFloat = max(w, h) * 0.55
                let x: CGFloat = -band + (w + band * 2) * CGFloat(progress)
                LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                       .init(color: .white.opacity(strength), location: 0.5),
                                       .init(color: .white.opacity(0), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: band, height: (w + h) * 1.4)
                    .rotationEffect(.degrees(20))
                    .position(x: x, y: h / 2)
                    .blendMode(.plusLighter)
            }
        }
        .clipped()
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

/// A 0→1 value that runs each time the piece plays (and again when `replay` changes).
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
            .v2Cue {
                started = true
                run(delay: delay)
            }
            .onChange(of: replay) { _, _ in
                guard started else { return }
                run(delay: 0)
            }
    }

    private func run(delay: Double) {
        if reduceMotion { progress = 1; return }
        v2Snap { progress = 0 }
        DispatchQueue.main.async {
            withAnimation(animation.delay(delay)) { progress = 1 }
        }
    }
}

// MARK: - The pulse at a line's end

/// A ring that pings out of a graph line's end dot, over and over. Run by Core Animation (no
/// SwiftUI redraws), only while on screen and not under a sheet.
struct V2Pulse: UIViewRepresentable {
    var color: Color
    /// The dot's size; the ring grows to `reach` times it.
    var size: CGFloat
    var reach: CGFloat = 3.2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> PulseView { PulseView() }

    func updateUIView(_ v: PulseView, context: Context) {
        v.configure(color: UIColor(color), reach: reach, still: reduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PulseView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    final class PulseView: UIView {
        private let ring = CAShapeLayer()
        private var reach: CGFloat = 0
        private var still = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clipsToBounds = false
            ring.opacity = 0
            layer.addSublayer(ring)
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .sheetCoverChanged, object: nil)
        }
        required init?(coder: NSCoder) { fatalError() }

        func configure(color: UIColor, reach: CGFloat, still: Bool) {
            ring.fillColor = color.cgColor
            if self.reach != reach || self.still != still {
                self.reach = reach
                self.still = still
                ring.removeAnimation(forKey: "pulse")
            }
            setNeedsLayout()
            refresh()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ring.frame = bounds
            ring.path = UIBezierPath(ovalIn: bounds).cgPath
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            refresh()
        }

        @objc func refresh() {
            let run = window != nil && !SheetCover.shared.isOpen && !still
            if run, ring.animation(forKey: "pulse") == nil {
                let grow = CABasicAnimation(keyPath: "transform.scale")
                grow.fromValue = 1
                grow.toValue = reach
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.75
                fade.toValue = 0
                let group = CAAnimationGroup()
                group.animations = [grow, fade]
                group.duration = 1.8
                group.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
                group.repeatCount = .infinity
                group.isRemovedOnCompletion = false
                ring.add(group, forKey: "pulse")
            } else if !run {
                ring.removeAnimation(forKey: "pulse")
            }
        }
    }
}
