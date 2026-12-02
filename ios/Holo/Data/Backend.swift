import Foundation
import Supabase

/// The shared Supabase client (sign-in and your collection, protected per user)
/// and the web app's API (scanning, search, catalog), used with the same login.
final class Backend {
    static let shared = Backend()

    let supabase: SupabaseClient
    let api: HoloAPI

    private init() {
        // The saved sign-in is reported at launch straight from the phone, before any refresh
        // (the library's coming behaviour, opted into now; it also silences its warning).
        supabase = SupabaseClient(
            supabaseURL: AppConfig.supabaseURL, supabaseKey: AppConfig.supabaseAnonKey,
            options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
        )
        api = HoloAPI(base: AppConfig.apiBaseURL, supabase: supabase)
    }
}

enum HoloError: LocalizedError {
    case server(code: String?, message: String)
    case signedOut

    var errorDescription: String? {
        switch self {
        case let .server(_, message): return message
        case .signedOut: return "Sign in again to continue."
        }
    }

    var code: String? {
        if case let .server(code, _) = self { return code }
        return nil
    }
}

/// The web app's API routes, called with the signed-in user's token.
final class HoloAPI {
    private let base: URL
    private let supabase: SupabaseClient
    private let session = URLSession(configuration: .default)
    private let decoder = JSONDecoder()

    init(base: URL, supabase: SupabaseClient) {
        self.base = base
        self.supabase = supabase
    }

