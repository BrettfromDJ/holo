import Charts
import SwiftUI

/// One card or product, laid out like the website's product page: the picture, an Anton title
/// and price, changes, the action row, price history, eBay sales, what it's worth, your position,
/// purchase history and notes.
struct ProductDetailView: View {
    /// The card it opened on; the arrows step to others in the list it came from (`paged`).
    private let startId: String
    /// A panel shown under the title: the scanner puts this scan's condition, printing, paid
    /// and ways out here, so the full page (comps, history) is a tap away while scanning.
    var extra: AnyView? = nil
    /// The card on show after stepping with the arrows.
    @State private var paged: String?
    private var productId: String { paged ?? startId }
    @State private var sequence = CardSequence.shared
    /// Shown in a sheet with Done on the right (the ⋯ menu then goes left).
    @Environment(\.cardPageInSheet) private var inSheet
    /// The card's set, found in the catalog's set list, so its name opens the set's page.
    @State private var cardSet: ExploreSet?
    @State private var openSet: ExploreSet?
    @State private var openArtist: String?
    /// The ⋯ action sheet.
    @State private var showMore = false

    init(productId: String, extra: AnyView? = nil) {
        self.startId = productId
        self.extra = extra
    }
    @Environment(CollectionStore.self) private var store
    @Environment(GroupsStore.self) private var groups
    @Environment(GradingStore.self) private var grading
    @Environment(DealStore.self) private var deals
    /// The art full screen (tap the card).
    @State private var viewingArt = false
    /// The headline price's "where it comes from" sheet.
    @State private var priceInfo: PriceInfo?
    /// The card grows from its place on the page into the full-screen view, and back.
    @Namespace private var artZoom
    @State private var certFor: HoldingView?
    @State private var bumperFor: HoldingView?
    @State private var adding = false
    @State private var naming = false
    @State private var newShelf = ""
    @State private var managing: HoldingView?
    @State private var selling: HoldingView?
    @State private var whatIf: HoldingView?
    @State private var watching = false
    @State private var editing: Txn?
    @State private var deleting: Txn?
    @State private var showHidden = false
    @State private var error: String?
    /// Which way the art slides when the printing changes: forward (the next printing) comes in
    /// from the right.
    @State private var swipeForward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The design's unit (1% of the page width) and how far the bars reach down.
    @State private var unit: CGFloat = 4.02
    @State private var topInset: CGFloat = 100
    /// The hero's light, from the card's own colours (shown once worked out).
    @State private var hue: Double?
    @State private var hueKnown = false
    /// Scrolled past the hero: a dark backdrop fades in behind the bar so text never runs under it.
    @State private var scrolled = false
    @Namespace private var printingSpace
    /// Market, My cards or eBay sales.
    @State private var tab = CardTab.launch
    /// The tabs have reached the bar: a copy stays pinned under it.
    @State private var pinned = false
    @State private var pageHeight: CGFloat = 800

    private var product: Product? { store.products[productId] }
    private var owned: [HoldingView] { store.holdings(for: productId) }
    /// The printing on show: the one you picked (or tapped in search / a set), else the one you
    /// own, else the first priced one.
    @State private var chosenPrinting: String?
    private var printing: String? { chosenPrinting ?? owned.first?.identity.printing ?? Editions.ordered(product?.printings ?? []).first }
    /// The card as pictured: an old set's Unlimited printing shows the Unlimited print's photo.
    private var artProduct: Product? { Editions.art(product, printing: printing) }
    /// Printings to switch between (only when there's more than one).
    private var printings: [String] {
        var list = product?.printings ?? []
        for h in owned { if let p = h.identity.printing, !list.contains(p) { list.append(p) } }
        // Shown 1st Edition first (the owner's call); the page still opens on the everyday
        // printing (`printing` uses Editions.ordered, Unlimited first).
        let ordered = Editions.ordered(list)
        let first = ordered.filter { $0.range(of: "1st edition", options: .caseInsensitive) != nil }
        return first + ordered.filter { !first.contains($0) }
    }
    private var price: Price? { store.marketPrice(productId, printing: printing) }
    /// The price history, oldest first.
    private var hist: [PricePoint] { store.sortedHistory(priceKey(productId, printing)) }
    /// The current price, or, for products without one, the latest point in its price history.
    private var headline: Double? { price?.market ?? hist.last?.price }

