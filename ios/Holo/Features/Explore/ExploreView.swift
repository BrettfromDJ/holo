import SwiftUI

/// Every brand, set, sealed product and single in the catalog and upcoming releases. Its search
/// box opens the app's search screen, ready to type.
struct ExploreView: View {
    @Environment(CollectionStore.self) private var store
    @State private var index: ExploreIndex?
    @State private var failed: String?
    /// Fetched from the server this time (the saved copy shows first, then this replaces it).
    @State private var fresh = false
    @State private var searchOpen = false
    @State private var path = NavigationPath()

    // `today` is read once per list, not once per set: formatting a date is slow and the
    // catalog has many sets.
    private var upcoming: [ExploreSet] {
        let today = Format.day()
        return (index?.sets ?? []).filter { ($0.releaseDate ?? "") >= today }.sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
    }

    private var recent: [ExploreSet] {
        let today = Format.day()
        return (index?.sets ?? []).filter { ($0.releaseDate ?? "") < today }.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SearchFieldButton(prompt: "Search cards and sealed, any brand", scan: .collection) { searchOpen = true }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                    landing
                }
                // The lit grid behind everything at the top (search bar included, so its glass
                // blurs it), running up under the status bar.
                .background(alignment: .top) { ExploreBackdrop().frame(height: 560) }
            }
            // A tap on this tab (from anywhere) closes pushed pages and scrolls back to the top.
            .tabTopReset("explore", path: $path)
            .background(Theme.background)
            .imageMaxPixel(600)
            .replaysAnimations()
            .tabBarClearance()
            .navigationBarTitleDisplayMode(.inline)
            .pageTitle("Explore")
            .fullScreenCover(isPresented: $searchOpen) { SearchScreen() }
            .task { await loadIndex() }
            .navigationDestination(for: ExploreGame.self) { g in BrandView(game: g, sets: (index?.sets ?? []).filter { $0.gameSlug == g.slug }) }
            .navigationDestination(for: ExploreSet.self) { SetView(set: $0) }
            .navigationDestination(for: String.self) { ProductDetailView(productId: $0) }
            .navigationDestination(for: ExploreRoute.self) { _ in ReleaseCalendarView(sets: index?.sets ?? []) }
        }
    }

    // MARK: The landing page

    @ViewBuilder private var landing: some View {
        if let failed {
            Text(failed).font(.geist(14)).foregroundStyle(Theme.muted).padding(32)
        } else if let index {
            // Filtered and sorted once per redraw, not once per use.
            let upcoming = self.upcoming
            let recent = self.recent
            VStack(alignment: .leading, spacing: 40) {
                // Categories first, then the next release, what's coming and what's just out.
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Games", subtitle: nil, size: 22)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        // The owner's order (as on Master Sets): Pokémon, One Piece, Lorcana, Magic, the rest, Pokémon Japan last.
                        ForEach(Array(ExploreGame.ordered(index.games).enumerated()), id: \.element.id) { i, g in
                            NavigationLink(value: g) { BrandCard(game: g, tint: BrandCard.tints[i % BrandCard.tints.count]) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                // No Next release tile (the owner's call): the next set leads Coming soon.
                if !upcoming.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            PageHeader(title: "Coming soon", subtitle: nil, size: 22)
                            Spacer()
                            NavigationLink(value: ExploreRoute.calendar) {
                                HStack(spacing: 4) { Text("Calendar"); Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)) }
                                    .font(.geist(13, .medium)).foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(.horizontal, 16)
                        SetCarousel(sets: Array(upcoming.prefix(12)), upcoming: true)
                    }
                    .reveal()
                }
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        PageHeader(title: "Just released", subtitle: nil, size: 22).padding(.horizontal, 16)
                        SetCarousel(sets: Array(recent.prefix(12)), upcoming: false)
                    }
                    .reveal()
                }
            }
            .padding(.bottom, 40)
        } else {
            // First visit only (later ones open on the saved copy): dim, still shapes, no spinner.
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.05)).frame(height: 220)
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)).frame(width: 140, height: 18).padding(.top, 14)
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)).frame(width: 150, height: 110)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .allowsHitTesting(false)
        }
    }

    private func loadIndex() async {
        guard !fresh else { return }
        if Demo.isOn {
            guard index == nil else { return }
            // Screenshots: a made-up catalog, and `-HoloExplore calendar|brand:<slug>|set:<slug>`
            // opens a page in it.
            let demo = DemoData.exploreIndex
            index = demo
            let open = (Demo.value("-HoloExplore") ?? "").split(separator: ":", maxSplits: 1).map(String.init)
            if open.first == "calendar" {
                path.append(ExploreRoute.calendar)
            } else if open.count == 2, open[0] == "brand", let g = demo.games.first(where: { $0.slug == open[1] }) {
                path.append(g)
            } else if open.count == 2, open[0] == "set", let s = demo.sets.first(where: { $0.slug == open[1] }) {
                path.append(s)
            }
            return
        }
        // Open on the copy saved at the last visit (read off the main thread), then refresh it in place.
        if index == nil, let saved = await Task.detached(priority: .userInitiated, operation: { SavedExplore.load() }).value {
            index = saved
        }
        failed = nil
        do {
            index = try await Backend.shared.api.exploreIndex()
            fresh = true
        } catch {
            // Leaving the tab cancels the load: not an error. It loads again when you come back.
            guard !error.isCancellation, !Task.isCancelled else { return }
            // With a saved copy showing, keep it quietly; the next visit tries again.
            if index == nil { failed = error.localizedDescription }
        }
    }
}

/// A set with its release date and a reminder bell.
struct ReleaseRow: View {
    var set: ExploreSet
    @Environment(CollectionStore.self) private var store
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            CachedImage(url: (set.iconUrl ?? set.imageUrl).flatMap(URL.init(string:))) { img in img.resizable().scaledToFit() } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(Theme.surface2)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(set.name).font(.subheadline.weight(.medium)).lineLimit(1)
                Text([set.shortGame, set.release?.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if (set.releaseDate ?? "") >= Format.day() {
                let on = store.reminders.contains(set.slug)
                Button {
                    busy = true
                    Task {
                        try? await store.setReminder(set, on: !on)
                        busy = false
                    }
                } label: {
                    Image(systemName: on ? "bell.fill" : "bell").foregroundStyle(on ? Theme.lime : Theme.muted)
                }
                .buttonStyle(.borderless)
                .disabled(busy)
                .accessibilityLabel(on ? "Turn off reminder" : "Remind me on release day")
            }
        }
    }
}

// MARK: - A brand's page

/// One brand: its logo and counts over a lit grid, its next release, then every set as a tile,
/// newest first, by year (like the website's brand page).
private struct BrandView: View {
    var game: ExploreGame
    var sets: [ExploreSet]
    @State private var query = ""

    /// Every word typed appears in the set's name (any case, accents ignored).
    private func matches(_ s: ExploreSet) -> Bool {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return true }
        return words.allSatisfy { s.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private var years: [(year: String, sets: [ExploreSet])] {
        let shown = sets.filter(matches)
        let grouped = Dictionary(grouping: shown) { $0.releaseDate.map { String($0.prefix(4)) } ?? "Undated" }
        return grouped.keys
            .sorted { a, b in a == "Undated" ? false : (b == "Undated" ? true : a > b) }
            .map { ($0, grouped[$0]!.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }) }
    }

