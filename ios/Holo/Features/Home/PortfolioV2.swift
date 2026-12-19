import Charts
import SwiftUI

// The Portfolio Summary page, built to the owner's Coradex-V2 design (Dec 2026).
// Every size comes from the design, which was drawn in units of 1% of a 402pt-wide screen
// (`u` below = screen width / 100), so the page keeps its proportions on every iPhone.

/// The page's colours, exactly as the design has them.
enum V2 {
    static let bg = Color(hex: 0x090A0E)
    static let muted = Color(hex: 0xA0A2B1)
    static let accent = Color(hex: 0x9EAFFF)
    static let up = Color(hex: 0x45F4AF)
    static let down = Color(hex: 0xFF607C)
    static let line = Color.white.opacity(24 / 255)

    /// The design's unit: 1% of the page width (capped so iPad's column keeps phone sizes).
    static func unit(_ width: CGFloat) -> CGFloat { min(max(width, 320), 440) / 100 }
}

private struct V2UnitKey: EnvironmentKey { static let defaultValue: CGFloat = 4.02 }

extension EnvironmentValues {
    /// 1% of the page width, the design's unit.
    var v2u: CGFloat {
        get { self[V2UnitKey.self] }
        set { self[V2UnitKey.self] = newValue }
    }
}

/// Inter at a size in design units, with the design's tracking (in em).
private struct InterStyle: ViewModifier {
    var size: CGFloat
    var weight: Font.Weight
    var track: CGFloat
    @Environment(\.v2u) private var u

    func body(content: Content) -> some View {
        content.font(.inter(size * u, weight)).tracking(track * size * u)
    }
}

extension View {
    /// Inter at `size` design units (1u = 1% of the page width), tracked `track` em.
    func inter(_ size: CGFloat, _ weight: Font.Weight = .regular, track: CGFloat = -0.035) -> some View {
        modifier(InterStyle(size: size, weight: weight, track: track))
    }
}

// MARK: - CSS gradients

/// A CSS `linear-gradient(<angle>deg, …)` filling its frame.
struct CSSLinear: View {
    var angle: Double
    var stops: [Gradient.Stop]

    var body: some View {
        GeometryReader { g in
            let ends = Self.ends(angle: angle, size: g.size)
            LinearGradient(stops: stops, startPoint: ends.0, endPoint: ends.1)
        }
    }

    /// Where CSS puts the gradient line's ends for this angle and box.
    static func ends(angle: Double, size: CGSize) -> (UnitPoint, UnitPoint) {
        let w = Double(max(size.width, 1))
        let h = Double(max(size.height, 1))
        let a: Double = angle * Double.pi / 180
        let dx: Double = sin(a)
        let dy: Double = -cos(a)
        let half: Double = (abs(w * dx) + abs(h * dy)) / 2
        let start = UnitPoint(x: (w / 2 - dx * half) / w, y: (h / 2 - dy * half) / h)
        let end = UnitPoint(x: (w / 2 + dx * half) / w, y: (h / 2 + dy * half) / h)
        return (start, end)
    }
}

/// A CSS `radial-gradient(ellipse rx ry at x y, …)`: radii and centre as fractions of the frame.
struct CSSRadial: View {
    var rx: CGFloat
    var ry: CGFloat
    var at: UnitPoint
    var stops: [Gradient.Stop]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            EllipticalGradient(stops: stops, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: rx * w * 2, height: ry * h * 2)
                .position(x: at.x * w, y: at.y * h)
        }
        .clipped()
    }
}

private func stop(_ hex: UInt32, _ at: CGFloat, _ alpha: Double = 1) -> Gradient.Stop {
    Gradient.Stop(color: Color(hex: hex).opacity(alpha), location: at)
}

// MARK: - Small pieces

/// The design's percentage pill (`em`): up, down or flat.
struct V2Pill: View {
    enum Tone { case up, down, flat }
    var text: String
    var tone: Tone
    var size: CGFloat = 3
    var padH: CGFloat = 1.6
    var padV: CGFloat = 0.85
    /// Radius in units; nil = capsule.
    var radius: CGFloat? = 1.5
    /// The text colour on a down pill (the design uses a few close pinks).
    var downText: UInt32 = 0xFF91AE
    @Environment(\.v2u) private var u

    static func tone(_ ratio: Double?) -> Tone {
        guard let r = ratio, abs(r) >= 0.0005 else { return .flat }
        return r > 0 ? .up : .down
    }

    var body: some View {
        let (fg, bg): (Color, Color) = switch tone {
        case .up: (V2.up, Color(hex: 0x79FFCE).opacity(24 / 255))
        case .down: (Color(hex: downText), Color(hex: 0xFF6586).opacity(32 / 255))
        case .flat: (Color(hex: 0xBBBBBB), Color.white.opacity(18 / 255))
        }
        Text(text)
            .inter(size, .bold, track: -0.02)
            .monospacedDigit()
            .foregroundStyle(fg)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, padH * u)
            .padding(.vertical, padV * u)
            .background(Group {
                if let radius { RoundedRectangle(cornerRadius: radius * u, style: .continuous).fill(bg) } else { Capsule().fill(bg) }
            })
    }
}

/// "+5.7%" / "−5.7%" / "+0.0%".
private func pct(_ ratio: Double?) -> String { Format.signedPercent(ratio ?? 0) }

/// A section heading: the title big and bold, an optional link on the right.
private struct V2Heading<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title).inter(6, .bold, track: -0.055).foregroundStyle(.white)
            Spacer(minLength: 8)
            trailing()
        }
        .v2Arrive(dy: 12)
    }
}

/// "See all  →" in the accent colour.
private struct V2Link: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(title)\u{00A0} →").inter(3.5, track: -0.025).foregroundStyle(V2.accent)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The design's thin rule between sections, with the space around it.
private struct V2Block<Content: View>: View {
    var top: CGFloat = 8
    @ViewBuilder var content: () -> Content
    @Environment(\.v2u) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(V2.line).frame(height: 1)
                .v2Grow(duration: 1.0)
            content().padding(.top, 7 * u)
        }
        .padding(.top, top * u)
    }
}

// MARK: - Icons (drawn as in the design)

/// The magnifying glass.
struct V2LensIcon: View {
    var size: CGFloat
    var body: some View {
        Canvas { ctx, s in
            let w = s.width
            let ring = CGRect(x: w * 0.06, y: w * 0.06, width: w * 0.75, height: w * 0.75)
            let lw = w * 0.096
            ctx.stroke(Path(ellipseIn: ring.insetBy(dx: lw / 2, dy: lw / 2)), with: .foreground, lineWidth: lw)
            var handle = Path()
            handle.move(to: CGPoint(x: w * 0.66, y: w * 0.66))
            handle.addLine(to: CGPoint(x: w * 0.9, y: w * 0.9))
            ctx.stroke(handle, with: .foreground, style: StrokeStyle(lineWidth: lw, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

/// The camera.
private struct V2CameraIcon: View {
    var size: CGFloat
    var body: some View {
        Canvas { ctx, s in
            let w = s.width
            let lw = w * 0.09
            let body = CGRect(x: 0, y: w * 0.17, width: w, height: w * 0.79).insetBy(dx: lw / 2, dy: lw / 2)
            ctx.stroke(Path(roundedRect: body, cornerRadius: w * 0.24), with: .color(.white), lineWidth: lw)
            let lens = CGRect(x: w * 0.28, y: w * 0.35, width: w * 0.44, height: w * 0.43).insetBy(dx: lw / 2, dy: lw / 2)
            ctx.stroke(Path(ellipseIn: lens), with: .color(.white), lineWidth: lw)
            // The viewfinder bump on top.
            let bump = CGRect(x: w * 0.42, y: w * 0.07, width: w * 0.16, height: w * 0.15)
            ctx.fill(Path(ellipseIn: bump), with: .color(.white))
        }
        .frame(width: size, height: size)
    }
}

/// Two lines, the lower one shorter: the menu.
private struct V2MenuIcon: View {
    var size: CGFloat
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, t = w * 0.104
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: w * 0.31, width: w, height: t), cornerRadius: t / 2), with: .color(.white))
            ctx.fill(Path(roundedRect: CGRect(x: w * 0.28, y: w * 0.64, width: w * 0.72, height: t), cornerRadius: t / 2), with: .color(.white))
        }
        .frame(width: size, height: size)
    }
}

