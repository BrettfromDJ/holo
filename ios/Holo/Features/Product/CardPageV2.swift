import Charts
import SwiftUI
import UIKit

// The card page in the owner's Coradex-V2 design (Dec 2026, "02-Open"): a hero lit in the card's
// own colours, the price and its changes, Your position, the price history, eBay sales, purchase
// history and similar cards, all straight on the page (no panels). Sizes are in the design's
// unit `u` = 1% of the page width (`\.v2u`), Inter throughout, the Portfolio page's colours (`V2`).

private func hex(_ v: UInt32, _ at: CGFloat, _ alpha: Double = 1) -> Gradient.Stop {
    Gradient.Stop(color: Color(hex: v).opacity(alpha), location: at)
}

// MARK: - The card's colours

/// The main hue of a product's picture, for the hero's light: read once from a small copy of the
/// picture (the artwork's middle for a card, so the yellow border and the text box don't count),
/// kept in memory and on the phone so the page never flickers between colours.
@MainActor
enum CardPalette {
    private static var memory: [String: Double] = [:]
    private static let store = UserDefaults.standard
    private static let storeKey = "card-hues-v2"

    private static func saved() -> [String: Double] { store.dictionary(forKey: storeKey) as? [String: Double] ?? [:] }

    /// The picture whose colours count.
    static func url(_ product: Product?) -> URL? { product?.imageURL ?? product?.smallTCGplayerURL }

    /// A hue already worked out (no waiting).
    static func known(_ product: Product?) -> Double? {
        guard let key = url(product)?.absoluteString else { return nil }
        if let hit = memory[key] { return hit }
        if let hit = saved()[key] { memory[key] = hit; return hit }
        return nil
    }

    /// The hue in degrees (0–360), or nil when the picture has no real colour (then the page
    /// keeps the Portfolio page's blue).
    static func hue(_ product: Product?) async -> Double? {
        if let hit = known(product) { return hit }
        guard let url = url(product) else { return nil }
        let sealed = product?.isSealed == true
        guard let image = await ImageCache.shared.load(url, maxPixel: 160), let cg = image.cgImage else { return nil }
        let found = await Task.detached(priority: .utility) { Self.dominantHue(cg, sealed: sealed) }.value
        guard let found else { return nil }
        let key = url.absoluteString
        memory[key] = found
        var all = saved()
        if all.count > 600 { all.removeAll() }
        all[key] = found
        store.set(all, forKey: storeKey)
        return found
    }

    /// The strongest colour family in the picture: pixels weighted by how vivid and bright they
    /// are (greys, near-whites and near-blacks don't count), grouped into 24 hue buckets, the
    /// heaviest bucket and its neighbours averaged.
    nonisolated static func dominantHue(_ image: CGImage, sealed: Bool) -> Double? {
        let side = 40
        let w = CGFloat(image.width), h = CGFloat(image.height)
        // A card's artwork window; a sealed product's whole picture.
        let crop: CGRect = sealed ? CGRect(x: 0, y: 0, width: w, height: h)
            : CGRect(x: w * 0.12, y: h * 0.11, width: w * 0.76, height: h * 0.44)
        guard let part = image.cropping(to: crop.integral) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drew: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return nil }
        var buckets = [Double](repeating: 0, count: 24)
        var sumX = [Double](repeating: 0, count: 24)
        var sumY = [Double](repeating: 0, count: 24)
        for i in 0..<(side * side) {
            let a = Double(pixels[i * 4 + 3]) / 255
            guard a > 0.5 else { continue }
            let r = Double(pixels[i * 4]) / 255 / a
            let g = Double(pixels[i * 4 + 1]) / 255 / a
            let b = Double(pixels[i * 4 + 2]) / 255 / a
            let mx = max(r, g, b), mn = min(r, g, b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            guard sat > 0.35, mx > 0.28 else { continue }
            var hue: Double
            let d = mx - mn
            if mx == r { hue = (g - b) / d } else if mx == g { hue = (b - r) / d + 2 } else { hue = (r - g) / d + 4 }
            hue *= 60
            if hue < 0 { hue += 360 }
            // Yellows (the art's frame, the card's border) count for much less: the card's
            // own colour wins (Charizard reads orange-red, not gold).
            let yellow = hue > 38 && hue < 68
            let weight: Double = sat * sat * mx * (yellow ? 0.25 : 1)
            let k = Int(hue / 15) % 24
            buckets[k] += weight
            sumX[k] += cos(hue * .pi / 180) * weight
            sumY[k] += sin(hue * .pi / 180) * weight
        }
        guard let best = buckets.indices.max(by: { buckets[$0] < buckets[$1] }), buckets[best] > 2 else { return nil }
        var x = 0.0, y = 0.0
        for k in [best - 1, best, best + 1] {
            let j = (k + 24) % 24
            x += sumX[j]
            y += sumY[j]
        }
        var deg = atan2(y, x) * 180 / .pi
        if deg < 0 { deg += 360 }
        return deg
    }
}

/// The hero's light (the owner's Card Studio design, Dec 2026): a deep navy-to-violet wash, an
/// electric blue light high on the right (the same on every card), a glow behind the card in the
/// card's own colour (Charizard orange, Gengar violet, water cards cyan), faint outlined
/// "threads", and a fade to the page's near-black at the bottom.
struct CardHeroBackground: View {
    /// The card's hue; nil keeps the glow blue.
    var hue: Double?
    /// The card's glow is shown (it fades in once its colour is known).
    var glow = true

    /// (location, strength) from 0.32 out to the edge on a smooth ease-out curve, so no edge shows.
    private static let falloff: [(Double, Double)] = (1...10).map { i in
        let t = Double(i) / 10
        let x = 1 - t
        return (0.32 + 0.68 * t, x * x * (3 - 2 * x))
    }

