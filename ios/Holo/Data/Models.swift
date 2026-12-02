import Foundation

// MARK: - Shapes the web API returns (camelCase JSON)

/// A card or sealed product, as the web app's API returns it.
struct Product: Codable, Identifiable, Hashable {
    let id: String
    var source: String?
    var externalId: String?
    var name: String
    var setName: String?
    var setId: String?
    var number: String?
    var rarity: String?
    var productType: String?
    /// "single" or "sealed".
    var kind: String
    var imageUrl: String?
    /// The catalog's own picture, kept when another photo is shown in its place (an old set's
    /// Unlimited print): tried if that photo doesn't load.
    var originalImageUrl: String? = nil
    var tcgplayerId: Int?
    var tcgplayerUrl: String?
    var printings: [String]?
    /// Who drew the card, when known (from pokemontcg.io; opens the artist's page).
    var artist: String? = nil

    /// Sealed by the catalog, or by a name that only ever means sealed (a few sealed products,
    /// like sticker collections, were stored as cards). Same rule as the web's looksSealed.
    var isSealed: Bool { kind == "sealed" || Product.looksSealed(name) }

    /// Checked once per name, then remembered (it's asked for on every redraw of a list).
    static func looksSealed(_ name: String) -> Bool {
        sealedLock.lock()
        if let known = sealedCache[name] { sealedLock.unlock(); return known }
        sealedLock.unlock()
        let stripped = name.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
        let result = stripped.range(of: sealedName, options: [.regularExpression, .caseInsensitive]) != nil
        sealedLock.lock()
        sealedCache[name] = result
        sealedLock.unlock()
        return result
    }

    nonisolated(unsafe) private static var sealedCache: [String: Bool] = [:]
    private static let sealedLock = NSLock()