/// Four dots: the Portfolio tab.
struct V2TilesIcon: View {
    var size: CGFloat
    var body: some View {
        Canvas { ctx, s in
            let cell = s.width / 2
            let d = cell * 0.54 * 2 * 0.72
            for i in 0..<2 {
                for j in 0..<2 {
                    let c = CGPoint(x: cell * (CGFloat(i) + 0.5), y: cell * (CGFloat(j) + 0.5))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .foreground)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// The portfolio symbol: a white card with an outlined one fanned behind it.
struct V2PortfolioSymbol: View {
    @Environment(\.v2u) private var u
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: u, style: .continuous).strokeBorder(.white, lineWidth: 1.5)
                .frame(width: 5 * u, height: 6.5 * u)
                .rotationEffect(.degrees(-14))
                .offset(x: -1.46 * u, y: -0.05 * u)
            RoundedRectangle(cornerRadius: u, style: .continuous).fill(.white)
                .frame(width: 5 * u, height: 6.5 * u)
                .rotationEffect(.degrees(10))
        }
        .frame(width: 5 * u, height: 6.5 * u)
        .padding(.leading, u)
    }
}

/// The small down chevron after the portfolio's name.
struct V2Chevron: View {
    @Environment(\.v2u) private var u
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 1.2 * u, y: 1.2 * u))
            p.addLine(to: CGPoint(x: 2.4 * u, y: 0))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 0.45 * u, lineCap: .square, lineJoin: .miter))
        .frame(width: 2.4 * u, height: 1.2 * u)
        .padding(.leading, 0.3 * u)
        .padding(.trailing, 0.6 * u)
    }
}

// MARK: - Hero

/// The top of the page: the blue light, the fanned outlines, the portfolio and its worth.
struct V2Hero: View {
    var store: CollectionStore
    /// The status bar's height: the hero's light runs up under it.
    var topInset: CGFloat
    var onSearch: () -> Void
    var onScan: () -> Void
    var onMenu: () -> Void
    var onWorth: () -> Void
    var onToday: () -> Void
    @Environment(\.v2u) private var u

    var body: some View {
        let s = store.summary
        VStack(alignment: .leading, spacing: 0) {
            // The portfolio (opens the switcher) and the three round buttons.
            HStack(spacing: 0) {
                PortfolioSwitcher(hero: true)
                    .v2Arrive(dx: -24, dy: 0, response: 0.8)
                Spacer(minLength: 8)
                HStack(spacing: 2 * u) {
                    round(V2LensIcon(size: 5 * u).foregroundStyle(.white), "Search", onSearch)
                        .v2Arrive(delay: 0.05, dy: 0, scale: 0.6)
                    round(V2CameraIcon(size: 5 * u), "Scan", onScan)
                        .v2Arrive(delay: 0.11, dy: 0, scale: 0.6)
                    round(V2MenuIcon(size: 5 * u), "Menu", onMenu)
                        .v2Arrive(delay: 0.17, dy: 0, scale: 0.6)
                }
            }
            .frame(height: 10 * u)
            // The worth, counting up as the page opens; the cents a little paler.
            V2Counter(value: s.value, delay: 0.1, duration: 1.4) { v in
                let money = Format.money(v)
                let dot = money.lastIndex(of: ".")
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(dot.map { String(money[..<$0]) } ?? money)
                    Text(dot.map { String(money[$0...]) } ?? "").foregroundStyle(Color(hex: 0xE2E9FF))
                }
            }
            .inter(14, .bold, track: -0.082)
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // Line height 1.1 in the design (Inter's own is about 1.21).
            .padding(.vertical, -0.77 * u)
            .padding(.top, 8 * u)
            .padding(.bottom, 2.5 * u)
            .contentShape(Rectangle())
            .onTapGesture { onWorth() }
            .accessibilityAddTraits(.isButton)
            // Today: the % on a filled pill, the dollars, "today".
            Button(action: onToday) {
                HStack(spacing: 2 * u) {
                    let down = s.dayChange < 0
                    Text("\(down ? "↘" : "↗") \(Format.signedPercent(s.dayRatio ?? 0).dropFirst())")
                        .inter(3.15, .bold)
                        .foregroundStyle(Color(hex: down ? 0x2A0710 : 0x061F19))
                        .padding(.horizontal, 1.8 * u)
                        .padding(.vertical, 0.7 * u)
                        .background(Capsule().fill(down ? V2.down : V2.up))
                        .v2Arrive(delay: 0.55, dy: 0, scale: 0.4, anchor: .leading, response: 0.5)
                    V2Counter(value: s.dayChange, delay: 0.5) { Text(Format.signedMoney($0)) }
                        .inter(3.6, .bold).foregroundStyle(down ? V2.down : V2.up)
                    Text("today").inter(3.6).foregroundStyle(.white)
                }
                .v2Arrive(delay: 0.45, dy: 10)
                .monospacedDigit()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Invested | All-time return.
            HStack(alignment: .top, spacing: 0) {
                stat("Invested", s.totalCost, Format.money)
                    .padding(.trailing, 10 * u)
                stat("All-time return", s.gain, Format.signedMoney)
                    .padding(.leading, 8 * u)
                    .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(48 / 255)).frame(width: 1).v2Grow(delay: 0.75, anchor: .top, duration: 0.7) }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 7 * u)
            .v2Arrive(delay: 0.6, dy: 14)
        }
        .padding(.horizontal, 5.5 * u)
        .padding(.top, topInset)
        .padding(.bottom, 8 * u)
        // Scrolling up, the figures drift up a little slower and fade.
        .visualEffect { content, proxy in
            let y = min(proxy.frame(in: .scrollView).minY, 0)
            return content
                .offset(y: -y * 0.25)
                .opacity(1 + Double(y / max(proxy.size.height * 0.75, 1)))
        }
        .background {
            // The light lags behind the page (parallax) and stretches to fill a pull-down.
            V2HeroBackground()
                .visualEffect { content, proxy in
                    let y = proxy.frame(in: .scrollView).minY
                    let h = max(proxy.size.height, 1)
                    return content
                        .scaleEffect(y > 0 ? 1 + y / h : 1, anchor: .top)
                        .offset(y: y > 0 ? -y : -y * 0.4)
                }
        }
    }

    private func round(_ icon: some View, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon
                .frame(width: 10 * u, height: 10 * u)
                .background(Circle().fill(Color.white.opacity(25 / 255)))
                .overlay(Circle().strokeBorder(Color.white.opacity(38 / 255), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func stat(_ label: String, _ value: Double, _ format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 1.2 * u) {
            Text(label).inter(3.25, track: -0.012).foregroundStyle(Color(hex: 0xC7C9E6))
            V2Counter(value: value, delay: 0.6) { Text(format($0)) }
                .inter(4.6, .bold, track: -0.05).monospacedDigit().foregroundStyle(.white)
        }
    }
}

/// The hero's light: a deep blue wash, a bright blue glow on the right, a fan of thin card
/// outlines, and a fade into the page at the bottom. Only the fan moves, once, as it opens.
private struct V2HeroBackground: View {
    @Environment(\.v2u) private var u

    var body: some View {
        ZStack {
            CSSLinear(angle: 148, stops: [stop(0x101231, 0), stop(0x171A78, 0.55), stop(0x090A0E, 0.9)])
            // The glow swells up from the right as the page opens.
            CSSRadial(rx: 0.8, ry: 0.84, at: UnitPoint(x: 0.99, y: 0.35),
                      stops: [stop(0x147BFF, 0), stop(0x263BFE, 0.38), stop(0x263BFE, 0.9, 0)])
                .v2Arrive(dy: 0, scale: 0.55, anchor: UnitPoint(x: 0.99, y: 0.35), response: 1.6, damping: 0.9)
            outlines
            LinearGradient(stops: [.init(color: V2.bg.opacity(0), location: 0.49), .init(color: V2.bg, location: 0.99)],
                           startPoint: .top, endPoint: .bottom)
        }
        .drawingGroup()
    }

    /// 23 rounded outlines fanned down to the left from the top right, fading in from the left.
    /// They open like a hand of cards as the page arrives.
    private var outlines: some View {
        V2Progress(animation: .spring(response: 1.6, dampingFraction: 0.82)) { p in
            V2Outlines(spread: p, u: u)
        }
        .mask(
            CSSLinear(angle: 100, stops: [.init(color: .clear, location: 0.51), .init(color: .black, location: 0.98)])
                .padding(.top, 5 * u)
        )
    }
}

/// The fan of card outlines; `spread` 0 is one stacked outline, 1 the full fan.
private struct V2Outlines: View, Animatable {
    var spread: Double
    var u: CGFloat

    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }

    var body: some View {
        Canvas { ctx, _ in
            let size = CGSize(width: 46 * u, height: 64 * u)
            let f = CGFloat(spread)
            for n in 0..<23 {
                let k = CGFloat(n) * f
                let c = CGPoint(x: (102 - 1.4 * k) * u, y: (53 + 1.45 * k) * u)
                let angle: CGFloat = (34 - 2.7 * k) * CGFloat.pi / 180
                let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
                    .insetBy(dx: 0.15 * u, dy: 0.15 * u)
                let path = Path(roundedRect: rect, cornerRadius: 5 * u, style: .continuous)
                    .applying(CGAffineTransform(rotationAngle: angle))
                    .applying(CGAffineTransform(translationX: c.x, y: c.y))
                ctx.stroke(path, with: .color(Color(hex: 0xABF8FF).opacity(0x73 / 255.0)), lineWidth: 0.3 * u)
            }
        }
    }
}

