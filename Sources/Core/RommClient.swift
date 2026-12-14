import Foundation

/// Talks to RomM's REST API: device-code sign-in, library, and streaming sessions.
final class RommClient {
    let baseURL: URL
    var accessToken: String?

    init(baseURL: URL, accessToken: String? = nil) {
        self.baseURL = baseURL
        self.accessToken = accessToken
    }

    enum APIError: LocalizedError {
        case http(Int, String)
        case pending
        case busy(String)

        var errorDescription: String? {
            switch self {
            case .http(let code, let body): return "Server returned \(code): \(body.prefix(300))"
            case .pending: return "Waiting for approval"
            case .busy(let message): return message
            }
        }
    }

    /// Scopes the app asks for: read the library and run streaming sessions.
    static let scopes = ["me.read", "roms.read", "platforms.read", "assets.read",
                         "roms.user.read", "roms.user.write", "collections.read", "firmware.read"]

    // MARK: Device-code sign-in

    struct DeviceInit: Decodable {
        let device_code: String
        let user_code: String
        let verification_path: String
        let verification_path_complete: String
        let expires_in: Int
        let interval: Int
    }

    struct DeviceToken: Decodable {
        let access_token: String
        let expires_at: String?
    }

    func startDeviceSignIn(deviceID: String, name: String) async throws -> DeviceInit {
        let body: [String: Any] = [
            "client_device_identifier": deviceID,
            "name": name,
            "client": "RomMCast",
            "platform": "macOS",
            "client_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
            "requested_scopes": Self.scopes,
        ]
        return try await send("POST", "/api/auth/device/init", json: body, auth: false)
    }

    /// Returns the token once the user approves; throws `.pending` until then.
    func pollDeviceToken(deviceCode: String) async throws -> DeviceToken {
        do {
            return try await send("POST", "/api/auth/device/token", json: ["device_code": deviceCode], auth: false)
        } catch APIError.http(let code, let body) where code == 400 || code == 428 {
            if body.contains("expired") || body.contains("denied") { throw APIError.http(code, body) }
            throw APIError.pending
        }
    }

    // MARK: Library

    struct Platform: Decodable, Identifiable, Hashable {
        let id: Int
        let slug: String
        let name: String
        let display_name: String?
        let rom_count: Int
        var title: String { display_name ?? name }
    }

    struct Rom: Decodable, Identifiable, Hashable {
        struct Metadatum: Decodable, Hashable {
            let genres: [String]?
            let first_release_date: Double?
            let average_rating: Double?
            let player_count: String?
            let companies: [String]?
        }
        let id: Int
        let name: String?
        let fs_name: String
        let platform_id: Int
        let platform_slug: String
        let platform_display_name: String?
        let summary: String?
        let path_cover_small: String?
        let path_cover_large: String?
        let metadatum: Metadatum?
        let regions: [String]?
        let languages: [String]?
        /// The newest user screenshot, or the first metadata screenshot.
        let screenshot_path: String?
        let merged_screenshots: [String]?
        let created_at: String?
        var title: String { name ?? fs_name }
        var releaseYear: Int? {
            guard let ms = metadatum?.first_release_date else { return nil }
            return Calendar.current.component(.year, from: Date(timeIntervalSince1970: ms / 1000))
        }
    }

    struct User: Decodable {
        let id: Int
        let username: String
        let avatar_path: String?
    }

    private struct RomPage: Decodable { let items: [Rom]; let total: Int? }

    struct StreamingConfig: Decodable {
        struct Container: Decodable { let platform: String; let label: String; let emulator: String }
        let enabled: Bool
        let containers: [Container]
    }

    func me() async throws -> User { try await send("GET", "/api/users/me") }

    struct Stats: Decodable { let PLATFORMS: Int; let ROMS: Int; let SAVES: Int?; let STATES: Int?; let SCREENSHOTS: Int? }
    func stats() async throws -> Stats { try await send("GET", "/api/stats") }

    struct Recommendation: Decodable, Hashable {
        struct Reason: Decodable, Hashable { let facet: String; let value: String }
        let rom: Rom
        let score: Double?
        let reasons: [Reason]?
        let seed_rom_id: Int?
        let seed_rom_name: String?
    }
    func recommendations(limit: Int = 12) async throws -> [Recommendation] {
        try await send("GET", "/api/recommendations", query: [URLQueryItem(name: "limit", value: String(limit))])
    }

    func randomRom(platformIDs: [Int]) async throws -> Rom {
        try await send("GET", "/api/roms/random", query: platformIDs.map { URLQueryItem(name: "platform_ids", value: String($0)) })
    }

