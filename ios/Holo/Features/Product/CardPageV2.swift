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

/// The hero's light, in the design's shape (an orange core, a red ring, a deep red wash for
/// Charizard), built from the card's own hue: the same steps round the colour wheel the design
/// takes from its orange, so every card gets as rich a light.
struct CardHeroBackground: View {
    /// Nil: the Portfolio page's blue.
    var hue: Double?

    private static func hsb(_ h: Double, _ s: Double, _ b: Double) -> Color {
        var x = h.truncatingRemainder(dividingBy: 360)
        if x < 0 { x += 360 }
        return Color(hue: x / 360, saturation: s, brightness: b)
    }

    var body: some View {
        let h: Double = hue ?? 228
        let core = Self.hsb(h + 27, 0.91, 1)
        let main = Self.hsb(h, 1, 0.996)
        let outer = Self.hsb(h - 15, 0.81, 0.565)
        let deep = Self.hsb(h - 14, 0.97, 0.59)
        let night = Self.hsb(h - 33, 0.74, 0.19)
        ZStack {
            CSSLinear(angle: 150, stops: [.init(color: night, location: 0), .init(color: deep, location: 0.43), .init(color: V2.bg, location: 0.86)])
            CSSRadial(rx: 0.7, ry: 0.49, at: UnitPoint(x: 0.56, y: 0.41),
                      stops: [.init(color: core, location: 0), .init(color: main, location: 0.47),
                              .init(color: outer, location: 0.78), .init(color: outer.opacity(0), location: 1)])
            LinearGradient(stops: [.init(color: V2.bg.opacity(0), location: 0.49), .init(color: V2.bg, location: 0.91)],
                           startPoint: .top, endPoint: .bottom)
        }
        .drawingGroup()
        .allowsHitTesting(false)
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

// MARK: - Your position

/// How your copies are doing, straight on the page: the total, the gain or loss, three columns,
/// and the copies with their lots underneath (each opens Your copy).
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
        let down = gain < -0.004
        CardBlock(top: 7) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    CardHeading(title: "Your position")
                    Spacer(minLength: 8)
                    Button { more() } label: {
                        HStack(spacing: 3 * u) {
                            Text(kind.rawValue)
                            Text("•••").tracking(0.1 * 3.5 * u)
                        }
                        .inter(3.5, .bold, track: 0)
                        .foregroundStyle(Color(hex: 0xB7BCCC))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your copies")
                    .actionsSheet(isPresented: $picking, title: "Your copies") { [owned.map { h in
                        SheetAction(title: "\(Int(h.quantity)) × \(label(h))", icon: "square.on.square") { open(h) }
                    }] }
                }
                // The total, counting up.
                V2Counter(value: value, delay: 0.1) { Text(Format.money($0)) }
                    .inter(9, .bold, track: -0.065)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 5 * u)
                    .padding(.bottom, u)
                // The gain or loss, its share and "Unrealized".
                if pricedCost > 0 {
                    HStack(spacing: 2 * u) {
                        Text(cardSignedMoney(gain)).inter(4.2, .bold).monospacedDigit()
                            .foregroundStyle(down ? Color(hex: 0xFF6D8E) : (abs(gain) < 0.005 ? .white : V2.up))
                        Text(cardPercent(ratio))
                            .inter(3, .bold, track: -0.02).monospacedDigit()
                            .foregroundStyle(down ? Color(hex: 0xFF6D8E) : V2.up)
                            .padding(.horizontal, 1.6 * u).padding(.vertical, 0.85 * u)
                            .background(RoundedRectangle(cornerRadius: 1.5 * u, style: .continuous)
                                .fill(down ? Color(hex: 0xFF5572).opacity(0x1C / 255.0) : Color(hex: 0x79FFCE).opacity(0x18 / 255.0)))
                        Text("Unrealized").inter(3.25, track: -0.012).foregroundStyle(V2.muted)
                    }
                } else {
                    Text("No cost recorded").inter(3.25, track: -0.012).foregroundStyle(V2.muted)
                }
                // Owned | Total paid | Avg. cost.
                HStack(alignment: .top, spacing: 0) {
                    column("Owned", qty == 1 ? "1 copy" : "\(Self.count(qty)) copies")
                    Spacer(minLength: 2 * u)
                    divider
                    column("Total paid", Format.money(cost)).padding(.leading, 4 * u)
                    Spacer(minLength: 2 * u)
                    divider
                    column("Avg. cost", Format.money(qty > 0 ? cost / qty : nil)).padding(.leading, 4 * u)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6 * u)
                // Each copy (opens Your copy), and the open lots.
                HStack(alignment: .firstTextBaseline, spacing: 2 * u) {
                    HStack(spacing: 0) {
                        ForEach(Array(owned.enumerated()), id: \.element.id) { i, h in
                            if i > 0 { Text(" · ") }
                            Button { open(h) } label: {
                                Text("\(Int(h.quantity)) × \(label(h))").contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("copy-row")
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 2 * u)
                    Text(lots == 1 ? "1 open lot" : "\(lots) open lots").lineLimit(1)
                }
                .inter(3.25, track: -0.012)
                .foregroundStyle(V2.muted)
                .padding(.top, 5 * u)
                if abs(realized) >= 0.005 {
                    HStack {
                        Text("Realized from sales")
                        Spacer()
                        Text(cardSignedMoney(realized)).monospacedDigit().foregroundStyle(realized < 0 ? Color(hex: 0xFF6D8E) : V2.up)
                    }
                    .inter(3.25, track: -0.012)
                    .foregroundStyle(V2.muted)
                    .padding(.top, 2 * u)
                }
            }
        }
    }

    private var divider: some View { Rectangle().fill(V2.line).frame(width: 1) }

    private func label(_ h: HoldingView) -> String { h.label ?? (product?.isSealed == true ? "Sealed" : "Near Mint") }

    private static func count(_ q: Double) -> String { q.rounded() == q ? String(Int(q)) : q.formatted() }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1.5 * u) {
            Text(title).inter(3.25, track: -0.012).foregroundStyle(V2.muted)
            Text(value).inter(4.5, .bold).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
        }
    }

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
        CardBlock(glow: true) {
            VStack(alignment: .leading, spacing: 0) {
                CardHeading(title: "Market price history")
                period(points, shown: shown).padding(.top, 2 * u)
                if points.count > 1 {
                    plot(points, buys: buys, shown: shown)
                        .padding(.top, 5 * u)
                    dates(points).padding(.top, 2 * u)
                } else {
                    empty.padding(.top, 5 * u)
                }
                chips.padding(.top, 5 * u)
                HStack {
                    if !buys.isEmpty {
                        Text("●\u{00A0}\u{00A0}Your purchases").inter(3, .bold, track: -0.02).foregroundStyle(.white)
                    }
                    Spacer(minLength: 2 * u)
                    Text("\(all.count) observation\(all.count == 1 ? "" : "s") · Drag to explore")
                        .inter(3, track: -0.02).foregroundStyle(Color(hex: 0xAAAEBD)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, 4 * u)
            }
        }
        .proPaywall($paywall)
    }

    /// "+$80.71  +8.8%  since Sep 19, 2026" (or the day under your finger).
    @ViewBuilder private func period(_ points: [CardDay], shown: CardDay?) -> some View {
        if let first = points.first, let last = shown ?? points.last, points.count > 1 {
            let diff = last.price - first.price
            let ratio: Double? = first.price > 0 ? diff / first.price : nil
            let tone = V2Pill.tone(ratio)
            HStack(spacing: 1.8 * u) {
                Text(cardSignedMoney(diff))
                    .inter(6.6, .bold, track: -0.055).monospacedDigit()
                    .foregroundStyle(tone == .down ? V2.down : (tone == .up ? V2.up : .white))
                    .lineLimit(1).minimumScaleFactor(0.7)
                V2Pill(text: cardPercent(ratio), tone: tone, size: 3.5, padH: 2, padV: 1, radius: nil)
                Text(shown != nil ? "on \(last.day.formatted(date: .abbreviated, time: .omitted))" : "since \(first.day.formatted(date: .abbreviated, time: .omitted))")
                    .inter(3.25, track: -0.012).foregroundStyle(shown != nil ? .white : V2.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        } else {
            Text(points.first.map { "\(Format.money($0.price)) · one day of history" } ?? "No history yet")
                .inter(3.25, track: -0.012).foregroundStyle(V2.muted)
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
                        .stroke(Color.white.opacity(0x1F / 255.0), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .v2Grow(delay: 0.06 * Double(i), duration: 0.9)
                    Text(scale.label(t)).font(.inter(2.8 * u)).foregroundStyle(Color(hex: 0xB3B5C5))
                        .fixedSize()
                        .frame(width: g.size.width - u, alignment: .trailing)
                        .position(x: (g.size.width - u) / 2, y: y - 4.5 * u + 1.7 * u)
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
                        .background(RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous).fill(Color(hex: 0x3853FA)))
                        .position(x: min(max(px, 10 * u), g.size.width - 10 * u), y: max(py - 6 * u, 2 * u))
                } else if let last = points.last {
                    CardEndDot(pulse: true)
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
        .padding(.trailing, u)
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
                Text(label).font(.inter(2.9 * u)).foregroundStyle(V2.muted)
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

    /// 1M · 3M · 1Y · All: the picked one lit blue (it slides between them). Free sees a month;
    /// the others open the Pro page (a small lock on them).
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
                    .inter(3.3, .bold)
                    .foregroundStyle(on ? .white : Color(hex: 0xB7B2C3))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2.2 * u)
                    .background {
                        if on { Capsule().fill(Color(hex: 0x4054FF)).matchedGeometryEffect(id: "pill", in: chipSpace) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(locked ? "\(r.1), Pro" : r.1)
            }
        }
        .padding(1.2 * u)
        .background(Capsule().fill(Color(hex: 0x14151D)))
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
            let color = Color(hex: 0x647DFF)
            ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.19), color.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(Color(hex: 0x526FFF)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            // Your purchases, white dots ringed in the page's dark, once the line has reached them.
            let r: CGFloat = size.width * 0.0125
            for b in buys {
                let fx = CGFloat(b.day.timeIntervalSince(x0) / span)
                let c = CGPoint(x: fx * size.width, y: scale.y(b.price) * size.height)
                guard c.x <= cut + 0.5 else { continue }
                let ring = r + size.width * 0.006
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)), with: .color(Color(hex: 0x0A0D28)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
    }
}

/// The lit dot at the line's end: white, a blue ring, a faint wider ring and a glow.
private struct CardEndDot: View {
    var pulse: Bool
    @Environment(\.v2u) private var u

    var body: some View {
        let d = 2 * u
        ZStack {
            if pulse {
                V2Pulse(color: Color(hex: 0x537BFF), size: d + 2 * u, reach: 2.8).frame(width: d + 2 * u, height: d + 2 * u)
            }
            Circle().fill(Color(hex: 0x486AFF)).frame(width: d * 3, height: d * 3).blur(radius: 2.5 * u)
            Circle().fill(Color(hex: 0x537BFF).opacity(0x38 / 255.0)).frame(width: d + 4.8 * u, height: d + 4.8 * u)
            Circle().fill(Color(hex: 0x3655FF)).frame(width: d + 2 * u, height: d + 2 * u)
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
        HStack(spacing: 3.6 * u) {
            art.frame(width: 10 * u)
            VStack(alignment: .leading, spacing: u) {
                Text(when).inter(4.25, .bold).foregroundStyle(.white).lineLimit(1)
                Text(what).inter(3.35, track: -0.012).foregroundStyle(V2.muted).lineLimit(1)
            }
            Spacer(minLength: 2 * u)
            Text((sale ? "+" : "") + Format.money(sale ? entry.saleProceeds : entry.acquisitionCost))
                .inter(4, .bold).monospacedDigit().foregroundStyle(.white).lineLimit(1)
            Menu {
                Button { onEdit() } label: { Label("Edit", systemImage: "pencil") }
                Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Text("•••").inter(3.35, .bold, track: 0.1).foregroundStyle(V2.muted)
                    .frame(width: 8 * u, height: 10 * u).contentShape(Rectangle())
            }
            .accessibilityLabel("Entry actions")
        }
        .padding(.vertical, 3.5 * u)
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