    private func request(_ path: String, query: [URLQueryItem] = []) async throws -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var req = URLRequest(url: components.url!)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = try? await supabase.auth.session.accessToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, as type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let body = try? decoder.decode(APIErrorBody.self, from: data)
            throw HoloError.server(code: body?.error?.code, message: body?.error?.message ?? "Something went wrong (\(status)).")
        }
        return try decoder.decode(T.self, from: data)
    }

    /// One page of the stored catalog's matches, with how many there are in all.
    /// `count` is how many the server sent (before code cards are left out), for the next offset.
    /// `fuzzy` is true when nothing matched exactly and these are close spellings ("charzard").
    func searchPage(_ query: String, offset: Int, limit: Int) async throws -> (hits: [SearchHit], total: Int, count: Int, fuzzy: Bool) {
        struct Page: Decodable { var products: [SearchHit]; var total: Int?; var fuzzy: Bool? }
        let items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "offset", value: "\(offset)"), URLQueryItem(name: "limit", value: "\(limit)")]
        let page = try await send(try await request("api/explore/search", query: items), as: Page.self)
        let hits = page.products.filter { !$0.product.isHiddenFromBrowsing }
        return (hits, page.total ?? (offset + page.products.count), page.products.count, page.fuzzy ?? false)
    }

    /// Every English Pokémon single, packed small, for the scanner to keep on the phone
    /// (`ScanCatalog`). Raw bytes, saved as they come. No sign-in sent: it's the same for
    /// everyone, and cached at the edge.
    func scanIndex(japanese: Bool = false) async throws -> Data {
        var url = base.appendingPathComponent("api/scan/index")
        if japanese { url = url.appending(queryItems: [URLQueryItem(name: "lang", value: "ja")]) }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 60
        let (data, response) = try await session.data(for: req)
        guard ((response as? HTTPURLResponse)?.statusCode ?? 0) == 200 else { throw HoloError.server(code: nil, message: "No card list.") }
        return data
    }

    /// The scanner's one quick lookup after reading a card: singles with that number (its set
    /// total as read or one off) and singles whose name starts with what was read.
    func scanLookup(name: String?, number: String) async throws -> [SearchHit] {
        struct Page: Decodable { var products: [SearchHit] }
        var req = try await request("api/scan/lookup")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [:]
        if let name { body["name"] = name }
        if !number.isEmpty { body["number"] = number }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(req, as: Page.self).products.filter { !$0.product.isHiddenFromBrowsing }
    }

    /// Search the stored catalog (free: no TCG API calls).
    func search(_ query: String) async throws -> [SearchHit] {
        try await searchPage(query, offset: 0, limit: 80).hits
    }

    /// Search TCG API live, for things the stored catalog doesn't have yet. Each call is a paid
    /// TCG API request, so only call it when someone asks for it (never while typing).
    func liveSearch(_ query: String) async throws -> [SearchHit] {
        struct Live: Decodable { var hits: [SearchHit] }
        let q = URLQueryItem(name: "q", value: query)
        let live = try await send(
            try await request("api/tcg/search", query: [q, URLQueryItem(name: "type", value: "all"), URLQueryItem(name: "game", value: "all")]),
            as: Live.self
        )
        return live.hits.filter { !$0.product.isHiddenFromBrowsing }
    }

    /// Save a product to the shared catalog (needed before it can be added) and get its prices.
    func importProduct(_ product: Product, printing: String?) async throws -> CatalogImport {
        var req = try await request("api/catalog")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["productId": product.id, "kind": product.kind]
        body["printing"] = printing ?? NSNull()
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(req, as: CatalogImport.self)
    }

    /// Identify the card, slab or sealed product in a photo. Uses one scan. `request` is how long
    /// the round trip took (upload, server, download), in seconds.
    func scan(jpeg: Data) async throws -> (result: ScanResult, request: TimeInterval) {
        let started = Date()
        // Say which game it is: left to guess, the scanner can read a faint Pokémon card as Magic.
        var req = try await request("api/scan", query: [URLQueryItem(name: "game", value: ScanGame.current.rawValue)])
        req.httpMethod = "POST"
        req.timeoutInterval = 75
        let boundary = "holo-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"image\"; filename=\"scan.jpg\"\r\n".utf8))
        body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body
        let result = try await send(req, as: ScanResult.self)
        return (result, Date().timeIntervalSince(started))
    }

    // MARK: Explore and market data (stored catalog; eBay and conditions are cached 12h at the CDN)

    /// Home's daily insights (see MarketInsights).
    func marketInsights() async throws -> MarketInsights {
        try await send(try await request("api/insights"), as: MarketInsights.self)
    }

    /// How the modern, mid-era and vintage markets moved (Home's Rising by era).
    func eraSummaries() async throws -> [EraSummary] {
        struct Body: Decodable { var eras: [EraSummary] }
        return try await send(try await request("api/eras"), as: Body.self).eras
    }

    /// Every card an artist drew, priciest first (oversized never shown).
    func artistCards(_ name: String) async throws -> [SearchHit] {
        struct Body: Decodable { var cards: [SearchHit] }
        return try await send(try await request("api/artists/\(name)"), as: Body.self).cards.filter { !$0.product.isOversized }
    }

    /// A scan's distance from each of a few cards' stored fingerprints (nearest first; cards with
    /// none stored are left out). The server does the comparing, so nothing is downloaded.
    func printDistances(_ print: [Float], among ids: [String]) async throws -> [(productId: String, imageUrl: String, distance: Float)] {
        struct Row: Decodable { var productId: String; var imageUrl: String; var distance: Float }
        struct Body: Decodable { var distances: [Row] }
        var req = try await request("api/scan/match")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["print": print.map { Double($0) }, "ids": ids])
        return try await send(req, as: Body.self).distances.map { ($0.productId, $0.imageUrl, $0.distance) }
    }

    /// The cards whose catalog fingerprints are nearest a scan's (nearest first).
    func matchPrint(_ print: [Float]) async throws -> [(hit: SearchHit, distance: Float)] {
        struct Match: Decodable {
            var distance: Float
            var hit: SearchHit
            init(from decoder: Decoder) throws {
                hit = try SearchHit(from: decoder)
                distance = try decoder.container(keyedBy: Key.self).decode(Float.self, forKey: .distance)
            }
            enum Key: String, CodingKey { case distance }
        }
        struct Body: Decodable { var matches: [Match] }
        var req = try await request("api/scan/match")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["print": print.map { Double($0) }, "k": 5])
        return try await send(req, as: Body.self).matches.map { ($0.hit, $0.distance) }
    }

    /// Home's themed collections (see `MarketTheme`).
    func themes() async throws -> [MarketTheme] {
        struct Body: Decodable { var themes: [MarketTheme] }
        // Oversized (jumbo) cards are never shown.
        return try await send(try await request("api/themes"), as: Body.self).themes.map { t in
            var t = t
            t.hits.removeAll { $0.product.isOversized }
            return t
        }
    }

    func exploreIndex() async throws -> ExploreIndex {
        var index = try await send(try await request("api/explore"), as: ExploreIndex.self)
        index.sets = index.sets.map { $0.withOwnArtOnPublicHost() }
        // The market lists come back empty when the server's read of them is slow or fails: keep
        // the last good ones instead of blanking Home (they change once a day anyway).
        let empty = (index.trending ?? []).isEmpty && (index.today ?? []).isEmpty && (index.drops ?? []).isEmpty && (index.hotSealed ?? []).isEmpty
        if empty, let saved = SavedExplore.load() {
            index.trending = saved.trending
            index.today = saved.today
            index.eras = saved.eras
            index.drops = saved.drops
            index.hotSealed = saved.hotSealed
            index.boosterBoxes = saved.boosterBoxes
            index.bestSellers = saved.bestSellers
        }
        // Oversized (jumbo) cards are never shown.
        index = index.withoutOversized()
        SavedSets.save(index.sets)
        SavedExplore.save(index)
        return index
    }

    func exploreSet(_ slug: String) async throws -> ExploreSetDetail {
        var detail = try await send(try await request("api/explore/sets/\(slug)"), as: ExploreSetDetail.self)
        detail.set = detail.set.withOwnArtOnPublicHost()
        detail.products.removeAll { $0.product.isHiddenFromBrowsing }
        return detail
    }

    /// A product's full price history. Free when Holo already has it; otherwise the server asks
    /// TCG API once (signed in only) and saves it for everyone, so it's never paid for twice.
    func priceHistory(_ id: String, printing: String?) async throws -> (points: [PricePoint], available: Bool, reason: String?) {
        struct Body: Encodable { var printing: String? }
        struct Reply: Decodable { var points: [PricePoint]?; var available: Bool?; var reason: String? }
        var req = try await request("api/explore/products/\(id)/history")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Body(printing: printing))
        let reply = try await send(req, as: Reply.self)
        return (reply.points ?? [], reply.available ?? true, reply.reason)
    }

    /// PriceCharting's graded values for products (stored nightly on the server: no API cost).
    func gradedValues(_ productIds: [String]) async throws -> [String: GradedValues] {
        struct Body: Decodable { var graded: [String: GradedValues] }
        let q = URLQueryItem(name: "ids", value: productIds.joined(separator: ","))
        return try await send(try await request("api/graded", query: [q]), as: Body.self).graded
    }

    func catalogProduct(_ id: String) async throws -> CatalogProduct {
        // appendingPathComponent escapes what needs escaping; ":" is fine in a path.
        return try await send(try await request("api/explore/products/\(id)"), as: CatalogProduct.self)
    }

    func ebaySales(_ productId: String, printing: String?) async throws -> EbaySales? {
        struct Body: Decodable { var ebay: EbaySales? }
        let q = printing.map { [URLQueryItem(name: "printing", value: $0)] } ?? []
        return try await send(try await request("api/tcg/products/\(productId)/ebay", query: q), as: Body.self).ebay
    }

    func conditionPrices(_ productId: String, printing: String?) async throws -> [ConditionPrice] {
        struct Body: Decodable { var conditions: [ConditionPrice] }
        let q = printing.map { [URLQueryItem(name: "printing", value: $0)] } ?? []
        return try await send(try await request("api/tcg/products/\(productId)/conditions", query: q), as: Body.self).conditions
    }

    /// eBay summaries for many cards in one request (by product id).
    func ebaySummaries(_ productIds: [String]) async throws -> [String: [EbaySummary]] {
        struct Body: Decodable { var ebay: [String: [EbaySummary]] }
        guard !productIds.isEmpty else { return [:] }
        let q = [URLQueryItem(name: "ids", value: productIds.sorted().joined(separator: ","))]
        return try await send(try await request("api/tcg/ebay", query: q), as: Body.self).ebay
    }

    struct PushTestResult: Decodable {
        var sent: Int
        var failed: Int
        var reasons: [String]
    }

    /// Ask the server to send a test notification to your phones.
    /// Delete the signed-in account and everything in it (the website does the deleting).
    func deleteAccount() async throws {
        struct Done: Decodable { var deleted: Bool }
        var req = try await request("api/account/delete")
        req.httpMethod = "POST"
        _ = try await send(req, as: Done.self)
    }

    func testPush() async throws -> PushTestResult {
        var req = try await request("api/push/test")
        req.httpMethod = "POST"
        return try await send(req, as: PushTestResult.self)
    }

    /// Scans left on the account (free to ask).
    func scansRemaining() async -> Int? {
        await scanInfo().left
    }

    /// Scans left, and which scanner the server uses ("cardsight" or "tcgapi").
    func scanInfo() async -> (left: Int?, provider: String?) {
        struct Balance: Decodable { var scansRemaining: Int?; var provider: String? }
        guard let req = try? await request("api/scan"), let b = try? await send(req, as: Balance.self) else { return (nil, nil) }
        return (b.scansRemaining, b.provider)
    }
}