    private static func hsb(_ h: Double, _ s: Double, _ b: Double) -> Color {
        var x = h.truncatingRemainder(dividingBy: 360)
        if x < 0 { x += 360 }
        return Color(hue: x / 360, saturation: s, brightness: b)
    }

    var body: some View {
        let h: Double = hue ?? 228
        // Charizard's (#ffab04 core, #ff5000 ring) as steps round the wheel from the card's hue.
        let light = Self.hsb(h + 21, 0.98, 1)
        let main = Self.hsb(h, 1, 1)
        ZStack {
            CSSLinear(angle: 155, stops: [hex(0x101231, 0.03), hex(0x261370, 0.40), hex(0x090A0E, 0.89)])
            CSSRadial(rx: 0.9, ry: 0.8, at: UnitPoint(x: 1.04, y: 0.17),
                      stops: [hex(0x168CFF, 0), hex(0x293EFF, 0.36), hex(0x293EFF, 0.8, 0)])
            // A wider glow that eases out gradually (it ended in a hard ring).
            CSSRadial(rx: 0.72, ry: 0.6, at: UnitPoint(x: 0.48, y: 0.63),
                      stops: [.init(color: light.opacity(0.85), location: 0.12), .init(color: main.opacity(0.8), location: 0.32)]
                        + Self.falloff.map { .init(color: main.opacity(0.8 * $0.1), location: $0.0) })
                .opacity(glow ? 1 : 0)
            CardThreads()
            LinearGradient(stops: [.init(color: V2.bg.opacity(0), location: 0.69), .init(color: V2.bg, location: 0.99)],
                           startPoint: .top, endPoint: .bottom)
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

/// Seventeen faint rounded outlines fanned behind the card, fading out at both ends.
private struct CardThreads: View {
    @Environment(\.v2u) private var u

    var body: some View {
        Canvas { ctx, _ in
            let w = 84 * u, h = 92 * u
            let center = CGPoint(x: 31 * u + w / 2, y: 23 * u + h / 2)
            for i in 0..<17 {
                var c = ctx
                c.translateBy(x: center.x, y: center.y)
                c.rotate(by: .degrees(15 + Double(i) * 3))
                c.translateBy(x: CGFloat(i) * u, y: 0)
                let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                c.stroke(Path(roundedRect: rect, cornerRadius: 10 * u, style: .continuous),
                         with: .color(Color(hex: 0xBAF5FF).opacity(0x41 / 255.0)), lineWidth: 0.27 * u)
            }
        }
        .mask {
            CSSLinear(angle: 110, stops: [.init(color: .clear, location: 0.48), .init(color: .black.opacity(0xBB / 255.0), location: 0.78),
                                          .init(color: .clear, location: 0.99)])
        }
    }
}

/// The card page's colours beyond the Portfolio page's (`V2`).
enum CardStudio {
    static let actionTop = Color(hex: 0x536DFF)
    static let actionBottom = Color(hex: 0x3531FC)
    static let mint = Color(hex: 0x4BE6AB)
    static let red = Color(hex: 0xFF687D)
    /// The active tab's underline.
    static let tab = Color(hex: 0x6981FF)
    /// A picked range or grade.
    static let picked = Color(hex: 0x4056FF)
    static let link = Color(hex: 0xA5B6FF)
    /// Quiet text: labels beside headings, small lines under figures.
    static let label = Color(hex: 0xBEBEC9)
    static let muted = Color(hex: 0xA6A6B0)
    static let line = Color.white.opacity(0x18 / 255.0)
    static let field = Color(hex: 0x222227)
    /// The cents: white, faded.
    static let cents = Color.white.opacity(0.5)

    /// "$1,000" white with ".69" smaller and faded (`centsFont`, when given, sets their size).
    /// `centsTracking` is the cents' own letter spacing: the big figure's tight spacing, in
    /// points, squeezed the small cents into each other and cut off the last digit.
    static func price(_ value: Double, centsFont: Font? = nil, centsTracking: CGFloat = 0) -> Text {
        let s = Format.money(value)
        guard let dot = s.lastIndex(of: ".") else { return Text(s) }
        var tail = Text(String(s[dot...])).foregroundColor(cents).tracking(centsTracking)
        if let centsFont { tail = tail.font(centsFont) }
        return Text(String(s[..<dot])) + tail
    }

    /// The sign as text as well as colour: "↗ 8.8%", "↘ 5.7%", "0.0%".
    static func arrowPercent(_ ratio: Double?) -> String {
        guard let r = ratio, r.isFinite else { return "—" }
        if abs(r) < 0.0005 { return "0.0%" }
        return (r > 0 ? "↗\u{2009}" : "↘\u{2009}") + String(format: "%.1f%%", abs(r) * 100)
    }
}

/// The blue action pill (Add more): #536dff → #3531fc with a faint light along its top.
struct CardActionLabel: View {
    var title: String
    var icon: String = "plus"
    @Environment(\.v2u) private var u

    var body: some View {
        HStack(spacing: 1.6 * u) {
            Image(systemName: icon).font(.system(size: 3.6 * u, weight: .bold))
            Text(title).lineLimit(1)
        }
        .inter(3.65, .bold)
        .foregroundStyle(.white)
        .padding(.horizontal, 4.2 * u)
        .padding(.vertical, 3.35 * u)
        .frame(minHeight: 44)
        .shadow(color: .black.opacity(0.28), radius: 0, y: 1)
        .background(SculptedCapsule(top: CardStudio.actionTop, bottom: CardStudio.actionBottom, shadow: CardStudio.actionBottom))
        .contentShape(Capsule())
    }
}

/// A raised, sculpted capsule (the owner's "more sculpted and 3D"): lit from above, a glossy
/// top, a darker underside, a bright top rim fading to a dark bottom rim, and a soft drop shadow
/// on a plain shape (never over glass).
struct SculptedCapsule: View {
    var top: Color
    var bottom: Color
    var shadow: Color = .black
    /// Smaller pills get a smaller shadow.
    var depth: CGFloat = 1

    var body: some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            // Gloss across the top half.
            Capsule().fill(LinearGradient(stops: [.init(color: .white.opacity(0.24), location: 0),
                                                  .init(color: .white.opacity(0.06), location: 0.45),
                                                  .init(color: .clear, location: 0.55)],
                                          startPoint: .top, endPoint: .bottom))
                .padding(1)
            // A darker underside.
            Capsule().fill(LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                                  .init(color: .black.opacity(0.22), location: 1)],
                                          startPoint: .top, endPoint: .bottom))
            // Rim: bright on top, dark underneath.
            Capsule().strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.5), location: 0),
                                                          .init(color: .white.opacity(0.08), location: 0.5),
                                                          .init(color: .black.opacity(0.35), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .background(
            Capsule().fill(shadow.opacity(0.45))
                .blur(radius: 5 * depth).offset(y: 3 * depth)
        )
    }
}

