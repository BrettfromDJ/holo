import SwiftUI
// (Spotlights: see CLAUDE.md, "Home's spotlights".)

/// Home's spotlights: a big poster every few rows, in Card of the day's look (the art blurred
/// behind, a soft glow, a slanted tag in the corner, a display title, one line, buttons), so
/// Home isn't only rows. Four kinds: a grail card, an artist, a set, a best-selling box.
/// Nothing moves; the art's blur is drawn once.

/// The artist's and set's cards for this open's spotlights, fetched as soon as Home knows which
/// (not when scrolled near: the artist read can take a few seconds, and a spotlight popping in
/// late pushed the page around). Kept for the launch.
@MainActor
final class SpotlightData {
    static let shared = SpotlightData()
    private var artists: [String: [SearchHit]] = [:]
    private var sets: [String: [SearchHit]] = [:]

    func cachedArtist(_ name: String) -> [SearchHit]? { artists[name] }
    func cachedSet(_ slug: String) -> [SearchHit]? { sets[slug] }

    /// The artist's priced cards, priciest first (one request to our own server).
    func artist(_ name: String) async -> [SearchHit] {
        if let c = artists[name] { return c }
        // Demos (and the screenshot runs, which have no server): the demo's own priciest singles stand in.
        if Demo.isOn {
            let idx = DemoData.exploreIndex
            let demo = ((idx.trending ?? []) + (idx.drops ?? []) + (idx.today ?? []))
                .filter { !$0.product.isSealed && $0.market != nil }
            var seen = Set<String>()
            let c = demo.filter { seen.insert($0.product.id).inserted }.sorted { ($0.market ?? 0) > ($1.market ?? 0) }
            artists[name] = c
            return c
        }
        let all = (try? await Backend.shared.api.artistCards(name)) ?? []
        let c = all.filter { $0.market != nil }.sorted { ($0.market ?? 0) > ($1.market ?? 0) }
        if !all.isEmpty { artists[name] = c }
        return c
    }

    /// The set's three priciest singles (one request; the demo's own sets first in a demo).
    func set(_ slug: String) async -> [SearchHit] {
        if let c = sets[slug] { return c }
        var detail = Demo.isOn ? DemoData.exploreSet(slug) : nil
        if detail == nil { detail = try? await Backend.shared.api.exploreSet(slug) }
        guard let detail else { return [] }
        let singles = detail.products.filter { !$0.product.isSealed && $0.market != nil && !SetView.looksSealed($0.product) && !$0.product.isOversized }
        let c = Array(singles.sorted { ($0.market ?? 0) > ($1.market ?? 0) }.prefix(3))
        sets[slug] = c
        return c
    }
}

/// An illustrator's page, pushed from Home's artist spotlight.
struct ArtistRoute: Hashable {
    var name: String
}

/// The poster every spotlight shares.
struct SpotlightPanel<Center: View, Buttons: View>: View {
    var tag: String
    var tone: Color
    /// The tag's text colour: black on every spotlight tag (the owner's call; white on purple read badly).
    var tagInk: Color = Theme.ink
    var tagIcon: String? = nil
    /// The picture blown up and blurred behind everything.
    var backdrop: URL?
    var title: String
    var line: Text
    @ViewBuilder var center: Center
    @ViewBuilder var buttons: Buttons

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        VStack(spacing: 0) {
            center
                .frame(maxWidth: .infinity)
                // Room above for the corner tag.
                .padding(.top, 52)
                .padding(.bottom, 22)
                .background {
                    RadialGradient(colors: [tone.opacity(0.3), .clear], center: .center, startRadius: 0, endRadius: 190)
                        .allowsHitTesting(false)
                }
            VStack(spacing: 10) {
                Text(title.noWidow).font(.display(28)).tracking(-0.9).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                line.font(.geist(14)).multilineTextAlignment(.center).lineLimit(2)
                HStack(spacing: 10) { buttons }
                    .padding(.top, 8)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
        .background { SpotlightBackdrop(url: backdrop, shape: shape) }
        .overlay(alignment: .topLeading) {
            // Every spotlight wears the Newest set tag (the owner's pick): plan blue, white text. The
            // glow keeps the spotlight's own colour.
            SkewTag(text: tag, color: Theme.planBlue, textColor: .white, icon: tagIcon)
                .padding(.top, 16).padding(.leading, 16)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 16)
        .reveal()
    }
}

/// Card of the day's backdrop: the art blown up and blurred, darker toward the bottom.
private struct SpotlightBackdrop: View {
    var url: URL?
    var shape: RoundedRectangle