// MARK: - Your top 10

struct V2TopTen: View {
    var holdings: [HoldingView]
    @Environment(\.v2u) private var u

    private var items: [HoldingView] {
        Array(holdings.filter { ($0.value ?? 0) > 0 }.sorted { ($0.value ?? 0) > ($1.value ?? 0) }.prefix(10))
    }

    var body: some View {
        let items = self.items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                V2Heading(title: "Your top 10") {
                    V2Link(title: "See all") { Router.shared.tabRequest = "collection" }
                }
                .padding(.horizontal, 5.5 * u)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 3 * u) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, h in
                            // They slide in from the right one after another.
                            V2RankTile(holding: h, rank: i + 1)
                                .v2Arrive(delay: 0.08 * Double(min(i, 4)), dx: 60, dy: 0, response: 0.75)
                        }
                    }
                    .padding(.horizontal, 5.5 * u)
                }
                .padding(.top, 5 * u)
            }
        }
    }
}

private struct V2RankTile: View {
    var holding: HoldingView
    var rank: Int
    @Environment(\.v2u) private var u
    @Environment(\.openHolding) private var openHolding

    var body: some View {
        Button { openHolding(holding.identity) } label: {
            VStack(alignment: .leading, spacing: 0) {
                V2RankCard(holding: holding, rank: rank)
                Text(holding.product.map(ActionsSheet.shortName) ?? "")
                    .inter(4.4, .bold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.top, 3 * u)
                    .padding(.bottom, u)
                HStack(spacing: 4) {
                    Text(Format.money(holding.value)).inter(3.7).monospacedDigit().foregroundStyle(Color(hex: 0xC2C4D0))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    let r = holding.change24hPct.map { $0 / 100 }
                    V2Pill(text: pct(r), tone: V2Pill.tone(r))
                        .v2Arrive(delay: 0.45 + 0.08 * Double(min(rank - 1, 4)), dy: 0, scale: 0.4, anchor: .trailing, response: 0.5, damping: 0.6)
                }
            }
            .frame(width: 40 * u)
            .contentShape(Rectangle())
        }
        .buttonStyle(V2Press())
    }
}

/// The coloured card behind a top-10 piece: its rank outlined huge, the piece tilted in front.
private struct V2RankCard: View, Equatable {
    var holding: HoldingView
    var rank: Int
    @Environment(\.v2u) private var u

    static func == (a: Self, b: Self) -> Bool {
        a.holding.id == b.holding.id && a.rank == b.rank && a.holding.quantity == b.holding.quantity
    }