/// The track a sculpted pill sits in: pressed into the page (dark at the top edge, a faint
/// light lip at the bottom).
struct SunkenCapsule: View {
    var fill: Color = Color(hex: 0x1C1C21)

    var body: some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [fill.opacity(0.75), fill], startPoint: .top, endPoint: .bottom))
            Capsule().strokeBorder(LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0),
                                                          .init(color: .clear, location: 0.5),
                                                          .init(color: .white.opacity(0.1), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }
}

/// A section heading with a quiet note on the right ("Price history · Past 3 months").
struct CardTitleRow<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.v2u) private var u

    var body: some View {
        HStack(alignment: .center, spacing: 2 * u) {
            Text(title).inter(5.6, .bold, track: -0.05).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 2 * u)
            trailing()
        }
        .padding(.bottom, 4 * u)
    }
}

/// A heading after a hairline: Purchase history, Similar cards.
struct CardBreakTitle: View {
    var title: String
    @Environment(\.v2u) private var u

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardStudio.line.frame(height: 1)
            Text(title).inter(5.6, .bold, track: -0.05).foregroundStyle(.white)
                .padding(.top, 6 * u)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 7 * u)
        .padding(.bottom, 4 * u)
    }
}

/// One of the vivid figure tiles (purple or cyan): a label at the top, the figure and a line
/// under it at the bottom, fine rings in the corner.
struct CardMetricTile<Aux: View>: View {
    enum Style { case purple, cyan }
    var style: Style
    var label: String
    var value: String
    @ViewBuilder var aux: () -> Aux
    @Environment(\.v2u) private var u

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4 * u, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Text(label).inter(3.45, track: -0.01).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 3 * u)
            Text(value).inter(6.1, .bold, track: -0.065).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.55)
            aux()
                .inter(3.15, track: -0.01).foregroundStyle(.white.opacity(0.87))
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.top, 0.7 * u)
        }
        .padding(4 * u)
        .frame(maxWidth: .infinity, minHeight: 28 * u, alignment: .leading)
        .background {
            ZStack {
                switch style {
                case .purple:
                    CSSRadial(rx: 1.3, ry: 1.41, at: UnitPoint(x: 0.92, y: 0),
                              stops: [hex(0xB556FF, 0), hex(0x6A19FA, 0.44), hex(0x300974, 1)])
                        .background(Color(hex: 0x300974))
                case .cyan:
                    CSSRadial(rx: 1.41, ry: 1.41, at: UnitPoint(x: 1, y: 0),
                              stops: [hex(0x00EDCA, 0), hex(0x007BCD, 0.53), hex(0x092B92, 1)])
                        .background(Color(hex: 0x092B92))
                }
                CardTileRings()
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        }
        .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0x36 / 255.0), location: 0), .init(color: .clear, location: 0.25)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
    }
}

/// Fine rings round the tile's bottom-right corner, fading in from the left.
private struct CardTileRings: View {
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * 1.2, y: size.height * 1.4)
            let rx = size.width * 0.9, ry = size.height * 1.4
            var k = 0.0745
            while k < 1.2 {
                let r = CGRect(x: c.x - rx * k, y: c.y - ry * k, width: rx * k * 2, height: ry * k * 2)
                ctx.stroke(Path(ellipseIn: r), with: .color(.white.opacity(0.27)), lineWidth: 0.6)
                k += 0.11
            }
        }
        .mask { CSSLinear(angle: 110, stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 1)]) }
    }
}

// MARK: - Shared pieces

/// A section on the page: its own soft panel (a faint fill and a hairline edge), so each part of
/// the page reads apart from the next (the owner's "more distinct sections"; were thin rules).
struct CardBlock<Content: View>: View {
    var top: CGFloat = 5
    /// A soft blue light inside the panel (the price chart's).
    var glow = false
    @ViewBuilder var content: () -> Content
    @Environment(\.v2u) private var u

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6 * u, style: .continuous)
        content()
            .padding(.horizontal, 5 * u)
            .padding(.vertical, 5.5 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    // Lighter than the page and lit from the top, so each section stands apart.
                    shape.fill(LinearGradient(colors: [Color(hex: 0x1A1D29), Color(hex: 0x12141C)], startPoint: .top, endPoint: .bottom))
                    if glow {
                        CSSRadial(rx: 0.7, ry: 0.48, at: UnitPoint(x: 0.79, y: 0.52), stops: [hex(0x293EFF, 0, 0x2B / 255.0), hex(0x293EFF, 1, 0)])
                            .clipShape(shape)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
            .padding(.top, top * u)
    }
}

/// A section's title, big and bold.
struct CardHeading: View {
    var title: String

    var body: some View {
        Text(title).inter(6, .bold, track: -0.055).foregroundStyle(.white)
    }
}