    var body: some View {
        ZStack {
            shape.fill(Color(hex: 0x080808))
            if let url {
                CachedImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
                    .environment(\.imageFadesIn, false)
                    .scaleEffect(1.4)
                    .blur(radius: 40, opaque: true)
                    .opacity(0.45)
                    .drawingGroup()
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.5), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

/// Card of the day's light 3D button, drawn into a link's label (links lose button styles in Home's list).
struct SpotlightLightLabel: View {
    var text: String
    var icon: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            Text(text).lineLimit(1).minimumScaleFactor(0.85)
        }
        .font(.geist(16, .semibold))
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 48)
        .padding(.horizontal, 10)
        .background {
            let r = RoundedRectangle(cornerRadius: 14, style: .continuous)
            ZStack {
                r.fill(Color(hex: 0x8A8A8E)).offset(y: 3)
                r.fill(Color(hex: 0xF5F5F7))
                r.fill(LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .top, endPoint: .center))
            }
            .shadow(color: .black.opacity(0.5), radius: 9, y: 6)
        }
        .offset(y: -1)
        .contentShape(Rectangle())
    }
}

/// "+ Wishlist", or "On wishlist" once it's there (tap again to take it off), as on Card of the day.
struct SpotlightWishButton: View {
    var hit: SearchHit
    @Environment(CollectionStore.self) private var store
    @State private var saving = false

    var body: some View {
        let wish = store.wish(for: hit.product.id)
        Button {
            guard !saving, !Demo.isOn else { return }
            Haptics.tap()
            saving = true
            Task {
                if let wish { try? await store.removeWish(wish.id) } else { try? await store.addWish(hit.product, printing: hit.printing, price: hit.market) }
                saving = false
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: wish == nil ? "plus" : "checkmark").font(.system(size: 15, weight: .bold))
                Text(wish == nil ? "Wishlist" : "On wishlist")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(Button3D(kind: .dark, height: 48))
    }
}

/// Three cards fanned, the middle one in front.
private struct SpotlightFan: View {
    var products: [Product]

    var body: some View {
        let shown = Array(products.prefix(3))
        ZStack {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, p in
                let side = Double(i) - Double(shown.count - 1) / 2
                ProductImage(product: p, cornerRadius: 9, large: true)
                    .frame(width: 140, height: 195)
                    // The shadow from a plain card shape behind it.
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black).shadow(color: .black.opacity(0.55), radius: 14, y: 8))
                    .rotationEffect(.degrees(side * 9))
                    .offset(x: side * 78, y: abs(side) * 14)
                    .zIndex(side == 0 ? 1 : 0)
            }
        }
        .frame(height: 225)
    }
}

/// "Dugtrio - 5/100 (EX Crystal Guardians)" → "Dugtrio": the line under it says which.
private func shortCardName(_ name: String) -> String {
    guard let r = name.range(of: " - "), name[r.upperBound...].first?.isNumber == true else { return name }
    return String(name[..<r.lowerBound])
}

// MARK: The four kinds

/// One standout card, big (a grail from this open's collections).
struct CardSpotlight: View {
    var hit: SearchHit
    var tag: String = "Grail spotlight"
    /// The "Newest set" tag's look (the owner's pick): plan blue with white text.
    var tone: Color = Theme.planBlue

    var body: some View {
        let p = hit.pictured
        SpotlightPanel(tag: tag, tone: tone, tagInk: .white, tagIcon: "sparkles", backdrop: p.imageURL,
                       title: shortCardName(p.name),
                       line: Text(p.setName ?? "").foregroundColor(Theme.muted) + Text(((p.setName ?? "").isEmpty ? "" : "  \u{2022}  ") + Format.money(hit.market)).foregroundColor(.white).fontWeight(.semibold)) {
            MarketLink(hit: hit) {
                ProductImage(product: p, cornerRadius: 12, large: true)
                    .frame(width: 210, height: 293)
                    .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
                    .contentShape(Rectangle())
            }
        } buttons: {
            MarketLink(hit: hit) { SpotlightLightLabel(text: "View card", icon: "rectangle.portrait.on.rectangle.portrait.angled.fill") }
                .buttonStyle(.plain)
            SpotlightWishButton(hit: hit)
        }
    }
}