    @ViewBuilder private var fill: some View {
        switch (rank - 1) % 3 {
        case 0: EllipticalGradient(stops: [stop(0xFFBF25, 0), stop(0xED4900, 0.45), stop(0x501104, 0.95)], center: UnitPoint(x: 0.63, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.85)
        case 1: EllipticalGradient(stops: [stop(0xFF68FF, 0), stop(0x8413FF, 0.45), stop(0x270563, 0.95)], center: UnitPoint(x: 0.63, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.85)
        default: CSSLinear(angle: 145, stops: [stop(0x18F3CF, 0), stop(0x004ADD, 1)])
        }
    }

    /// Cards at their own shape, slabs in their frame, sealed square.
    private var artSize: CGSize {
        if holding.identity.isGraded { return CGSize(width: 25 * u, height: 40 * u) }
        if holding.product?.isSealed == false, holding.product?.imageURL != nil { return CGSize(width: 25 * u, height: 25 * u * 1.37) }
        return CGSize(width: 27 * u, height: 27 * u)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5 * u, style: .continuous)
        let size = artSize
        fill
        .frame(width: 40 * u, height: 50 * u)
        // The rank, outlined in huge bold italics, its baseline 4u above the card's foot
        // (Arial's descent is 0.212 of its size).
        .overlay(alignment: .bottomLeading) {
            V2Numeral(rank: rank).offset(x: -3 * u, y: (0.212 * 48 - 4) * u)
                // The rank drifts against the swipe, so it reads as further back.
                .scrollTransition(.interactive, axis: .horizontal) { c, phase in
                    c.offset(x: phase.value * -8 * u)
                }
                // It rises into place behind the piece.
                .v2Arrive(delay: 0.3 + 0.08 * Double(min(rank - 1, 4)), dx: -4 * u, dy: 10 * u, response: 0.8)
        }
        .overlay {
            art(size)
                .frame(width: size.width, height: size.height)
                // Swiping the row turns each piece a little more as it comes and goes.
                .scrollTransition(.interactive, axis: .horizontal) { c, phase in
                    c.rotation3DEffect(.degrees(phase.value * -16), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                }
                .rotation3DEffect(.degrees(-24), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                .rotationEffect(.degrees(9))
                .offset(x: 2.5 * u)
                // It lands on the card with a little turn.
                .v2Arrive(delay: 0.15 + 0.08 * Double(min(rank - 1, 4)), dy: 6 * u, scale: 0.8, rotate: -14, response: 0.8)
        }
        // A light sweeps across once the piece has landed.
        .v2Shine(delay: 0.6 + 0.08 * Double(min(rank - 1, 4)), duration: 0.9, strength: 0.32)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(37 / 255), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if holding.quantity > 1 {
                Text("×\(Int(holding.quantity))")
                    .inter(3, .bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 2 * u)
                    .padding(.vertical, u)
                    .background(Capsule().fill(Color(hex: 0x100F14)))
                    .padding(2 * u)
                    .v2Arrive(delay: 0.65 + 0.08 * Double(min(rank - 1, 4)), dy: 0, scale: 0.3, response: 0.45, damping: 0.55)
            }
        }
    }

    @ViewBuilder private func art(_ size: CGSize) -> some View {
        let sealed = holding.product?.isSealed == true && !holding.identity.isGraded
        if sealed {
            ProductImage(product: holding.product, cornerRadius: 0, caption: false)
                .shadow(color: Color(hex: 0x220110).opacity(0.67), radius: 4 * u, x: 2 * u, y: 3 * u)
        } else {
            let r = RoundedRectangle(cornerRadius: u, style: .continuous)
            HoldingArt(product: holding.product, identity: holding.identity, cornerRadius: u, caption: false)
                // A thin gold edge and an amber one behind (the design's stacked shadows).
                .background(r.fill(Color(hex: 0xBD6700)).offset(x: 0.65 * u, y: 0.3 * u)
                    .shadow(color: Color(hex: 0x220110).opacity(0.67), radius: 2 * u, x: 2 * u, y: 3 * u))
                .background(r.fill(Color(hex: 0xFFFEAB)).offset(x: 0.3 * u, y: 0.1 * u))
        }
    }
}

/// A rank in Arial bold italics, outlined (the inside shows the card).
private struct V2Numeral: View {
    var rank: Int
    @Environment(\.v2u) private var u

    var body: some View {
        let text = Text("\(rank)").font(.custom("Arial-BoldItalicMT", size: 48 * u))
        let w = 0.39 * u
        ZStack {
            ForEach(0..<12, id: \.self) { k in
                let a = Double(k) * .pi / 6
                text.foregroundStyle(Color.white.opacity(0xA6 / 255.0)).offset(x: cos(a) * w, y: sin(a) * w)
            }
            text.foregroundStyle(.black).blendMode(.destinationOut)
        }
        .fixedSize()
        .compositingGroup()
        .drawingGroup()
        .accessibilityLabel("Number \(rank)")
    }
}

// MARK: - Collection mix

struct V2Mix: View {
    var holdings: [HoldingView]
    @Environment(\.v2u) private var u

    struct Slice: Identifiable, Equatable {
        var kind: HoldingCategory
        var value: Double
        var id: String { kind.rawValue }

        /// The ring's colours from the slice's start to its end, and the legend's square.
        var ring: (UInt32, UInt32) {
            switch kind {
            case .singles: return (0x778EFF, 0x3948FF)
            case .sealed: return (0x12DCFF, 0x24FFCF)
            case .graded: return (0xA584FF, 0xD77BFF)
            }
        }

        var swatch: UInt32 {
            switch kind {
            case .singles: return 0x576AFF
            case .sealed: return 0x1CEACB
            case .graded: return 0xA584FF
            }
        }
    }

    var body: some View {
        let slices = [HoldingCategory.singles, .sealed, .graded].compactMap { kind -> Slice? in
            let hs = holdings.filter { $0.category == kind }
            guard !hs.isEmpty else { return nil }
            return Slice(kind: kind, value: hs.reduce(0) { $0 + ($1.value ?? 0) })
        }
        let total = max(slices.reduce(0) { $0 + $1.value }, 0.01)
        let count = holdings.reduce(0) { $0 + max(1, Int($1.quantity)) }
        V2Block {
            Button { Router.shared.tabRequest = "collection" } label: {
                VStack(alignment: .leading, spacing: 0) {
                    V2Heading(title: "Collection mix") {
                        Text("View cards\u{00A0} →").inter(3.5, track: -0.025).foregroundStyle(V2.accent)
                    }
                    HStack(spacing: 7 * u) {
                        V2Dial(slices: slices, total: total, count: count)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(slices.enumerated()), id: \.element.id) { i, s in
                                VStack(alignment: .leading, spacing: u) {
                                    HStack(spacing: 1.8 * u) {
                                        RoundedRectangle(cornerRadius: u, style: .continuous).fill(Color(hex: s.swatch))
                                            .frame(width: 2.5 * u, height: 2.5 * u)
                                            .v2Arrive(delay: 0.3 + 0.12 * Double(i), dy: 0, scale: 0.1, rotate: -90, response: 0.5, damping: 0.5)
                                        Text(s.kind.rawValue).inter(3.6).foregroundStyle(.white)
                                        Spacer(minLength: 4)
                                        V2Counter(value: s.value / total * 100, delay: 0.25 + 0.12 * Double(i), duration: 1.3) { Text("\(Int($0.rounded()))%") }
                                            .inter(3.25, track: -0.012).monospacedDigit().foregroundStyle(V2.muted)
                                    }
                                    V2Counter(value: s.value, delay: 0.2 + 0.12 * Double(i)) { Text(Format.money($0)) }
                                        .inter(5.2, .bold, track: -0.05).monospacedDigit().foregroundStyle(.white)
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                }
                                .v2Arrive(delay: 0.15 + 0.12 * Double(i), dx: 24, dy: 0)
                                .padding(.top, i == 0 ? 0 : 3.5 * u)
                                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(V2.line).frame(height: 1).v2Grow(delay: 0.2 + 0.12 * Double(i), duration: 0.8) } }
                                .padding(.top, i == 0 ? 0 : 3.5 * u)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 5.5 * u)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(V2Press())
            .accessibilityHint("Opens your cards")
        }
    }
}

/// The ring of 50 short segments, coloured by kind, with the piece count in the middle. The
/// segments light up one after another around the ring as it arrives, the count rolling up.
private struct V2Dial: View {
    var slices: [V2Mix.Slice]
    var total: Double
    var count: Int
    @Environment(\.v2u) private var u

    var body: some View {
        let d = 36 * u
        ZStack {
            // A soft dark blue disc behind the middle.
            RadialGradient(stops: [stop(0x131839, 0), stop(0x131839, 0.68, 0)], center: .center, startRadius: 0, endRadius: d / 2 * 1.4142)
            // The ring spins in as its segments light one after another, each swelling and
            // flaring white as it lights; then a ring of light ripples out once.
            V2Progress(replay: slices.map(\.id).joined(), delay: 0.15, animation: .timingCurve(0.3, 0.05, 0.2, 1, duration: 1.6)) { p in
                V2Ring(slices: slices, total: total, progress: p)
            }
            .v2Arrive(dy: 0, scale: 0.6, rotate: -110, response: 1.1, damping: 0.75)
            V2Progress(delay: 1.45, animation: .easeOut(duration: 1.1)) { p in
                Circle()
                    .strokeBorder(Color(hex: slices.first?.swatch ?? 0x576AFF), lineWidth: 1.6 * u)
                    .scaleEffect(1 + 0.24 * p)
                    .opacity(p > 0 && p < 1 ? 0.7 * (1 - p) : 0)
            }
            .allowsHitTesting(false)
            VStack(spacing: 0.5 * u) {
                V2Counter(value: Double(count), delay: 0.15, duration: 1.6) { Text("\(Int($0.rounded()))") }
                    .inter(8, .bold, track: -0.07).monospacedDigit().foregroundStyle(.white)
                    .padding(.vertical, -0.44 * u)
                Text(count == 1 ? "piece" : "pieces").inter(3.25, track: -0.012).foregroundStyle(V2.muted)
            }
            .v2Arrive(delay: 0.2, dy: 0, scale: 0.4, response: 0.6, damping: 0.6)
        }
        .frame(width: d, height: d)
    }
}

/// The segments themselves; `progress` 0→1 lights them clockwise from the top.
private struct V2Ring: View, Animatable {
    var slices: [V2Mix.Slice]
    var total: Double
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = size.width / 2, inner = outer * 0.755
            // Where each slice starts and ends, as fractions of the ring.
            var bounds: [(V2Mix.Slice, Double, Double)] = []
            var at = 0.0
            for s in slices {
                let share = s.value / total
                bounds.append((s, at, at + share))
                at += share
            }
            func color(_ f: Double, flare: Double) -> Color {
                guard let b = bounds.first(where: { f < $0.2 }) ?? bounds.last else { return .white }
                let t = (f - b.1) / max(b.2 - b.1, 0.0001)
                return mix(b.0.ring.0, b.0.ring.1, t, white: flare)
            }
            // Six segments fade in at a time as the light runs round.
            let lit: Double = progress * 56
            for k in 0..<50 {
                let deg: Double = 1 + Double(k) * 7.2
                let start: Double = deg * Double.pi / 180
                let end: Double = start + 5.8 * Double.pi / 180
                let a: Double = min(max((lit - Double(k)) / 6, 0), 1)
                // Half way through lighting, a segment is at its thickest and whitest.
                let swell: Double = sin(a * Double.pi)
                let inK: CGFloat = inner - (outer - inner) * CGFloat(0.55 * swell)
                let track = segment(c, outer, inner, start, end)
                if a < 1 { ctx.fill(track, with: .color(.white.opacity(0.06))) }
                if a > 0 {
                    let mid: Double = (deg + 2.9) / 360
                    let p = swell > 0.001 ? segment(c, outer, inK, start, end) : track
                    ctx.fill(p, with: .color(color(mid, flare: 0.65 * swell).opacity(a)))
                }
            }
        }
    }

    private func segment(_ c: CGPoint, _ outer: CGFloat, _ inner: CGFloat, _ start: Double, _ end: Double) -> Path {
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: .radians(start - .pi / 2), endAngle: .radians(end - .pi / 2), clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: .radians(end - .pi / 2), endAngle: .radians(start - .pi / 2), clockwise: true)
        p.closeSubpath()
        return p
    }

    private func mix(_ a: UInt32, _ b: UInt32, _ t: Double, white: Double) -> Color {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) / 255 }
        let t = min(max(t, 0), 1)
        func lerp(_ s: UInt32) -> Double {
            let v: Double = ch(a, s) + (ch(b, s) - ch(a, s)) * t
            return v + (1 - v) * white
        }
        return Color(.sRGB, red: lerp(16), green: lerp(8), blue: lerp(0), opacity: 1)
    }
}