/// "+0.5%", "−0.9%", "0.0%" (never "−0.0%").
func cardPercent(_ ratio: Double?) -> String {
    guard let r = ratio, r.isFinite else { return "—" }
    if abs(r) < 0.0005 { return "0.0%" }
    return Format.signedPercent(r)
}

/// "+$80.71", "−$12.30", "$0.00" (never "−$0.00").
func cardSignedMoney(_ v: Double) -> String {
    if abs(v) < 0.005 { return Format.money(0) }
    return Format.signedMoney(v)
}

/// A dark capsule button (TCGplayer, See sold, For sale) or the bright blue one (Add more).
struct CardButtonLabel: View {
    var title: String
    var icon: String?
    var leading = false
    var primary = false
    @Environment(\.v2u) private var u

    var body: some View {
        HStack(spacing: 2 * u) {
            if leading, let icon { Image(systemName: icon).font(.system(size: 3.6 * u, weight: .bold)) }
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
            if !leading, let icon { Image(systemName: icon).font(.system(size: 3.2 * u, weight: .bold)) }
        }
        .inter(3.7, .bold)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 11.6 * u)
        .background {
            if primary {
                CSSLinear(angle: 140, stops: [hex(0x6078FF, 0), hex(0x323AFF, 1)]).clipShape(Capsule())
            } else {
                Capsule().fill(Color(hex: 0x1A1C26))
            }
        }
        .contentShape(Capsule())
    }
}

// MARK: - Sign pills

/// A change as a pill, with its arrow or sign in the text too. Solid: mint (or pink) with dark
/// text, like the design's 24h and chart pills. Tinted: a faint wash behind coloured text.
struct CardSignPill: View {
    var ratio: Double?
    var solid = true
    var size: CGFloat = 3.4
    @Environment(\.v2u) private var u

    var body: some View {
        let tone = V2Pill.tone(ratio)
        let (fg, bg): (Color, Color) = {
            switch (tone, solid) {
            case (.up, true): return (Color(hex: 0x03241B), Color(hex: 0x47F4AF))
            case (.down, true): return (Color(hex: 0x2A0710), CardStudio.red)
            case (.flat, true): return (Color(hex: 0xDADBE1), Color.white.opacity(0.14))
            case (.up, false): return (CardStudio.mint, Color(hex: 0x40FFB3).opacity(0x1A / 255.0))
            case (.down, false): return (CardStudio.red, Color(hex: 0xFF4164).opacity(0x1F / 255.0))
            case (.flat, false): return (Color(hex: 0xDADBE1), Color.white.opacity(0.1))
            }
        }()
        Text(solid ? CardStudio.arrowPercent(ratio) : cardPercent(ratio))
            .inter(size, .bold, track: -0.025)
            .monospacedDigit()
            .foregroundStyle(fg)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 1.8 * u).padding(.vertical, 0.9 * u)
            .background(Capsule().fill(bg))
    }
}

// MARK: - My cards

/// The My cards tab: Your position (the total with periwinkle cents, the gain or loss, a purple
/// Total paid tile and a cyan Average cost tile whose copies each open Your copy). The purchase
/// history and the rest follow it on the page.
struct CardPosition: View {
    var product: Product?
    var owned: [HoldingView]
    /// A copy's actions (Your copy).
    var open: (HoldingView) -> Void
    @Environment(\.v2u) private var u
    @State private var picking = false

