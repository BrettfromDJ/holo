import Foundation

/// A made-up collection for screenshots and trying the app without an account: launch with
/// `-HoloDemo`. Nothing is saved. In the app (Account → Demo collection) the cards are matched to
/// the real catalog, so prices and history are real; screenshots (no server) use these made-up ones.
enum DemoData {
    struct Item {
        var slug: String
        var name: String
        var set: String
        var type: String
        var sealed: Bool
        var start: Double
        var now: Double
        var image: String?
        var number: String? = nil
        var rarity: String? = nil
    }

    static let items: [Item] = [
        Item(slug: "es-bb", name: "Evolving Skies Booster Box", set: "Evolving Skies", type: "Booster Box", sealed: true, start: 640, now: 1184.5, image: local("es-bb")),
        Item(slug: "cel-upc", name: "Celebrations Ultra Premium Collection", set: "Celebrations", type: "Ultra Premium Collection", sealed: true, start: 210, now: 338.6, image: local("cel-upc")),
        Item(slug: "151-upc", name: "Scarlet & Violet—151 Ultra Premium Collection", set: "Scarlet & Violet—151", type: "Ultra Premium Collection", sealed: true, start: 118, now: 212.3, image: local("151-upc")),
        Item(slug: "ss-bb", name: "Surging Sparks Booster Box", set: "Surging Sparks", type: "Booster Box", sealed: true, start: 152, now: 214.9, image: local("ss-bb")),
        Item(slug: "pe-etb", name: "Prismatic Evolutions Elite Trainer Box", set: "Prismatic Evolutions", type: "Elite Trainer Box", sealed: true, start: 142, now: 118.75, image: local("pe-etb")),
        Item(slug: "cz-etb", name: "Crown Zenith Elite Trainer Box", set: "Crown Zenith", type: "Elite Trainer Box", sealed: true, start: 58, now: 96.2, image: local("cz-etb")),
        Item(slug: "pf-tin", name: "Paldean Fates Tin", set: "Paldean Fates", type: "Tin", sealed: true, start: 27, now: 29.85, image: local("pf-tin")),
        Item(slug: "jt-pack", name: "Journey Together Booster Pack", set: "Journey Together", type: "Booster Pack", sealed: true, start: 5.4, now: 4.62, image: local("jt-pack")),
        Item(slug: "umbreon-vmax-alt", name: "Umbreon VMAX (Alternate Full Art)", set: "Evolving Skies", type: "Cards", sealed: false, start: 520, now: 1392, image: card("swsh7", "215"), number: "215/203", rarity: "Secret Rare"),
        Item(slug: "charizard-ex-151", name: "Charizard ex - 199/165", set: "Scarlet & Violet—151", type: "Cards", sealed: false, start: 118, now: 104.25, image: card("sv3pt5", "199"), number: "199/165", rarity: "Special Illustration Rare"),
        Item(slug: "pikachu-ex-ss", name: "Pikachu ex - 238/191", set: "Surging Sparks", type: "Cards", sealed: false, start: 285, now: 371.5, image: card("sv8", "238"), number: "238/191", rarity: "Special Illustration Rare"),
        Item(slug: "charizard-base", name: "Charizard (Base Set)", set: "Base Set", type: "Cards", sealed: false, start: 520, now: 455, image: card("base1", "4"), number: "4/102", rarity: "Holo Rare"),
        Item(slug: "giratina-v-alt", name: "Giratina V (Alternate Full Art)", set: "Lost Origin", type: "Cards", sealed: false, start: 215, now: 318.4, image: card("swsh11", "186"), number: "186/196", rarity: "Ultra Rare"),
        Item(slug: "rayquaza-vmax-alt", name: "Rayquaza VMAX (Alternate Full Art)", set: "Evolving Skies", type: "Cards", sealed: false, start: 270, now: 548, image: card("swsh7", "218"), number: "218/203", rarity: "Secret Rare"),
        Item(slug: "mew-ex-gold", name: "Mew ex - 205/165", set: "Scarlet & Violet—151", type: "Cards", sealed: false, start: 44, now: 27.9, image: card("sv3pt5", "205"), number: "205/165", rarity: "Hyper Rare"),
        Item(slug: "lugia-v-alt", name: "Lugia V (Alternate Full Art)", set: "Silver Tempest", type: "Cards", sealed: false, start: 190, now: 262, image: card("swsh12", "186"), number: "186/195", rarity: "Ultra Rare"),
        Item(slug: "gengar-vmax-alt", name: "Gengar VMAX (Alternate Art Secret)", set: "Fusion Strike", type: "Cards", sealed: false, start: 310, now: 404, image: card("swsh8", "271"), number: "271/264", rarity: "Secret Rare"),
        Item(slug: "espeon-vmax-alt", name: "Espeon VMAX (Alternate Art Secret)", set: "Fusion Strike", type: "Cards", sealed: false, start: 320, now: 512, image: card("swsh8", "270"), number: "270/264", rarity: "Secret Rare"),
        Item(slug: "charizard-ex-of", name: "Charizard ex - 223/197", set: "Obsidian Flames", type: "Cards", sealed: false, start: 72, now: 58.3, image: card("sv3", "223"), number: "223/197", rarity: "Special Illustration Rare"),
    ]