    private var next: ExploreSet? {
        let today = Format.day()
        return sets.filter { ($0.releaseDate ?? "") >= today }.min { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
    }

    var body: some View {
        let today = Format.day()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                VStack(alignment: .leading, spacing: 22) {
                    // Its own view: tapping it or typing doesn't redraw the page of sets.
                    SettlingSearchBox(query: $query, prompt: "Search \(game.name) sets")
                    let years = self.years
                    if years.isEmpty && !query.isEmpty {
                        Text("No sets match \u{201C}\(query)\u{201D}.").font(.geist(14)).foregroundStyle(Theme.muted)
                    }
                    ForEach(years, id: \.year) { group in
                        VStack(alignment: .leading, spacing: 14) {
                            SectionCount(title: group.year, count: group.sets.count, noun: "set")
                            LazyVGrid(columns: twoColumns, alignment: .leading, spacing: 20) {
                                ForEach(Array(group.sets.enumerated()), id: \.element.id) { i, s in
                                    NavigationLink(value: s) {
                                        SetTile(set: s, upcoming: (s.releaseDate ?? "") >= today, width: nil, showGame: false)
                                    }
                                    .buttonStyle(.plain)
                                    // Whole tiles rise in one after another; the art inside never fades.
                                    .modifier(StaggerIn(order: i))
                                }
                            }
                            .environment(\.imageFadesIn, false)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 40)
        }
        .background(Theme.background)
        .imageMaxPixel(600)
        .replaysAnimations()
        .tabBarClearance()
        .navigationBarTitleDisplayMode(.inline)
        .pageTitle(game.name)
        .scrollDismissesKeyboard(.immediately)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                CachedImage(url: game.logoUrl.flatMap(URL.init(string:))) { img in
                    img.resizable().scaledToFit().whiteLogo(game.drawnInBlack).shadow(color: .black.opacity(0.5), radius: 9, y: 8)
                } placeholder: {
                    Text(game.name.prefix(1).uppercased()).font(.display(40)).tracking(-1.6).foregroundStyle(Theme.lime)
                }
                .frame(width: 110, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(text: "Brand")
                    DisplayText(text: game.name, size: 30).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let next { NextRelease(set: next) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 0)
        .background(alignment: .top) { ExploreBackdrop() }
    }
}

// MARK: - A set's page

/// A set's page, like the website's: its banner and name over a lit grid (with a countdown and
/// bell before release), its size and value counting up, how much of it you own, its chase
/// cards, the best sealed value per pack, then every product under Singles and Sealed tabs with
/// a sort. Cards and sealed share one card-shaped frame so the grid lines up.
struct SetView: View {
    var set: ExploreSet
    @Environment(CollectionStore.self) private var store
    @State private var detail: ExploreSetDetail?
    @State private var failed = false
    @State private var tab = SetTab.singles
    @State private var sort = Sort.price
    @State private var sorting = false
    /// What the page works out from the set's products, once when it loads (see `SetDerived`).
    @State private var derived: SetDerived?

    enum SetTab { case singles, sealed }

    enum Sort: String, CaseIterable {
        case price = "Price: high to low"
        case perPack = "Price per pack: low to high"
        case number = "Collector number"
        case name = "Name"
    }

    private var info: ExploreSet { detail?.set ?? set }
    private var products: [SearchHit] { detail?.products ?? [] }
    private var singles: [SearchHit] { derived?.singles ?? [] }
    private var sealed: [SearchHit] { derived?.sealed ?? [] }

    var body: some View {
        // Which products you own: built once per redraw (it used to be rebuilt for every tile).
        let ownedIds = Set(store.holdings.map(\.identity.productId))
        let products = self.products
        let ownedCount = products.filter { ownedIds.contains($0.product.id) }.count
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                SetHero(set: info, productCount: products.count, ownedCount: ownedCount,
                        updatedAt: derived?.updatedAt)
                    .padding(.bottom, 30)
                if detail == nil && !failed {
                    SkeletonGrid()
                } else if products.isEmpty {
                    emptyNote
                } else if let derived {
                    VStack(alignment: .leading, spacing: 36) {
                        // (The Singles / Sealed / Set value tiles were removed: the owner's call.)
                        chase(derived, ownedIds: ownedIds)
                            .cardSequence(derived.chase.map(\.product.id))
                    }
                    .padding(.bottom, 36)
                    Section {
                        // The card page's arrows step through the grid as it's sorted.
                        grid(derived, ownedIds: ownedIds)
                            .cardSequence(derived.list(tab, sort).map(\.product.id))
                    } header: {
                        controls
                    }
                }
            }
            .padding(.bottom, 40)
        }
        .background(Theme.background)
        .imageMaxPixel(600)
        .replaysAnimations()
        .tabBarClearance()
        .navigationBarTitleDisplayMode(.inline)
        .pageTitle(info.name)
        .task { await load() }
    }

    private func load() async {
        guard detail == nil else { return }
        var loaded: ExploreSetDetail?
        if Demo.isOn {
            loaded = DemoData.exploreSet(set.slug) ?? ExploreSetDetail(set: set, products: [])
        } else {
            failed = false
            do { loaded = try await Backend.shared.api.exploreSet(set.slug) } catch {
                // Backing out before it loaded cancels it: not a failure.
                if !error.isCancellation, !Task.isCancelled { failed = true }
            }
        }
        if let loaded {
            // Worked out before the page shows the products, so the first redraw has it.
            derived = SetDerived(products: loaded.products, gameSlug: loaded.set.gameSlug)
            detail = loaded
        }
        // Open on whichever tab has products.
        if singles.isEmpty && !sealed.isEmpty { tab = .sealed }
    }

    private var emptyNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(failed ? "Couldn't load this set" : "Cards for this set are on the way").font(.geist(16, .semibold))
            Text(failed ? "Check your connection and try again."
                 : (info.releaseDate ?? "") >= Format.day()
                 ? "Its cards and sealed products show up here once the set is out."
                 : "The catalog adds a few sets each day. Check back soon.")
                .font(.geist(14)).foregroundStyle(Theme.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border))
        .padding(.horizontal, 16)
    }

    // MARK: Chase cards

    @ViewBuilder private func chase(_ derived: SetDerived, ownedIds: Set<String>) -> some View {
        let top = derived.chase
        if let first = top.first {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Chase cards", subtitle: "The most valuable singles in this set", size: 22).padding(.horizontal, 16)
                link(first) { TopChase(hit: first, owned: ownedIds.contains(first.product.id)) }
                    .padding(.horizontal, 16)
                if top.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(top.dropFirst().enumerated()), id: \.element.id) { i, hit in
                                link(hit) { ChaseTile(hit: hit, rank: i + 2) }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                    }
                }
            }
            .reveal()
        }
    }

    nonisolated static func looksSealed(_ p: Product) -> Bool {
        let text = "\(p.name) \(p.productType ?? "")".lowercased()
        return text.range(of: #"\b(booster|box|bundle|pack|tin|collection|display|case|blister|deck|kit|trainer box|etb|starter)\b"#,
                          options: .regularExpression) != nil
    }

    // MARK: Every product

    private var controls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Chip(title: "Singles", selected: tab == .singles, count: singles.count) { pick(.singles) }
                Chip(title: "Sealed", selected: tab == .sealed, count: sealed.count) { pick(.sealed) }
            }
            Spacer(minLength: 0)
            // Sort: our own sheet of choices (not Apple's menu), a check on the current one.
            Button { Haptics.tap(); sorting = true } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sort")
            .actionsSheet(isPresented: $sorting, title: "Sort by") {
                [Sort.allCases.filter { tab == .sealed || $0 != .perPack }.map { option in
                    SheetAction(title: option.rawValue, checked: sort == option) { sort = option }
                }]
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func pick(_ t: SetTab) {
        withAnimation(.snappy(duration: 0.3)) { tab = t }
    }

    private func grid(_ derived: SetDerived, ownedIds: Set<String>) -> some View {
        let shown = derived.list(tab, sort)
        let by: Sort = tab == .singles && sort == .perPack ? .price : sort
        return VStack(alignment: .leading, spacing: 14) {
            MonoLabel(text: "\(shown.count) \(tab == .singles ? "singles" : "sealed") · \(by.rawValue)")
            if shown.isEmpty {
                Text(tab == .singles ? "No singles in this set." : "No sealed products in this set.")
                    .font(.geist(14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 50)
            }
            LazyVGrid(columns: twoColumns, alignment: .leading, spacing: 28) {
                ForEach(shown) { hit in
                    link(hit) {
                        SetProductTile(hit: hit, owned: ownedIds.contains(hit.product.id), perPack: tab == .sealed ? derived.perPack[hit.id] : nil, square: tab == .sealed)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .id(tab)
        .transition(.opacity)
    }

    private func link<Content: View>(_ hit: SearchHit, @ViewBuilder label: () -> Content) -> some View {
        CardLink(productId: hit.product.id, product: hit.product) { label() }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { store.seed(hit) })
    }
}

/// Everything a set's page works out from its products, once when the set loads (and each sort
/// once, on first use), so a tab, sort or reminder tap doesn't refilter and re-sort the whole
/// set or re-run the pack-count patterns over every sealed product. A reference type held in
/// `@State`, so filling its sort cache never redraws the page.
private final class SetDerived {
    let singles: [SearchHit]
    let sealed: [SearchHit]
    /// Price per pack, by product id (sealed products with a known pack count and price).
    let perPack: [String: Double]
    /// The most valuable singles, top ten.
    let chase: [SearchHit]
    let setValue: Double
    let updatedAt: String?
    private var sorted: [String: [SearchHit]] = [:]

    init(products: [SearchHit], gameSlug: String?) {
        let singles = products.filter { !$0.product.isSealed }
        let sealed = products.filter(\.product.isSealed)
        var perPack: [String: Double] = [:]
        for hit in sealed {
            if let per = Packs.perPack(hit.market, Packs.count(hit.product, gameSlug: gameSlug)) { perPack[hit.id] = per }
        }
        self.singles = singles
        self.sealed = sealed
        self.perPack = perPack
        // Cards only: the catalog sometimes files a box or pack as a single, so leave out
        // anything named or typed like sealed product too.
        chase = Array(singles.filter { $0.market != nil && !SetView.looksSealed($0.product) }.sorted { ($0.market ?? 0) > ($1.market ?? 0) }.prefix(10))
        setValue = singles.compactMap(\.market).reduce(0, +)
        updatedAt = products.compactMap(\.priceUpdatedAt).max()
    }

    /// A tab's products in the chosen order (singles have no per-pack order: by price instead).
    func list(_ tab: SetView.SetTab, _ sort: SetView.Sort) -> [SearchHit] {
        let by: SetView.Sort = tab == .singles && sort == .perPack ? .price : sort
        let key = "\(tab == .singles ? "singles" : "sealed")|\(by.rawValue)"
        if let hit = sorted[key] { return hit }
        let items = tab == .singles ? singles : sealed
        let list: [SearchHit]
        switch by {
        case .price: list = items.sorted { ($0.market ?? -1) > ($1.market ?? -1) }
        case .perPack: list = items.sorted { (perPack[$0.id] ?? .infinity) < (perPack[$1.id] ?? .infinity) }
        case .number:
            list = items.sorted { a, b in
                guard let x = a.product.number else { return false }
                guard let y = b.product.number else { return true }
                return x.localizedStandardCompare(y) == .orderedAscending
            }
        case .name: list = items.sorted { $0.product.name.localizedStandardCompare($1.product.name) == .orderedAscending }
        }
        sorted[key] = list
        return list
    }
}

/// The top of a set's page: the banner, the name, what's in it, and a countdown before release.
struct SetHero: View {
    var set: ExploreSet
    var productCount: Int
    var ownedCount: Int
    var updatedAt: String?
    /// A shorter top (a master set's page): the logo and banner take less height.
    var compact = false

    private var upcoming: Bool { (set.releaseDate ?? "") >= Format.day() }

    /// "5%", or "<1%" for a sliver.
    static func share(_ owned: Int, of total: Int) -> String {
        guard total > 0 else { return "0%" }
        let r = Double(owned) / Double(total)
        return r < 0.01 ? "<1%" : "\(Int((r * 100).rounded()))%"
    }

    private var meta: String {
        let date = set.release?.formatted(date: .abbreviated, time: .omitted)
        return [
            date.map { upcoming ? "Out \($0)" : "Released \($0)" },
            productCount > 0 ? "\(productCount) product\(productCount == 1 ? "" : "s")" : nil,
            // How much of the set you own sits here, in the line, not in a panel of its own.
        ].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            art
            VStack(alignment: .leading, spacing: 8) {
                MonoLabel(text: set.gameName)
                DisplayText(text: set.name, size: 34).frame(maxWidth: .infinity, alignment: .leading)
                // Over our blurred art, a stronger white so it never reads as grey.
                Text(meta).font(.geist(13)).foregroundStyle(ownArt != nil ? Color.white.opacity(0.8) : Theme.muted).monospacedDigit()
            }
            if upcoming { ReleaseCountdown(set: set) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(alignment: .top) {
            if let banner = ownArt { ArtBackdrop(url: banner) } else { ExploreBackdrop() }
        }
    }

    /// Our own set art (a background and a logo): the background fills the top of the page, blurred,
    /// and the logo stands on it. Other sets keep the framed banner.
    private var ownArt: URL? {
        guard set.logoUrl != nil else { return nil }
        return set.iconUrl.flatMap(URL.init(string:))
    }

    @ViewBuilder private var art: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if ownArt != nil, let logo = set.logoUrl.flatMap(URL.init(string:)) {
            CachedImage(url: logo) { img in img.resizable().scaledToFit() } placeholder: { Color.clear }
                .environment(\.imageFadesIn, false)
                .frame(maxWidth: compact ? 220 : 300, maxHeight: compact ? 96 : 150)
                .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 120 : 210)
                .accessibilityLabel(set.name)
        } else if let banner = set.iconUrl.flatMap(URL.init(string:)) {
            // Sized to the frame, not the picture: the banner fills it and is cut at its edges.
            Color.clear
                .aspectRatio(compact ? 2.4 : 3.0 / 2.0, contentMode: .fit)
                .overlay { CachedImage(url: banner) { img in img.resizable().scaledToFill() } placeholder: { Theme.well } }
                .overlay { SetLogoOverlay(url: set.logoUrl) }
                .environment(\.imageFadesIn, false)
                .clipShape(shape)
                // Glow first, then the spinning border, so the glow isn't redrawn every frame.
                .shadow(color: Theme.lime.opacity(0.22), radius: 22)
                .overlay(ElectricBorder(radius: 22))
                .tiltCard(4, cornerRadius: 22)
        } else if let sample = set.imageUrl.flatMap(URL.init(string:)) {
            ZStack {
                shape.fill(Theme.well)
                CachedImage(url: sample) { img in img.resizable().scaledToFit() } placeholder: { Color.clear }
                    .padding(28)
            }
            .frame(height: compact ? 120 : 180)
            .overlay(shape.strokeBorder(Theme.border))
        }
    }
}

/// A tile rising into place once, a beat after the one before it (the first dozen; later ones
/// as they scroll in). One opacity and offset animation per tile, nothing looping.
struct StaggerIn: ViewModifier {
    var order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9).delay(Double(min(order, 11)) * 0.05)) { shown = true }
            }
    }
}