    private static let sealedName = #"\b(booster (box|bundle|pack|display|case)|elite trainer box|etb|ultra[- ]premium collection|premium collection|illustration collection|special collection|collection box|binder collection|poster collection|figure collection|pin collection|sticker collection|tech sticker|(mini |stacking )?tins?|blister|build (&|and) battle|trainer box|gift (set|box)|deck box|theme deck|starter deck|battle deck|league battle deck|display box|sleeved booster|surprise box|collector chest|booster bundle|bundle)\b"#
    /// Online game code cards ("Code Card - Surging Sparks Booster Pack"): kept out of the app.
    var isCodeCard: Bool {
        let text = "\(name) \(productType ?? "") \(rarity ?? "")"
        return Product.codeCardRule.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    /// Oversized (jumbo) cards: never shown anywhere you browse (same rule as the website's `isOversized`).
    var isOversized: Bool {
        let text = "\(name) \(setName ?? "") \(productType ?? "") \(rarity ?? "") \(number ?? "")"
        return Product.oversizedRule.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    // Compiled once (these run for every card in every list).
    private static let codeCardRule = try! NSRegularExpression(pattern: #"\bcode\s*card\b|\bonline code\b"#, options: [.caseInsensitive])
    private static let oversizedRule = try! NSRegularExpression(pattern: #"over-?\s?sized?|\bjumbo\b"#, options: [.caseInsensitive])
    /// Left out of search, sets and Home's lists.
    var isHiddenFromBrowsing: Bool { isCodeCard || isOversized }
    /// Our own photo for a sealed product when we have one (`SealedArt`), else the catalog's.
    var imageURL: URL? { SealedArt.url(self) ?? imageUrl.flatMap(URL.init(string:)) }

    /// The catalog's biggest versions of the picture, best first, when its address follows a
    /// known pattern (TCGplayer's CDN, pokemontcg.io, TCGdex and Scryfall serve small previews
    /// by default). Empty otherwise. The card page tries them in turn, then the usual picture.
    var largeImageURLs: [URL] {
        // Our own sealed photos are full size already.
        if SealedArt.url(self) != nil { return [] }
        let s = imageUrl ?? ""
        var out: [String] = []
        // Any card with a TCGplayer ID: TCGplayer's 1000px picture, whatever address the
        // catalog gave (the catalog's own picture is a small preview).
        // Our own photos (the Unlimited prints of the old sets) are full size already.
        let ownHiRes = s.contains("images.pokemontcg.io/") || s.contains("assets.tcgdex.net/") || s.contains("cards.scryfall.io/") || s.contains("/cards/pokemon/")
        if let id = tcgplayerId, id > 0, !ownHiRes {
            out = ["https://tcgplayer-cdn.tcgplayer.com/product/\(id)_in_1000x1000.jpg"]
        }
        if s.contains("tcgplayer-cdn.tcgplayer.com/product/"),
           let r = s.range(of: #"_(\d+w|in_\d+x\d+)\.jpg$"#, options: .regularExpression) {
            out.append(s.replacingCharacters(in: r, with: "_in_1000x1000.jpg"))
        }
        // pokemontcg.io: the hi-res scan.
        if s.contains("images.pokemontcg.io/"), s.hasSuffix(".png"), !s.hasSuffix("_hires.png") {
            out = [String(s.dropLast(4)) + "_hires.png"]
        }
        // TCGdex: /low.webp|png|jpg → /high.png (600×825, the largest it serves).
        if s.contains("assets.tcgdex.net/"), let r = s.range(of: #"/low\.(webp|png|jpg)$"#, options: .regularExpression) {
            out = [s.replacingCharacters(in: r, with: "/high.png")]
        }
        // Scryfall: the full-size PNG (745×1040), then large.
        if s.contains("cards.scryfall.io/"), let r = s.range(of: #"/(small|normal|large)/"#, options: .regularExpression) {
            let png = s.replacingCharacters(in: r, with: "/png/").replacingOccurrences(of: ".jpg", with: ".png")
            let large = s.replacingCharacters(in: r, with: "/large/")
            out = [png, large]
        }
        var seen = Set<String>()
        return out.filter { $0 != s && seen.insert($0).inserted }.compactMap(URL.init(string:))
    }

    /// TCGplayer's small (400px wide) picture, for a product with no picture of its own.
    var smallTCGplayerURL: URL? {
        guard let id = tcgplayerId, id > 0 else { return nil }
        return URL(string: "https://tcgplayer-cdn.tcgplayer.com/product/\(id)_400w.jpg")
    }

    /// The biggest version of the picture (see `largeImageURLs`).
    var largeImageURL: URL? { largeImageURLs.first }

    /// "Evolving Skies · #215/203"
    var subtitle: String {
        [setName, number.map { "#\($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A current price for one printing.
struct Price: Codable, Hashable {
    var productId: String
    var printing: String?
    var market: Double?
    var low: Double?
    var change24hPct: Double?
    var change7dPct: Double?
    var change30dPct: Double?
    var updatedAt: String?
    var status: String?
    /// "tcgapi" (TCGplayer market), or "pricecharting" for cards TCGplayer doesn't price.
    var source: String? = nil
}

/// A search result: a product with its headline price.
struct SearchHit: Codable, Identifiable, Hashable {
    var product: Product
    var printing: String?
    var market: Double?
    var priceUpdatedAt: String?
    var gameName: String?
    /// Stored price changes in percent (12.5 = +12.5%); sent with Explore's market sections only.
    var change7dPct: Double? = nil
    var change30dPct: Double? = nil
    /// Today's change in percent; sent with Explore's `today` movers only.
    var change24hPct: Double? = nil
    /// Release date of the product's set ("YYYY-MM-DD"), when the catalog knows it (for "Newest set").
    var releaseDate: String? = nil
    /// Best-selling sealed only: how many sold in the last year (PriceCharting's sales volume).
    var soldYear: Int? = nil

    var id: String { product.id }
}

struct PricePoint: Codable, Hashable, Identifiable {
    var date: String
    var price: Double
    var id: String { date }

    var day: Date { Format.isoDay.date(from: date) ?? Date() }
}

/// POST /api/catalog: the product, its prices and its history, saved to the shared catalog.
struct CatalogImport: Codable {
    var product: Product
    var prices: [Price]
    var history: [PricePoint]
}

// MARK: Scanning (/api/scan)

struct ScanGrade: Codable, Hashable {
    var company: String
    var grade: String
}

struct ScanRead: Codable, Hashable {
    /// "raw", "slab", "sealed" or "unknown".
    var kind: String
    var grade: ScanGrade?
}

struct ScanCandidate: Codable, Hashable {
    var product: Product
    var printing: String?
    var printings: [String]
    var market: Double?
    /// On a slab: the eBay sold price for the grade on its label.
    var slabMarket: Double?
    var score: Double

    /// What it's worth: a slab at its grade's price when known, else the card's market price.
    func value(for read: ScanRead?) -> Double? {
        if read?.kind == "slab", let slab = slabMarket { return slab }
        return market
    }
}

struct ScanResult: Codable, Hashable {
    /// "matched", "ambiguous", "retake", "not_found" or "unsupported".
    var status: String
    var message: String?
    var read: ScanRead?
    var candidates: [ScanCandidate]
    var scansRemaining: Int?
    /// More cards found in the same photo (CardSight reads several at once).
    var others: [ScanResult]? = nil
    /// How long each server step took (milliseconds) and whether the server had to wake up.
    var timing: ScanTiming? = nil
}

/// The server's laps for one scan: `auth`, `form`, `cardsight` (or `identify`), `catalog`, `total`
/// in milliseconds, plus `cold` when that request also paid the server's wake-up.
struct ScanTiming: Codable, Hashable {
    var auth: Double?
    var form: Double?
    var cardsight: Double?
    var identify: Double?
    var catalog: Double?
    var total: Double?
    var cold: Bool?
    /// The same split under the names an earlier server build used (`checks` = sign-in and
    /// allowance together, `server` = the whole request on the server).
    var checks: Double?
    var server: Double?
}

struct APIErrorBody: Codable {
    struct Inner: Codable {
        var code: String?
        var message: String?
    }
    var error: Inner?
}

// MARK: - Database rows (snake_case, read straight from Supabase)

struct ProductRow: Codable {
    var id: String
    var source: String
    var external_id: String
    var name: String
    var set_name: String?
    var set_id: String?
    var number: String?
    var rarity: String?
    var product_type: String?
    var kind: String
    var image_url: String?
    var tcgplayer_id: Int?
    var tcgplayer_url: String?
    var printings: [String]?
    var artist: String?

    var product: Product {
        Product(
            id: id, source: source, externalId: external_id, name: name, setName: set_name, setId: set_id,
            number: number, rarity: rarity, productType: product_type, kind: kind, imageUrl: image_url,
            tcgplayerId: tcgplayer_id, tcgplayerUrl: tcgplayer_url, printings: printings, artist: artist
        )
    }
}

struct PriceRow: Codable {
    var product_id: String
    /// "" is the default printing.
    var printing: String
    var market_price: Double?
    var low_price: Double?
    var change_24h_pct: Double?
    var change_7d_pct: Double?
    var change_30d_pct: Double?
    var source_updated_at: String?
    var status: String
    var source: String?

    var price: Price {
        Price(
            productId: product_id, printing: printing.isEmpty ? nil : printing, market: market_price, low: low_price,
            change24hPct: change_24h_pct, change7dPct: change_7d_pct, change30dPct: change_30d_pct,
            updatedAt: source_updated_at, status: status, source: source
        )
    }
}

struct SnapshotRow: Codable {
    var product_id: String
    var printing: String
    var snapshot_date: String
    var market_price: Double
}

struct HoldingRow: Codable, Identifiable {
    var id: String
    var product_id: String
    var printing: String?
    var condition: String
    var grade_company: String?
    var grade: String?
    var manual_value: Double?
    var manual_value_date: String?

    var identity: HoldingIdentity {
        HoldingIdentity(productId: product_id, printing: printing, condition: condition, gradeCompany: grade_company, grade: grade)
    }
}

struct NewHoldingRow: Codable {
    var user_id: String
    var product_id: String
    var printing: String?
    var condition: String
    var grade_company: String?
    var grade: String?
}

struct TransactionRow: Codable {
    var id: String
    var holding_id: String
    var type: String
    var trade_date: String
    var quantity: Double
    var unit_price: Double
    var fees: Double
    var shipping: Double
    var tax: Double
    var source: String?
    var notes: String?
    var corrects_id: String?
    var created_at: String
}

struct NewTransactionRow: Codable {
    var user_id: String
    var holding_id: String
    var type: String
    var trade_date: String
    var quantity: Double
    var unit_price: Double
    var fees: Double
    var shipping: Double
    var tax: Double
    var source: String?
    var notes: String?
    var corrects_id: String?
}

/// A holding's details, written with explicit nulls (a raw copy has no grade).
struct HoldingDetails: Encodable {
    var printing: String?
    var condition: String
    var grade_company: String?
    var grade: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(printing, forKey: .printing)
        try c.encode(condition, forKey: .condition)
        try c.encode(grade_company, forKey: .grade_company)
        try c.encode(grade, forKey: .grade)
    }

    enum CodingKeys: String, CodingKey { case printing, condition, grade_company, grade }
}

/// Move a holding's entries to another holding.
struct HoldingMove: Encodable {
    var holding_id: String
}

struct ManualValueUpdate: Codable {
    var manual_value: Double?
    var manual_value_date: String?
}

// MARK: - Shared keys

/// Two units are interchangeable when product, printing, condition and grade all match.
struct HoldingIdentity: Hashable, Codable {
    var productId: String
    var printing: String?
    var condition: String
    var gradeCompany: String?
    var grade: String?

    var isGraded: Bool { gradeCompany != nil && grade != nil }
    var gradeLabel: String? { isGraded ? "\(gradeCompany!) \(grade!)" : nil }

    /// Same as the web app's holdingKey().
    var key: String { [productId, printing ?? "", condition, gradeLabel ?? ""].joined(separator: "|") }
}

/// Same as the web app's priceKey().
func priceKey(_ productId: String, _ printing: String?) -> String { "\(productId)|\(printing ?? "")" }

/// Raw conditions, with the share of Near Mint a copy is estimated at (as on the web).
enum CardCondition: String, CaseIterable, Identifiable {
    case nearMint = "Near Mint"
    case lightlyPlayed = "Lightly Played"
    case moderatelyPlayed = "Moderately Played"
    case heavilyPlayed = "Heavily Played"
    case damaged = "Damaged"

    var id: String { rawValue }

    var short: String {
        switch self {
        case .nearMint: return "NM"
        case .lightlyPlayed: return "LP"
        case .moderatelyPlayed: return "MP"
        case .heavilyPlayed: return "HP"
        case .damaged: return "DMG"
        }
    }

    var share: Double {
        switch self {
        case .nearMint: return 1
        case .lightlyPlayed: return 0.85
        case .moderatelyPlayed: return 0.7
        case .heavilyPlayed: return 0.5
        case .damaged: return 0.35
        }
    }

    /// Sealed and unknown conditions count at full price.
    static func share(for condition: String) -> Double {
        CardCondition(rawValue: condition)?.share ?? 1
    }

    /// A played copy's share of Near Mint: what that condition actually sells for on TCGplayer
    /// for this card (`measured`, keyed by `measuredKey`) when known, else the usual estimate.
    static func share(for id: HoldingIdentity, measured: [String: Double]) -> Double {
        measured[measuredKey(id.productId, id.printing, id.condition)] ?? share(for: id.condition)
    }

    static func measuredKey(_ productId: String, _ printing: String?, _ condition: String) -> String {
        "\(priceKey(productId, printing))|\(condition)"
    }

    /// Each played condition's price as a share of Near Mint, from TCGplayer's per-condition
    /// prices. Kept between 5% and 100% so one odd listing can't swing a value wildly.
    static func measuredShares(_ all: [ConditionPrice], printing: String? = nil) -> [String: Double] {
        // One printing's rows: the one asked for, else the first one that has a Near Mint price.
        let pick: String?? = all.contains { $0.printing == printing } ? .some(printing)
            : all.first { $0.condition == CardCondition.nearMint.rawValue && $0.price != nil }.map { $0.printing }
        let rows = pick.map { p in all.filter { $0.printing == p } } ?? all
        guard let nm = rows.first(where: { $0.condition == CardCondition.nearMint.rawValue })?.price, nm > 0 else { return [:] }
        var out: [String: Double] = [:]
        for r in rows where r.condition != CardCondition.nearMint.rawValue {
            if let p = r.price, p > 0 { out[r.condition] = min(1, max(0.05, p / nm)) }
        }
        return out
    }
}

let gradingCompanies = ["PSA", "BGS", "CGC", "SGC", "TAG"]

// MARK: - Watchlist, wishlist and per-user state

struct WatchRow: Codable, Identifiable {
    var id: String
    var product_id: String
    var printing: String?
    var target_price: Double?
    var notes: String?
    var created_at: String
}

struct NewWatchRow: Codable {
    var user_id: String
    var product_id: String
    var printing: String?
    var target_price: Double?
}

struct WatchTargetUpdate: Codable {
    var target_price: Double?
}

/// A wishlist entry, stored as JSON in user_state ("wishlist"), shared with the website.
struct WishItem: Codable, Identifiable, Hashable {
    enum Priority: String, Codable, CaseIterable { case grail, want, maybe }

    var id: String
    var product: Product
    var printing: String?
    var priority: Priority
    /// Price you'd happily pay.
    var target: Double?
    /// Latest known market price.
    var price: Double?
    var addedAt: String
    /// The market price when it went on the wishlist ("+$40 since added"); older items have none.
    var addedPrice: Double? = nil
}

/// One row of user_state: a JSON value per key, per user.
struct UserStateRow<Value: Codable>: Codable {
    var user_id: String
    var key: String
    var value: Value
    var updated_at: String
}

struct UserStateValue<Value: Decodable>: Decodable {
    var value: Value
}

// MARK: - Explore (/api/explore)

struct ExploreGame: Codable, Identifiable, Hashable {
    var slug: String
    var name: String
    var logoUrl: String?
    var sets: Int
    var loadedSets: Int
    var cardCount: Int?
    var id: String { slug }
}

struct ExploreSet: Codable, Identifiable, Hashable {
    var slug: String
    var gameSlug: String
    var gameName: String
    var name: String
    /// yyyy-MM-dd
    var releaseDate: String?
    var imageUrl: String?
    var iconUrl: String?
    /// Our own art for English Pokémon sets: the logo drawn over the banner, and the set's symbol.
    var logoUrl: String?
    var symbolUrl: String?
    var productCount: Int?
    /// False until the daily catalog sync has loaded this set's products.
    var loaded: Bool
    var id: String { slug }

    var release: Date? { releaseDate.flatMap { Format.isoDay.date(from: String($0.prefix(10))) } }
}

/// Singles rising most this week, split by their set's era (Corodex's own split, by series):
/// vintage before Diamond & Pearl (Wizards of the Coast and EX, to early 2007), mid-era Diamond &
/// Pearl through XY (2007–2016), modern from Sun & Moon (2017). Same split as the website's `eraOf`.
struct MarketEras: Codable, Hashable {
    var modern: [SearchHit] = []
    var midEra: [SearchHit] = []
    var vintage: [SearchHit] = []

    static func era(of releaseDate: String?) -> String? {
        guard let d = releaseDate.map({ String($0.prefix(10)) }), !d.isEmpty else { return nil }
        return d < "2007-05-01" ? "vintage" : d < "2017-02-01" ? "midEra" : "modern"
    }
}

struct ExploreIndex: Codable {
    var games: [ExploreGame]
    var sets: [ExploreSet]
    /// Market sections (optional so older responses still decode): singles with the biggest
    /// 7-day rise and fall, and booster boxes by price.
    var trending: [SearchHit]? = nil
    /// Today's biggest rises (24 hours), for Home's Card of the day.
    var today: [SearchHit]? = nil
    /// The week's biggest rises among singles, by era of their set (Home's Rising by era).
    var eras: MarketEras? = nil
    var drops: [SearchHit]? = nil
    /// Sealed products with the biggest 7-day rise.
    var hotSealed: [SearchHit]? = nil
    var boosterBoxes: [SearchHit]? = nil
    /// The most-sold sealed Pokémon in the last year (Home's Best-selling sealed).
    var bestSellers: [SearchHit]? = nil
}

extension ExploreSet {
    /// Our own set art always from the site's public address: an address the server built from a
    /// deployment's private host (behind Vercel's login) wouldn't load in the app.
    func withOwnArtOnPublicHost() -> ExploreSet {
        func fix(_ s: String?) -> String? {
            guard let s, let r = s.range(of: "/sets/pokemon") else { return s }
            return AppConfig.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + s[r.lowerBound...]
        }
        var copy = self
        copy.iconUrl = fix(iconUrl)
        copy.logoUrl = fix(logoUrl)
        copy.symbolUrl = fix(symbolUrl)
        return copy
    }
}

struct ExploreSetDetail: Codable {
    var set: ExploreSet
    var products: [SearchHit]
}

/// GET /api/explore/products/:id — a catalog product with its prices and history, by printing key.
struct CatalogProduct: Codable {
    var product: Product
    var prices: [Price]
    var history: [String: [PricePoint]]
}

// MARK: - eBay and condition prices

/// PriceCharting's values for a product (GET /api/graded): ungraded, and each grade: "PSA 10",
/// "BGS 10", "CGC 10", "SGC 10" per grader; "9.5", "9", "8", "7" for any grader.
struct GradedValues: Codable, Hashable {
    var ungraded: Double?
    var grades: [String: Double]
    var updatedAt: String

    /// The value for this exact slab, when PriceCharting has one.
    func value(company: String, grade: String) -> Double? {
        guard let g = Double(grade) else { return nil }
        let key = g == 10 ? "\(company.uppercased()) 10" : (g == g.rounded() ? String(Int(g)) : String(g))
        return grades[key]
    }
}

struct EbayStats: Codable, Hashable {
    var median: Double?
    var count: Int
    var lastPrice: Double?
    var lastSold: String?
}

struct EbaySale: Codable, Hashable, Identifiable {
    var soldDate: String
    var price: Double
    var bestOffer: Bool
    var listPrice: Double?
    /// "PSA 10", or nil when ungraded.
    var grade: String?
    /// Condition from the title, ungraded sales only.
    var condition: String?
    var title: String
    var url: String
    var id: String { url + soldDate + String(price) }
}

struct EbaySales: Codable, Hashable {
    var printing: String?
    var ungraded: EbayStats
    var graded: [String: EbayStats]
    var sales: [EbaySale]
    var asOf: String
}

struct EbaySummary: Codable, Hashable {
    var printing: String?
    var ungraded: EbayStats
    var graded: [String: EbayStats]
    var asOf: String
}

/// A TCGplayer price for one condition, from live listings.
struct ConditionPrice: Codable, Hashable {
    var printing: String?
    var condition: String
    var price: Double?
    /// "median" (of 3+ listings) or "lowest".
    var basis: String
    var samples: Int
}

/// How one era's market moved (from /api/eras): its typical change across every tracked single,
/// how many went up and down, and its biggest moves.
struct EraSummary: Codable, Hashable {
    var era: String
    /// "7d" (this week) or "24h" (today).
    var window: String
    /// The middle change, in percent (2.4 = +2.4%).
    var median: Double
    var up: Int
    var down: Int
    var flat: Int
    var tracked: Int
    var moves: [EraMove]
}

/// One of an era's biggest moves: the card and its change.
struct EraMove: Codable, Hashable, Identifiable {
    var hit: SearchHit
    var changePct: Double
    var id: String { hit.product.id }

    private enum Key: String, CodingKey { case changePct }
    init(from decoder: Decoder) throws {
        hit = try SearchHit(from: decoder)
        changePct = try decoder.container(keyedBy: Key.self).decode(Double.self, forKey: .changePct)
    }
    init(hit: SearchHit, changePct: Double) { self.hit = hit; self.changePct = changePct }
    func encode(to encoder: Encoder) throws {
        try hit.encode(to: encoder)
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(changePct, forKey: .changePct)
    }
}

/// One of Today in the hobby's stories.
struct MarketStory: Codable, Equatable, Hashable {
    var headline: String
    var stat: String
    /// up, down or flat (colors the figure).
    var tone: String
    var cardId: String?
}

/// Home's daily insights from /api/insights: "Today in the hobby" and a line on why each
/// highlighted card moved (keyed by product id). Written once a day on the server by Claude.
struct MarketInsights: Codable, Equatable {
    var day: String?
    var briefing: String?
    var reasons: [String: String] = [:]
    /// "Today in the hobby" as three swipeable stories (a headline, one figure, the card).
    var stories: [MarketStory]? = nil
    /// "Did you know?" about Card of the day, by its id.
    var facts: [String: String]? = nil

    /// The last ones fetched, kept on the phone so Home shows them at once next time.
    /// Read once per launch (see `saved`).
    static let launchSaved: MarketInsights? = saved
    static var saved: MarketInsights? {
        get { UserDefaults.standard.data(forKey: "market-insights").flatMap { try? JSONDecoder().decode(MarketInsights.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "market-insights") }
    }

    /// For demos and screenshots.
    static let demo = MarketInsights(day: nil,
        briefing: "Modern alt arts led the week, with Umbreon VMAX up 14% and Pikachu ex close behind. Vintage held steady while sealed Evolving Skies kept climbing.",
        reasons: ["sample:espeon-vmax-alt": "Up 1.3% today on top of a strong week, now at $512."])
}