    typealias Lot = (String, Int, Double, Double, String, String?, String?)

    /// The made-up collection for each demo kind.
    static func lots(_ kind: DemoKind) -> [Lot] {
        switch kind {
        case .mixed: return lots
        case .sealed: return sealedLots
        case .singles: return singlesLots
        case .graded: return gradedLots
        }
    }

    static let sealedLots: [Lot] = [
        ("es-bb", 640, 2, 655, "Near Mint", nil, nil),
        ("cel-upc", 520, 1, 215, "Near Mint", nil, nil),
        ("151-upc", 300, 2, 120, "Near Mint", nil, nil),
        ("ss-bb", 120, 1, 160, "Near Mint", nil, nil),
        ("pe-etb", 90, 3, 140, "Near Mint", nil, nil),
        ("cz-etb", 400, 2, 60, "Near Mint", nil, nil),
        ("pf-tin", 200, 4, 26, "Near Mint", nil, nil),
        ("jt-pack", 5, 12, 5.5, "Near Mint", nil, nil),
    ]

    static let singlesLots: [Lot] = [
        ("umbreon-vmax-alt", 600, 1, 540, "Near Mint", nil, nil),
        ("rayquaza-vmax-alt", 450, 1, 280, "Near Mint", nil, nil),
        ("charizard-ex-151", 40, 2, 115, "Near Mint", nil, nil),
        ("pikachu-ex-ss", 20, 1, 300, "Near Mint", nil, nil),
        ("charizard-base", 700, 1, 480, "Lightly Played", nil, nil),
        ("giratina-v-alt", 1, 1, 300, "Near Mint", nil, nil),
        ("mew-ex-gold", 300, 3, 42, "Near Mint", nil, nil),
        ("lugia-v-alt", 250, 1, 200, "Moderately Played", nil, nil),
        ("gengar-vmax-alt", 380, 1, 320, "Near Mint", nil, nil),
        ("espeon-vmax-alt", 500, 1, 330, "Near Mint", nil, nil),
        ("charizard-ex-of", 60, 1, 75, "Near Mint", nil, nil),
    ]

    static let gradedLots: [Lot] = [
        ("umbreon-vmax-alt", 600, 1, 540, "Near Mint", nil, nil),
        ("umbreon-vmax-alt", 300, 1, 1900, "Near Mint", "PSA", "10"),
        ("charizard-base", 700, 1, 2400, "Near Mint", "PSA", "9"),
        ("pikachu-ex-ss", 3, 1, 330, "Near Mint", "PSA", "10"),
        ("rayquaza-vmax-alt", 450, 1, 560, "Near Mint", "CGC", "9.5"),
        ("charizard-ex-151", 40, 2, 115, "Near Mint", nil, nil),
        ("gengar-vmax-alt", 380, 1, 900, "Near Mint", "BGS", "9.5"),
        ("mew-ex-gold", 300, 2, 42, "Near Mint", nil, nil),
        ("giratina-v-alt", 1, 1, 300, "Near Mint", nil, nil),
    ]