/// An illustrator: three of their priciest cards fanned, and the way to every card they drew.
struct ArtistSpotlight: View {
    var name: String
    @State private var cards: [SearchHit]?

    var body: some View {
        Group {
            if let cards, cards.count >= 3 {
                SpotlightPanel(tag: "Artist spotlight", tone: Theme.purple, tagIcon: "paintbrush.pointed.fill", backdrop: cards[0].pictured.imageURL,
                               title: name,
                               line: Text("Illustrator  \u{2022}  \(cards.count) cards").foregroundColor(Theme.muted)) {
                    SpotlightFan(products: cards.prefix(3).map(\.pictured))
                } buttons: {
                    NavigationLink(value: ArtistRoute(name: name)) { SpotlightLightLabel(text: "Every card they drew", icon: "paintbrush.pointed.fill") }
                        .buttonStyle(.plain)
                }
            } else {
                // Something to appear while loading: an empty view never appears, so its task never ran.
                Color.clear.frame(height: 1)
            }
        }
        // Usually loaded already (Home starts it on open); public data, so demos show it too.
        .task(id: name) {
            if cards == nil { cards = SpotlightData.shared.cachedArtist(name) }
            if cards == nil { cards = await SpotlightData.shared.artist(name) }
        }
    }
}

/// A set: its own banner art behind, its top three singles fanned, its top pull, and the way in.
struct SetSpotlight: View {
    var set: ExploreSet
    @State private var hits: [SearchHit]?

    var body: some View {
        Group {
            // A set whose best card is under $20 isn't much of a spotlight (theme decks).
            if let hits, hits.count >= 3, (hits[0].market ?? 0) >= 20 {
                let top = hits[0]
                SpotlightPanel(tag: "Set spotlight", tone: Theme.blue, tagIcon: "square.stack.3d.up.fill",
                               backdrop: (set.iconUrl ?? set.imageUrl).flatMap(URL.init(string:)),
                               title: set.name,
                               line: Text("Top pull ").foregroundColor(Theme.muted) + Text(Format.money(top.market)).foregroundColor(.white).fontWeight(.semibold)
                                + Text("  \u{2022}  " + shortCardName(top.product.name)).foregroundColor(Theme.muted)) {
                    SpotlightFan(products: hits.prefix(3).map(\.pictured))
                } buttons: {
                    NavigationLink(value: set) { SpotlightLightLabel(text: "See the set", icon: "square.grid.2x2.fill") }
                        .buttonStyle(.plain)
                }
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .task(id: set.slug) {
            if hits == nil { hits = SpotlightData.shared.cachedSet(set.slug) }
            if hits == nil { hits = await SpotlightData.shared.set(set.slug) }
        }
    }
}

/// A best-selling box, big in its well, with how many sold this year.
struct SealedSpotlight: View {
    var hit: SearchHit

    var body: some View {
        let p = hit.pictured
        let sold = hit.soldYear.map { "\($0.formatted()) sold this year" }
        SpotlightPanel(tag: sold == nil ? "Sealed spotlight" : "Best seller", tone: Theme.blue, tagIcon: "shippingbox.fill", backdrop: p.imageURL,
                       title: p.name,
                       line: Text(sold ?? (p.setName ?? "")).foregroundColor(Theme.muted) + Text("  \u{2022}  " + Format.money(hit.market)).foregroundColor(.white).fontWeight(.semibold)) {
            MarketLink(hit: hit) {
                SealedWell(product: p, cornerRadius: 26, caption: false)
                    .frame(width: 230, height: 230)
                    .contentShape(Rectangle())
            }
        } buttons: {
            MarketLink(hit: hit) { SpotlightLightLabel(text: "View product", icon: "shippingbox.fill") }
                .buttonStyle(.plain)
            SpotlightWishButton(hit: hit)
        }
    }
}
