import SwiftUI

// Summary's livelier pieces (the owner's "add some pop" pass, Dec 2026): the mix card under the
// hero, Moving today, and the panel look Performance and Recently added sit in. Colour comes from
// meaning (categories, ups and downs), motion only on arrival, nothing loops.

/// The faint lit panel Summary's sections sit in: a white wash, a tint glowing in from the top
/// edge, a hairline. Painted (not live glass), so charts and rows inside cost nothing extra.
struct SummaryPanel: ViewModifier {
    var tint: Color = Theme.lime

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        content
            .background {
                ZStack(alignment: .top) {
                    shape.fill(Color.white.opacity(0.035))
                    LinearGradient(colors: [tint.opacity(0.10), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
                        .clipShape(shape)
                }
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func summaryPanel(tint: Color = Theme.lime) -> some View { modifier(SummaryPanel(tint: tint)) }
}

// MARK: - Mix card

/// What you hold at a glance, in the category colours: how many pieces, one bar split Singles /
/// Sealed / Graded by worth (it grows in from the left the first time), and each kind's worth.
/// The whole card opens Cards (it replaces the plain View cards button).
struct MixCard: View {
    var holdings: [HoldingView]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    private struct Slice: Identifiable {
        var kind: HoldingCategory
        var value: Double
        var count: Int
        var id: String { kind.rawValue }
    }

    private var groups: [Slice] {
        [HoldingCategory.singles, .sealed, .graded].compactMap { kind in
            let hs = holdings.filter { $0.category == kind }
            guard !hs.isEmpty else { return nil }
            return Slice(kind: kind, value: hs.reduce(0) { $0 + ($1.value ?? 0) }, count: hs.reduce(0) { $0 + max(1, Int($1.quantity)) })
        }
    }

    var body: some View {
        let groups = self.groups
        let total = max(groups.reduce(0) { $0 + $1.value }, 0.01)
        let count = groups.reduce(0) { $0 + $1.count }
        Button { Router.shared.tabRequest = "collection" } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(count) \(count == 1 ? "piece" : "pieces")").font(.display(22)).tracking(-0.6).foregroundStyle(.white)
                    Spacer()
                    HStack(spacing: 5) {
                        Text("View cards")
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                    }
                    .font(.geist(14, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                // The bar: each kind's share of the worth, a small gap between, a soft glow of its colour.
                GeometryReader { geo in
                    let gaps = CGFloat(max(groups.count - 1, 0)) * 4
                    HStack(spacing: 4) {
                        ForEach(groups) { g in
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(LinearGradient(colors: [g.kind.color.opacity(0.75), g.kind.color], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, (geo.size.width - gaps) * g.value / total))
                                .shadow(color: g.kind.color.opacity(0.55), radius: 8)
                        }
                    }
                    .scaleEffect(x: grown ? 1 : 0.02, anchor: .leading)
                }
                .frame(height: 12)
                HStack(alignment: .top, spacing: 8) {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Circle().fill(g.kind.color).frame(width: 7, height: 7)
                                Text(g.kind.rawValue).font(.geist(12, .medium)).foregroundStyle(Theme.muted)
                            }
                            Text(Format.money(g.value)).font(.geist(15, .semibold)).monospacedDigit().foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text("\(Int((g.value / total * 100).rounded()))%").font(.geist(12)).monospacedDigit().foregroundStyle(Theme.subtle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Painted, not live glass: it scrolls with the page (glass re-blurred every scroll frame).
        .summaryPanel(tint: Theme.purple)
        .onFirstVisible {
            if reduceMotion { grown = true } else { withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.15)) { grown = true } }
        }
        .onAppear { if reduceMotion { grown = true } }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your cards")
    }
}

// MARK: - Moving today

/// Your pieces that moved today, biggest dollar move first: each one's art with the day's change
/// set big over a dark fade at its foot (lime up, pink down) and a soft glow of the same colour
/// behind. Hidden when fewer than two moved.
struct MovingToday: View {
    var store: CollectionStore
    @Environment(\.openHolding) private var openHolding
    @State private var movers: [Mover] = []
    /// Today's movers, or the week's when fewer than two moved today (a quiet day or weekend).
    @State private var week = false

    struct Mover: Identifiable, Equatable {
        var holding: HoldingView
        var pct: Double
        var dollars: Double
        var id: String { holding.id }
        static func == (a: Mover, b: Mover) -> Bool { a.id == b.id && a.pct == b.pct && a.dollars == b.dollars }
    }

    static let width: CGFloat = 132
    static let height: CGFloat = 184

    private var key: String { "\(store.holdings.count)-\(store.summary.value)-\(store.summary.dayChange)" }

    private func gather() {
        func list(days: Int, floor: Double) -> [Mover] {
            Array(store.holdings.compactMap { h -> Mover? in
                guard !h.isManual, let v = h.value, v > 0, let pct = store.move(h, days: days), abs(pct) >= floor, pct > -100 else { return nil }
                return Mover(holding: h, pct: pct, dollars: v - v / (1 + pct / 100))
            }
            .sorted { abs($0.dollars) > abs($1.dollars) }
            .prefix(12))
        }
        let today = list(days: 1, floor: 0.5)
        if today.count >= 2 { movers = today; week = false } else { movers = list(days: 7, floor: 1); week = true }
    }

    var body: some View {
        Group {
            if movers.count >= 2 {
                let up = movers.filter { $0.pct > 0 }.count
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .lastTextBaseline) {
                        PageHeader(title: week ? "Moving this week" : "Moving today", size: 30)
                        Spacer()
                        HStack(spacing: 10) {
                            if up > 0 { Label("\(up)", systemImage: "arrow.up").foregroundStyle(Theme.lime) }
                            if movers.count - up > 0 { Label("\(movers.count - up)", systemImage: "arrow.down").foregroundStyle(Theme.planPink) }
                        }
                        .font(.geist(13, .semibold)).monospacedDigit()
                        .labelStyle(TightLabel())
                    }
                    .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(movers) { m in
                                Button { openHolding(m.holding.identity) } label: { tile(m) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        // Room for the glows, so the scroll view doesn't clip them flat.
                        .padding(.vertical, 14)
                    }
                    .padding(.vertical, -14)
                }
            }
        }
        .task(id: key) { gather() }
    }

    private func tile(_ m: Mover) -> some View {
        let tone = m.pct >= 0 ? Theme.lime : Theme.planPink
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return HoldingArt(product: m.holding.product, identity: m.holding.identity, cornerRadius: 8, caption: false)
            .frame(width: Self.width, height: Self.height)
            .overlay(alignment: .bottom) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Format.signedPercent(m.pct / 100))
                            .font(.display(26)).tracking(-0.9).monospacedDigit()
                            .foregroundStyle(tone)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(Format.signedMoney(m.dollars)).font(.geist(12, .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(10)
                }
                .frame(height: Self.height * 0.5)
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(tone.opacity(0.45), lineWidth: 1))
            // The glow from a plain shape behind, not from the art itself.
            .background(shape.fill(Color.black).shadow(color: tone.opacity(0.45), radius: 12, y: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(m.holding.product?.name ?? "") \(Format.signedPercent(m.pct / 100)) \(week ? "this week" : "today")")
    }
}

/// An icon and its label close together.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.font(.system(size: 11, weight: .bold))
            configuration.title
        }
    }
}