/// A set's background art across the top of its page, blurred, running up under the status bar
/// and fading into the page. Still: the blur is drawn once, not each frame.
struct ArtBackdrop: View {
    var url: URL
    /// Card art (a collection's page) takes a heavier blur than a set's wide background.
    var blur: CGFloat = 16

    var body: some View {
        CachedImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
            .environment(\.imageFadesIn, false)
            .frame(height: 660)
            .frame(maxWidth: .infinity)
            .clipped()
            .blur(radius: blur, opaque: true)
            .overlay(Color.black.opacity(0.25))
            .drawingGroup()
            // A long, soft fade into the black page.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.42), .init(color: .clear, location: 0.92)],
                                 startPoint: .top, endPoint: .bottom))
            .padding(.top, -260)
            .allowsHitTesting(false)
    }
}

/// Days to release in big lime numbers, with the reminder bell.
private struct ReleaseCountdown: View {
    var set: ExploreSet
    @Environment(CollectionStore.self) private var store
    @State private var busy = false

    private var days: Int {
        guard let d = set.release else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0)
    }

    var body: some View {
        let on = store.reminders.contains(set.slug)
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel(text: days == 0 ? "Out" : "Out in")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(days)").displayTrim(44)
                        .font(.display(44)).monospacedDigit().foregroundStyle(Theme.lime)
                        .fixedSize()
                    Text(days == 0 ? "today" : (days == 1 ? "day" : "days")).font(.geist(14)).foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 0)
            Button {
                busy = true
                Task { try? await store.setReminder(set, on: !on); busy = false }
            } label: {
                Label(on ? "Reminder on" : "Remind me", systemImage: on ? "bell.fill" : "bell")
            }
            .buttonStyle(Button3D(kind: on ? .lime : .dark, fullWidth: false, height: 40))
            .disabled(busy)
        }
        .padding(16)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// "You own 3 of 212": a lime bar that fills in.