/// The catalog's set list as last loaded, kept on the phone so pages that show set art (Master
/// Sets) have it at once on the next launch, then refresh it. Not account data.
enum SavedSets {
    private static var file: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("explore-sets.json")
    }

    static func load() -> [ExploreSet] {
        guard let file, let data = try? Data(contentsOf: file) else { return [] }
        return ((try? JSONDecoder().decode([ExploreSet].self, from: data)) ?? []).map { $0.withOwnArtOnPublicHost() }
    }

    static func save(_ sets: [ExploreSet]) {
        guard let file, !sets.isEmpty, let data = try? JSONEncoder().encode(sets) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

/// Explore as last loaded (sets, brands and market rows), kept on the phone so Explore opens on it
/// at once and refreshes in place, instead of waiting for the whole catalog. Not account data.
extension ExploreIndex {
    /// The market lists without oversized (jumbo) cards.
    func withoutOversized() -> ExploreIndex {
        var i = self
        let keep: (SearchHit) -> Bool = { !$0.product.isOversized }
        i.trending = trending?.filter(keep)
        i.today = today?.filter(keep)
        i.drops = drops?.filter(keep)
        i.hotSealed = hotSealed?.filter(keep)
        i.boosterBoxes = boosterBoxes?.filter(keep)
        i.bestSellers = bestSellers?.filter(keep)
        if let e = eras { i.eras = MarketEras(modern: e.modern.filter(keep), midEra: e.midEra.filter(keep), vintage: e.vintage.filter(keep)) }
        return i
    }
}

enum SavedExplore {
    /// Read off the main thread as the app starts, so Home has it before it draws.
    nonisolated(unsafe) static var preloaded: ExploreIndex?
    static func preload() {
        Task.detached(priority: .userInitiated) { preloaded = load() }
    }

    private static var file: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("explore-index.json")
    }

    static func load() -> ExploreIndex? {
        guard let file, let data = try? Data(contentsOf: file), var index = try? JSONDecoder().decode(ExploreIndex.self, from: data) else { return nil }
        index.sets = index.sets.map { $0.withOwnArtOnPublicHost() }
        return index.withoutOversized()
    }

    static func save(_ index: ExploreIndex) {
        guard let file, !index.sets.isEmpty, let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

/// Which game the scanner reads (kept on this phone; Pokémon unless you switch). The scanning
/// service supports these three; telling it stops one game's card being read as another's.
enum ScanGame: String, CaseIterable, Identifiable {
    case pokemon
    case magic
    case onePiece = "one-piece"

    static let key = "holo.scanGame"
    static var current: ScanGame { UserDefaults.standard.string(forKey: key).flatMap(ScanGame.init(rawValue:)) ?? .pokemon }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .pokemon: return "Pokémon"
        case .magic: return "Magic"
        case .onePiece: return "One Piece"
        }
    }
}

extension Error {
    /// The request was cancelled (you left the screen before it finished), not a real failure:
    /// never show it as an error.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let u = self as? URLError, u.code == .cancelled { return true }
        let ns = self as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }
}