    /// (slug, days ago, quantity, unit price, condition, grade company, grade)
    static let lots: [Lot] = [
        ("es-bb", 640, 2, 655, "Near Mint", nil, nil),
        ("cel-upc", 520, 1, 215, "Near Mint", nil, nil),
        ("151-upc", 300, 1, 120, "Near Mint", nil, nil),
        ("ss-bb", 120, 1, 160, "Near Mint", nil, nil),
        ("pe-etb", 90, 3, 140, "Near Mint", nil, nil),
        ("cz-etb", 400, 2, 60, "Near Mint", nil, nil),
        ("pf-tin", 200, 4, 26, "Near Mint", nil, nil),
        ("jt-pack", 5, 12, 5.5, "Near Mint", nil, nil),
        ("umbreon-vmax-alt", 600, 1, 540, "Near Mint", nil, nil),
        ("charizard-ex-151", 40, 1, 115, "Near Mint", nil, nil),
        ("pikachu-ex-ss", 3, 1, 330, "Near Mint", "PSA", "10"),
        ("charizard-base", 700, 1, 480, "Lightly Played", nil, nil),
        ("giratina-v-alt", 1, 1, 300, "Near Mint", nil, nil),
    ]

    static func product(_ i: Item) -> Product {
        Product(id: "sample:\(i.slug)", source: "sample", externalId: i.slug, name: i.name, setName: i.set,
                setId: i.set.lowercased(), number: i.number, rarity: i.rarity, productType: i.type,
                kind: i.sealed ? "sealed" : "single", imageUrl: i.image, tcgplayerId: nil, tcgplayerUrl: tcgplayerSearch(i.name),
                printings: [i.sealed ? "Normal" : "Holofoil"])
    }

    /// Demo cards have no TCGplayer page of their own: link to a TCGplayer search for the name,
    /// so the card page's "View on TCGplayer" button shows in demos and screenshots.
    static func tcgplayerSearch(_ name: String) -> String? {
        guard let q = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return "https://www.tcgplayer.com/search/pokemon/product?q=\(q)"
    }

    /// A repeatable wandering price path from `start` to `now` over `days`.
    static func series(_ i: Item, days: Int = 760) -> [PricePoint] {
        var seed = UInt64(abs(i.slug.hashValueStable)) | 1
        func rand() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        var walk: [Double] = [0]
        for _ in 1 ... days { walk.append(walk.last! + (rand() - 0.5) * 0.03) }
        let a = log(i.start), b = log(i.now)
        let today = Date()
        return (0 ... days).map { d in
            let t = Double(d) / Double(days)
            let price = exp(a + t * (b - a) + walk[d] - t * walk[days])
            let date = Calendar.current.date(byAdding: .day, value: d - days, to: today) ?? today
            return PricePoint(date: Format.day(date), price: (price * 100).rounded() / 100)
        }
    }

    // MARK: Real cards

    /// A demo card matched to the real catalog.
    struct Real {
        var product: Product
        var printing: String?
        var prices: [String: Price] = [:]
        var history: [String: [PricePoint]] = [:]
    }

    private static let matchKey = "holo.demoReal.v1"

    /// The demo's cards have been matched to the catalog on this phone before.
    static var hasMatches: Bool { !((UserDefaults.standard.dictionary(forKey: matchKey) ?? [:]).isEmpty) }

    /// Each demo item's real catalog id and printing, by slug: kept on the phone after the first
    /// match, else found with the stored catalog search (free).
    static func matchReal() async -> [String: (id: String, printing: String?)] {
        var saved = (UserDefaults.standard.dictionary(forKey: matchKey) as? [String: [String]]) ?? [:]
        for item in items where saved[item.slug] == nil {
            guard let hit = await find(item) else { continue }
            saved[item.slug] = [hit.product.id, hit.printing ?? hit.product.printings?.first ?? ""]
        }
        UserDefaults.standard.set(saved, forKey: matchKey)
        return saved.compactMapValues { v in
            guard let id = v.first, id.hasPrefix("tcgapi:") else { return nil }
            let printing = v.count > 1 && !v[1].isEmpty ? v[1] : nil
            return (id, printing)
        }
    }

