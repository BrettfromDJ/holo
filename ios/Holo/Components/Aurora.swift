import SwiftUI

/// The page-top background (the owner's pick from the Explore mock-ups, "Aurora", then asked for
/// on every page with the colours varied): one soft ribbon of two colours running down across the
/// top, a faint hint of a third, no grid. It sways a little as the page opens and then rests:
/// anything moving under the glass search fields and chips makes them re-blur every frame, so the
/// motion stops after `settleAfter` seconds (back on when the page reappears). Still with Reduce
/// Motion. The caller sizes, masks and places it as the old backdrops were.
struct Aurora: View {
    var first: Color = Theme.blue
    var second: Color = Theme.purple
    var hint: Color = Theme.lime
    /// How strong the ribbon is (Explore's is 1).
    var strength: Double = 1
    /// Where the faint third colour sits.
    var hintAt = UnitPoint(x: 0.75, y: 0.3)
    /// The ribbon's slant: true runs top-left to bottom-right, false the other way.
    var leaning = true
    var moves = true
    var settleAfter: Double = 10

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true
    @State private var settled = false
    @State private var start = Date()

    var body: some View {
        let still = reduceMotion || !moves
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || settled || !onScreen)) { context in
            // Eases in and out over the sway, so it starts and comes to rest without a jump.
            let t = still ? 0 : context.date.timeIntervalSince(start)
            let fade = min(1, t / 2) * max(0, min(1, (settleAfter - t) / 2.5))
            let phase = t * 2 * .pi / 9
            ribbon(dx: CGFloat(sin(phase) * 26 * fade), dy: CGFloat(sin(phase * 0.7) * 10 * fade))
        }
        .task(id: onScreen) {
            guard onScreen, !still else { return }
            start = Date()
            settled = false
            try? await Task.sleep(for: .seconds(settleAfter))
            settled = true
        }
        .onVisibilityChange { onScreen = $0 }
        .allowsHitTesting(false)
    }

    private func ribbon(dx: CGFloat, dy: CGFloat) -> some View {
        ZStack {
            LinearGradient(stops: [.init(color: .clear, location: 0.18),
                                   .init(color: first.opacity(0.35 * strength), location: 0.38),
                                   .init(color: second.opacity(0.32 * strength), location: 0.55),
                                   .init(color: .clear, location: 0.75)],
                           startPoint: UnitPoint(x: leaning ? 0.33 : 0.67, y: 0),
                           endPoint: UnitPoint(x: leaning ? 0.67 : 0.33, y: 1))
                // Wider than the page, so swaying never shows its edge.
                .padding(.horizontal, -60)
                .offset(x: dx, y: dy)
            RadialGradient(colors: [hint.opacity(0.12 * strength), .clear], center: hintAt, startRadius: 0, endRadius: 200)
                .offset(x: -dx * 0.6)
        }
    }
}

extension View {
    /// The page's background with an Aurora at the top that stays put while the content scrolls
    /// (for list pages: Account, Watchlist and Wishlist, Search).
    func auroraBackground(_ first: Color, _ second: Color, hint: Color = Theme.lime, leaning: Bool = true) -> some View {
        background {
            ZStack(alignment: .top) {
                Theme.background
                Aurora(first: first, second: second, hint: hint, strength: 0.7, leaning: leaning)
                    .frame(height: 440)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
            .ignoresSafeArea()
        }
    }
}