struct OwnedProgress: View {
    var owned: Int
    var total: Int
    /// What's counted ("products" on a set's page, "cards" on a master set).
    var noun = "products"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = false

    var body: some View {
        let ratio = total > 0 ? Double(owned) / Double(total) : 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(text: "You own")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        CountingText(value: Double(owned), format: { "\(Int($0.rounded()))" })
                            .font(.display(34)).tracking(-0.9).monospacedDigit().foregroundStyle(Theme.lime).displayTrim(34).fixedSize()
                        Text("of \(total) \(noun)").font(.geist(14)).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                Text(ratio < 0.01 ? "<1%" : "\(Int((ratio * 100).rounded()))%").font(.geist(15, .semibold)).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(Theme.lime)
                        .frame(width: max(8, geo.size.width * (filled ? ratio : 0)))
                        .shadow(color: Theme.lime.opacity(0.5), radius: 6)
                }
            }
            .frame(height: 8)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border))
        .onAppear { fill() }
        .onReplay { filled = false; fill() }
    }

    private func fill() {
        if reduceMotion { filled = true } else { withAnimation(.spring(duration: 1.1).delay(0.15)) { filled = true } }
    }
}

/// The set's most valuable card, big, leaning with the phone and catching the light if it's foil.
struct TopChase: View {
    var hit: SearchHit
    var owned: Bool

    var body: some View {
        let p = hit.pictured
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(alignment: .center, spacing: 18) {
            // Drifts and shines like the card page's hero, with sparks rising behind it.
            HoloCard(foil: p.isFoil, textured: false, cornerRadius: 7) {
                ProductImage(product: p, cornerRadius: 7).frame(width: 120, height: 168)
            }
            .drifting()
            // A tap on the art opens the card, like the rest of the panel (no press-and-tilt here).
            .notTiltable()
            .frame(width: 120, height: 168)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    SkewTag(text: "No. 1 chase", icon: "flame.fill")
                    if owned { SkewTag(text: "Owned", color: Theme.planBlue, textColor: .white) }
                }
                Text(p.name).font(.geist(17, .semibold)).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading)
                if let r = p.rarity { RarityBadge(rarity: r) }
                CountingText(value: hit.market ?? 0, format: { Format.money($0) })
                    .font(.display(34)).tracking(-0.9).monospacedDigit().foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6).displayTrim(34)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background {
            ZStack {
                shape.fill(Color(hex: 0x070707))
                GridPattern(step: 28, opacity: 0.06)
                RadialGradient(colors: [Theme.lime.opacity(0.2), .clear], center: UnitPoint(x: 0.15, y: 0.5), startRadius: 0, endRadius: 200)
                // Behind the card: lime and white sparks rising, with a few glints.
                ChaseSparks().frame(width: 190).frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipShape(shape)
        }
        // Glow first, then the spinning border, so the glow isn't redrawn every frame.
        .shadow(color: Theme.lime.opacity(0.18), radius: 18)
        .overlay(ElectricBorder(radius: 22))
    }
}

/// Sparks rising behind the No. 1 chase card, lime and white, swaying and fading as they climb,
/// plus four-pointed glints flashing in turn. One canvas worked out from the clock, 30 times a
/// second, only while it's on screen; Reduce Motion leaves a still scatter.
struct ChaseSparks: View {
    var body: some View {
        // Lime and white sparks rising, by iOS's own particle system (smooth, nothing per frame here).
        ZStack {
            ParticleEmitter(kind: .rise(UIColor(Theme.lime), count: 16))
            ParticleEmitter(kind: .rise(.white, count: 8))
        }
        .allowsHitTesting(false)
    }
}

/// A chase card in the row under the top one, with its rank.
struct ChaseTile: View {
    var hit: SearchHit
    var rank: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProductImage(product: hit.pictured, cornerRadius: 6)
                .frame(width: 118, height: 165)
                .overlay(alignment: .topLeading) {
                    Text("#\(rank)").font(.display(15)).tracking(-0.4).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Parallelogram(inset: 4).fill(Theme.lime))
                        .padding(6)
                }
            // Name and price tight together; Anton's tall line box trimmed so they sit close.
            VStack(alignment: .leading, spacing: 6) {
                Text(hit.product.name).font(.geist(13, .medium)).foregroundStyle(.white).lineLimit(1)
                Text(Format.money(hit.market)).font(.display(17)).tracking(-0.4).monospacedDigit().foregroundStyle(.white).displayTrim(17)
            }
        }
        .frame(width: 118, alignment: .leading)
    }
}

/// A product in a set's grid, like the website's tile: cards and sealed share one tall,
/// card-shaped frame (sealed sits in a dark well), then the name, number and rarity, and price.
private struct SetProductTile: View {
    var hit: SearchHit
    var owned: Bool
    var perPack: Double?
    /// A grid of only sealed products: square wells (no card beside them to match).
    var square = false