    func recentlyAdded(limit: Int = 20) async throws -> [Rom] {
        let page: RomPage = try await send("GET", "/api/roms", query: [
            URLQueryItem(name: "order_by", value: "created_at"),
            URLQueryItem(name: "order_dir", value: "desc"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
        return page.items
    }

    func search(_ term: String, limit: Int = 60) async throws -> [Rom] {
        let page: RomPage = try await send("GET", "/api/roms", query: [
            URLQueryItem(name: "search_term", value: term),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
        return page.items
    }

    struct Collection: Decodable, Identifiable, Hashable {
        let id: Int
        let name: String
        let description: String?
        let rom_count: Int?
        let is_favorite: Bool?
        let path_cover_small: String?
        let path_cover_large: String?
    }
    func collections() async throws -> [Collection] { try await send("GET", "/api/collections") }

    func collectionRoms(_ id: Int) async throws -> [Rom] {
        let page: RomPage = try await send("GET", "/api/roms", query: [
            URLQueryItem(name: "collection_id", value: String(id)), URLQueryItem(name: "limit", value: "500"),
        ])
        return page.items
    }

    /// Games most recently played, newest first.
    func recentlyPlayed(limit: Int = 20) async throws -> [Rom] {
        let page: RomPage = try await send("GET", "/api/roms", query: [
            URLQueryItem(name: "last_played", value: "true"),
            URLQueryItem(name: "order_by", value: "last_played"),
            URLQueryItem(name: "order_dir", value: "desc"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
        return page.items
    }
    func platforms() async throws -> [Platform] { try await send("GET", "/api/platforms") }
    func streamingConfig() async throws -> StreamingConfig { try await send("GET", "/api/streaming/config") }

    func roms(platformID: Int) async throws -> [Rom] {
        let page: RomPage = try await send("GET", "/api/roms", query: [
            URLQueryItem(name: "platform_ids", value: String(platformID)),
            URLQueryItem(name: "limit", value: "1000"),
            URLQueryItem(name: "order_by", value: "name"),
            URLQueryItem(name: "order_dir", value: "asc"),
        ])
        return page.items
    }

    /// Resolves a server path such as a cover's `/assets/…/big.png?ts=2026-09-20 03:20:41`;
    /// RomM's paths can contain spaces, which must be encoded.
    func url(forPath path: String) -> URL? {
        let encoded = path.replacingOccurrences(of: " ", with: "%20")
        return URL(string: encoded, relativeTo: baseURL)?.absoluteURL
    }

    // MARK: Streaming sessions

    struct LaunchingSession: Codable {
        let platform: String
        let container: String
        let label: String
        let rom_name: String
        let claimed_at: String
    }

    struct SessionStatus: Decodable {
        struct Termination: Decodable { let reason: String?; let message: String? }
        let status: String
        let platform: String
        let host: String?
        let extraction_phase: String?
        let termination: Termination?
    }

    func claimSession(romID: Int) async throws -> LaunchingSession {
        do {
            return try await send("POST", "/api/streaming/sessions", json: ["rom_id": romID, "multiplayer": false])
        } catch APIError.http(409, let body) {
            throw APIError.busy("Every streaming container is busy. \(body.prefix(200))")
        }
    }

    func status(platform: String, claimedAt: String) async throws -> SessionStatus {
        try await send("GET", "/api/streaming/sessions/\(platform)/status",
                       query: [URLQueryItem(name: "claimed_at", value: claimedAt)])
    }

    @discardableResult
    func heartbeat(_ s: LaunchingSession) async throws -> SessionStatus {
        try await send("POST", "/api/streaming/sessions/\(s.platform)/heartbeat", query: sessionQuery(s))
    }

    func saveAndExit(_ s: LaunchingSession) async throws {
        let _: [String: AnyDecodable] = try await send("POST", "/api/streaming/sessions/\(s.platform)/save-and-exit",
                                                         query: sessionQuery(s), json: ["wait": true])
    }

    private func sessionQuery(_ s: LaunchingSession) -> [URLQueryItem] {
        [URLQueryItem(name: "container", value: s.container), URLQueryItem(name: "claimed_at", value: s.claimed_at)]
    }

    // MARK: Plumbing

    private func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [],
                                    json: Any? = nil, auth: Bool = true) async throws -> T {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query
            // URLComponents leaves "+" as is, which servers read as a space; claimed_at timestamps contain "+00:00".
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if auth, let token = accessToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Decodes any JSON value; used where the app ignores a response's shape.
struct AnyDecodable: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { return }
        if (try? c.decode(Bool.self)) != nil { return }
        if (try? c.decode(Double.self)) != nil { return }
        if (try? c.decode(String.self)) != nil { return }
        if (try? c.decode([AnyDecodable].self)) != nil { return }
        _ = try? c.decode([String: AnyDecodable].self)
    }
}