// MARK: - Performance

struct V2Performance: View {
    var store: CollectionStore
    @Environment(\.v2u) private var u
    @State private var range = Range.month
    @State private var scrubbed: Date?
    @State private var days: [Day] = []
    @State private var highId: Int?
    @State private var lowId: Int?
    @Namespace private var chipSpace

    enum Range: String, CaseIterable {
        case day = "1D", week = "1W", month = "1M", quarter = "3M", year = "1Y", all = "ALL"

        var days: Int? {
            switch self {
            case .day: return 1
            case .week: return 7
            case .month: return 30
            case .quarter: return 90
            case .year: return 365
            case .all: return nil
            }
        }

        var phrase: String {
            switch self {
            case .day: return "Today"
            case .week: return "Past week"
            case .month: return "Past month"
            case .quarter: return "Past 3 months"
            case .year: return "Past year"
            case .all: return "All time"
            }
        }
    }

    struct Day: Identifiable, Equatable {
        var id: Int
        var date: Date
        var value: Double
    }

    private var key: String {
        "\(range.rawValue)-\(store.timeline.count)-\(store.timeline.last?.date ?? "")-\(store.timeline.last?.value ?? 0)"
    }

    private func prepare() {
        let all = range.days.map { Array(store.timeline.suffix($0 + 1)) } ?? store.timeline
        let step = max(1, all.count / 120)
        var out: [Day] = []
        for (i, p) in all.enumerated() where i % step == 0 || i == all.count - 1 {
            out.append(Day(id: i, date: p.day, value: p.value))
        }
        days = out
        highId = out.max { $0.value < $1.value }?.id
        lowId = out.min { $0.value < $1.value }?.id
    }