    var body: some View {
        // The picture of the printing this tile is priced at (an old set's Unlimited half shows
        // the Unlimited print); the stored product keeps the catalog's own picture.
        let p = hit.pictured
        let rarity = p.rarity.flatMap { $0.isEmpty || $0.lowercased() == "none" ? nil : $0 }
        let sub = [p.number.map { "#\($0)" }, rarity ?? (p.isSealed ? p.productType : nil)].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(square ? 1 : 5.0 / 7.0, contentMode: .fit)
                .overlay(alignment: .bottom) {
                    if p.isSealed || p.imageURL == nil {
                        SealedWell(product: p, cornerRadius: 14, caption: true)
                    } else {
                        ProductImage(product: p, cornerRadius: 8, trim: 1.05).aspectRatio(63.0 / 88.0, contentMode: .fit)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if owned {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .medium))
                            Text("Owned").font(.geist(11, .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        // A dark pill, not glass: one per tile in a grid adds up.
                        .background(Capsule().fill(Theme.background.opacity(0.85)))
                        .padding(8)
                    }
                }
            Text(p.name).font(.geist(13, .medium)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                .padding(.top, 10)
            if !sub.isEmpty {
                Text(sub).font(.geist(12)).foregroundStyle(Theme.muted).lineLimit(1).padding(.top, 2)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let m = hit.market {
                    Text(Format.money(m)).font(.display(19)).tracking(-0.5).monospacedDigit().foregroundStyle(.white)
                } else {
                    Text("No price").font(.geist(13)).foregroundStyle(Theme.subtle)
                }
                if let perPack { Text("\(Format.money(perPack))/pack").font(.geist(12)).foregroundStyle(Theme.muted) }
                if let age = Format.priceAge(hit.priceUpdatedAt) { Text(age).font(.geist(11)).foregroundStyle(Theme.subtle) }
            }
            .lineLimit(1)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Card-shaped placeholders that breathe while a set loads.
private struct SkeletonGrid: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        LazyVGrid(columns: twoColumns, spacing: 28) {
            ForEach(0 ..< 6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.well).aspectRatio(5.0 / 7.0, contentMode: .fit)
            }
        }
        .padding(.horizontal, 16)
        // Still placeholders (no loading animation).
        .opacity(0.6)
    }
}

// MARK: - Release calendar

/// Upcoming sets by month, plus the last 30 days of releases: counts and the next release up
/// top, then a row per set with its date, art, a countdown tag and a reminder bell.
struct ReleaseCalendarView: View {
    var sets: [ExploreSet]
    @Environment(CollectionStore.self) private var store

    private var upcoming: [ExploreSet] {
        let today = Format.day()
        return sets.filter { ($0.releaseDate ?? "") >= today }.sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
    }

    private func months(_ upcoming: [ExploreSet]) -> [(month: String, sets: [ExploreSet])] {
        let grouped = Dictionary(grouping: upcoming) { String(($0.releaseDate ?? "").prefix(7)) }
        return grouped.keys.sorted().map { ($0, grouped[$0]!) }
    }

    private var recent: [ExploreSet] {
        let today = Format.day()
        let since = Format.day(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        return sets.filter { let d = $0.releaseDate ?? ""; return d < today && d >= since }.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
    }

    var body: some View {
        let soon = Format.day(Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date())
        // Filtered and sorted once per redraw, not once per use.
        let upcoming = self.upcoming
        let recent = self.recent
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 8) {
                        StatTile(label: "Upcoming", value: Double(upcoming.count))
                        StatTile(label: "Next 30 days", value: Double(upcoming.filter { ($0.releaseDate ?? "") <= soon }.count))
                        StatTile(label: "Reminders", value: Double(upcoming.filter { store.reminders.contains($0.slug) }.count), tint: Theme.lime)
                    }
                    if let next = upcoming.first { NextRelease(set: next) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .background(alignment: .top) { ExploreBackdrop() }
                if upcoming.isEmpty {
                    Text("No upcoming releases in the catalog\u{00A0}yet.").font(.geist(14)).foregroundStyle(Theme.muted).padding(.horizontal, 16)
                }
                ForEach(months(upcoming), id: \.month) { group in
                    section(monthTitle(group.month), group.sets, upcoming: true)
                }
                if !recent.isEmpty {
                    section("Out in the last 30 days", recent, upcoming: false)
                }
            }
            .padding(.bottom, 40)
        }
        .background(Theme.background)
        .imageMaxPixel(600)
        .replaysAnimations()
        .tabBarClearance()
        .navigationBarTitleDisplayMode(.inline)
        .pageTitle("Release calendar")
    }

    private func section(_ title: String, _ sets: [ExploreSet], upcoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionCount(title: title, count: sets.count, noun: "set")
            VStack(spacing: 10) {
                ForEach(sets) { s in
                    NavigationLink(value: s) { CalendarRow(set: s, upcoming: upcoming) }.buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .reveal()
    }

    private func monthTitle(_ ym: String) -> String {
        Format.isoDay.date(from: ym + "-01")?.formatted(.dateTime.month(.wide).year()) ?? ym
    }
}

/// One set on the calendar: a date block, its art, its name and countdown, and a bell.
private struct CalendarRow: View {
    var set: ExploreSet
    var upcoming: Bool
    @Environment(CollectionStore.self) private var store
    @State private var busy = false

    private var days: Int? {
        guard let d = set.release else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day
    }

    var body: some View {
        let on = store.reminders.contains(set.slug)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            VStack(spacing: 4) {
                MonoLabel(text: set.release?.formatted(.dateTime.month(.abbreviated)) ?? "TBA")
                Text(set.release?.formatted(.dateTime.day()) ?? "–")
                    .font(.display(26)).tracking(-0.7).monospacedDigit().displayTrim(26)
                    .foregroundStyle(upcoming && (days ?? 99) <= 7 ? Theme.lime : .white)
            }
            .frame(width: 50, height: 60)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.well))
            // Its art when it has some; the name beside it is enough otherwise (no empty box).
            if set.iconUrl != nil || set.imageUrl != nil {
                SetArt(set: set, parallax: true)
                    .frame(width: 78, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(set.name).font(.geist(15, .semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                if upcoming, let days {
                    SkewTag(text: days <= 0 ? "Out today" : "In \(days) day\(days == 1 ? "" : "s")",
                            color: days <= 7 ? Theme.lime : Theme.planBlue, textColor: days <= 7 ? Theme.ink : .white)
                } else {
                    Text(set.shortGame).font(.geist(12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if upcoming {
                Button {
                    busy = true
                    Task { try? await store.setReminder(set, on: !on); busy = false }
                } label: {
                    Image(systemName: on ? "bell.fill" : "bell")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Theme.ink : Theme.muted)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(on ? Theme.lime : Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel(on ? "Turn off reminder" : "Remind me on release day")
            }
        }
        .padding(10)
        .background(shape.fill(Theme.surface))
        .overlay(shape.strokeBorder(Theme.border))
    }
}

// MARK: - Shared Explore pieces

private let twoColumns = [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]

/// The routes Explore pushes besides brands, sets and products.
enum ExploreRoute: Hashable { case calendar }

/// "2025  4 SETS": a section title in Anton with a mono count.
private struct SectionCount: View {
    var title: String
    var count: Int
    var noun: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.display(24)).tracking(-0.6).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            MonoLabel(text: "\(count) \(noun)\(count == 1 ? "" : "s")")
            Spacer(minLength: 0)
        }
    }
}

/// A glass tile with a mono label and a number that counts up.
struct StatTile: View {
    var label: String
    var value: Double
    var money = false
    var tint: Color = .white
    /// Out of how many ("42 /120"), with a thin bar along the tile's foot (a master set's Owned).
    var of: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MonoLabel(text: label).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                CountingText(value: value, format: { money ? Self.money($0) : Self.count($0) })
                    .font(.display(28)).tracking(-0.7).monospacedDigit().foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.6).displayTrim(28)
                if let of { Text("/\(of)").font(.geist(13)).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1).fixedSize() }
            }
            // Out of how many, as a thin bar under the figure, in the tile's own spacing.
            if let of, of > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        Capsule().fill(tint).frame(width: max(3, geo.size.width * min(1, value / Double(of))))
                    }
                }
                .frame(height: 4)
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        // Tiles in a row match the tallest one.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func count(_ v: Double) -> String { v >= 10_000 ? String(format: "%.0fK", v / 1000) : Int(v.rounded()).formatted() }
    static func money(_ v: Double) -> String { v >= 100_000 ? "$" + String(format: "%.0fK", v / 1000) : Format.moneyWhole(v) }
}

