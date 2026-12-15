import Foundation
import SwiftUI

/// App state: sign-in, library browsing, and the one game being played.
@MainActor
final class AppModel: ObservableObject {
    enum Screen { case signIn, library, playing }
    enum Tab: String, CaseIterable {
        case home = "Home", platforms = "Platforms", collections = "Collections", search = "Search"
        var icon: String {
            switch self {
            case .home: "house"
            case .platforms: "gamecontroller"
            case .collections: "bookmark"
            case .search: "magnifyingglass"
            }
        }
    }
    enum Route: Hashable {
        case platform(RommClient.Platform), game(RommClient.Rom), collection(RommClient.Collection)
    }

    @Published var screen: Screen = .signIn
    @Published var tab: Tab = .home { didSet { if tab != oldValue { path = [] } } }
    @Published var path: [Route] = []
    @Published var serverText: String = UserDefaults.standard.string(forKey: "server") ?? ""
    @Published var pairing: RommClient.DeviceInit?
    @Published var error: String?
    @Published var user: RommClient.User?
    @Published var platforms: [RommClient.Platform] = []
    @Published var romsByPlatform: [Int: [RommClient.Rom]] = [:]
    @Published var recent: [RommClient.Rom] = []
    @Published var recommended: [RommClient.Recommendation] = []
    @Published var recentlyAdded: [RommClient.Rom] = []
    @Published var randomPick: RommClient.Rom?
    @Published var stats: RommClient.Stats?
    @Published var collections: [RommClient.Collection] = []
    @Published var collectionRoms: [Int: [RommClient.Rom]] = [:]
    @Published var searchText = ""
    @Published var searchResults: [RommClient.Rom] = []
    @Published var searching = false
    /// RomM's BackgroundArt: the view's art (a game's cover on its page), overridden while a card is hovered.
    @Published var viewArt: URL?
    @Published var hoverArt: URL?
    private var hoverWork: DispatchWorkItem?
    private var searchTask: Task<Void, Never>?
    @Published var loading = false
    /// Emulator label per platform slug, from RomM's streaming config (e.g. "wii" → "Dolphin").
    @Published var emulators: [String: String] = [:]
    @Published var player: PlayerSession?
    /// The connected controller's name, or nil when none is connected.
    @Published var controllerName: String?
    /// Shown briefly when a controller connects or a game starts.
    @Published var controllerToast: String?

    let input = GamepadInput()
    /// Controller browsing of the library on Mac, iPhone and iPad.
    let pad = PadNavigator()
    private var toastTask: Task<Void, Never>?
    private(set) var client: RommClient?
    private var pairingTask: Task<Void, Never>?

    init() {
        input.onControllerChange = { [weak self] name in
            Task { @MainActor in
                guard let self else { return }
                self.controllerName = name
                self.showToast(name.map { "\($0) connected" } ?? "Controller disconnected")
            }
        }
        input.onMenuInput = { [weak self] action in
            Task { @MainActor in self?.player?.handleMenu(action) }
        }
        #if !os(tvOS)
        input.onBrowseInput = { [weak self] now, before in
            Task { @MainActor in self?.pad.handle(now, before) }
        }
        #endif
        input.start()
        if let url = URL(string: serverText), let token = TokenStore.load(server: url) {
            client = RommClient(baseURL: url, accessToken: token)
            screen = .library
            Task { await loadLibrary() }
        }
    }

    // MARK: Sign-in