    private static func norm(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The catalog's entry for a demo item: a single by name, set and number; sealed by name.
    private static func find(_ item: Item) async -> SearchHit? {
        if item.sealed {
            guard let hits = try? await Backend.shared.api.search(item.name) else { return nil }
            let sealed = hits.filter(\.product.isSealed)
            let want = norm(item.name)
            return sealed.first { norm($0.product.name) == want }
                ?? sealed.first { norm($0.product.name).contains(want) && norm($0.product.setName ?? "").contains(norm(item.set).prefix(8)) }
        }
        // "Umbreon VMAX (Alternate Full Art)" → "Umbreon VMAX"; "Charizard ex - 199/165" → "Charizard ex".
        var base = item.name
        if let r = base.range(of: " (") { base = String(base[..<r.lowerBound]) }
        if let r = base.range(of: " - ") { base = String(base[..<r.lowerBound]) }
        let num = (item.number ?? "").split(separator: "/").first.map { String(Int($0) ?? 0) } ?? ""
        guard !num.isEmpty else { return nil }
        var hits = (try? await Backend.shared.api.search("\(base) \(num)")) ?? []
        if hits.isEmpty { hits = (try? await Backend.shared.api.search(base)) ?? [] }
        func number(_ h: SearchHit) -> String {
            (h.product.number ?? "").split(separator: "/").first.map { String(Int($0.filter(\.isNumber)) ?? -1) } ?? ""
        }
        let singles = hits.filter { !$0.product.isSealed && number($0) == num && norm($0.product.name).hasPrefix(norm(base)) }
        let set = norm(item.set)
        return singles.first { h in
            let s = norm(h.product.setName ?? "")
            return !s.isEmpty && (s.contains(set) || set.contains(s))
        }
            ?? (singles.count == 1 ? singles.first : nil)
    }

    // MARK: Explore (screenshots only: the real catalog needs the website's API)

    /// The demo sets: (name, pokemontcg.io code, release date). Three made-up sets are upcoming.
    private static let demoSets: [(String, String?, String)] = [
        ("Journey Together", "sv9", "2025-03-28"), ("Prismatic Evolutions", "sv8pt5", "2025-01-17"),
        ("Surging Sparks", "sv8", "2024-11-08"), ("Paldean Fates", "sv4pt5", "2024-01-26"),
        ("Scarlet & Violet—151", "sv3pt5", "2023-09-22"), ("Obsidian Flames", "sv3", "2023-08-11"),
        ("Crown Zenith", "swsh12pt5", "2023-01-20"), ("Silver Tempest", "swsh12", "2022-11-11"),
        ("Lost Origin", "swsh11", "2022-09-09"), ("Fusion Strike", "swsh8", "2021-11-12"),
        ("Celebrations", "cel25", "2021-10-08"), ("Evolving Skies", "swsh7", "2021-08-27"),
        ("Base Set", "base1", "1999-01-09"),
    ]

    static func slug(_ name: String) -> String {
        name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
    }

    static var exploreIndex: ExploreIndex {
        let day = { (n: Int) in Format.day(Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date()) }
        let upcoming = [("Crystal Tides", 5), ("Starfall Legends", 26), ("Ember Crown", 61)].map { name, days in
            ExploreSet(slug: slug(name), gameSlug: "pokemon", gameName: "Pokémon", name: name, releaseDate: day(days),
                       imageUrl: nil, iconUrl: nil, productCount: nil, loaded: false)
        }
        let sets = demoSets.map { name, code, date in
            ExploreSet(slug: slug(name), gameSlug: "pokemon", gameName: "Pokémon", name: name, releaseDate: date,
                       imageUrl: code.map { "https://images.pokemontcg.io/\($0)/logo.png" }, iconUrl: nil,
                       productCount: items.filter { $0.set == name }.count, loaded: true)
        }
        let game = ExploreGame(slug: "pokemon", name: "Pokémon", logoUrl: "https://images.pokemontcg.io/base1/logo.png",
                               sets: sets.count + upcoming.count, loadedSets: sets.count, cardCount: items.filter { !$0.sealed }.count)
        // Market sections from the demo price paths: 7- and 30-day changes in percent.
        let now = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3 * 3600))
        let hits: [SearchHit] = items.map { i in
            let s = series(i)
            func change(_ days: Int) -> Double? {
                guard s.count > days, let last = s.last?.price else { return nil }
                let then = s[s.count - 1 - days].price
                return then > 0 ? (last / then - 1) * 100 : nil
            }
            return SearchHit(product: product(i), printing: product(i).printings?.first, market: s.last?.price, priceUpdatedAt: now,
                             gameName: "Pokémon", change7dPct: change(7), change30dPct: change(30), change24hPct: change(1))
        }
        let singles = hits.filter { !$0.product.isSealed && ($0.market ?? 0) >= 5 }
        let trending = singles.filter { ($0.change7dPct ?? 0) > 0 }.sorted { ($0.change7dPct ?? 0) > ($1.change7dPct ?? 0) }
        // Rising by era, from each demo card's set date.
        let dates = Dictionary(demoSets.map { ($0.0, $0.2) }, uniquingKeysWith: { a, _ in a })
        let setOf = Dictionary(items.map { (product($0).id, $0.set) }, uniquingKeysWith: { a, _ in a })
        let rising = trending
        func inEra(_ era: String) -> [SearchHit] {
            Array(rising.filter { MarketEras.era(of: setOf[$0.product.id].flatMap { dates[$0] }) == era }.prefix(10))
        }
        let eras = MarketEras(modern: inEra("modern"), midEra: inEra("midEra"), vintage: inEra("vintage"))
        let today = singles.filter { ($0.change24hPct ?? 0) > 0 && ($0.market ?? 0) >= 10 }.sorted { ($0.change24hPct ?? 0) > ($1.change24hPct ?? 0) }
        let drops = singles.filter { ($0.change7dPct ?? 0) < 0 }.sorted { ($0.change7dPct ?? 0) < ($1.change7dPct ?? 0) }
        let boxes = hits.filter { $0.product.productType == "Booster Box" }.sorted { ($0.market ?? 0) > ($1.market ?? 0) }
        let hotSealed = hits.filter { $0.product.isSealed && ($0.market ?? 0) >= 20 && ($0.change7dPct ?? 0) > 0 }
            .sorted { ($0.change7dPct ?? 0) > ($1.change7dPct ?? 0) }
        // Best-selling sealed: the cheaper boxes sell most (made-up counts).
        let sellers = hits.filter(\.product.isSealed).sorted { ($0.market ?? 0) < ($1.market ?? 0) }.prefix(10).enumerated().map { i, h in
            var h = h
            h.soldYear = 4800 - i * 410
            return h
        }
        return ExploreIndex(games: [game], sets: upcoming + sets, trending: Array(trending.prefix(12)),
                            today: Array(today.prefix(5)), eras: eras, drops: Array(drops.prefix(12)), hotSealed: Array(hotSealed.prefix(12)), boosterBoxes: Array(boxes.prefix(15)),
                            bestSellers: Array(sellers))
    }

    static func exploreSet(_ slug: String) -> ExploreSetDetail? {
        guard let set = exploreIndex.sets.first(where: { $0.slug == slug }) else { return nil }
        let now = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3 * 3600))
        let hits = items.filter { $0.set == set.name }.map { i in
            SearchHit(product: product(i), printing: product(i).printings?.first, market: series(i).last?.price, priceUpdatedAt: now, gameName: "Pokémon")
        }
        return ExploreSetDetail(set: set, products: hits)
    }

    private static func local(_ name: String) -> String? { Bundle.main.url(forResource: name, withExtension: "jpg")?.absoluteString }
    private static func card(_ set: String, _ num: String) -> String { "https://images.pokemontcg.io/\(set)/\(num)_hires.png" }
}

private extension String {
    /// FNV-1a, so the made-up prices are the same on every launch.
    var hashValueStable: Int {
        var h: UInt64 = 1469598103934665603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int(truncatingIfNeeded: h >> 1)
    }
}

/// Which made-up collection demo mode shows.
enum DemoKind: String, CaseIterable, Identifiable {
    case mixed, sealed, singles, graded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mixed: return "Mixed"
        case .sealed: return "Sealed only"
        case .singles: return "Singles only"
        case .graded: return "Singles + graded"
        }
    }

    /// The demo chosen in Account (kept on this phone), or nil for your real collection.
    static var selected: DemoKind? {
        get { UserDefaults.standard.string(forKey: "holo.demoKind").flatMap(DemoKind.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "holo.demoKind") }
    }
}