    private var shown: Day? {
        guard let scrubbed, !days.isEmpty else { return nil }
        var lo = 0, hi = days.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if days[mid].date < scrubbed { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(days[lo - 1].date.timeIntervalSince(scrubbed)) < abs(days[lo].date.timeIntervalSince(scrubbed)) { lo -= 1 }
        return days[lo]
    }

    /// The x-axis words under the chart, for the range.
    private var dateLabels: [String] {
        switch range {
        case .day: return ["24h ago", "16h ago", "8h ago", "Now"]
        case .week: return ["7d ago", "5d ago", "2d ago", "Today"]
        case .month: return ["30d ago", "20d ago", "10d ago", "Today"]
        case .quarter: return ["90d ago", "60d ago", "30d ago", "Today"]
        case .year: return ["12mo ago", "8mo ago", "4mo ago", "Today"]
        case .all:
            guard let a = days.first?.date, let b = days.last?.date else { return ["", "", "", "Today"] }
            let span = b.timeIntervalSince(a)
            let f: (Date) -> String = { $0.formatted(.dateTime.month(.abbreviated).year(.twoDigits)) }
            return [f(a), f(a.addingTimeInterval(span / 3)), f(a.addingTimeInterval(span * 2 / 3)), "Today"]
        }
    }

    var body: some View {
        let first = days.first?.value ?? 0
        let last = days.last?.value ?? 0
        let change = last - first
        let ratio = first > 0 ? change / first : nil
        let down = change < 0
        V2Block {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Performance").inter(6, .bold, track: -0.055).foregroundStyle(.white)
                    Spacer()
                    Text(range.phrase).inter(3.25, track: -0.012).foregroundStyle(V2.muted)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: range)
                }
                .v2Arrive(dy: 12)
                HStack(spacing: 1.8 * u) {
                    // Counts up on arrival and glides to each range's figure.
                    V2Counter(value: change, delay: 0.2) { Text(Format.signedMoney($0)) }
                        .inter(6.6, .bold, track: -0.055).monospacedDigit()
                        .foregroundStyle(down ? V2.down : V2.up)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if let ratio {
                        V2Pill(text: "\(down ? "↘" : "↗") \(Format.signedPercent(ratio).dropFirst())", tone: down ? .down : .up,
                               size: 3.5, padH: 2, padV: 1, radius: nil)
                            .contentTransition(.numericText(value: ratio))
                            .animation(.snappy, value: ratio)
                            .v2Arrive(delay: 0.5, dy: 0, scale: 0.5, anchor: .leading, response: 0.5)
                    }
                }
                .padding(.top, 2.5 * u)
                .padding(.bottom, 9 * u)
                if days.count > 1 {
                    plot
                    HStack {
                        ForEach(Array(dateLabels.enumerated()), id: \.offset) { i, label in
                            if i > 0 { Spacer(minLength: 0) }
                            Text(label).font(.inter(2.9 * u)).foregroundStyle(V2.muted)
                                .v2Arrive(delay: 0.5 + 0.08 * Double(i), dy: 8)
                        }
                    }
                    .padding(.top, 2 * u)
                }
                chips.padding(.top, 5 * u)
            }
        }
        .background {
            CSSRadial(rx: 0.7, ry: 0.48, at: UnitPoint(x: 0.79, y: 0.52), stops: [stop(0x293EFF, 0, 0x2B / 255.0), stop(0x293EFF, 1, 0)])
                .padding(.horizontal, -6 * u)
                .allowsHitTesting(false)
        }
        .task(id: key) { prepare() }
    }

    private var plot: some View {
        let scale = V2PlotScale(values: days.map(\.value))
        let x0 = days[0].date, x1 = max(days[days.count - 1].date, x0.addingTimeInterval(1))
        return ZStack(alignment: .topLeading) {
            // Three dashed lines with their values on the right.
            GeometryReader { g in
                ForEach(Array(scale.ticks.enumerated()), id: \.offset) { i, t in
                    let fractions: [CGFloat] = [0.76, 0.47, 0.18]
                    let y: CGFloat = g.size.height * fractions[i]
                    Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y)) }
                        .stroke(Color.white.opacity(31 / 255), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .v2Grow(delay: 0.08 * Double(i), duration: 1.0)
                    Text(V2PlotScale.label(t)).font(.inter(2.8 * u)).tracking(-0.035 * 2.8 * u).foregroundStyle(Color(hex: 0xB7AFC4))
                        .fixedSize()
                        .frame(width: g.size.width - u, alignment: .trailing)
                        .position(x: (g.size.width - u) / 2, y: y + 1.5 * u + 1.7 * u)
                        .v2Arrive(delay: 0.35 + 0.1 * Double(i), dx: 3 * u, dy: 0)
                }
            }
            // The line draws in from the left (again on each new range), the lit dot riding its
            // tip with the value counting in its bubble; then the dot follows your finger.
            V2Progress(replay: range, delay: 0.15) { p in
                ZStack {
                    V2Line(days: days, scale: scale, x0: x0, x1: x1, progress: p).equatable()
                    V2Tip(days: days, scale: scale, x0: x0, x1: x1, progress: p, shown: self.shown)
                        .allowsHitTesting(false)
                }
            }
            // The finger's position comes from a Chart with nothing drawn (it scrolls well with the page).
            Chart { RuleMark(x: .value("Day", x0)).foregroundStyle(.clear) }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXScale(domain: x0...x1)
                .chartXSelection(value: $scrubbed)
        }
        .frame(height: 41 * u)
        .padding(.trailing, u)
        .sensoryFeedback(trigger: self.shown?.id) { _, new in
            guard let new else { return nil }
            if new == highId { return .impact(weight: .heavy, intensity: 1) }
            if new == lowId { return .impact(weight: .medium, intensity: 0.9) }
            return .selection
        }
    }

    private var chips: some View {
        HStack(spacing: 0) {
            ForEach(Array(Range.allCases.enumerated()), id: \.element) { i, r in
                if i > 0 { Spacer(minLength: 0) }
                let on = r == range
                Button {
                    scrubbed = nil
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { range = r }
                } label: {
                    Text(r.rawValue).inter(3.3, .bold)
                        .foregroundStyle(on ? .white : Color(hex: 0xB7B2C3))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2.2 * u)
                        .background {
                            // The lit pill slides to the picked range.
                            if on {
                                CSSLinear(angle: 150, stops: [stop(0x687AFF, 0), stop(0x2538FF, 1)]).clipShape(Capsule())
                                    .matchedGeometryEffect(id: "pill", in: chipSpace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                // 16% of the track each, the rest shared out between them.
                .frame(width: (89 - 2.4) * u * 0.16)
                .v2Arrive(delay: 0.25 + 0.05 * Double(i), dy: 10, scale: 0.8, response: 0.55, damping: 0.7)
            }
        }
        .padding(1.2 * u)
        .background(Capsule().fill(Color(hex: 0x14151D)).v2Grow(delay: 0.15, anchor: .center, duration: 0.7))
        .sensoryFeedback(.selection, trigger: range)
    }
}

/// Where values sit on the chart: three round ticks at 76%, 47% and 18% of the height.
struct V2PlotScale: Equatable {
    var ticks: [Double]

    init(values: [Double]) {
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let mid = (lo + hi) / 2
        var pick: [Double] = [0, 1, 2]
        let mags = [1.0, 2.0, 2.5, 5.0]
        outer: for e in -2...9 {
            for m in mags {
                let s = m * pow(10, Double(e))
                let t1 = (mid / s).rounded() * s
                let t0 = t1 - s, t2 = t1 + s
                // The plot's edges sit 24/29 of a step under the low tick and 18/29 over the high one.
                if lo >= t0 - s * 24 / 29, hi <= t2 + s * 18 / 29 {
                    pick = [t0, t1, t2]
                    break outer
                }
            }
        }
        ticks = pick
    }

    /// Height fraction from the top for a value.
    func y(_ v: Double) -> CGFloat {
        let span = max(ticks[2] - ticks[0], 0.0001)
        return CGFloat(0.76 - (v - ticks[0]) / span * 0.58)
    }

    /// "$15K", "$12.5K", "$950", "$1.2M".
    static func label(_ v: Double) -> String {
        func trim(_ x: Double) -> String {
            let s = String(format: "%.1f", x)
            return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
        }
        if abs(v) >= 1_000_000 { return "$\(trim(v / 1_000_000))M" }
        if abs(v) >= 1000 { return "$\(trim(v / 1000))K" }
        return "$\(Int(v.rounded()))"
    }
}

/// The value line and the faint fill under it: straight segments, drawn up to `progress`
/// (0→1 across the width) as it arrives, then left alone while you scrub.
private struct V2Line: View, Equatable, Animatable {
    var days: [V2Performance.Day]
    var scale: V2PlotScale
    var x0: Date
    var x1: Date
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// The points (as fractions of the plot) up to `progress`, the last one cut between two days.
    static func points(_ days: [V2Performance.Day], _ scale: V2PlotScale, _ x0: Date, _ x1: Date, _ progress: Double) -> [(CGPoint, Double)] {
        let span: Double = max(x1.timeIntervalSince(x0), 1)
        let all: [(CGPoint, Double)] = days.map { d -> (CGPoint, Double) in
            let fx = CGFloat(d.date.timeIntervalSince(x0) / span)
            return (CGPoint(x: fx, y: scale.y(d.value)), d.value)
        }
        let cut = CGFloat(min(max(progress, 0), 1))
        var out: [(CGPoint, Double)] = []
        for (i, p) in all.enumerated() {
            if p.0.x <= cut { out.append(p); continue }
            if i > 0 {
                let a = all[i - 1]
                let t = (cut - a.0.x) / max(p.0.x - a.0.x, 0.0001)
                out.append((CGPoint(x: cut, y: a.0.y + (p.0.y - a.0.y) * t), a.1 + (p.1 - a.1) * Double(t)))
            }
            break
        }
        return out
    }

    var body: some View {
        Canvas { ctx, size in
            let pts: [CGPoint] = Self.points(days, scale, x0, x1, progress).map { CGPoint(x: $0.0.x * size.width, y: $0.0.y * size.height) }
            guard pts.count > 1, let first = pts.first, let last = pts.last else { return }
            var line = Path()
            line.addLines(pts)
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            let color = Color(hex: 0x647DFF)
            ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.19), color.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(Color(hex: 0x526FFF)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The dot at the line's tip while it draws (its bubble counting the value), then at the end
/// or under your finger.
private struct V2Tip: View, Animatable {
    var days: [V2Performance.Day]
    var scale: V2PlotScale
    var x0: Date
    var x1: Date
    var progress: Double
    var shown: V2Performance.Day?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { g in
            let point: (CGPoint, Double)? = {
                if progress >= 1, let shown {
                    let span: Double = max(x1.timeIntervalSince(x0), 1)
                    let fx = CGFloat(shown.date.timeIntervalSince(x0) / span)
                    return (CGPoint(x: min(max(fx, 0), 1), y: scale.y(shown.value)), shown.value)
                }
                return V2Line.points(days, scale, x0, x1, progress).last
            }()
            if let point, progress > 0.01 {
                // Once the line is drawn, its end dot pulses (not while your finger is on it).
                V2Dot(value: point.1, pulse: progress >= 1 && shown == nil)
                    .position(x: point.0.x * g.size.width, y: point.0.y * g.size.height)
                    .opacity(min(progress * 8, 1))
            }
        }
    }
}

/// The lit dot at the line's end and its value in a blue bubble above.
private struct V2Dot: View {
    var value: Double
    var pulse = false
    @Environment(\.v2u) private var u

    var body: some View {
        let d = 2.5 * u
        ZStack {
            if pulse {
                V2Pulse(color: Color(hex: 0x537BFF), size: d + 2 * u, reach: 2.8)
                    .frame(width: d + 2 * u, height: d + 2 * u)
            }
            Circle().fill(Color(hex: 0x486AFF)).frame(width: d * 2.4, height: d * 2.4).blur(radius: 2.5 * u)
            Circle().fill(Color(hex: 0x537BFF).opacity(0x38 / 255.0)).frame(width: d + 4.8 * u, height: d + 4.8 * u)
            Circle().fill(Color(hex: 0x3655FF)).frame(width: d + 2 * u, height: d + 2 * u)
            Circle().fill(.white).frame(width: d, height: d)
        }
        .frame(width: d, height: d)
        .overlay(alignment: .bottomTrailing) {
            Text(Format.money(value))
                .inter(3.2, .bold)
                .monospacedDigit()
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 2.1 * u)
                .padding(.vertical, 1.3 * u)
                .background(RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous).fill(Color(hex: 0x3853FA)))
                .alignmentGuide(.bottom) { $0[.bottom] + 5.6 * u }
                .alignmentGuide(.trailing) { $0[.trailing] - 0.9 * u }
        }
    }
}

// MARK: - Highlights

struct V2Highlights: View {
    var store: CollectionStore
    @Environment(\.v2u) private var u

    var body: some View {
        let holdings = store.holdings
        let star = holdings.filter { ($0.gain ?? 0) > 0 && !$0.isManual }.max { ($0.gain ?? 0) < ($1.gain ?? 0) }
        let mover = weekMover(holdings, except: star?.id)
        if star != nil || mover != nil {
            V2Block {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Highlights").inter(6, .bold, track: -0.055).foregroundStyle(.white)
                        .v2Arrive(dy: 12)
                    if let star {
                        V2StarCard(holding: star, series: store.series(star.identity))
                            .v2Arrive(delay: 0.05, dy: 34, scale: 0.96, response: 0.8)
                            .padding(.top, 4.5 * u)
                    }
                    if let m = mover {
                        V2MoveCard(holding: m.0, ratio: m.1, dollars: m.2, series: store.series(m.0.identity, days: 30))
                            .v2Arrive(delay: 0.18, dy: 34, scale: 0.96, response: 0.8)
                            .padding(.top, (star == nil ? 4.5 : 3) * u)
                    }
                }
            }
        }
    }

    /// The piece whose worth moved most this week, in dollars.
    private func weekMover(_ holdings: [HoldingView], except: String?) -> (HoldingView, Double, Double)? {
        holdings.compactMap { h -> (HoldingView, Double, Double)? in
            guard h.id != except, !h.isManual, let v = h.value, v > 0, let p = store.move(h, days: 7), abs(p) >= 0.05, p > -100 else { return nil }
            return (h, p / 100, v - v / (1 + p / 100))
        }
        .max { abs($0.2) < abs($1.2) }
    }
}

/// The piece in a highlight card: a sealed box bare, a card or slab as it is.
private struct V2SpotArt: View {
    var holding: HoldingView
    var width: CGFloat

    var body: some View {
        let sealed = holding.product?.isSealed == true && !holding.identity.isGraded
        Group {
            if sealed {
                ProductImage(product: holding.product, cornerRadius: 0, caption: false)
                    .frame(width: width, height: width * 1.15)
            } else if holding.identity.isGraded {
                // Kept short enough to stay above the star card's strip.
                HoldingArt(product: holding.product, identity: holding.identity, cornerRadius: 4, caption: false)
                    .frame(width: width * 0.66, height: width * 0.66 * 1.6)
            } else {
                HoldingArt(product: holding.product, identity: holding.identity, cornerRadius: 4, caption: false)
                    .frame(width: width * 0.75, height: width * 0.75 * 1.395)
            }
        }
    }
}

private struct V2StarCard: View {
    var holding: HoldingView
    var series: [TimelinePoint]
    @Environment(\.v2u) private var u
    @Environment(\.openHolding) private var openHolding

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5 * u, style: .continuous)
        Button { openHolding(holding.identity) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("✦\u{00A0}\u{00A0}Portfolio star").inter(3.15, .bold, track: -0.02).foregroundStyle(Color(hex: 0xFFCF92))
                    .v2Arrive(delay: 0.2, dx: -14, dy: 0)
                Text(holding.product.map(ActionsSheet.shortName) ?? "")
                    .inter(4.85, .bold, track: -0.05)
                    .lineSpacing(-0.1 * 4.85 * u)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .frame(width: 51 * u, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 3 * u)
                HStack(spacing: 2 * u) {
                    V2Counter(value: holding.gain ?? 0, delay: 0.3) { Text(Format.signedMoney($0)) }.inter(6.5, .bold, track: -0.06).monospacedDigit().foregroundStyle(V2.up)
                    V2Pill(text: pct(holding.gainRatio), tone: V2Pill.tone(holding.gainRatio))
                        .v2Arrive(delay: 0.55, dy: 0, scale: 0.4, anchor: .leading, response: 0.5, damping: 0.6)
                }
                // Paid · Worth · the last 90 days, on a dark strip across the foot.
                HStack(alignment: .center) {
                    column("Paid", holding.costBasis, Format.money)
                        .v2Arrive(delay: 0.35, dy: 10)
                    Spacer(minLength: 4)
                    column("Worth", holding.value ?? 0, Format.money)
                        .v2Arrive(delay: 0.42, dy: 10)
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: u) {
                        Text("Last 90 days").inter(3.25, track: -0.012).foregroundStyle(Color(hex: 0xD3C8CF))
                        V2Spark(values: series.map(\.value), color: V2.up).frame(width: 28 * u, height: 7 * u)
                            .v2DrawIn(delay: 0.5, duration: 1.1)
                            .overlay { V2SparkEnd(values: series.map(\.value), color: V2.up, delay: 1.55) }
                    }
                    .v2Arrive(delay: 0.49, dy: 10)
                }
                .padding(.horizontal, 5 * u)
                .padding(.top, 3.5 * u)
                .padding(.bottom, 4 * u)
                .background(Color(hex: 0x140D19).opacity(0xC9 / 255.0))
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0x21 / 255.0)).frame(height: 1) }
                .padding(.horizontal, -5 * u)
                .padding(.top, 5 * u)
                .padding(.bottom, -4 * u)
            }
            .padding(5 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    CSSLinear(angle: 145, stops: [stop(0x4F160F, 0), stop(0x210E19, 0.72)])
                    CSSRadial(rx: 0.56, ry: 0.95, at: UnitPoint(x: 0.95, y: 0.33),
                              stops: [stop(0xFFAD15, 0), stop(0xFF4200, 0.46), stop(0xFF4200, 0.99, 0)])
                    GeometryReader { g in
                        // The rings ripple out from the glow.
                        V2Orbit().frame(width: g.size.width, height: g.size.height * 0.75)
                            .v2Arrive(delay: 0.15, dy: 0, scale: 0.6, anchor: UnitPoint(x: 0.82, y: 0.42), response: 1.3)
                    }
                }
                .drawingGroup()
            }
            .overlay(alignment: .topTrailing) {
                V2SpotArt(holding: holding, width: 24 * u)
                    .rotationEffect(.degrees(10))
                    // The piece tumbles in from the right and settles at its angle.
                    .v2Arrive(delay: 0.25, dx: 12 * u, dy: -4 * u, scale: 0.7, rotate: 28, response: 0.85)
                    .shadow(color: Color(hex: 0x1E060C).opacity(0x90 / 255.0), radius: 2 * u, x: u, y: 3 * u)
                    .padding(.trailing, 5.5 * u)
                    .padding(.top, 5 * u)
                    .allowsHitTesting(false)
            }
            .v2Shine(delay: 0.8, duration: 1.1, strength: 0.2)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0x20 / 255.0), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(V2Press())
    }

    private func column(_ label: String, _ value: Double, _ format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: u) {
            Text(label).inter(3.25, track: -0.012).foregroundStyle(Color(hex: 0xD3C8CF))
            V2Counter(value: value, delay: 0.45) { Text(format($0)) }.inter(3.8).monospacedDigit().foregroundStyle(.white)
        }
    }
}

