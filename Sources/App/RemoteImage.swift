import SwiftUI

/// Loads images from the RomM server, including SVG platform icons, with an in-memory cache.
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    /// Sent with requests to RomM's /api (user screenshots need it); public /assets don't.
    var token: String?
    var host: String?
    private let cache = NSCache<NSURL, PlatformImage>()
    private var inflight: [URL: Task<PlatformImage?, Never>] = [:]

    func image(for url: URL) async -> PlatformImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        if let running = inflight[url] { return await running.value }
        let task = Task<PlatformImage?, Never> {
            var request = URLRequest(url: url)
            if let token = self.token, url.host() == self.host, url.path().hasPrefix("/api/") {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            guard let (data, resp) = try? await URLSession.shared.data(for: request),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return Platform.image(from: data)
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: PlatformImage?

    var body: some View {
        ZStack {
            if let image {
                Image(platformImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .animation(RTheme.motionMed, value: image != nil)
        .task(id: url) {
            image = nil
            if let url { image = await ImageCache.shared.image(for: url) }
        }
    }
}

/// An image at a fixed height whose width follows the image's own shape, like RomM's cards.
struct NaturalImage<Placeholder: View>: View {
    let url: URL?
    let height: CGFloat
    var defaultAspect: CGFloat = 0.6667
    var minAspect: CGFloat = 0.5
    var maxAspect: CGFloat = 2.0
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: PlatformImage?

    var body: some View {
        let aspect = image.map { min(max($0.size.width / max($0.size.height, 1), minAspect), maxAspect) } ?? defaultAspect
        ZStack {
            if let image {
                Image(platformImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            } else {
                placeholder()
            }
        }
        .frame(width: height * aspect, height: height)
        .clipped()
        .animation(RTheme.motionMed, value: image != nil)
        .task(id: url) {
            image = nil
            if let url { image = await ImageCache.shared.image(for: url) }
        }
    }
}

/// RomM's cover placeholder: the cover-placeholder gradient with the game's name.
struct CoverPlaceholder: View {
    let title: String

    var body: some View {
        ZStack {
            LinearGradient(colors: [RTheme.coverPlaceholderBright, RTheme.coverPlaceholder],
                           startPoint: .top, endPoint: .bottom)
            VStack(spacing: px(8)) {
                Image(systemName: "gamecontroller").font(.system(size: px(26))).foregroundStyle(RTheme.fgFaint)
                Text(title).font(.system(size: RTheme.fontSm, weight: .medium)).foregroundStyle(RTheme.fgMuted)
                    .multilineTextAlignment(.center).lineLimit(3).padding(.horizontal, px(10))
            }
        }
    }
}
