import ImageIO
import SwiftUI

/// A product's picture, fading in once it has downloaded, or the website's lime line-art
/// silhouette when there is none.
struct ProductImage: View {
    var product: Product?
    var cornerRadius: CGFloat = 8
    /// Show the type and set under the silhouette (large tiles).
    var caption = false
    /// Big on screen (the card page): ask for the catalog's large picture, falling back to the
    /// usual one, and trim the faint edge some scans have.
    var large = false
    /// Zooms the picture a little inside its rounded frame, trimming the thin white border some
    /// catalog thumbnails have around the card (it showed on the set page's grid).
    var trim: CGFloat = 1
    /// Set on the card page so everything there, slabs included, asks for the biggest picture.
    @Environment(\.largeProductImages) private var pageLarge
    @Environment(\.quietPlaceholder) private var quietPlaceholder

    var body: some View {
        // The biggest version first, then each smaller one, then the usual picture.
        let bigs = (large || pageLarge) ? (product?.largeImageURLs ?? []) : []
        // A product with no picture of its own but a TCGplayer ID uses TCGplayer's picture: a
        // small one for thumbnails, the full one only if that small size isn't there.
        let usual = product?.imageURL ?? product?.smallTCGplayerURL
        let missingOwn = product?.imageURL == nil
        // Last tries when a picture won't load: the catalog's own (when another photo stood in
        // for it) and TCGplayer's.
        let backups: [URL] = [product?.originalImageUrl.flatMap(URL.init(string:)), product?.smallTCGplayerURL].compactMap { $0 }.filter { $0 != usual }
        let steps: [URL] = Array(bigs.dropFirst()) + (bigs.isEmpty ? [] : [usual].compactMap { $0 })
            + (bigs.isEmpty && missingOwn ? [product?.largeImageURL].compactMap { $0 } : []) + backups
        CachedImage(url: bigs.first ?? usual, fallback: steps.first, fallbacks: Array(steps.dropFirst())) { image in
            image.resizable().aspectRatio(contentMode: .fit)
                .scaleEffect(large ? max(1.015, trim) : trim)
        } placeholder: {
            if quietPlaceholder {
                // A small, faint picture mark on a dark tile, where the lime outline is too loud.
                ZStack {
                    Color.white.opacity(0.04)
                    Image(systemName: "photo").font(.system(size: 20, weight: .regular)).foregroundStyle(Color.white.opacity(0.22))
                }
            } else {
                Silhouette(product: product, showCaption: caption)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct QuietPlaceholderKey: EnvironmentKey { static let defaultValue = false }
private struct ImageFadesInKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Off for set artwork: it appears in place as it arrives, never fading or sliding in.
    var imageFadesIn: Bool {
        get { self[ImageFadesInKey.self] }
        set { self[ImageFadesInKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Missing pictures show a small faint mark instead of the lime line-art outline.
    var quietPlaceholder: Bool {
        get { self[QuietPlaceholderKey.self] }
        set { self[QuietPlaceholderKey.self] = newValue }
    }
}

/// A remote picture that's downloaded once and kept in memory. Unlike AsyncImage it shows a
/// picture it already has immediately, so it survives views that redraw every frame (the
/// floating fan, the ticker, the holo card) instead of restarting its download each time.
/// While downloading it leaves the space empty and fades the picture in when it arrives; the
/// placeholder only shows when there's no picture or it couldn't be downloaded.
/// True once a picture inside has loaded. Shine, glare and foil layers read it so they never show
/// over an empty frame before the card's art arrives.
/// Its value is the loaded picture's shape (width ÷ height), so the layer covers just the
/// picture: a wide card shown in a tall frame gets a wide shine, not one over the empty frame.
struct ArtLoadedKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = value ?? nextValue() }
}

extension View {
    /// Lays `overlay` over this view only once a picture inside it has loaded, sized to the
    /// picture as it's shown (fitted inside the frame).
    func overlayOnceArtLoads<V: View>(@ViewBuilder _ overlay: @escaping () -> V) -> some View {
        overlayPreferenceValue(ArtLoadedKey.self) { aspect in
            if let aspect, aspect > 1 {
                // Only a wide picture is measured (most cards are tall: no extra layout for them).
                GeometryReader { geo in
                    let frame = geo.size.width / max(geo.size.height, 1)
                    if aspect > 1, frame < 1 {
                        // A wide card in a tall frame: the layer covers just the picture, fitted
                        // full width and centred (a slab or a tall card keeps the whole frame).
                        overlay()
                            .frame(width: geo.size.width, height: geo.size.width / aspect)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    } else {
                        overlay().frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            } else if aspect != nil {
                overlay()
            }
        }
    }
}

struct CachedImage<Content: View, Placeholder: View>: View {
    var url: URL?
    /// Tried when `url` can't be loaded (e.g. a large version that doesn't exist).
    var fallback: URL? = nil
    /// Tried after `fallback`, in turn.
    var fallbacks: [URL] = []
    @ViewBuilder var content: (Image) -> Content
    @Environment(\.imageFadesIn) private var fadesIn
    @ViewBuilder var placeholder: () -> Placeholder
    /// Long lists set this (`.imageMaxPixel(…)`) so pictures are shrunk to thumbnail size off the
    /// main thread instead of decoding full-size photos while you scroll.
    @Environment(\.imageMaxPixel) private var envMaxPixel
    /// Speed tests can turn thumbnails off to measure what they cost.
    private var maxPixel: CGFloat? { Demo.perfNoThumbnails ? nil : envMaxPixel }
    @State private var image: UIImage?
    /// The address `image` was loaded from. A view handed a new address (the same view showing
    /// a different card) must not keep showing the old picture.
    @State private var imageURL: URL?
    @State private var failed = false

    init(url: URL?, fallback: URL? = nil, fallbacks: [URL] = [], @ViewBuilder content: @escaping (Image) -> Content, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.fallback = fallback
        self.fallbacks = fallbacks
        self.content = content
        self.placeholder = placeholder
        _image = State(initialValue: url.flatMap { ImageCache.shared.cached($0) })
        _imageURL = State(initialValue: url)
    }

    var body: some View {
        ZStack {
            // While a large version loads, show any copy of the usual picture already here.
            if let image = (imageURL == url ? image : nil) ?? url.flatMap({ ImageCache.shared.cached($0, maxPixel: maxPixel) ?? ImageCache.shared.cached($0) })
                ?? ([fallback].compactMap { $0 } + fallbacks).lazy.compactMap({ ImageCache.shared.anyCached($0) }).first {
                content(Image(uiImage: image)).transition(fadesIn ? .opacity : .identity)
                    // Tells a shine or foil layer over it that the picture is here (see ArtLoadedKey).
                    .preference(key: ArtLoadedKey.self, value: image.size.height > 0 ? image.size.width / image.size.height : 0.716)
            } else if url == nil || failed {
                placeholder()
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            if imageURL != url {
                image = nil
                imageURL = url
                failed = false
            }
            guard let url, image == nil, ImageCache.shared.cached(url, maxPixel: maxPixel) == nil, ImageCache.shared.cached(url) == nil else { return }
            failed = false
            // A thumbnail that can't be made (some pictures don't shrink cleanly) falls back to the
            // full-size picture, as Collection shows it, instead of leaving the space empty.
            var loaded = await ImageCache.shared.load(url, maxPixel: maxPixel)
            if loaded == nil, maxPixel != nil { loaded = await ImageCache.shared.load(url) }
            for next in [fallback].compactMap({ $0 }) + fallbacks where loaded == nil {
                loaded = await ImageCache.shared.load(next, maxPixel: maxPixel)
            }
            #if DEBUG
            // The card page's picture (the only one with fallbacks): which file and how big, in
            // Xcode's console, so a soft card can be traced to its source.
            if fallback != nil, let loaded {
                print("[Card picture] \(Int(loaded.size.width * loaded.scale))×\(Int(loaded.size.height * loaded.scale)) px")
            }
            #endif
            // Handed another address while this one loaded: leave it to that load. A picture that
            // arrives for this address is always shown, even if this wait was called off on the
            // way (a grid pauses tiles as it lays out and scrolls): dropping it left tiles empty
            // until they were scrolled away and back.
            guard imageURL == url else { return }
            if let loaded {
                if fadesIn {
                    withAnimation(.easeOut(duration: 0.3)) { image = loaded }
                } else {
                    // Set art: appears in place, with no animation at all.
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { image = loaded }
                }
            } else {
                failed = true
            }
        }
    }
}

/// Downloads each picture once (sharing one download between everything asking for it) and
/// keeps them in memory.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()

    init() {
        memory.countLimit = 400
        // Also capped by size (a card page's picture alone is a few MB once decoded), so the
        // phone isn't pushed into memory warnings that throw everything out.
        memory.totalCostLimit = 150 * 1024 * 1024
    }

    /// Thumbnails are cached apart from full-size pictures.
    private func key(_ url: URL, _ maxPixel: CGFloat?) -> URL {
        guard let maxPixel else { return url }
        return URL(string: url.absoluteString + "#px\(Int(maxPixel))") ?? url
    }

    func cached(_ url: URL, maxPixel: CGFloat? = nil) -> UIImage? { memory.object(forKey: key(url, maxPixel) as NSURL) }

    /// Any size of this picture already in memory: full size, or a thumbnail the app's lists use.
    func anyCached(_ url: URL) -> UIImage? {
        for px in [nil, 720, 600, 400, 360] as [CGFloat?] { if let hit = cached(url, maxPixel: px) { return hit } }
        return nil
    }

    /// A picture once downloaded is used from the phone's storage from then on, without asking the
    /// server again (card and set pictures don't change; checking each one on every launch made
    /// pages fill in slowly).
    static func request(_ url: URL) -> URLRequest {
        // 12 seconds: a picture that hangs gives its place in line to the next one sooner.
        URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
    }

    /// At most this many downloads at once. A page of set tiles asks for 40 or so pictures at
    /// once; sent all together, the last ones waited in line so long they timed out and those
    /// tiles stayed empty. Waiting here, a download's clock starts only when it's sent.
    private static let gate = DownloadGate(limit: 10)

    /// A picture's bytes: from the phone's storage when it's there, else downloaded (in turn, see
    /// `gate`), tried up to three times. Nil only when every try failed or it isn't a picture.
    static func download(_ url: URL) async -> Data? {
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 800_000_000) }
            await gate.enter()
            let result = try? await URLSession.shared.data(for: request(url))
            await gate.leave()
            if let (data, response) = result {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                if (200..<300).contains(status), !data.isEmpty { return data }
                // Not found or refused: trying again won't help.
                if (400..<500).contains(status) { return nil }
            }
        }
        return nil
    }

    func load(_ url: URL, maxPixel: CGFloat? = nil) async -> UIImage? {
        let cacheKey = key(url, maxPixel)
        if let hit = memory.object(forKey: cacheKey as NSURL) { return hit }
        lock.lock()
        let task: Task<UIImage?, Never>
        if let running = inFlight[cacheKey] {
            task = running
        } else {
            task = Task.detached(priority: .userInitiated) {
                if let maxPixel {
                    // Read the file and decode it straight to thumbnail size (ImageIO), never full size.
                    let data: Data?
                    if url.isFileURL { data = try? Data(contentsOf: url) } else { data = await ImageCache.download(url) }
                    return data.flatMap { ImageCache.downsample($0, maxPixel: maxPixel) }
                }
                if url.isFileURL { return UIImage(contentsOfFile: url.path) }
                guard let data = await ImageCache.download(url) else { return nil }
                // Decode here, off the main thread, so scrolling a grid of new pictures stays smooth.
                return await UIImage(data: data)?.byPreparingForDisplay() ?? UIImage(data: data)
            }
            inFlight[cacheKey] = task
        }
        lock.unlock()
        let image = await task.value
        lock.lock()
        inFlight[cacheKey] = nil
        lock.unlock()
        if let image {
            let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            memory.setObject(image, forKey: cacheKey as NSURL, cost: cost)
        }
        return image
    }

    /// Decode just a thumbnail: no full-size bitmap is ever made, and it comes out ready to draw.
    static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        // ImageIO's thumbnailer first: clean edges, and no full-size bitmap is ever made.
        if let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) { return UIImage(cgImage: cg) }
        }
        // A picture ImageIO can't thumbnail: decode it and scale it down to whole pixels (a
        // fractional size left a faint light line around cards).
        guard let full = UIImage(data: data), full.size.width > 0, full.size.height > 0 else { return nil }
        let w = full.size.width * full.scale, h = full.size.height * full.scale
        guard max(w, h) > maxPixel else { return full.preparingForDisplay() ?? full }
        let ratio = maxPixel / max(w, h)
        let size = CGSize(width: (w * ratio).rounded(), height: (h * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

private struct LargeProductImagesKey: EnvironmentKey {
    static let defaultValue = false
}

private struct ImageMaxPixelKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// Product pictures below ask for the catalog's biggest version (the card page).
    var largeProductImages: Bool {
        get { self[LargeProductImagesKey.self] }
        set { self[LargeProductImagesKey.self] = newValue }
    }

    /// Pictures below are decoded at most this many pixels on their long side (nil: full size).
    var imageMaxPixel: CGFloat? {
        get { self[ImageMaxPixelKey.self] }
        set { self[ImageMaxPixelKey.self] = newValue }
    }
}

extension View {
    /// Decode the pictures in this view as thumbnails (for long, scrolling lists).
    func imageMaxPixel(_ pixels: CGFloat) -> some View { environment(\.imageMaxPixel, pixels) }
}

/// A holding's artwork: graded copies sit in a slab with their label, single cards stand bare,
/// and sealed products sit inside a dark rounded well that fills the space they're given (a
/// card-shaped space makes a card-shaped well), like the website.
struct HoldingArt: View {
    var product: Product?
    var identity: HoldingIdentity?
    var cornerRadius: CGFloat = 14
    var caption = true
    @Environment(GradingStore.self) private var grading: GradingStore?

    var body: some View {
        if let id = identity, id.isGraded, let company = id.gradeCompany, let grade = id.grade {
            // Wearing the bumper chosen for it, if any, with its cert and Pristine mark (shared with the website).
            Slab(
                product: product, company: company, grade: grade,
                bumper: Bumper.byId(grading?.bumpers[id.key]),
                cert: grading?.certs[id.key],
                pristine: grading?.pristine.contains(id.key) ?? false
            )
        } else if product?.isSealed == false, product?.imageURL != nil {
            ProductImage(product: product, cornerRadius: cornerRadius, caption: caption)
        } else {
            SealedWell(product: product, cornerRadius: cornerRadius, caption: caption)
        }
    }
}

/// A sealed product (or anything without a card picture) inside the website's image well.
struct SealedWell: View {
    var product: Product?
    var cornerRadius: CGFloat = 14
    var caption = true

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = max(cornerRadius, side * 0.12)
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.well)
                ProductImage(product: product, cornerRadius: 3, caption: caption)
                    .padding(side * 0.14)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// A small tinted label for a condition or grade.
struct Tag: View {
    var text: String
    var tint: Color = Theme.muted

    var body: some View {
        Text(text)
            .font(.geist(11, .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.16), in: Capsule())
    }
}

/// A compact row: picture, name, a detail line, and a figure on the right.
struct MiniRow: View {
    var holding: HoldingView
    var trailing: String
    var tint: Color

    var body: some View {
        HStack(spacing: 12) {
            HoldingArt(product: holding.product, identity: holding.identity, cornerRadius: 6, caption: false).frame(width: 36, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(holding.product?.name ?? "Unknown").font(.geist(15, .medium)).lineLimit(1)
                Text([holding.label, holding.product?.setName].compactMap { $0 }.joined(separator: " · ")).font(.geist(13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer()
            Text(trailing).font(.geist(15, .semibold)).monospacedDigit().foregroundStyle(tint)
        }
        .contentShape(Rectangle())
    }
}

/// Lets a fixed number of downloads run at once; the rest wait their turn, first come first served.
actor DownloadGate {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func enter() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func leave() {
        if waiting.isEmpty {
            running -= 1
        } else {
            // Hand this place straight to the next in line.
            waiting.removeFirst().resume()
        }
    }
}