private struct V2MoveCard: View {
    var holding: HoldingView
    var ratio: Double
    var dollars: Double
    var series: [TimelinePoint]
    @Environment(\.v2u) private var u
    @Environment(\.openHolding) private var openHolding

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5 * u, style: .continuous)
        let down = dollars < 0
        Button { openHolding(holding.identity) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(down ? "↘" : "↗")\u{00A0}\u{00A0}Biggest move this week").inter(3.15, .bold, track: -0.02).foregroundStyle(Color(hex: 0xF2CAFF))
                    .v2Arrive(delay: 0.3, dx: -14, dy: 0)
                Text(holding.product.map(ActionsSheet.shortName) ?? "")
                    .inter(4.85, .bold, track: -0.05)
                    .lineSpacing(-0.1 * 4.85 * u)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .frame(width: 51 * u, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 3 * u)
                HStack(spacing: 2 * u) {
                    V2Counter(value: dollars, delay: 0.4) { Text(Format.signedMoney($0)) }.inter(6.5, .bold, track: -0.06).monospacedDigit().foregroundStyle(down ? V2.down : V2.up)
                    V2Pill(text: pct(ratio), tone: down ? .down : .up, downText: 0xFF92B8)
                        .v2Arrive(delay: 0.65, dy: 0, scale: 0.4, anchor: .leading, response: 0.5, damping: 0.6)
                }
                if series.count > 1 {
                    V2Spark(values: series.map(\.value), color: down ? Color(hex: 0xFF92BE) : V2.up)
                        .frame(width: 30 * u, height: 7 * u)
                        .v2DrawIn(delay: 0.6, duration: 1.1)
                        .overlay { V2SparkEnd(values: series.map(\.value), color: down ? Color(hex: 0xFF92BE) : V2.up, delay: 1.65) }
                        .padding(.leading, u)
                }
            }
            .padding(5 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    CSSLinear(angle: 130, stops: [stop(0x2F1464, 0), stop(0x180D29, 1)])
                    CSSRadial(rx: 0.52, ry: 1.1, at: UnitPoint(x: 0.93, y: 0.54),
                              stops: [stop(0xFF51BE, 0), stop(0xAC00FF, 0.44), stop(0xAC00FF, 0.97, 0)])
                    // The stripes sweep in from the left.
                    V2Stripes()
                        .v2Arrive(delay: 0.25, dx: -50, dy: 0, response: 1.2)
                }
                .drawingGroup()
            }
            .overlay(alignment: .topTrailing) {
                V2SpotArt(holding: holding, width: 26 * u)
                    .rotationEffect(.degrees(8))
                    .v2Arrive(delay: 0.35, dx: 12 * u, dy: -4 * u, scale: 0.7, rotate: 28, response: 0.85)
                    .shadow(color: Color(hex: 0x1E060C).opacity(0x90 / 255.0), radius: 2 * u, x: u, y: 3 * u)
                    .padding(.trailing, 4.5 * u)
                    .padding(.top, 10 * u)
                    .allowsHitTesting(false)
            }
            .v2Shine(delay: 0.8, duration: 1.1, strength: 0.2)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0x20 / 255.0), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(V2Press())
    }
}

/// CSS `skewX(-15deg)` about the middle of a box `h` tall.
private func skew(_ h: CGFloat) -> CGAffineTransform {
    let t: CGFloat = -0.267949 // tan(-15°)
    return CGAffineTransform(a: 1, b: 0, c: t, d: 1, tx: -t * h / 2, ty: 0)
}