    /// The change over `days` from the price history, for products without a current price.
    private func histChange(_ days: Int) -> Double? {
        guard let last = hist.last, let lastDay = Format.isoDay.date(from: last.date),
              let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: lastDay) else { return nil }
        let cut = Format.day(cutoff)
        guard let base = hist.last(where: { $0.date <= cut }), base.price > 0 else { return nil }
        return (last.price - base.price) / base.price * 100
    }

    var body: some View {
        let u = unit
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 0) {
                    quote
                    if let extra { extra.padding(.top, 5 * u) }
                    CardTabs(tab: $tab, owned: Int(ownedCount))
                        .opacity(pinned ? 0 : 1)
                        .background {
                            // Watched straight from the frame: past the hero the backdrop shows,
                            // and once the tabs reach the bar a copy pins under it.
                            GeometryReader { g in
                                let y = g.frame(in: .named("cardScroll")).minY
                                Color.clear
                                    .onChange(of: y < topInset + 0.5 * u) { _, on in if on != pinned { pinned = on } }
                            }
                        }
                        .padding(.top, 6.4 * u)
                        .padding(.bottom, 6 * u)
                    // Tall enough that switching tabs never moves the page under your thumb.
                    VStack(alignment: .leading, spacing: 0) {
                        switch tab {
                        case .market: marketPanel
                        case .owned: ownedPanel
                        case .sales: salesPanel
                        }
                        // The same card in other sets, printings, promos and languages.
                        if let product, !product.isSealed {
                            OtherVersionsRow(product: product, v2: true)
                        }
                        if let error { Text(error).inter(3.4).foregroundStyle(CardStudio.red).padding(.top, 5 * u) }
                    }
                    .frame(minHeight: max(pageHeight - topInset - 16 * u, 0), alignment: .top)
                }
                .padding(.horizontal, 5.5 * u)
                .padding(.bottom, 10 * u)
            }
        }
        .coordinateSpace(name: "cardScroll")
        // Behind the bar once scrolled: the page's dark, solid through the title, then a short
        // fade; once the tabs reach the bar, they pin under it on the same dark.
        .overlay(alignment: .top) {
            // A soft backdrop, not a hard dark band: solid under the status bar, then easing out
            // well below the bar's buttons (solid under the tabs once they pin).
            VStack(spacing: 0) {
                if pinned {
                    V2.bg.frame(height: topInset)
                    CardTabs(tab: $tab, owned: Int(ownedCount))
                        .padding(.horizontal, 5.5 * u)
                        .padding(.top, 0.5 * u)
                        .background(V2.bg)
                    Self.softFade.frame(height: 14 * u).allowsHitTesting(false)
                } else {
                    Self.softFade.frame(height: topInset + 22 * u).allowsHitTesting(false)
                }
            }
            .opacity(scrolled || pinned ? 1 : 0)
            .allowsHitTesting(pinned)
            .ignoresSafeArea(edges: .top)
        }
        // Stepping to another card starts its page fresh, at the top.
        .id(productId)
        // The hero runs up under the status bar and the bar's buttons.
        .ignoresSafeArea(edges: .top)
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { topInset = g.safeAreaInsets.top; unit = V2.unit(g.size.width); pageHeight = g.size.height }
                    .onChange(of: g.safeAreaInsets.top) { _, v in topInset = v }
                    .onChange(of: g.size.width) { _, w in unit = V2.unit(w) }
                    .onChange(of: g.size.height) { _, h in pageHeight = h }
            }
        }
        .environment(\.v2u, unit)
        .background(V2.bg)
        .navigationDestination(item: $openSet) { SetView(set: $0) }
        .navigationDestination(item: $openArtist) { ArtistPage(name: $0) }
        // A card page shows its picture full size, even when opened from a list of thumbnails.
        .environment(\.imageMaxPixel, nil)
        .replaysAnimations()
        .tabBarClearance()
        .navigationBarTitleDisplayMode(.inline)
        // Never a bar or blur behind the top, pushed or in a sheet.
        .toolbarBackground(.hidden, for: .navigationBar)
        .clearTopEdge()
        // What it is and its rarity sit at the top center, where a page title would go. Whether
        // you own it is the lime "Owned" tag under the set line.
        .toolbar {
            // "Base Set  #004/102" between back and ⋯; the set name opens its page.
            ToolbarItem(placement: .principal) {
                Button { if let cardSet { Haptics.tap(); openSet = cardSet } } label: {
                    HStack(spacing: 2.5 * unit) {
                        if let set = product?.setName { Text(OtherVersionsRow.shortSet(set) ?? set).fontWeight(.bold) }
                        if let number = product?.number { Text("#\(Self.paddedNumber(number))").opacity(0.78) }
                    }
                    .font(.inter(3.9 * unit)).tracking(-0.035 * 3.9 * unit)
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(cardSet == nil)
                .accessibilityLabel(navTitle + (cardSet == nil ? "" : ". Open the set"))
            }
            // Everything you can do with this card, in one ⋯ menu (share included). In a sheet it
            // sits on the left, apart from Done on the right (not one combined pill).
            ToolbarItem(placement: inSheet ? .topBarLeading : .topBarTrailing) { moreMenu }
        }
        .sheet(item: $managing) { h in HoldingSheet(identity: h.identity) }
        .sheet(item: $priceInfo) { PriceInfoSheet(info: $0) }
        .fullScreenCover(isPresented: $viewingArt) {
            ArtViewer(product: artProduct, slab: heroSlab?.identity)
                .zoomTransition(id: "art", in: artZoom)
        }
        .sheet(item: $selling) { h in SellSheet(holding: h) }
        .sheet(item: $whatIf) { h in SellCalculatorSheet(holding: h) }
        .sheet(item: $certFor) { h in CertSheet(holding: h) }
        .sheet(item: $bumperFor) { h in BumperSheet(holding: h) }
        // Screenshots: -HoloWhatIf opens the calculator for the first copy you own.
        .task {
            if Demo.isOn, ProcessInfo.processInfo.arguments.contains("-HoloAddPurchase"), !adding {
                try? await Task.sleep(nanoseconds: 800_000_000)
                adding = true
            }
            if Demo.isOn, ProcessInfo.processInfo.arguments.contains("-HoloWhatIf"), whatIf == nil {
                try? await Task.sleep(nanoseconds: 800_000_000)
                whatIf = owned.first
            }
        }
        .sheet(item: $editing) { t in EntryEditSheet(entry: t) }
        // Opened from the hold menu's Add to collection: the form comes straight up once the
        // card is on hand.
        .task(id: product?.id) {
            guard Router.shared.addOnOpen, product != nil else { return }
            Router.shared.addOnOpen = false
            try? await Task.sleep(nanoseconds: 450_000_000)
            adding = true
        }
        .sheet(isPresented: $adding) {
            if let product { AddPurchaseSheet(hit: SearchHit(product: product, printing: printing, market: headline)) }
        }
        .sheet(isPresented: $watching) {
            if let product { WatchSheet(product: product, printing: printing, market: headline) }
        }
        .alert("Delete this entry?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                guard let t = deleting else { return }
                Task { await run { try await store.delete(t) } }
            }
        } message: {
            Text("Your totals update as if it never happened. The original stays in the\u{00A0}record.")
        }
        // Cards you don't own aren't loaded with your collection: fetch them from the catalog.
        .task(id: "\(productId)|\(product?.setName ?? "")") {
            await findSet()
        }
        // The hero's light, from the card's colours (kept until the new picture's are ready).
        .task(id: CardPalette.url(artProduct)?.absoluteString ?? "") {
            guard CardPalette.url(artProduct) != nil else { return }
            if let known = CardPalette.known(artProduct) { hue = known; hueKnown = true; return }
            let found = await CardPalette.hue(artProduct)
            guard !Task.isCancelled else { return }
            hue = found
            withAnimation(.easeOut(duration: 0.45)) { hueKnown = true }
        }
        .task(id: productId) {
            if chosenPrinting == nil { chosenPrinting = store.takeOpenPrinting(productId) }
            await store.showCatalogProduct(productId)
            // The cards either side, fetched now so the arrows open them at once (one quick read
            // of our own catalog each; already-loaded ones are skipped).
            if let n = sequence.neighbours(of: productId) {
                if let id = n.next { await store.showCatalogProduct(id) }
                if let id = n.previous { await store.showCatalogProduct(id) }
            }
            // Then the full price history, if Holo doesn't have it yet (like the website).
            await store.loadFullHistory(productId, printing: printing)
        }
    }

    // MARK: Next and previous

    /// Arrows either side of the picture: the previous and next card in the list this page was
    /// opened from (a set, search results, a row on Home…).
    @ViewBuilder private var pager: some View {
        if let n = sequence.neighbours(of: productId) {
            HStack {
                arrow("chevron.left", to: n.previous, label: "Previous card")
                Spacer()
                arrow("chevron.right", to: n.next, label: "Next card")
            }
            .padding(.horizontal, -4)
        }
    }

    private func arrow(_ icon: String, to id: String?, label: String) -> some View {
        Button {
            guard let id else { return }
            Haptics.tap()
            chosenPrinting = nil
            cardSet = nil
            paged = id
        } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .liquidGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(id == nil ? 0 : 1)
        .disabled(id == nil)
        .accessibilityLabel(label)
    }

    /// The card's set in the catalog's set list (saved on the phone, else fetched): by name.
    private func findSet() async {
        guard let name = product?.setName ?? store.products[productId]?.setName else { return }
        let saved = await Task.detached(priority: .utility) { SavedSets.load() }.value
        let key = name.lowercased()
        if let hit = saved.first(where: { $0.name.lowercased() == key }) { cardSet = hit; return }
        if let fresh = try? await Backend.shared.api.exploreIndex() {
            cardSet = fresh.sets.first { $0.name.lowercased() == key }
        }
    }

    // MARK: Picture

    /// A single card bare at its own shape (260 wide), a slab in its frame, sealed in a square.
    private var webURL: URL? {
        let id = productId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: ":"))) ?? productId
        return URL(string: "product/\(id)", relativeTo: AppConfig.apiBaseURL)?.absoluteURL
    }

    private var shareText: String {
        [product?.name, headline.map { Format.money($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    /// "Base Set · #004/102" (for VoiceOver and sharing).
    private var navTitle: String {
        [product?.setName.map { OtherVersionsRow.shortSet($0) ?? $0 }, product?.number.map { "#\(Self.paddedNumber($0))" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// A collector number padded to its set's width: "4/102" reads "004/102".
    static func paddedNumber(_ n: String) -> String {
        let parts = n.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let total = Int(parts[1]), let num = Int(parts[0]), parts[0].allSatisfy(\.isNumber) else { return n }
        let width = String(total).count
        return String(repeating: "0", count: max(0, width - String(num).count)) + String(num) + "/" + parts[1]
    }

    /// How many copies you own.
    private var ownedCount: Double { owned.reduce(0) { $0 + $1.quantity } }

    /// The hero (the owner's Card Studio design): the name centred under the bar, the rarity and
    /// finish line, then the card upright at 62% of the width, all on a light made from the
    /// card's own colours with the electric blue high on the right. Runs up under the status bar.
    private var hero: some View {
        let u = unit
        return VStack(spacing: 0) {
            nameBlock
                .padding(.horizontal, 5.5 * u)
            piece
                .frame(maxWidth: .infinity)
                .overlay { if extra == nil { pager.padding(.horizontal, 3 * u) } }
                // Only the card rises in (each time the arrows step to another): the light stays put.
                .modifier(Entrance())
                .padding(.top, 5.5 * u)
            printingChips
        }
        .padding(.top, topInset)
        .padding(.bottom, 9 * u)
        .frame(maxWidth: .infinity)
        .background {
            CardHeroBackground(hue: hue, glow: hueKnown)
                .overlay {
                    // Once the name starts under the bar, the bar's dark backdrop fades in.
                    GeometryReader { g in
                        Color.clear.onChange(of: g.frame(in: .named("cardScroll")).minY < -2 * unit) { _, on in
                            if on != scrolled { withAnimation(.easeOut(duration: 0.2)) { scrolled = on } }
                        }
                    }
                }
        }
    }

    /// The art, keyed by printing so it slides across when the printing changes. With more than
    /// one printing, swiping it left or right steps to the next or previous one (the chips follow).
    private var piece: some View {
        let many = printings.count > 1
        return ZStack {
            pieceArt
                .id(many ? (printing ?? "") : "")
                .transition(printingTransition)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(printingSwipe, including: many ? .all : .subviews)
    }

    private var printingTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: swipeForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: swipeForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private var printingSwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { g in
                let dx = g.translation.width
                let flick = g.predictedEndTranslation.width
                guard abs(dx) > abs(g.translation.height) * 1.5, abs(dx) > 50 || abs(flick) > 120 else { return }
                stepPrinting(dx < 0 ? 1 : -1)
            }
    }

    /// The next (1) or previous (-1) printing; nothing past either end.
    private func stepPrinting(_ step: Int) {
        let list = printings
        guard list.count > 1 else { return }
        let next = (list.firstIndex(of: printing ?? "") ?? 0) + step
        guard list.indices.contains(next) else { return }
        selectPrinting(list[next])
    }

    /// Show another printing: the art slides the way you'd expect (later printings come in from
    /// the right), with a tick, and its full price history loads.
    private func selectPrinting(_ p: String) {
        guard p != printing else { return }
        let list = printings
        let from = list.firstIndex(of: printing ?? "") ?? 0
        let to = list.firstIndex(of: p) ?? 0
        // Set the direction first, so the outgoing art already knows which way to leave.
        swipeForward = to >= from
        UISelectionFeedbackGenerator().selectionChanged()
        let animation: Animation = reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.3, dampingFraction: 0.86)
        DispatchQueue.main.async {
            withAnimation(animation) { chosenPrinting = p }
        }
        Task { await store.loadFullHistory(productId, printing: p) }
    }

    /// The slab the hero shows, when every copy you own is graded.
    private var heroSlab: HoldingView? {
        guard let slab = owned.first(where: { $0.identity.isGraded }), owned.allSatisfy({ $0.identity.isGraded }) else { return nil }
        return slab
    }

    @ViewBuilder private var pieceArt: some View {
        let u = unit
        Group {
            if product == nil {
                // Still loading the card's details: hold its space empty, no stand-in picture.
                Color.clear.frame(width: 62 * u, height: 62 * u * 900 / 650)
            } else if let slab = heroSlab {
                HoldingArt(product: artProduct, identity: slab.identity)
                    .frame(width: 56 * u, height: 90 * u)
                    .shadow(color: Color(hex: 0x330800).opacity(0x57 / 255.0), radius: 2.5 * u, y: 3 * u)
                    .onTapGesture { viewingArt = true }
            } else if product?.isSealed == false {
                // The card upright and whole at 62% of the width: never tilted, cropped or framed.
                ProductImage(product: artProduct, cornerRadius: 3.1 * u, large: true)
                    .frame(width: 62 * u, height: 62 * u * 900 / 650)
                    .background(alignment: .bottom) {
                        // A soft dark pool under the card.
                        Ellipse().fill(Color(hex: 0x240600)).frame(width: 40 * u, height: 8 * u)
                            .blur(radius: 3 * u).offset(y: 2 * u)
                    }
                    .shadow(color: Color(hex: 0x330800).opacity(0x57 / 255.0), radius: 2.5 * u, y: 3 * u)
                    .shadow(color: Color(hex: 0x2F0000).opacity(0x35 / 255.0), radius: 0.75 * u, y: u)
                    .onTapGesture { viewingArt = true }
            } else {
                // Sealed at its own shape, as big as fits.
                ProductImage(product: artProduct, cornerRadius: 2 * u, large: true)
                    .frame(maxWidth: 74 * u, maxHeight: 84 * u)
                    .shadow(color: Color(hex: 0x330800).opacity(0x57 / 255.0), radius: 2.5 * u, y: 3 * u)
                    .onTapGesture { if product?.imageURL != nil { viewingArt = true } }
            }
        }
        .zoomSource(id: "art", in: artZoom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(product.map { "\($0.name), picture" } ?? "Picture")
        .accessibilityAddTraits(.isImage)
        .accessibilityAction(named: "View full screen") { viewingArt = true }
        // The big art is decoded at full size: the page it was opened from may ask for small
        // thumbnails (Overview, Collection and Explore do, for smooth scrolling).
        .environment(\.imageMaxPixel, nil)
        // The biggest picture the catalog has, for the bare card and for the card inside a slab.
        .environment(\.largeProductImages, true)
        .frame(maxWidth: .infinity)
    }

    // MARK: Title, price and changes

    /// The name without the number sellers add ("Charizard ex - 199/165"): the number is in the bar.
    private var shownName: String {
        guard let name = product?.name else { return " " }
        let short = name.replacingOccurrences(of: #"\s+-\s+#?[A-Za-z]{0,5}\d+(/[A-Za-z]{0,5}\d+)?\s*$"#, with: "", options: .regularExpression)
        return short.isEmpty ? name : short
    }

    /// "Umbreon VMAX (Alternate Full Art)" → ("Umbreon VMAX", "(Alternate Full Art)").
    /// The page colour easing to clear (smoothstep), so the edge never shows.
    static let softFade = LinearGradient(stops: (0...12).map { i in
        let t = Double(i) / 12
        let x = 1 - t
        return .init(color: V2.bg.opacity(min(1, 1.25 * x * x * (3 - 2 * x))), location: t)
    }, startPoint: .top, endPoint: .bottom)

    static func nameParts(_ name: String) -> (main: String, rest: String?) {
        guard let r = name.range(of: " ("), r.lowerBound > name.startIndex else { return (name, nil) }
        return (String(name[..<r.lowerBound]), String(name[name.index(after: r.lowerBound)...]))
    }

    /// The name centred, then "✦ Holo Rare · Holofoil".
    private var nameBlock: some View {
        let u = unit
        let rarity = product?.rarity.flatMap { $0.isEmpty ? nil : $0 } ?? (product?.isSealed == true ? "Sealed" : nil)
        return VStack(spacing: 0) {
            // The name always on one line, shrinking to fit; a bracketed part
            // ("(Alternate Full Art)") goes on a second line, smaller.
            let parts = Self.nameParts(shownName)
            VStack(spacing: 0.4 * u) {
                Text(parts.main)
                    .inter(11.6, .bold, track: -0.075)
                    .lineLimit(1).minimumScaleFactor(0.3)
                if let rest = parts.rest {
                    Text(rest)
                        .inter(6, .bold, track: -0.05)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .opacity(0.9)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.top, 3 * u)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if rarity != nil || printing != nil {
                HStack(spacing: 2 * u) {
                    FinishStar().frame(width: 3.4 * u, height: 3.4 * u)
                    if let rarity { Text(rarity).fontWeight(.bold) }
                    if let printing, !printing.isEmpty {
                        Text((rarity == nil ? "" : "·\u{00A0}\u{00A0}") + printing).opacity(0.9)
                    }
                }
                .inter(3.5, track: -0.03)
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.top, 1.5 * u)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Other printings to switch between, centred under the card (only when there's more than one).
    @ViewBuilder private var printingChips: some View {
        let u = unit
        if printings.count > 1 {
            // A segmented tab: one dark track, the picked printing a blue pill that slides.
            HStack(spacing: 0) {
                ForEach(printings, id: \.self) { p in
                    let on = p == printing
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { selectPrinting(p) }
                    } label: {
                        Text(p).inter(3.3, .bold, track: -0.02)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(on ? .white : Color(hex: 0xBEBEC5))
                            .padding(.horizontal, 3 * u)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background {
                                if on {
                                    SculptedCapsule(top: Color(hex: 0x5A6EFF), bottom: CardStudio.picked, shadow: CardStudio.picked, depth: 0.6)
                                        .matchedGeometryEffect(id: "printing-pill", in: printingSpace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(0.9 * u)
            .background(SunkenCapsule())
            .sensoryFeedback(.selection, trigger: printing)
            .padding(.horizontal, 5.5 * u)
            .padding(.top, 5 * u)
        }
    }

    /// The price for one card from the market source ("Market price · Ungraded"), big with
    /// periwinkle cents, Add more beside it, then the 24h / 7d / 30d changes.
    private var quote: some View {
        let u = unit
        let sealed = product?.isSealed == true
        let source = price == nil ? (headline == nil ? "Market price" : "Last stored price") : (price?.source == "pricecharting" ? "PriceCharting" : "Market price")
        let kind = sealed ? "Sealed" : "Ungraded"
        let differing = owned.filter { $0.identity.isGraded || $0.isConditionEstimate }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 3 * u) {
                VStack(alignment: .leading, spacing: 0.8 * u) {
                    Text("\(source) · \(kind)").inter(3.4, track: -0.02).foregroundStyle(Color(hex: 0xC1C1CB)).lineLimit(1)
                    Group {
                        if let market = headline {
                            V2Counter(value: market, delay: 0.1) { CardStudio.price($0, centsFont: .inter(7 * u, .bold), centsTracking: -0.01 * 7 * u) }
                        } else {
                            Text("No price")
                        }
                    }
                    .inter(11.7, .bold, track: -0.08)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.45)
                    // Room for the last digit: tight spacing makes the text measure narrower than it draws.
                    .padding(.trailing, u)
                }
                // Tap the price: where it comes from, and what eBay's recent sales say.
                .contentShape(Rectangle())
                .onTapGesture { priceInfo = headlineInfo }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(source), \(kind): \(headline.map { Format.money($0) } ?? "no price")")
                .accessibilityHint("Shows where the price comes from")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { priceInfo = headlineInfo }
                Spacer(minLength: 0)
                Button { adding = true } label: {
                    CardActionLabel(title: owned.isEmpty ? "Add" : "Add more")
                }
                .buttonStyle(V2Press())
                .accessibilityLabel(owned.isEmpty ? "Add to portfolio" : "Add more to portfolio")
            }
            // The headline is the Near Mint (ungraded) price; copies you own that differ are listed here.
            if !differing.isEmpty {
                Text(differing.map { "Your \($0.label ?? "copy") \($0.isConditionEstimate ? "≈ " : "")\(Format.money($0.price))" }.joined(separator: "  ·  "))
                    .inter(3.3, track: -0.012).monospacedDigit()
                    .foregroundStyle(CardStudio.muted)
                    .padding(.top, 1.5 * u)
            }
            // Three equal columns, a hairline at the start of the second and third.
            HStack(spacing: 0) {
                change("24h", price?.change24hPct ?? histChange(1), pill: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                changeColumn(change("7d", price?.change7dPct ?? histChange(7), pill: false))
                changeColumn(change("30d", price?.change30dPct ?? histChange(30), pill: false))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 3.5 * u)
        }
        .padding(.top, 1 * u)
    }

    private func changeColumn(_ content: some View) -> some View {
        HStack(spacing: 0) {
            CardStudio.line.frame(width: 1).padding(.trailing, 4.6 * unit)
            content
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Tabs

    /// Market: the price history with its ranges and your purchases, the TCGplayer link and how
    /// fresh the price is.
    private var marketPanel: some View {
        CardPriceHistory(productId: productId, printing: printing, owned: owned,
                         tcgplayer: price?.source == "pricecharting" ? nil : WorthPanel.url(product, printing: printing),
                         freshness: sourceLine)
    }

    /// My cards: Your position, the purchase history, slab tools and notes; or a way in when you
    /// own none.
    @ViewBuilder private var ownedPanel: some View {
        let u = unit
        if owned.isEmpty {
            VStack(spacing: 3 * u) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 6 * u, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(width: 16 * u, height: 16 * u)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
                Text("Not in your portfolio").inter(5.6, .bold, track: -0.05).foregroundStyle(.white)
                Text("Add a copy to track what you paid and how it's doing.")
                    .inter(3.55, track: -0.02).foregroundStyle(CardStudio.muted).multilineTextAlignment(.center)
                Button { adding = true } label: { CardActionLabel(title: "Add to portfolio") }
                    .buttonStyle(V2Press())
                    .padding(.top, 2 * u)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6 * u)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                CardPosition(product: product, owned: owned) { managing = $0 }
                history
                slabTools
                notes
            }
        }
    }

    /// eBay sales: Pro (each lookup is a paid call); catalog and demo cards only.
    @ViewBuilder private var salesPanel: some View {
        if !EbaySalesCache.supports(productId) {
            Text("eBay sales aren't tracked for this product.")
                .inter(3.55).foregroundStyle(CardStudio.muted).padding(.vertical, 6 * unit)
        } else if Pro.shared.unlocked {
            EbaySalesPanel(productId: productId, printing: printing, grade: owned.first(where: { $0.identity.isGraded })?.identity.gradeLabel, v2: true)
                // Its grade menu opens over what follows.
                .zIndex(2)
        } else {
            EbayLockedPanel()
        }
    }

    /// "TCG API · Updated 22h ago".
    private var sourceLine: String {
        guard let price else {
            return hist.last.map { "Last market price \($0.day.formatted(date: .abbreviated, time: .omitted)) · no current price yet" } ?? "No market price available. Not counted as $0."
        }
        let from = price.source == "pricecharting" ? "PriceCharting" : "TCG API"
        return from + (price.updatedAt.flatMap(relative).map { " · Updated \($0)" } ?? "")
    }

    /// What the headline price is and where it's from, for its tap.
    private var headlineInfo: PriceInfo {
        var rows: [(String, String)] = [
            ("Source", price?.source == "pricecharting" ? "PriceCharting (TCGplayer has no price)" : price == nil ? "Last stored price" : "TCGplayer market price"),
        ]
        if let age = PriceInfo.age(price?.updatedAt) { rows.append(("Updated", age)) }
        if let printing, !printing.isEmpty { rows.append(("Printing", printing)) }
        return PriceInfo(title: product?.isSealed == false ? "TCGplayer market price · ungraded" : "Market price", value: headline, rows: rows,
                         ebay: (productId, printing, nil),
                         note: PriceInfo.isStale(price?.updatedAt) ? "This price is more than 3 days old; it refreshes with the daily sync." : nil,
                         stale: PriceInfo.isStale(price?.updatedAt))
    }

    /// The price's source, ending in a "TCGplayer ↗" link to check it there (when the card has
    /// a TCGplayer page and the price is TCGplayer's).
    private func sourceLine(_ text: String) -> AttributedString {
        var line = AttributedString(text)
        guard price?.source != "pricecharting", let url = product?.tcgplayerUrl.flatMap(URL.init(string:)) else { return line }
        var link = AttributedString("TCGplayer \u{2197}")
        link.link = url
        link.foregroundColor = .white
        link.font = .geist(12, .semibold)
        line += AttributedString(" · ")
        line += link
        return line
    }

    /// "24h ↗ 0.5%" (a mint pill), "7d +0.9%", "30d 0.0%": the sign in the text as well as the colour.
    private func change(_ label: String, _ pct: Double?, pill: Bool) -> some View {
        let ratio = pct.map { $0 / 100 }
        let tone = V2Pill.tone(ratio)
        let color: Color = pct == nil ? CardStudio.muted : (tone == .up ? CardStudio.mint : (tone == .down ? CardStudio.red : Color(hex: 0xDADBE1)))
        return HStack(spacing: unit) {
            Text(label).inter(3.3, track: -0.02).foregroundStyle(CardStudio.muted)
            if pill, pct != nil {
                CardSignPill(ratio: ratio, size: 3.6)
            } else {
                Text(cardPercent(ratio)).inter(3.6, .bold, track: -0.02).monospacedDigit().foregroundStyle(color)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func relative(_ iso: String) -> String? {
        guard let d = ISOTime.fractional.date(from: iso) ?? ISOTime.plain.date(from: iso) else { return nil }
        let minutes = Int((Date().timeIntervalSince(d) / 60).rounded())
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = Int((Double(minutes) / 60).rounded())
        if hours < 24 { return "\(hours)h ago" }
        return "\(Int((Double(hours) / 24).rounded()))d ago"
    }

    // MARK: The action row

    /// The ⋯ button at the top right: everything the page can do, in our own action sheet.
    private var moreMenu: some View {
        Button { Haptics.tap(); showMore = true } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .actionsSheet(isPresented: $showMore, title: product?.name, product: product) { moreActions }
    }

    private var moreActions: [[SheetAction]] {
        var out: [[SheetAction]] = []
        var first = [SheetAction(title: owned.isEmpty ? "Add to portfolio" : "Add more", icon: "plus") { adding = true }]
        if deals.deal.kind != .empty, let product {
            let p = product, pr = printing, m = headline, o = owned, d = deals
            first.append(SheetAction(title: "Add to deal", icon: "arrow.left.arrow.right", children: [[
                SheetAction(title: "Coming in", icon: "arrow.down.left") { DealAddButton.add(.incoming, product: p, printing: pr, market: m, owned: o, deals: d) },
                SheetAction(title: "Going out", icon: "arrow.up.right") { DealAddButton.add(.outgoing, product: p, printing: pr, market: m, owned: o, deals: d) },
            ]]))
        }
        out.append(first)
        if !owned.isEmpty {
            out.append([
                copyAction("Record sale", icon: "tag") { selling = $0 },
                copyAction("What if I sell?", icon: "plus.forwardslash.minus") { whatIf = $0 },
            ])
        }
        var keep: [SheetAction] = []
        let watch = store.watch(for: productId)
        keep.append(SheetAction(title: watch == nil ? "Watch price" : "Stop watching", icon: watch == nil ? "eye" : "eye.slash") {
            if let watch { Task { await run { try await store.removeWatch(watch.id) } } } else { watching = true }
        })
        let wish = store.wish(for: productId)
        keep.append(SheetAction(title: wish == nil ? "Add to wishlist" : "Remove from wishlist", icon: wish == nil ? "heart" : "heart.slash") {
            guard let product else { return }
            Task { await run { if let wish { try await store.removeWish(wish.id) } else { try await store.addWish(product, printing: printing, price: price?.market) } } }
        })
        let id = productId
        var lists: [SheetAction] = groups.shelves.map { shelf in
            SheetAction(title: shelf.name, icon: "rectangle.stack", checked: shelf.product_ids.contains(id)) {
                Task { await run { try await groups.toggle(shelf.id, productId: id) } }
            }
        }
        lists.append(SheetAction(title: "New list…", icon: "plus", outlined: true, onCreate: { name in
            Task { await run { _ = try await groups.createShelf(name, productIds: [id]) } }
        }))
        keep.append(SheetAction(title: "Add to list", icon: "square.stack", children: [lists]))
        if !owned.isEmpty, !groups.portfolios.isEmpty {
            // A check on every portfolio your copies show in; picking one moves them there.
            let current = Set(owned.flatMap { groups.portfoliosOf($0.identity.key) })
            let keys = owned.map(\.identity.key)
            let rows = ([GroupsStore.main] + groups.portfolios.map(\.id)).map { pid in
                SheetAction(title: groups.name(of: pid), icon: "folder", checked: current.contains(pid)) {
                    Task { await run { try await groups.moveMany(keys, to: pid, store: store) } }
                }
            }
            keep.append(SheetAction(title: "Portfolio", icon: "folder", children: [rows]))
        }
        out.append(keep)
        var more = [SheetAction(title: "View full screen", icon: "arrow.up.left.and.arrow.down.right") { viewingArt = true }]
        if let cardSet { more.append(SheetAction(title: "Open the set", icon: "square.grid.2x2") { openSet = cardSet }) }
        if let artist = product?.artist, !artist.isEmpty {
            more.append(SheetAction(title: "Cards by \(artist)", icon: "paintbrush.pointed") { openArtist = artist })
        }
        if let url = webURL { more.append(SheetAction(title: "Share", icon: "square.and.arrow.up", share: url)) }
        out.append(more)
        return out
    }

    /// One action for your copies: straight away with one copy, a page to pick one when there are more.
    private func copyAction(_ title: String, icon: String, pick: @escaping (HoldingView) -> Void) -> SheetAction {
        if owned.count == 1, let only = owned.first {
            return SheetAction(title: title, icon: icon) { pick(only) }
        }
        let rows = owned.map { h in SheetAction(title: "\(h.label ?? "Near Mint") \u{00D7}\(Int(h.quantity))") { pick(h) } }
        return SheetAction(title: title, icon: icon, children: [rows])
    }

    // MARK: Slabs: cert number and bumper

    /// For each graded copy you own: its cert number (with a lookup link) and its bumper.
    @ViewBuilder private var slabTools: some View {
        let u = unit
        let slabs = owned.filter(\.identity.isGraded)
        if !slabs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardBreakTitle(title: slabs.count == 1 ? "Your slab" : "Your slabs")
                    ForEach(slabs) { h in
                        let cert = grading.certs[h.identity.key]
                        let bumper = Bumper.byId(grading.bumpers[h.identity.key])
                        VStack(alignment: .leading, spacing: 0) {
                            if slabs.count > 1 {
                                Text(h.identity.gradeLabel ?? "Slab").inter(3.7, .bold).foregroundStyle(.white).padding(.bottom, 2 * u)
                            }
                            HStack(spacing: 2 * u) {
                                VStack(alignment: .leading, spacing: u) {
                                    Text("Cert number").inter(3.25, track: -0.012).foregroundStyle(V2.muted)
                                    Text(cert ?? "Not added").font(.mono(3.8 * u, .medium)).foregroundStyle(cert == nil ? V2.muted : .white)
                                }
                                Spacer()
                                if let cert, let company = h.identity.gradeCompany, let url = URL(string: Grading.certLookupURL(company: company, cert: cert)) {
                                    Link(destination: url) { smallButton("Look up", icon: "arrow.up.right") }.buttonStyle(V2Press())
                                }
                                Button { certFor = h } label: { smallButton(cert == nil ? "Add" : "Edit", icon: nil) }.buttonStyle(V2Press())
                            }
                            .padding(.vertical, 3.5 * u)
                            Rectangle().fill(V2.line).frame(height: 1)
                            Button { bumperFor = h } label: {
                                HStack(spacing: 3 * u) {
                                    Circle().fill(bumper?.fill ?? LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom))
                                        .overlay(Circle().strokeBorder(.white.opacity(0.2)))
                                        .overlay { if bumper == nil { Image(systemName: "plus").font(.system(size: 2.6 * u, weight: .semibold)).foregroundStyle(V2.muted) } }
                                        .frame(width: 6 * u, height: 6 * u)
                                    VStack(alignment: .leading, spacing: u) {
                                        Text("Bumper").inter(3.25, track: -0.012).foregroundStyle(V2.muted)
                                        Text(bumper?.name ?? "Add a bumper").inter(3.8, .bold).foregroundStyle(.white)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 3 * u, weight: .semibold)).foregroundStyle(V2.muted)
                                }
                                .padding(.vertical, 3.5 * u)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 2 * u)
                    }
                }
            }
        }
    }

    private func smallButton(_ title: String, icon: String?) -> some View {
        HStack(spacing: 1.2 * unit) {
            Text(title)
            if let icon { Image(systemName: icon).font(.system(size: 2.8 * unit, weight: .bold)) }
        }
        .inter(3.3, .bold)
        .foregroundStyle(.white)
        .padding(.horizontal, 3.6 * unit)
        .frame(height: 8.6 * unit)
        .background(Capsule().fill(Color(hex: 0x1A1C26)))
        .contentShape(Capsule())
    }

    // MARK: Purchase history and notes

    private var entries: [Txn] { owned.flatMap { store.entries(for: $0.identity) }.sorted { $0.date > $1.date } }

    private var history: some View {
        let u = unit
        let entries = self.entries
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                CardBreakTitle(title: "Purchase history")
                ForEach(entries, id: \.id) { t in
                    CardPurchaseRow(entry: t, product: artProduct, edited: store.wasEdited(t),
                                    onEdit: { editing = t }, onDelete: { deleting = t })
                }
                if entries.isEmpty {
                    Text("No active entries.").inter(3.55).foregroundStyle(CardStudio.muted).padding(.vertical, 3 * u)
                }
                let hidden = store.hiddenEntries(productId: productId)
                if !hidden.isEmpty {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { showHidden.toggle() } } label: {
                        Text("\(showHidden ? "Hide" : "Show") deleted & edit records (\(hidden.count))")
                            .inter(3.25, .bold, track: -0.012).foregroundStyle(V2.accent)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 3 * u)
                    if showHidden {
                        VStack(alignment: .leading, spacing: 1.5 * u) {
                            ForEach(hidden, id: \.id) { t in
                                Text(hiddenLine(t)).inter(3.1, track: -0.01).monospacedDigit().foregroundStyle(V2.muted)
                            }
                        }
                        .padding(.top, 2 * u)
                    }
                }
            }
        }
    }

    private func hiddenLine(_ t: Txn) -> String {
        let when = ISOTime.plain.date(from: t.createdAt)?.formatted(date: .abbreviated, time: .omitted) ?? String(t.createdAt.prefix(10))
        if t.kind == .correction {
            let note = t.notes.flatMap { ["Deleted", "Edited", "Voided", "Corrected"].contains($0) || $0.isEmpty ? nil : " · \($0)" } ?? ""
            return "\(t.quantity == 0 ? "Deleted" : "Edited") an entry · \(when)\(note)"
        }
        let kind = t.kind == .adjustment ? "Adjustment" : t.kind.rawValue.capitalized
        return "\(kind) · \(Int(abs(t.quantity))) × \(Format.money(t.unitPrice)) (deleted) · \(when)"
    }

    @ViewBuilder private var notes: some View {
        let u = unit
        let withNotes = entries.filter { !($0.notes ?? "").isEmpty }
        if !withNotes.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4 * u) {
                    CardBreakTitle(title: "Notes").padding(.bottom, -4 * u)
                    ForEach(withNotes, id: \.id) { t in
                        VStack(alignment: .leading, spacing: u) {
                            Text(t.notes ?? "").inter(3.7, track: -0.02).foregroundStyle(.white)
                            Text(Format.isoDay.date(from: t.date)?.formatted(date: .abbreviated, time: .omitted) ?? t.date)
                                .inter(3.1, track: -0.01).foregroundStyle(V2.muted)
                        }
                    }
                }
            }
        }
    }

    private func run(_ work: () async throws -> Void) async {
        do {
            error = nil
            try await work()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The card page's scroll position (its content's top).

/// ISO 8601 timestamp parsers, made once: a formatter is slow to create, and the product page,
/// its panels and Explore parse timestamps on every redraw.
enum ISOTime {
    static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let plain = ISO8601DateFormatter()
}

/// A small outlined (or filled) badge: "Card", "Ultra Rare".
struct Badge: View {
    var text: String
    var filled = false

    var body: some View {
        Text(text)
            .font(.geist(12, .medium))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 22)
            // Filled is glass, so whatever scrolls under it is blurred (it sits on the card art and
            // can ride over the page when the sheet's top floats).
            .background { if filled { Color.clear.liquidGlass(in: Capsule()) } }
            .overlay(Capsule().strokeBorder(filled ? .clear : Theme.borderStrong))
    }
}

/// Market price history with ranges, and your purchases marked on the line.
private struct PriceHistoryCard: View {
    var productId: String
    var printing: String?
    var owned: [HoldingView]
    @Environment(CollectionStore.self) private var store
    @State private var range = Pro.shared.unlocked ? 90 : Pro.freeHistoryDays
    @State private var pro = Pro.shared
    @State private var paywall: ProReason?
    /// The parsed, thinned series, kept between redraws (see `HistoryMemo`).
    @State private var memo = HistoryMemo()
    /// Where your finger is on the chart while you hold and drag (nil when you're not).
    @State private var scrubbed: Date?

    private var all: [PricePoint] { store.history[priceKey(productId, printing)] ?? [] }

    /// The day nearest the finger: a quick halving search over the sorted days.
    private func nearest(_ points: [DayPrice]) -> DayPrice? {
        guard let scrubbed, !points.isEmpty else { return nil }
        var lo = 0, hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if points[mid].day < scrubbed { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(points[lo - 1].day.timeIntervalSince(scrubbed)) < abs(points[lo].day.timeIntervalSince(scrubbed)) { lo -= 1 }
        return points[lo]
    }

    private func purchases(since first: String?) -> [Txn] {
        guard let first else { return [] }
        return owned.flatMap { store.entries(for: $0.identity) }.filter { $0.kind == .purchase && $0.date >= first }
    }

    var body: some View {
        // Worked out once per redraw (and the series once per history and range), not once
        // per use: the page redraws often and parsing hundreds of dates each time is slow.
        let all = self.all
        let points = memo.points(all, range: range)
        let buys = purchases(since: points.first?.date)
        let shown = nearest(points)
        VStack(alignment: .leading, spacing: 0) {
            Text("Market price history").font(.geist(15, .semibold))
            Group {
                // While you hold the chart: that day's price and its change since the range began.
                if let first = points.first, let last = shown ?? points.last {
                    let diff = last.price - first.price
                    HStack(spacing: 4) {
                        Text(Format.money(last.price)).fontWeight(.medium)
                        Text(Format.signedMoney(diff)).foregroundStyle(Theme.tone(diff))
                        DeltaPill(ratio: first.price > 0 ? diff / first.price : nil, size: 12)
                        if shown != nil {
                            Text("on \(last.day.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(.white)
                        } else {
                            Text("since \(first.day.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(Theme.muted)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    Text("No history").foregroundStyle(Theme.muted)
                }
            }
            .font(.geist(13)).monospacedDigit()
            .padding(.top, 4)
            // Free sees a month; the longer ranges open the Pro page (a lime lock beside them, as
            // on the eBay sales panel).
            HStack(spacing: 8) {
                ChipPicker(options: [(30, "1M"), (90, "3M"), (365, "1Y"), (0, "ALL")],
                           selection: Binding(get: { range }, set: { new in
                               if new == 30 || pro.unlocked { range = new } else { paywall = .history }
                           }))
                if !pro.unlocked {
                    Button { paywall = .history } label: {
                        Image(systemName: "lock.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.lime)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Longer price history with Pro")
                }
            }
            .scaleEffect(0.86, anchor: .leading)
            .padding(.top, 12)
            .proPaywall($paywall)
            if points.count > 1, let firstDay = points.first?.day, let lastDay = points.last?.day {
                let domain = ChartTicks.domain(points.map(\.price) + buys.map(\.unitPrice))
                let buyMarks = buys.map { BuyMark(id: $0.id, day: Format.isoDay.date(from: $0.date) ?? Date(), price: $0.unitPrice) }
                let xDomain = firstDay...max(lastDay, firstDay.addingTimeInterval(1))
                // The series is its own unchanging layer (skipped while you drag); only the thin
                // marker layer on top follows your finger, so scrubbing doesn't redraw every mark.
                HistorySeries(points: points, buys: buyMarks, domain: domain, xDomain: xDomain, range: range)
                    .equatable()
                    .overlay {
                        Chart {
                            if let shown {
                                RuleMark(x: .value("Day", shown.day)).foregroundStyle(.white.opacity(0.3))
                                PointMark(x: .value("Day", shown.day), y: .value("Price", shown.price)).foregroundStyle(Theme.lime).symbolSize(70)
                            }
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .chartYScale(domain: domain)
                        .chartXScale(domain: xDomain)
                        // Hold and drag to read any day (like Overview's Performance chart).
                        .chartXSelection(value: $scrubbed)
                        .sensoryFeedback(.selection, trigger: shown?.id)
                    }
                    .frame(height: 220)
                    .padding(.top, 12)
            } else {
                let load = store.historyLoad[priceKey(productId, printing)]
                VStack(spacing: 8) {
                    if load == .loading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Theme.muted)
                            Text("Loading price history…").font(.geist(13, .medium))
                        }
                    } else {
                        if case let .note(note) = load {
                            Text(note).font(.geist(13, .medium)).multilineTextAlignment(.center)
                        } else {
                            Text("Not enough price history yet").font(.geist(13, .medium))
                        }
                        Text("Corodex stores a daily snapshot for products you own or watch, so this chart fills in over time. Missing days are never filled with\u{00A0}estimates.")
                            .font(.geist(13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        if case let .failed(message) = load {
                            Text(message).font(.geist(12)).foregroundStyle(Theme.warn).multilineTextAlignment(.center)
                            Button("Try again") { Task { await store.loadFullHistory(productId, printing: printing, retry: true) } }
                                .buttonStyle(Button3D(kind: .dark, fullWidth: false, height: 36))
                        }
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .padding(.top, 16)
            }
            HStack(spacing: 6) {
                if !buys.isEmpty {
                    Circle().fill(.white).frame(width: 8, height: 8)
                    Text("Your purchases").foregroundStyle(Theme.muted).padding(.trailing, 6)
                }
                Text(shown == nil ? "Hold and drag to see any day · \(all.count) daily observation\(all.count == 1 ? "" : "s")" : "\(all.count) daily observation\(all.count == 1 ? "" : "s") · gaps are shown as-is, never interpolated").foregroundStyle(Theme.subtle)
            }
            .font(.geist(11))
            .padding(.top, 8)
        }
        .surface(padding: 20)
    }
}

/// One of your purchases on the price chart.
private struct BuyMark: Identifiable, Equatable {
    var id: String
    var day: Date
    var price: Double
}

/// The price history's line and area (and your buys): drawn once per series and range, never
/// while you drag (the marker is a separate layer above it).
private struct HistorySeries: View, Equatable {
    var points: [DayPrice]
    var buys: [BuyMark]
    var domain: ClosedRange<Double>
    var xDomain: ClosedRange<Date>
    var range: Int

    var body: some View {
        Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Day", p.day), yStart: .value("Floor", domain.lowerBound), yEnd: .value("Price", p.price))
                    .foregroundStyle(LinearGradient(colors: [Theme.lime.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", p.day), y: .value("Price", p.price))
                    .foregroundStyle(Theme.lime)
                    .lineStyle(StrokeStyle(lineWidth: 2.2))
                    .interpolationMethod(.monotone)
            }
            ForEach(buys) { b in
                PointMark(x: .value("Day", b.day), y: .value("Price", b.price))
                    .foregroundStyle(.white)
                    .symbolSize(50)
            }
        }
        .chartXAxis(.hidden)
        .insideYAxis()
        .chartYScale(domain: domain)
        .chartXScale(domain: xDomain)
        .drawIn(replay: range)
    }
}

/// A price point with its day already parsed.
private struct DayPrice: Identifiable, Equatable {
    var date: String
    var day: Date
    var price: Double
    var id: String { date }
}

/// The price history card's series, worked out once per history and range instead of on every
/// redraw: each point's date is parsed once, and a long range is thinned to at most 180 points
/// (each bucket keeps its low and high, so peaks and dips still show) so the chart stays light.
/// A reference type held in `@State`, so filling it never redraws the view.
private final class HistoryMemo {
    private var source: [PricePoint] = []
    private var parsed: [DayPrice] = []
    private var ranged: [Int: [DayPrice]] = [:]

    func points(_ all: [PricePoint], range: Int) -> [DayPrice] {
        if all != source {
            source = all
            parsed = all.map { DayPrice(date: $0.date, day: $0.day, price: $0.price) }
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
    static func thin(_ pts: [DayPrice], to limit: Int = 180) -> [DayPrice] {
        guard pts.count > limit, limit >= 4 else { return pts }
        let buckets = (limit - 2) / 2
        let inner = pts.count - 2
        let size = Double(inner) / Double(buckets)
        var out: [DayPrice] = [pts[0]]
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

/// The lit stage behind a product: the website's faint grid with a glow in the product's mood
/// and a pink one opposite, fading out at the top and bottom.
private struct ProductStage: View {
    var mood: Color
    private let breathe = true

    var body: some View {
        ZStack {
            GridPattern(step: 36, opacity: 0.055)
            // A bright core right behind the piece, then a wide wash, so it reads as light.
            // They breathe by fading the finished layers (cheap), not by changing the gradient's
            // colors, which redrew the blurred core every frame. Same values: at rest the core
            // is 0.8 × 0.75 = 0.6 and the wash 0.75 × 0.32 = 0.24, as before.
            // Already soft: no blur (it was redrawn behind the drifting card).
            RadialGradient(colors: [mood.opacity(0.75), mood.opacity(0.3125), .clear], center: UnitPoint(x: 0.5, y: 0.5), startRadius: 0, endRadius: 210)
                .opacity(breathe ? 1 : 0.8)
            RadialGradient(colors: [mood.opacity(0.32), .clear], center: UnitPoint(x: 0.5, y: 0.5), startRadius: 0, endRadius: 320)
                .opacity(breathe ? 1 : 0.75)
            RadialGradient(colors: [Theme.purple.opacity(0.28), .clear], center: UnitPoint(x: 0.9, y: 0.2), startRadius: 0, endRadius: 220)
            RadialGradient(colors: [Theme.planBlue.opacity(0.26), .clear], center: UnitPoint(x: 0.1, y: 0.85), startRadius: 0, endRadius: 220)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                     .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        // Still: it used to breathe on a never-ending animation, which kept the page from ever
        // resting, so the ⋯ menu often missed its first tap. The card's own drift is the motion.
    }
}

/// The piece rises into place with a little spring when the page opens.
private struct Entrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.9)
            .offset(y: shown || reduceMotion ? 0 : 24)
            .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) { shown = true } }
            .onReplay {
                guard !reduceMotion else { return }
                shown = false
                withAnimation(.spring(response: 0.6, dampingFraction: 0.75).delay(0.05)) { shown = true }
            }
    }
}

/// A small piece that pops in after a delay.
private struct PopIn: ViewModifier {
    var delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.7)
            .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(delay)) { shown = true } }
            .onReplay {
                guard !reduceMotion else { return }
                shown = false
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(delay)) { shown = true }
            }
    }
}


private struct CardPageInSheetKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A card page shown in a sheet with its own Done: the ⋯ menu moves to the left.
    var cardPageInSheet: Bool {
        get { self[CardPageInSheetKey.self] }
        set { self[CardPageInSheetKey.self] = newValue }
    }
}