    func beginSignIn() {
        error = nil
        guard let url = URL(string: serverText.trimmingCharacters(in: .whitespaces)), url.scheme != nil else {
            error = "Enter the full RomM address, like https://romm.example.com"
            return
        }
        UserDefaults.standard.set(url.absoluteString, forKey: "server")
        let client = RommClient(baseURL: url)
        self.client = client
        pairingTask?.cancel()
        pairingTask = Task {
            do {
                let start = try await client.startDeviceSignIn(deviceID: TokenStore.deviceID,
                                                               name: Platform.deviceName)
                pairing = start
                let deadline = Date().addingTimeInterval(TimeInterval(start.expires_in))
                while Date() < deadline, !Task.isCancelled {
                    try await Task.sleep(nanoseconds: UInt64(max(start.interval, 2)) * 1_000_000_000)
                    do {
                        let token = try await client.pollDeviceToken(deviceCode: start.device_code)
                        client.accessToken = token.access_token
                        TokenStore.save(token.access_token, server: url)
                        pairing = nil
                        screen = .library
                        await loadLibrary()
                        return
                    } catch RommClient.APIError.pending {
                        continue
                    }
                }
                if !Task.isCancelled { error = "The sign-in code expired. Try again."; pairing = nil }
            } catch {
                self.error = error.localizedDescription
                pairing = nil
            }
        }
    }

    func cancelSignIn() {
        pairingTask?.cancel()
        pairing = nil
    }

    func approvalURL() -> URL? {
        guard let pairing, let client else { return nil }
        return client.url(forPath: pairing.verification_path_complete)
    }

    func signOut() {
        if let url = client?.baseURL { TokenStore.delete(server: url) }
        client = nil
        user = nil
        platforms = []
        romsByPlatform = [:]
        recent = []
        recommended = []
        recentlyAdded = []
        randomPick = nil
        stats = nil
        collections = []
        path = []
        screen = .signIn
    }

    // MARK: Library