/// The star card's thin elliptical rings, slanted, fading in towards the right.
private struct V2Orbit: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Canvas { ctx, _ in
                let c = CGPoint(x: w * 0.82, y: h * 0.42)
                let rx = w * 0.38, ry = h * 0.55
                for k in 0..<24 {
                    let f = 0.0835 + 0.11 * CGFloat(k)
                    let r = CGRect(x: c.x - rx * f, y: c.y - ry * f, width: rx * f * 2, height: ry * f * 2)
                    ctx.stroke(Path(ellipseIn: r), with: .color(.white.opacity(0.8)), lineWidth: max(0.6, rx * 0.004))
                }
            }
            .mask(CSSLinear(angle: 100, stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.6), location: 1)]))
            .transformEffect(skew(h))
        }
    }
}

/// The move card's fine diagonal lines, slanted, fading in towards the right.
private struct V2Stripes: View {
    @Environment(\.v2u) private var u

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Canvas { ctx, _ in
                let a: CGFloat = 119 * CGFloat.pi / 180
                let d = CGPoint(x: sin(a), y: -cos(a))
                let n = CGPoint(x: -d.y, y: d.x)
                let gap = 2.9 * u
                let reach = (w + h) * 1.2
                var p = Path()
                var s = -reach
                while s < reach {
                    let o = CGPoint(x: w / 2 + d.x * s, y: h / 2 + d.y * s)
                    p.move(to: CGPoint(x: o.x - n.x * reach, y: o.y - n.y * reach))
                    p.addLine(to: CGPoint(x: o.x + n.x * reach, y: o.y + n.y * reach))
                    s += gap
                }
                ctx.stroke(p, with: .color(.white.opacity(0xBB / 255.0)), lineWidth: 0.15 * u)
            }
            .mask(CSSLinear(angle: 100, stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.6), location: 1)]))
            .transformEffect(skew(h))
        }
    }
}

/// The lit dot at a sparkline's end, popping in once the line has drawn, then pulsing.
private struct V2SparkEnd: View {
    var values: [Double]
    var color: Color
    var delay: Double
    @Environment(\.v2u) private var u

    var body: some View {
        GeometryReader { g in
            if values.count > 1, let lo = values.min(), let hi = values.max(), let v = values.last {
                let f: CGFloat = CGFloat((v - lo) / max(hi - lo, 0.0001))
                let y: CGFloat = g.size.height * (0.88 - 0.8 * f)
                let d: CGFloat = 1.7 * u
                ZStack {
                    V2Pulse(color: color, size: d, reach: 3.4).frame(width: d, height: d)
                    Circle().fill(color).frame(width: d, height: d)
                    Circle().fill(.white).frame(width: d * 0.45, height: d * 0.45)
                }
                .v2Arrive(delay: delay, dy: 0, scale: 0.1, response: 0.45, damping: 0.5)
                .position(x: g.size.width, y: y)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A small line chart with a faint fill: straight segments, the low near the foot.
private struct V2Spark: View, Equatable {
    var values: [Double]
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
            let span = max(hi - lo, 0.0001)
            let last = CGFloat(values.count - 1)
            let pts: [CGPoint] = values.enumerated().map { i, v -> CGPoint in
                let f = CGFloat((v - lo) / span)
                return CGPoint(x: size.width * CGFloat(i) / last, y: size.height * (0.88 - 0.8 * f))
            }
            var line = Path()
            line.addLines(pts)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.15), color.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Recently added

struct V2Recent: View {
    var items: [CollectionStore.RecentPurchase]
    @Environment(\.v2u) private var u
    @Environment(\.openHolding) private var openHolding

    private static let glows: [UInt32] = [0xFF6200, 0x008AFF, 0x991DFF, 0x06CCC5]

    var body: some View {
        let latest = Array(items.prefix(4))
        if !latest.isEmpty {
            // Days in order, newest first, each with its entries.
            let days = latest.reduce(into: [(String, [CollectionStore.RecentPurchase])]()) { out, item in
                if let i = out.firstIndex(where: { $0.0 == item.entry.date }) { out[i].1.append(item) } else { out.append((item.entry.date, [item])) }
            }
            V2Block {
                VStack(alignment: .leading, spacing: 0) {
                    V2Heading(title: "Recently added") {
                        NavigationLink(value: MorePage.activity) {
                            Text("See all\u{00A0} →").inter(3.5, track: -0.025).foregroundStyle(V2.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(days, id: \.0) { day, entries in
                            HStack(spacing: 2 * u) {
                                Text(Format.isoDay.date(from: day)?.formatted(.dateTime.month(.wide).day().year()) ?? day)
                                    .inter(3.35).foregroundStyle(Color(hex: 0xA9ACC1))
                                    .v2Arrive(dx: -12, dy: 0)
                                Rectangle().fill(V2.line).frame(height: 1)
                                    .v2Grow(delay: 0.1, duration: 0.9)
                            }
                            .padding(.bottom, 1.6 * u)
                            ForEach(entries) { item in
                                let index = latest.firstIndex { $0.id == item.id } ?? 0
                                row(item, glow: Self.glows[index % Self.glows.count], index: index)
                                    .v2Arrive(delay: 0.07 * Double(index), dx: 28, dy: 0)
                            }
                        }
                    }
                    .padding(.top, 5 * u)
                }
            }
        }
    }

    private func row(_ item: CollectionStore.RecentPurchase, glow: UInt32, index: Int) -> some View {
        Button { openHolding(item.entry.identity) } label: {
            HStack(spacing: 3.6 * u) {
                thumb(item, glow: glow, index: index)
                VStack(alignment: .leading, spacing: u) {
                    Text(item.product.map(ActionsSheet.shortName) ?? "").inter(4.25, .bold).foregroundStyle(.white).lineLimit(1)
                    Text("\(Int(item.entry.quantity)) × \(Format.money(item.entry.unitPrice)) paid").inter(3.35, track: -0.012)
                        .monospacedDigit().foregroundStyle(V2.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: u) {
                    Group {
                        if let v = item.value {
                            V2Counter(value: v, delay: 0.1 + 0.07 * Double(index)) { Text(Format.money($0)) }
                        } else {
                            Text(Format.money(item.value))
                        }
                    }
                    .inter(4.25, .bold).monospacedDigit().foregroundStyle(.white)
                    V2Pill(text: pct(item.change), tone: V2Pill.tone(item.change), size: 3.15)
                        .v2Arrive(delay: 0.3 + 0.07 * Double(index), dy: 0, scale: 0.4, anchor: .trailing, response: 0.5, damping: 0.6)
                }
            }
            .padding(.vertical, 2.2 * u)
            .contentShape(Rectangle())
        }
        .buttonStyle(V2Press())
    }

    private func thumb(_ item: CollectionStore.RecentPurchase, glow: UInt32, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3 * u, style: .continuous)
        let w = 16 * u, h = 17.5 * u
        let sealed = item.product?.isSealed == true && !item.entry.identity.isGraded
        return ZStack {
            Color(hex: 0x100C17)
            // The glow from the top right, the ellipse the design's "at 70% 25%" draws.
            EllipticalGradient(stops: [stop(glow, 0), stop(glow, 1, 0)], center: UnitPoint(x: 0.7, y: 0.25),
                               startRadiusFraction: 0, endRadiusFraction: 1.15)
            Group {
                if sealed {
                    ProductImage(product: item.product, cornerRadius: 0, caption: false)
                        .frame(width: 11 * u, height: 12 * u)
                } else {
                    HoldingArt(product: item.product, identity: item.entry.identity, cornerRadius: u, caption: false)
                        .frame(width: 9.5 * u, height: 9.5 * u * (item.entry.identity.isGraded ? 1.6 : 1.395))
                }
            }
            .rotationEffect(.degrees(-8))
            .shadow(color: .black.opacity(0.6), radius: 0.7 * u, y: u)
            // The piece flips into its tilt a beat after the row arrives.
            .v2Arrive(delay: 0.12 + 0.07 * Double(index), dy: 0, scale: 0.7, rotate: 22, response: 0.6)
        }
        .frame(width: w, height: h)
        .clipShape(shape)
        .overlay(alignment: .top) {
            shape.stroke(Color.white.opacity(0x21 / 255.0), lineWidth: 1)
                .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.08)))
        }
    }
}