/// The lit grid and soft glows behind the top of each Explore page.
private struct ExploreBackdrop: View {
    var body: some View {
        // Aurora (the owner's pick, option 2): one soft blue-to-purple ribbon running down across
        // the top, a hint of lime on the right; no grid. Still, no motion.
        ZStack {
            LinearGradient(stops: [.init(color: .clear, location: 0.18),
                                   .init(color: Theme.blue.opacity(0.35), location: 0.38),
                                   .init(color: Theme.purple.opacity(0.32), location: 0.55),
                                   .init(color: .clear, location: 0.75)],
                           startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
            RadialGradient(colors: [Theme.lime.opacity(0.12), .clear], center: UnitPoint(x: 0.75, y: 0.3), startRadius: 0, endRadius: 200)
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        // Up past the status bar, so no black band shows at the very top.
        .padding(.top, -400)
        .padding(.bottom, -40)
        .allowsHitTesting(false)
    }
}

/// Our own set logo, centred over the set's background art (English Pokémon sets).
struct SetLogoOverlay: View {
    var url: String?

    var body: some View {
        if let logo = url.flatMap(URL.init(string:)) {
            GeometryReader { geo in
                CachedImage(url: logo) { img in img.resizable().scaledToFit() } placeholder: { Color.clear }
                    .frame(maxWidth: geo.size.width * 0.74, maxHeight: geo.size.height * 0.62)
                    .shadow(color: .black.opacity(0.55), radius: 7, y: 3)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .allowsHitTesting(false)
        }
    }
}

/// A set's art filling its frame: the banner, else a sample product on a dark well, else its name.
struct SetArt: View {
    var set: ExploreSet
    /// The banner drifts a little slower than the page scrolls (in vertical scroll views).
    var parallax = false

    private var icon: some View {
        Image(systemName: "square.stack.3d.up").font(.system(size: 18)).foregroundStyle(Color.white.opacity(0.25))
    }

    /// No art at all (often a set not out yet): its name, set large on a faint glow, so the
    /// tile reads as a set instead of an empty box.
    private var nameMark: some View {
        ZStack {
            RadialGradient(colors: [Theme.lime.opacity(0.1), .clear], center: .bottomLeading, startRadius: 0, endRadius: 160)
            GridPattern(step: 18, opacity: 0.05)
            Text(set.name)
                .font(.display(19)).tracking(-0.5)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
        }
    }

    private var isPokemon: Bool { self.set.gameSlug.lowercased().hasPrefix("pokemon") }
    /// A Pokémon set without our own art: TCG API's banner for these is a blurry copy of the
    /// Pokémon logo, so the crisp logo stands in for it.
    private var usesLogoMark: Bool { isPokemon && !(self.set.iconUrl ?? "").contains("/sets/pokemon") }

    /// The Pokémon logo (the owner's file, a vector), centred with generous room around it.
    private var pokemonMark: some View {
        Image("PokemonLogo").resizable().scaledToFit()
            .padding(.horizontal, 34).padding(.vertical, 28)
            .accessibilityHidden(true)
    }

    /// Only when the banner couldn't be loaded: a sample product from the set instead.
    @ViewBuilder private var failedBanner: some View {
        if isPokemon {
            ZStack {
                Theme.well
                pokemonMark
            }
        } else if let sample = set.imageUrl.flatMap(URL.init(string:)) {
            ZStack {
                Theme.well
                // The catalog's picture (often just a logo): small, with room around it.
                CachedImage(url: sample) { img in img.resizable().scaledToFit() } placeholder: { icon }
                    .padding(.horizontal, 30).padding(.vertical, 24)
            }
        } else {
            nameMark
        }
    }

    var body: some View {
        ZStack {
            Theme.well
            // Underneath: the mark, for a moment while the banner loads (drawn, not downloaded).
            if usesLogoMark {
                pokemonMark
            } else if set.iconUrl == nil {
                if isPokemon {
                    // No art of our own: the Pokémon logo, crisp and small with room around it
                    // (the catalog's own picture for these is a blurry copy of it).
                    pokemonMark
                } else if let sample = set.imageUrl.flatMap(URL.init(string:)) {
                    // The catalog's picture (often just a logo): small, with room around it.
                    CachedImage(url: sample) { img in img.resizable().scaledToFit() } placeholder: { icon }
                        .padding(.horizontal, 30).padding(.vertical, 24)
                } else {
                    nameMark
                }
            } else {
                icon
            }
            if !usesLogoMark, let banner = set.iconUrl.flatMap(URL.init(string:)) {
                Color.clear
                    .overlay {
                        if parallax {
                            // A little taller than the frame, so drifting never shows an edge.
                            CachedImage(url: banner) { img in img.resizable().scaledToFill() } placeholder: { failedBanner }
                                .padding(.vertical, -14)
                                .scrollTransition(.interactive, axis: .vertical) { view, phase in
                                    view.offset(y: phase.value * -12)
                                }
                        } else {
                            CachedImage(url: banner) { img in img.resizable().scaledToFill() } placeholder: { failedBanner }
                        }
                    }
                    .clipped()
                    .overlay { SetLogoOverlay(url: set.logoUrl) }
            }
        }
        .environment(\.imageFadesIn, false)
        .transaction { $0.animation = nil }
    }
}

/// "3h ago" from an ISO timestamp.
private func agoText(_ iso: String?) -> String? {
    guard let iso else { return nil }
    guard let date = ISOTime.fractional.date(from: iso) ?? ISOTime.plain.date(from: iso) else { return nil }
    let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
    if minutes < 60 { return "\(minutes)m ago" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours)h ago" }
    return "\(Int((Double(hours) / 24).rounded()))d ago"
}

/// How many booster packs a sealed product holds, from its name or its type's standard
/// contents (a port of the website's lib/packs.ts).
enum Packs {
    private static let words: [String: Int] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
                                               "eight": 8, "nine": 9, "ten": 10, "twelve": 12]
    /// Booster box contents differ by game.
    private static let boxPacks: [String: Int] = ["pokemon": 36, "pokemon-japan": 30, "magic": 36, "yugioh": 24, "onepiece": 24, "lorcana": 24]

    private static func franchise(_ slug: String?) -> String? {
        guard let s = slug?.lowercased() else { return nil }
        if s.contains("pokemon") { return s.contains("japan") ? "pokemon-japan" : "pokemon" }
        if s.contains("magic") { return "magic" }
        if s.range(of: "yu-?gi-?oh", options: .regularExpression) != nil { return "yugioh" }
        if s.range(of: "one-?piece", options: .regularExpression) != nil { return "onepiece" }
        if s.contains("lorcana") { return "lorcana" }
        return nil
    }

    static func count(_ product: Product, gameSlug: String?) -> Int? {
        guard product.isSealed else { return nil }
        let name = product.name.lowercased()
            .replacingOccurrences(of: #"\([^)]*\b(case|lot|set of)\b[^)]*\)"#, with: " ", options: .regularExpression)
        func has(_ pattern: String) -> Bool { name.range(of: pattern, options: .regularExpression) != nil }
        // Cases and multi-box lots would need a box count too; leave them out.
        if has(#"\bcase\b|\blot\b|\bx\s?\d+\b|\d+\s?x\b"#) { return nil }
        if let r = name.range(of: #"\b(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|twelve)[\s-]*(?:booster[\s-]*)?packs?\b"#,
                              options: .regularExpression) {
            let token = name[r].split(whereSeparator: { $0 == " " || $0 == "-" }).first.map(String.init) ?? ""
            if let n = words[token] ?? Int(token), n > 0 { return n }
        }
        if has(#"\b(single|sleeved)? ?booster pack\b|\bsleeved booster\b"#) && !has("box|bundle|display|blister") { return 1 }
        if has(#"elite trainer box|\betb\b"#) { return 9 }
        if has("booster bundle") { return 6 }
        if has("collector booster (box|display)") { return 12 }
        if has("set booster (box|display)") { return 30 }
        if has("(play|draft) booster (box|display)") { return 36 }
        if has("booster (box|display)"), let key = franchise(gameSlug), let n = boxPacks[key] { return n }
        return nil
    }

    static func perPack(_ price: Double?, _ count: Int?) -> Double? {
        guard let price, let count else { return nil }
        return price / Double(count)
    }
}

// MARK: - Explore landing pieces

/// The top of Explore (and the new Home): the next release as a big card with a countdown and
/// its reminder bell.
struct CatalogHero: View {
    var index: ExploreIndex
    var next: ExploreSet?

    var body: some View {
        // Just the next release (the brands, sets and cards counts were removed).
        VStack(alignment: .leading, spacing: 22) {
            if let next { NextRelease(set: next) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

/// The next set to come out: its art, name and date, a big day countdown in lime, and a bell.
private struct NextRelease: View {
    var set: ExploreSet
    @Environment(CollectionStore.self) private var store
    @State private var busy = false

    private var days: Int {
        guard let d = set.release else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0)
    }

    var body: some View {
        let on = store.reminders.contains(set.slug)
        NavigationLink(value: set) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    SkewTag(text: "Next release", color: Theme.planBlue, textColor: .white, icon: "sparkles")
                    DisplayText(text: set.name, size: 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text([set.shortGame, set.release?.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: " · "))
                        .font(.geist(13)).foregroundStyle(Theme.muted).lineLimit(1)
                    Button {
                        busy = true
                        Task { try? await store.setReminder(set, on: !on); busy = false }
                    } label: {
                        Label(on ? "Reminder on" : "Remind me", systemImage: on ? "bell.fill" : "bell")
                    }
                    .buttonStyle(Button3D(kind: on ? .lime : .dark, fullWidth: false, height: 36))
                    .disabled(busy)
                }
                Spacer(minLength: 0)
                if let release = set.release, release.timeIntervalSinceNow > 0, release.timeIntervalSinceNow < 86400 {
                    // Under a day to go: the hours, minutes and seconds ticking, the digits rolling,
                    // over a slow lime pulse.
                    LastDayCountdown(release: release)
                        .padding(.trailing, 6)
                } else {
                    VStack(spacing: 6) {
                        // The days, plain (no split-flap tiles).
                        Text("\(days)").displayTrim(60)
                            .font(.display(60)).monospacedDigit().foregroundStyle(Theme.lime)
                            .fixedSize()
                        MonoLabel(text: days == 0 ? "today" : (days == 1 ? "day" : "days"))
                    }
                    .frame(minWidth: 70)
                    .padding(.trailing, 6)
                }
            }
            .padding(.vertical, 18)
            .padding(.leading, 18)
            .padding(.trailing, 20)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x070707))
                    if let url = (set.iconUrl ?? set.imageUrl).flatMap(URL.init(string:)) {
                        // The set's banner, faded in from the right behind the countdown.
                        // Sized to the card, not the picture: the picture fills it and is cut at its edges.
                        Color.clear
                            .overlay { CachedImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear } }
                            .clipped()
                            .opacity(0.22)
                            .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
                    }
                    RadialGradient(colors: [Theme.lime.opacity(0.16), .clear], center: .trailing, startRadius: 0, endRadius: 220)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            // The glow is cast before the spinning border goes on, so it's drawn once instead of
            // every frame the bolt moves (the border sits inside the card, so it looks the same).
            .shadow(color: Theme.lime.opacity(0.2), radius: 18)
            .overlay(ElectricBorder(radius: 22))
        }
        .buttonStyle(.plain)
    }
}

/// The last day before a set comes out: "05:42:17" ticking once a second (the digits roll), with
/// a soft lime glow behind it breathing in and out. Paused off screen; still under Reduce Motion.
private struct LastDayCountdown: View {
    var release: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true
    @State private var now = Date()
    @State private var glow = false

    var body: some View {
        let left = max(0, Int(release.timeIntervalSince(now)))
        let text = String(format: "%02d:%02d:%02d", left / 3600, (left % 3600) / 60, left % 60)
        VStack(spacing: 6) {
            Text(text)
                .font(.display(30)).monospacedDigit().foregroundStyle(Theme.lime)
                .contentTransition(.numericText(countsDown: true))
                .fixedSize()
            MonoLabel(text: "to go")
        }
        .background {
            RadialGradient(colors: [Theme.lime.opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: 80)
                .scaleEffect(glow ? 1.15 : 0.8)
                .opacity(glow ? 1 : 0.45)
                .allowsHitTesting(false)
        }
        .frame(minWidth: 70)
        .onVisibilityChange { on in if on != onScreen { onScreen = on } }
        .task(id: onScreen) {
            guard onScreen else { return }
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true }
            }
            while !Task.isCancelled {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { now = Date() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: onScreen) { _, on in if !on { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { glow = false } } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(left / 3600) hours \((left % 3600) / 60) minutes to go")
    }
}

// MARK: Market sections (trending, drops, booster boxes)

/// A stored percent change (12.5 = +12.5%), lime up and pink down.
struct ChangeText: View {
    var pct: Double?
    var size: CGFloat = 12

    var body: some View {
        let v = pct ?? 0
        let tint: Color = pct == nil ? Theme.subtle : v > 0 ? Theme.up : v < 0 ? Theme.down : Theme.muted
        // In its pill, like every percentage next to a figure (a dash for no data stays bare).
        Text(pct == nil ? "—" : Format.signedPercent(v / 100))
            .font(.geist(size, .semibold)).monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, pct == nil ? 0 : 6).padding(.vertical, pct == nil ? 0 : 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(pct == nil ? Color.clear : tint.opacity(0.12)))
    }
}

/// Opens a card from Explore's market sections: Owned if you hold it, else its page.
struct MarketLink<Label: View>: View {
    var hit: SearchHit
    @ViewBuilder var label: Label
    @Environment(CollectionStore.self) private var store

    var body: some View {
        CardLink(productId: hit.product.id, product: hit.product) { label }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { store.seed(hit) })
    }
}

/// A sideways row of singles with their price and 7-day change (Trending this week).
struct MoverCarousel: View {
    var hits: [SearchHit]
    /// Sealed: square wells instead of card-shaped art.
    var square = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(hits) { hit in
                    MarketLink(hit: hit) { MoverTile(hit: hit, square: square) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}

struct MoverTile: View {
    var hit: SearchHit
    var square = false

    var body: some View {
        let width: CGFloat = square ? 120 : 96
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if square {
                    SealedWell(product: hit.product, cornerRadius: 18, caption: false).frame(width: 120, height: 120)
                } else {
                    ProductImage(product: hit.pictured, cornerRadius: 5).frame(width: 96, height: 134)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.product.name).font(.geist(13, .medium)).foregroundStyle(.white).lineLimit(1)
                Text(Format.money(hit.market)).font(.display(16)).tracking(-0.4).monospacedDigit().foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                ChangeText(pct: hit.change7dPct)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Booster boxes as a compact list: art, name and set, market price and 30-day change.
struct BoosterBoxList: View {
    var hits: [SearchHit]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(hits.enumerated()), id: \.element.id) { i, hit in
                if i > 0 { Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 60) }
                MarketLink(hit: hit) { BoosterBoxRow(hit: hit) }
            }
        }
    }
}

struct BoosterBoxRow: View {
    var hit: SearchHit

    var body: some View {
        let p = hit.product
        // 30-day change, or the 7-day one when that's all there is.
        let use30 = hit.change30dPct != nil || hit.change7dPct == nil
        HStack(spacing: 12) {
            SealedWell(product: p, cornerRadius: 10, caption: false)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.geist(14, .medium)).foregroundStyle(.white).lineLimit(1)
                Text(p.setName ?? hit.gameName ?? "").font(.geist(12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.money(hit.market)).font(.geist(14, .semibold)).monospacedDigit().foregroundStyle(.white)
                HStack(spacing: 4) {
                    ChangeText(pct: use30 ? hit.change30dPct : hit.change7dPct)
                    Text(use30 ? "30d" : "7d").font(.geist(11)).foregroundStyle(Theme.subtle)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// A sideways row of sets as tiles: the set's art on a dark well, its name, the date, and for
/// upcoming sets an "in N days" tag and a reminder bell.
struct SetCarousel: View {
    var sets: [ExploreSet]
    var upcoming: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(sets) { s in
                    NavigationLink(value: s) { SetTile(set: s, upcoming: upcoming) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}

struct SetTile: View {
    var set: ExploreSet
    var upcoming: Bool
    /// Fixed for carousels; nil fills a grid column.
    var width: CGFloat? = 170
    /// The brand under the name (carousels); the brand page shows the product count instead.
    var showGame = true
    @Environment(CollectionStore.self) private var store

    private var days: Int? {
        guard let d = set.release else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day
    }

    private var subtitle: String {
        let date = set.release?.formatted(.dateTime.month(.abbreviated).day().year())
        if showGame { return [set.shortGame, date].compactMap { $0 }.joined(separator: " · ") }
        let count = set.loaded ? set.productCount.flatMap { $0 > 0 ? "\($0) product\($0 == 1 ? "" : "s")" : nil } : nil
        return [date ?? "Undated", count].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            // The set's banner art (TCG API's set icon) fills the frame; without one, a sample
            // product sits centered.
            // In a grid (the brand page) the banner drifts with the scroll; carousels scroll sideways.
            SetArt(set: set, parallax: width == nil)
                .aspectRatio(3.0 / 2.0, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if upcoming, let days {
                        SkewTag(text: days <= 0 ? "Out today" : "In \(days) day\(days == 1 ? "" : "s")",
                                color: days <= 7 ? Theme.lime : Theme.planBlue, textColor: days <= 7 ? Theme.ink : .white)
                            .padding(10)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if upcoming, store.reminders.contains(set.slug) {
                        Image(systemName: "bell.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink)
                            .frame(width: 24, height: 24).background(Circle().fill(Theme.lime))
                            .padding(8)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.border))
            VStack(alignment: .leading, spacing: 2) {
                Text(set.name).font(.geist(14, .medium)).lineLimit(1).foregroundStyle(.white)
                Text(subtitle).font(.geist(12)).foregroundStyle(Theme.muted).lineLimit(1).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: width)
    }
}

/// A brand as a tinted card: its logo, name, and how many sets and cards it has.
private struct BrandCard: View {
    var game: ExploreGame
    var tint: Color

    static let tints: [Color] = [Theme.lime, Theme.planPink, Theme.planBlue, Theme.azure]

    var body: some View {
        let name = MasterSetsView.shortName(game.name)
        // The logo big, in place of the name (the owner's call); the name only stands in when
        // there's no logo. Pokémon Japan shares Pokémon's logo, so it says Japan under it.
        VStack(alignment: .center, spacing: 10) {
            CachedImage(url: game.logoUrl.flatMap(URL.init(string:))) { img in
                img.resizable().scaledToFit().whiteLogo(game.drawnInBlack).shadow(color: .black.opacity(0.5), radius: 9, y: 8)
            } placeholder: {
                Text(name).font(.display(22)).tracking(-0.6).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(height: 66)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            HStack(spacing: 6) {
                if name == "Pokémon Japan" { MonoLabel(text: "Japan", color: .white) }
                Text("\(game.sets) sets" + (game.cardCount.map { " · \($0.formatted(.number.notation(.compactName))) cards" } ?? ""))
                    .font(.geist(12)).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .center)
        // Plain dark tiles with a fine light edge (the coloured tints were too loud): the logos
        // carry the colour.
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
    }
}

extension ExploreSet {
    /// The game's short name ("Magic", "Yu-Gi-Oh!", "One Piece"), as on Master Sets.
    var shortGame: String { MasterSetsView.shortName(gameName) }
}

extension ExploreGame {
    /// Games in the owner's order: Pokémon, One Piece, Lorcana, Magic, then the rest by how many
    /// sets, Pokémon Japan last (the same order as Master Sets' titles).
    static func ordered(_ games: [ExploreGame]) -> [ExploreGame] {
        func rank(_ g: ExploreGame) -> Int {
            switch MasterSetsView.shortName(g.name) {
            case "Pokémon": return 0
            case "One Piece": return 1
            case "Lorcana": return 2
            case "Magic": return 3
            case "Pokémon Japan": return 5
            default: return 4
            }
        }
        return games.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.sets > $1.sets }
    }

    /// Logos drawn in black (One Piece), which vanish on the dark theme: shown white instead,
    /// as on the website (`logoTone`).
    var drawnInBlack: Bool {
        "\(slug) \(name)".range(of: #"one[\s-]?piece"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

private extension View {
    /// The logo as a white silhouette (black first, then inverted).
    @ViewBuilder func whiteLogo(_ on: Bool) -> some View {
        if on { brightness(-1).colorInvert() } else { self }
    }
}