    func loadLibrary() async {
        guard let client else { return }
        loading = true
        defer { loading = false }
        await PlayerSession.releaseLeftover(client: client)
        do {
            async let me = client.me()
            let config = try await client.streamingConfig()
            var labels: [String: String] = [:]
            for c in config.containers where labels[c.platform] == nil { labels[c.platform] = c.label }
            emulators = labels
            let streamable = Set(config.containers.map(\.platform))
            platforms = try await client.platforms()
                .filter { streamable.contains($0.slug) && $0.rom_count > 0 }
                .sorted { $0.title < $1.title }
            user = try? await me
            let streamableIDs = Set(platforms.map(\.id))
            ImageCache.shared.token = client.accessToken
            ImageCache.shared.host = client.baseURL.host()
            async let recentReq = client.recentlyPlayed()
            async let recReq = client.recommendations()
            async let addedReq = client.recentlyAdded()
            async let statsReq = client.stats()
            async let collReq = client.collections()
            recent = ((try? await recentReq) ?? []).filter { streamableIDs.contains($0.platform_id) }
            recommended = ((try? await recReq) ?? []).filter { streamableIDs.contains($0.rom.platform_id) }
            recentlyAdded = ((try? await addedReq) ?? []).filter { streamableIDs.contains($0.platform_id) }
            stats = try? await statsReq
            collections = (try? await collReq) ?? []
            await shuffleRandomPick()
            for platform in platforms { await loadRoms(platform) }
            #if DEBUG
            // Development only: start a game by ROM id for testing.
            if let id = ProcessInfo.processInfo.environment["ROMCAST_AUTOPLAY"].flatMap(Int.init),
               let rom = romsByPlatform.values.joined().first(where: { $0.id == id }) { play(rom) }
            // Development only: open a page, e.g. game:16, platform:3, tab:search.
            if let route = ProcessInfo.processInfo.environment["ROMCAST_ROUTE"] {
                let parts = route.split(separator: ":").map(String.init)
                if parts.count == 2 {
                    switch parts[0] {
                    case "game": if let r = romsByPlatform.values.joined().first(where: { String($0.id) == parts[1] }) { open(.game(r)) }
                    case "platform": if let p = platforms.first(where: { String($0.id) == parts[1] }) { open(.platform(p)) }
                    case "tab": if let t = Tab.allCases.first(where: { $0.rawValue.lowercased() == parts[1] }) { tab = t }
                    default: break
                    }
                }
            }
            #endif
        } catch RommClient.APIError.http(401, _) {
            signOut()
            error = "Your sign-in expired. Sign in again."
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadRoms(_ platform: RommClient.Platform) async {
        guard let client else { return }
        do { romsByPlatform[platform.id] = try await client.roms(platformID: platform.id) }
        catch { self.error = error.localizedDescription }
    }

    func shuffleRandomPick() async {
        guard let client, !platforms.isEmpty else { return }
        randomPick = try? await client.randomRom(platformIDs: platforms.map(\.id))
    }

    func loadCollection(_ c: RommClient.Collection) async {
        guard let client else { return }
        let ids = Set(platforms.map(\.id))
        collectionRoms[c.id] = ((try? await client.collectionRoms(c.id)) ?? []).filter { ids.contains($0.platform_id) }
    }

    /// Searches as the user types, after a short pause.
    func runSearch() {
        searchTask?.cancel()
        let term = searchText.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty, let client else { searchResults = []; searching = false; return }
        searching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let ids = Set(platforms.map(\.id))
            let found = ((try? await client.search(term)) ?? []).filter { ids.contains($0.platform_id) }
            guard !Task.isCancelled else { return }
            searchResults = found
            searching = false
        }
    }

    /// The newest screenshot for a game, else its cover.
    func screenshotURL(_ rom: RommClient.Rom) -> URL? {
        if let path = rom.screenshot_path ?? rom.merged_screenshots?.first, !path.isEmpty {
            return client?.url(forPath: path)
        }
        return coverURL(rom)
    }

    func platform(for rom: RommClient.Rom) -> RommClient.Platform? {
        platforms.first { $0.id == rom.platform_id }
    }

    func coverURL(_ rom: RommClient.Rom, large: Bool = true) -> URL? {
        let path = large ? (rom.path_cover_large ?? rom.path_cover_small) : (rom.path_cover_small ?? rom.path_cover_large)
        guard let path, !path.isEmpty else { return nil }
        return client?.url(forPath: path)
    }

    /// RomM's own platform artwork, served by the RomM web app.
    func platformIconURL(_ slug: String) -> URL? {
        client?.url(forPath: "/assets/platforms/\(slug).svg")
    }


    /// RomM's default background: its animated purple art.
    var defaultArt: URL? { client?.url(forPath: "/assets/auth_background.svg") ?? (serverText.isEmpty ? nil : URL(string: serverText + "/assets/auth_background.svg")) }
    var backgroundArt: URL? { hoverArt ?? viewArt ?? defaultArt }

    /// Previews a card's cover behind the page after RomM's 80 ms dwell.
    func hoverCard(_ url: URL?, _ on: Bool) {
        hoverWork?.cancel()
        guard on else { hoverArt = nil; return }
        let work = DispatchWorkItem { [weak self] in self?.hoverArt = url }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    func open(_ route: Route) { hoverCard(nil, false); path.append(route) }
    func back() { hoverCard(nil, false); if !path.isEmpty { path.removeLast() } }

    func showToast(_ text: String) {
        controllerToast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { controllerToast = nil }
        }
    }

    // MARK: Playing

    func play(_ rom: RommClient.Rom) {
        guard let client, player == nil else { return }
        let session = PlayerSession(client: client, rom: rom, input: input)
        session.onEnded = { [weak self] message in
            Task { @MainActor in
                guard let self else { return }
                self.player = nil
                self.screen = .library
                // A game that ends on its own just returns to the library with a short notice.
                if let message { self.showToast(message) }
                if let fresh = try? await client.recentlyPlayed() {
                    let ids = Set(self.platforms.map(\.id))
                    self.recent = fresh.filter { ids.contains($0.platform_id) }
                }
            }
        }
        player = session
        screen = .playing
        showToast(controllerName.map { "\($0) connected" } ?? "No controller connected")
        session.start()
    }

    /// Saves and releases a running game before the app quits.
    func prepareToQuit() async {
        guard let player else { return }
        await player.exitAndWait()
    }
}