    var body: some View {
        let qty = owned.reduce(0) { $0 + $1.quantity }
        let value = owned.reduce(0) { $0 + ($1.value ?? 0) }
        let cost = owned.reduce(0) { $0 + $1.costBasis }
        let pricedCost = owned.filter { $0.value != nil }.reduce(0) { $0 + $1.costBasis }
        let gain = value - pricedCost
        let ratio: Double? = pricedCost > 0 ? gain / pricedCost : nil
        let realized = owned.reduce(0) { $0 + $1.realizedGain }
        let lots = owned.reduce(0) { $0 + $1.lots.count }
        let kind = HoldingCategory.of(product, copies: owned)
        let tone = V2Pill.tone(ratio)
        VStack(alignment: .leading, spacing: 0) {
            CardTitleRow(title: "Your position") {
                Button { more() } label: {
                    HStack(spacing: 3 * u) {
                        Text(kind.rawValue)
                        Text("•••").tracking(0.25 * u)
                    }
                    .inter(3.35, track: -0.01)
                    .foregroundStyle(CardStudio.label)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Your copies")
                .actionsSheet(isPresented: $picking, title: "Your copies") { [owned.map { h in
                    SheetAction(title: "\(Self.count(h.quantity)) × \(label(h))", icon: "square.on.square") { open(h) }
                }] }
            }
            .padding(.bottom, -4 * u)
            // The total, counting up, with periwinkle cents.
            V2Counter(value: value, delay: 0.1) { CardStudio.price($0, centsFont: .inter(5.4 * u, .bold), centsTracking: -0.01 * 5.4 * u) }
                .inter(9, .bold, track: -0.08)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 0.8 * u)
                .accessibilityLabel("Worth \(Format.money(value))")
            // The gain or loss, its share and "Unrealized".
            Group {
                if pricedCost > 0 {
                    HStack(spacing: 2.4 * u) {
                        Text(cardSignedMoney(gain)).inter(4, .bold).monospacedDigit()
                            .foregroundStyle(tone == .down ? CardStudio.red : (tone == .up ? CardStudio.mint : .white))
                        CardSignPill(ratio: ratio, solid: false)
                        Text("Unrealized").inter(3.3, track: -0.01).foregroundStyle(Color(hex: 0xA8ACBE))
                    }
                } else {
                    Text("No cost recorded").inter(3.3, track: -0.01).foregroundStyle(Color(hex: 0xA8ACBE))
                }
            }
            .padding(.top, 1.4 * u)
            // Total paid (purple) and Average cost (cyan), each copy under it opening Your copy.
            HStack(spacing: 3 * u) {
                CardMetricTile(style: .purple, label: "Total paid", value: Format.money(cost)) {
                    Text(lots == 1 ? "1 open lot" : "\(lots) open lots")
                }
                // The whole tile opens Your copy (several copies: pick one), a big tap target.
                Button { more() } label: {
                    CardMetricTile(style: .cyan, label: "Average cost", value: Format.money(qty > 0 ? cost / qty : nil)) {
                        Text(owned.map { "\(Self.count($0.quantity)) × \(label($0))" }.joined(separator: " · "))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(V2Press())
                .accessibilityIdentifier("copy-row")
                .accessibilityLabel(owned.count == 1 ? "\(Self.count(owned[0].quantity)) \(label(owned[0])), open your copy" : "Your copies")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6 * u)
            if abs(realized) >= 0.005 {
                HStack {
                    Text("Realized from sales")
                    Spacer()
                    Text(cardSignedMoney(realized)).monospacedDigit().fontWeight(.bold)
                        .foregroundStyle(realized < 0 ? CardStudio.red : CardStudio.mint)
                }
                .inter(3.4, track: -0.01)
                .foregroundStyle(CardStudio.label)
                .padding(.top, 4 * u)
            }
        }
    }

    private func label(_ h: HoldingView) -> String { h.label ?? (product?.isSealed == true ? "Sealed" : "Near Mint") }

    static func count(_ q: Double) -> String { q.rounded() == q ? String(Int(q)) : q.formatted() }

    /// One copy: Your copy straight away; several: pick one.
    private func more() {
        Haptics.tap()
        if owned.count == 1, let only = owned.first { open(only) } else { picking = true }
    }
}

// MARK: - Market price history

/// The chart's three price lines: round values, the top one 3% down the plot, the bottom 95%.
struct CardPlotScale: Equatable {
    var low: Double
    var step: Double

    init(values: [Double]) {
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        var span = max(hi - lo, max(abs(hi) * 0.02, 0.01))
        var step = Self.nice(span / 2)
        var low = (lo / step).rounded(.down) * step
        // Widen until the top line is at or above the highest value.
        var guardCount = 0
        while low + 2 * step < hi, guardCount < 8 {
            span *= 1.25
            step = Self.nice(span / 2)
            low = (lo / step).rounded(.down) * step
            guardCount += 1
        }
        self.low = low
        self.step = step
    }

    /// 1, 2, 2.5 or 5 × a power of ten, at or above `x`.
    static func nice(_ x: Double) -> Double {
        guard x > 0 else { return 1 }
        let p = pow(10, floor(log10(x)))
        for m in [1.0, 2, 2.5, 5, 10] where m * p >= x { return m * p }
        return 10 * p
    }

    var ticks: [Double] { [low + 2 * step, low + step, low] }

    /// A value's height as a fraction of the plot from the top.
    func y(_ v: Double) -> CGFloat {
        let t: Double = (v - low) / max(2 * step, 0.000001)
        return CGFloat(0.95 - 0.92 * t)
    }

    func label(_ v: Double) -> String { step < 1 ? Format.money(v) : Format.moneyWhole(v) }
}

/// A price point with its day parsed.
struct CardDay: Identifiable, Equatable {
    var date: String
    var day: Date
    var price: Double
    var id: String { date }
}

/// One of your purchases on the chart.
struct CardBuy: Identifiable, Equatable {
    var id: String
    var day: Date
    var price: Double
}

/// The series, parsed and thinned once per history and range (not on every redraw).
final class CardHistoryMemo {
    private var source: [PricePoint] = []
    private var parsed: [CardDay] = []
    private var ranged: [Int: [CardDay]] = [:]

    func points(_ all: [PricePoint], range: Int) -> [CardDay] {
        if all != source {
            source = all
            parsed = all.map { CardDay(date: $0.date, day: $0.day, price: $0.price) }
            ranged = [:]
        }
        if let hit = ranged[range] { return hit }
        var list = parsed
        if range > 0, let last = parsed.last?.day {
            let since = Calendar.current.date(byAdding: .day, value: -range, to: last) ?? last
            list = parsed.filter { $0.day >= since }
        }
        let thinned = Self.thin(list)
        ranged[range] = thinned
        return thinned
    }

    /// At most `limit` points: the first and last, then each bucket's low and high in date order.
    static func thin(_ pts: [CardDay], to limit: Int = 180) -> [CardDay] {
        guard pts.count > limit, limit >= 4 else { return pts }
        let buckets = (limit - 2) / 2
        let inner = pts.count - 2
        let size = Double(inner) / Double(buckets)
        var out: [CardDay] = [pts[0]]
        out.reserveCapacity(limit)
        for b in 0..<buckets {
            let lo = 1 + Int(Double(b) * size)
            let hi = min(pts.count - 1, 1 + Int(Double(b + 1) * size))
            guard lo < hi else { continue }
            var low = lo, high = lo
            for i in lo..<hi {
                if pts[i].price < pts[low].price { low = i }
                if pts[i].price > pts[high].price { high = i }
            }
            if low == high {
                out.append(pts[low])
            } else {
                out.append(pts[min(low, high)])
                out.append(pts[max(low, high)])
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }
}

/// Market price history, like the Portfolio page's Performance: the change over the range, the
/// blue line with its fill, dashed price lines, your purchases as white dots, a lit end dot, and
/// 1M · 3M · 1Y · All. Hold and drag to read any day.
struct CardPriceHistory: View {
    var productId: String
    var printing: String?
    var owned: [HoldingView]
    /// The card's TCGplayer page (printing + Near Mint), for the link under the chart.
    var tcgplayer: URL? = nil
    /// "TCG API · Updated 22h ago".
    var freshness: String = ""
    @Environment(CollectionStore.self) private var store
    @Environment(\.v2u) private var u
    @State private var range = Pro.shared.unlocked ? 90 : Pro.freeHistoryDays
    @State private var pro = Pro.shared
    @State private var paywall: ProReason?
    @State private var memo = CardHistoryMemo()
    @State private var scrubbed: Date?
    @Namespace private var chipSpace

    private static let ranges: [(Int, String)] = [(30, "1M"), (90, "3M"), (365, "1Y"), (0, "All")]

    private var all: [PricePoint] { store.history[priceKey(productId, printing)] ?? [] }

    private func nearest(_ points: [CardDay]) -> CardDay? {
        guard let scrubbed, !points.isEmpty else { return nil }
        var lo = 0, hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if points[mid].day < scrubbed { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(points[lo - 1].day.timeIntervalSince(scrubbed)) < abs(points[lo].day.timeIntervalSince(scrubbed)) { lo -= 1 }
        return points[lo]
    }

    private func purchases(since first: String?) -> [CardBuy] {
        guard let first else { return [] }
        let txns: [Txn] = owned.flatMap { store.entries(for: $0.identity) }.filter { $0.kind == .purchase && $0.date >= first }
        return txns.compactMap { t -> CardBuy? in
            guard let day = Format.isoDay.date(from: String(t.date.prefix(10))), t.unitPrice > 0 else { return nil }
            return CardBuy(id: t.id, day: day, price: t.unitPrice)
        }
    }

    var body: some View {
        let all = self.all
        let points = memo.points(all, range: range)
        let buys: [CardBuy] = purchases(since: points.first?.date)
        let shown = nearest(points)
        VStack(alignment: .leading, spacing: 0) {
            CardTitleRow(title: "Price history") {
                Text(shown.map { $0.day.formatted(date: .abbreviated, time: .omitted) } ?? Self.rangeName(range))
                    .inter(3.35, track: -0.01).foregroundStyle(shown != nil ? .white : CardStudio.label)
                    .lineLimit(1)
            }
            period(points, shown: shown)
            if points.count > 1 {
                plot(points, buys: buys, shown: shown)
                    .padding(.top, 7 * u)
                dates(points).padding(.top, 2 * u)
            } else {
                empty.padding(.top, 5 * u)
            }
            chips.padding(.vertical, 5 * u)
            HStack {
                if let tcgplayer {
                    Link(destination: tcgplayer) {
                        Text("TCGplayer\u{00A0}↗").inter(3.55, .bold).foregroundStyle(CardStudio.link)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("View on TCGplayer")
                }
                Spacer(minLength: 2 * u)
                Text(freshness).inter(3.1, track: -0.01).foregroundStyle(CardStudio.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, 2 * u)
        }
        .proPaywall($paywall)
    }

    private static func rangeName(_ days: Int) -> String {
        switch days {
        case 30: return "Past month"
        case 90: return "Past 3 months"
        case 365: return "Past year"
        default: return "All time"
        }
    }

    /// "+$80.71  ↗ 8.8%" over the range (or to the day under your finger).
    @ViewBuilder private func period(_ points: [CardDay], shown: CardDay?) -> some View {
        if let first = points.first, let last = shown ?? points.last, points.count > 1 {
            let diff = last.price - first.price
            let ratio: Double? = first.price > 0 ? diff / first.price : nil
            let tone = V2Pill.tone(ratio)
            HStack(spacing: 2 * u) {
                Text(cardSignedMoney(diff))
                    .inter(6.8, .bold, track: -0.055).monospacedDigit()
                    .foregroundStyle(tone == .down ? CardStudio.red : (tone == .up ? CardStudio.mint : .white))
                    .lineLimit(1).minimumScaleFactor(0.7)
                CardSignPill(ratio: ratio)
            }
        } else {
            Text(points.first.map { "\(Format.money($0.price)) · one day of history" } ?? "No history yet")
                .inter(3.4, track: -0.012).foregroundStyle(CardStudio.muted)
        }
    }

    private func plot(_ points: [CardDay], buys: [CardBuy], shown: CardDay?) -> some View {
        let scale = CardPlotScale(values: points.map(\.price) + buys.map(\.price))
        let x0 = points[0].day
        let x1 = max(points[points.count - 1].day, x0.addingTimeInterval(1))
        return ZStack(alignment: .topLeading) {
            // Three dashed price lines, their values just above them on the right.
            GeometryReader { g in
                ForEach(Array(scale.ticks.enumerated()), id: \.offset) { i, t in
                    let y: CGFloat = g.size.height * scale.y(t)
                    Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y)) }
                        .stroke(Color.white.opacity(0x24 / 255.0), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .v2Grow(delay: 0.06 * Double(i), duration: 0.9)
                    Text(scale.label(t)).font(.inter(2.8 * u)).foregroundStyle(CardStudio.muted)
                        .fixedSize()
                        .frame(width: g.size.width, alignment: .trailing)
                        .position(x: g.size.width / 2, y: y - 2.3 * u)
                }
            }
            // The line draws in from the left (again on each range), then rests.
            V2Progress(replay: range, delay: 0.1) { p in
                CardLine(points: points, buys: buys, scale: scale, x0: x0, x1: x1, progress: p)
            }
            // The lit end dot (pulsing), or the day under your finger with its price.
            GeometryReader { g in
                let span: Double = max(x1.timeIntervalSince(x0), 1)
                if let shown {
                    let fx = CGFloat(shown.day.timeIntervalSince(x0) / span)
                    let px: CGFloat = fx * g.size.width
                    let py: CGFloat = scale.y(shown.price) * g.size.height
                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1, height: g.size.height).position(x: px, y: g.size.height / 2)
                    CardEndDot(pulse: false).position(x: px, y: py)
                    Text(Format.money(shown.price))
                        .inter(3.2, .bold).monospacedDigit().foregroundStyle(.white).fixedSize()
                        .padding(.horizontal, 2.1 * u).padding(.vertical, 1.3 * u)
                        .background(RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous).fill(CardStudio.picked))
                        .position(x: min(max(px, 10 * u), g.size.width - 10 * u), y: max(py - 6 * u, 2 * u))
                } else if let last = points.last {
                    CardEndDot(pulse: false)
                        .position(x: g.size.width, y: scale.y(last.price) * g.size.height)
                        .v2Arrive(delay: 1.2, dy: 0, scale: 0.2, response: 0.45, damping: 0.55)
                }
            }
            .allowsHitTesting(false)
            // The finger's position comes from a Chart with nothing drawn.
            Chart { RuleMark(x: .value("Day", x0)).foregroundStyle(.clear) }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXScale(domain: x0...x1)
                .chartXSelection(value: $scrubbed)
                .sensoryFeedback(.selection, trigger: shown?.id)
        }
        .frame(height: 46 * u)
        .padding(.trailing, 1.2 * u)
    }

    private func dates(_ points: [CardDay]) -> some View {
        let a = points[0].day, b = points[points.count - 1].day
        let span = b.timeIntervalSince(a)
        let long = span > 400 * 86_400
        let f: (Date) -> String = { long ? $0.formatted(.dateTime.month(.abbreviated).year(.twoDigits)) : $0.formatted(.dateTime.month(.abbreviated).day()) }
        let labels = [f(a), f(a.addingTimeInterval(span / 3)), f(a.addingTimeInterval(span * 2 / 3)), f(b)]
        return HStack {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                if i > 0 { Spacer(minLength: 0) }
                Text(label).inter(3, track: -0.02).foregroundStyle(CardStudio.muted)
            }
        }
    }

    private var empty: some View {
        let load = store.historyLoad[priceKey(productId, printing)]
        return VStack(spacing: 2 * u) {
            if load == .loading {
                Text("Loading price history…").inter(3.4, .bold)
            } else {
                if case let .note(note) = load {
                    Text(note).inter(3.4, .bold).multilineTextAlignment(.center)
                } else {
                    Text("Not enough price history yet").inter(3.4, .bold)
                }
                Text("Corodex stores a daily snapshot for products you own or watch, so this chart fills in over time. Missing days are never filled with\u{00A0}estimates.")
                    .inter(3.25, track: -0.012).foregroundStyle(V2.muted).multilineTextAlignment(.center)
                if case let .failed(message) = load {
                    Text(message).inter(3, track: 0).foregroundStyle(V2.down).multilineTextAlignment(.center)
                    Button { Task { await store.loadFullHistory(productId, printing: printing, retry: true) } } label: {
                        CardButtonLabel(title: "Try again", icon: nil)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 40 * u)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 5 * u)
        .frame(maxWidth: .infinity, minHeight: 46 * u)
        .overlay(RoundedRectangle(cornerRadius: 4 * u, style: .continuous).strokeBorder(V2.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    /// 1M · 3M · 1Y · All in a dark track, the picked one filled blue (it slides between them).
    /// Free sees a month; the others open the Pro page (a small lock on them).
    private var chips: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.ranges.enumerated()), id: \.element.0) { i, r in
                let on = r.0 == range
                let locked = !pro.unlocked && r.0 != 30
                Button {
                    if locked { paywall = .history; return }
                    scrubbed = nil
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { range = r.0 }
                } label: {
                    HStack(spacing: u) {
                        Text(r.1)
                        if locked { Image(systemName: "lock.fill").font(.system(size: 2.4 * u, weight: .bold)) }
                    }
                    .inter(3.5, .bold)
                    .foregroundStyle(on ? .white : Color(hex: 0xBEBEC5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2.3 * u)
                    .frame(minHeight: 40)
                    .background {
                        if on { SculptedCapsule(top: Color(hex: 0x5A6EFF), bottom: CardStudio.picked, shadow: CardStudio.picked, depth: 0.6).matchedGeometryEffect(id: "pill", in: chipSpace) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(locked ? "\(r.1), Pro" : r.1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(u)
        .background(SunkenCapsule())
        .sensoryFeedback(.selection, trigger: range)
    }
}

/// The line, its fill and your purchases, drawn up to `progress` as it arrives.
private struct CardLine: View, Equatable, Animatable {
    var points: [CardDay]
    var buys: [CardBuy]
    var scale: CardPlotScale
    var x0: Date
    var x1: Date
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let span: Double = max(x1.timeIntervalSince(x0), 1)
            let all: [CGPoint] = points.map { d -> CGPoint in
                let fx = CGFloat(d.day.timeIntervalSince(x0) / span)
                return CGPoint(x: fx * size.width, y: scale.y(d.price) * size.height)
            }
            let cut: CGFloat = CGFloat(min(max(progress, 0), 1)) * size.width
            var pts: [CGPoint] = []
            for (i, p) in all.enumerated() {
                if p.x <= cut { pts.append(p); continue }
                if i > 0 {
                    let a = all[i - 1]
                    let t: CGFloat = (cut - a.x) / max(p.x - a.x, 0.0001)
                    pts.append(CGPoint(x: cut, y: a.y + (p.y - a.y) * t))
                }
                break
            }
            guard pts.count > 1, let first = pts.first, let last = pts.last else { return }
            var line = Path()
            line.addLines(pts)
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            let fill = Color(hex: 0x425CFF)
            ctx.fill(area, with: .linearGradient(Gradient(colors: [fill.opacity(0xAA / 255.0), fill.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(Color(hex: 0x6483FF)), style: StrokeStyle(lineWidth: size.width * 0.0063, lineCap: .round, lineJoin: .round))
            // Your purchases, white dots ringed in the page's dark, once the line has reached them.
            let r: CGFloat = size.width * 0.0125
            for b in buys {
                let fx = CGFloat(b.day.timeIntervalSince(x0) / span)
                let c = CGPoint(x: fx * size.width, y: scale.y(b.price) * size.height)
                guard c.x <= cut + 0.5 else { continue }
                let ring = r + size.width * 0.0056
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)), with: .color(Color(hex: 0x121215)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
    }
}

/// The lit dot at the line's end: white, a blue ring and a faint wider ring.
private struct CardEndDot: View {
    var pulse: Bool
    @Environment(\.v2u) private var u

    var body: some View {
        let d = 2.45 * u
        ZStack {
            Circle().fill(Color(hex: 0x4569FF).opacity(0x33 / 255.0)).frame(width: d + 4.6 * u, height: d + 4.6 * u)
            Circle().fill(Color(hex: 0x4569FF)).frame(width: d + 1.6 * u, height: d + 1.6 * u)
            Circle().fill(.white).frame(width: d, height: d)
        }
        .frame(width: d, height: d)
    }
}

// MARK: - Purchase history

/// One entry: the card upright on the page, the date, how many and where from, the amount, ⋯.
struct CardPurchaseRow: View {
    var entry: Txn
    var product: Product?
    var edited: Bool
    var onEdit: () -> Void
    var onDelete: () -> Void
    @Environment(\.v2u) private var u

    var body: some View {
        let qty = Int(abs(entry.quantity))
        let sale = entry.kind == .sale
        let when = Format.isoDay.date(from: entry.date)?.formatted(.dateTime.month(.abbreviated).day().year()) ?? entry.date
        let what = [sale ? "Sold \(qty) " + (qty == 1 ? "copy" : "copies") : (qty == 1 ? "1 copy" : "\(qty) copies"),
                    entry.source, edited ? "Edited" : nil].compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 3.5 * u) {
            art.frame(width: 10 * u)
            VStack(alignment: .leading, spacing: 0.8 * u) {
                Text(when).inter(3.9, .bold).foregroundStyle(.white).lineLimit(1)
                Text(what).inter(3.1, track: -0.01).foregroundStyle(CardStudio.muted).lineLimit(1)
            }
            Spacer(minLength: 2 * u)
            Text((sale ? "+" : "") + Format.money(sale ? entry.saleProceeds : entry.acquisitionCost))
                .inter(3.9, .bold).monospacedDigit().foregroundStyle(.white).lineLimit(1)
            Menu {
                Button { onEdit() } label: { Label("Edit", systemImage: "pencil") }
                Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Text("•••").inter(3.1, .bold, track: 0.1).foregroundStyle(CardStudio.muted)
                    .frame(width: 9 * u, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Entry actions")
        }
        .padding(.vertical, 2.4 * u)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var art: some View {
        if product?.isSealed == true {
            ProductImage(product: product, cornerRadius: 0, caption: false)
                .aspectRatio(1, contentMode: .fit)
        } else {
            ProductImage(product: product, cornerRadius: 0.5 * u, caption: false)
                .aspectRatio(650.0 / 900.0, contentMode: .fit)
        }
    }
}

// MARK: - Tabs

/// The card page's three views.
enum CardTab: String, CaseIterable, Identifiable {
    case market, owned, sales
    var id: String { rawValue }

    var title: String {
        switch self {
        case .market: return "Market"
        case .owned: return "My cards"
        case .sales: return "eBay sales"
        }
    }

    /// The tab a screenshot run opens on (`-HoloCardTab owned|sales`), else Market.
    static var launch: CardTab {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-HoloCardTab"), args.indices.contains(i + 1) else { return .market }
        return CardTab(rawValue: args[i + 1]) ?? .market
    }
}

/// Market · My cards (with how many you own) · eBay sales over a hairline; the active one
/// white with a blue underline that slides to it.
struct CardTabs: View {
    @Binding var tab: CardTab
    var owned: Int
    @Environment(\.v2u) private var u
    @Namespace private var space

    var body: some View {
        // A sunken track, the tab you're on a raised pill that slides (the owner's "sculpted").
        HStack(spacing: 0) {
            ForEach(Array(CardTab.allCases.enumerated()), id: \.element) { i, t in
                item(t)
            }
        }
        .padding(0.9 * u)
        .background(SunkenCapsule())
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func item(_ t: CardTab) -> some View {
        let on = t == tab
        return Button {
            guard t != tab else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { tab = t }
        } label: {
            HStack(spacing: 1.5 * u) {
                Text(t.title).inter(3.95, .bold, track: -0.035)
                if t == .owned, owned > 0 {
                    Text("\(owned)")
                        .inter(2.85, .bold, track: 0)
                        .padding(.horizontal, 1.25 * u).padding(.vertical, 0.4 * u)
                        .background(RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous).fill(Color.white.opacity(0x18 / 255.0)))
                }
            }
            .foregroundStyle(on ? .white : Color(hex: 0xA3A3AC))
            .padding(.vertical, 2.6 * u)
            // A third of the row each.
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if on {
                    SculptedCapsule(top: Color(hex: 0x5A6EFF), bottom: CardStudio.picked, shadow: CardStudio.picked, depth: 0.6)
                        .matchedGeometryEffect(id: "underline", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card-tab-\(t.rawValue)")
        .accessibilityLabel(t == .owned && owned > 0 ? "My cards, \(owned)" : t.title)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

/// The four-point sparkle before the rarity: white, aqua, pink and gold.
struct FinishStar: View {
    var body: some View {
        CSSLinear(angle: 125, stops: [.init(color: .white, location: 0), .init(color: Color(hex: 0x7AFFFF), location: 0.33),
                                      .init(color: Color(hex: 0xFFCCFF), location: 0.66), .init(color: Color(hex: 0xFFE370), location: 1)])
            .clipShape(FourPointStar())
            .accessibilityHidden(true)
    }
}

private struct FourPointStar: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var path = Path()
        path.addLines([p(0.5, 0), p(0.62, 0.36), p(1, 0.5), p(0.62, 0.62), p(0.5, 1), p(0.38, 0.62), p(0, 0.5), p(0.38, 0.36)])
        path.closeSubpath()
        return path
    }
}
