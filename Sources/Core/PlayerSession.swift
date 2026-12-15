import Foundation

/// Runs one game: claims a RomM session, waits for the container, streams it, and exits cleanly.
@MainActor
final class PlayerSession: ObservableObject {
    @Published var status = "Starting…"
    @Published var showingVideo = false
    /// True while Save and Exit waits for RomM to save and release the game.
    @Published var saving = false
    /// The pause menu; while it's open the controller drives the menu, not the game.
    @Published var menuOpen = false { didSet { input.menuOpen = menuOpen; if menuOpen { menuSelection = 0 } } }
    /// 0 Resume, 1 Save and Exit.
    @Published var menuSelection = 0

    let rom: RommClient.Rom
    let video = VideoRenderer()
    var onEnded: ((String?) -> Void)?

    private let client: RommClient
    private var launch: RommClient.LaunchingSession?
    private var connection: SelkiesConnection?
    /// Asks the server for one player slot per connected controller.
    private var room: RoomConnection?
    private var audio: AudioPlayer?
    private let input: GamepadInput
    private var heartbeatTask: Task<Void, Never>?
    private var runTask: Task<Void, Never>?
    private var ending = false

    // MARK: Leftover sessions

    private static let pendingKey = "pendingStreamingSession"

    /// Remembers a claimed session so it can be released even if the app is force-quit or crashes.
    private static func remember(_ launch: RommClient.LaunchingSession?) {
        if let launch, let data = try? JSONEncoder().encode(launch) {
            UserDefaults.standard.set(data, forKey: pendingKey)
        } else {
            UserDefaults.standard.removeObject(forKey: pendingKey)
        }
    }

    /// Saves and releases a session a previous run left claimed. Call at launch.
    static func releaseLeftover(client: RommClient) async {
        guard let data = UserDefaults.standard.data(forKey: pendingKey),
              let launch = try? JSONDecoder().decode(RommClient.LaunchingSession.self, from: data) else { return }
        NSLog("releasing leftover session on \(launch.platform) (\(launch.label))")
        do {
            try await client.saveAndExit(launch)
            remember(nil)
        } catch RommClient.APIError.http(let code, _) where (400..<500).contains(code) {
            remember(nil)   // already gone on the server
        } catch {
            NSLog("leftover release failed: \(error.localizedDescription)")
        }
    }

    init(client: RommClient, rom: RommClient.Rom, input: GamepadInput) {
        self.client = client
        self.rom = rom
        self.input = input
    }

    func start() {
        runTask = Task { await run() }
    }

    private func run() async {
        do {
            status = "Asking RomM for a streaming container…"
            let launch = try await client.claimSession(romID: rom.id)
            self.launch = launch
            Self.remember(launch)
            status = "Starting \(launch.rom_name) on \(launch.label)…"

            var host: String?
            for _ in 0..<180 where !Task.isCancelled {
                let s = try await client.status(platform: launch.platform, claimedAt: launch.claimed_at)
                if let t = s.termination {
                    throw RommClient.APIError.busy("The session ended: \(t.message ?? t.reason ?? s.status)")
                }
                if let phase = s.extraction_phase { status = "Preparing game (\(phase))…" }
                if let h = s.host, !h.isEmpty { host = h; break }
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard let host, let conn = SelkiesConnection.make(baseURL: client.baseURL, roomHost: host) else {
                throw RommClient.APIError.busy("The container never became ready.")
            }
            startHeartbeat(launch)
            connect(conn)
            joinRoom(host)
        } catch {
            finish(message: error.localizedDescription, release: launch != nil)
        }
    }

    private func connect(_ conn: SelkiesConnection) {
        connection = conn
        audio = AudioPlayer()
        video.onNeedKeyframe = { [weak conn] in conn?.requestKeyframe() }
        video.onFirstFrame = { [weak self] in Task { @MainActor in self?.showingVideo = true } }
        conn.onVideo = { [weak self] frame in
            DispatchQueue.main.async { self?.video.render(frame) }
        }
        conn.onAudio = { [weak self] packet in
            Task { @MainActor in self?.audio?.play(packet) }
        }
        conn.onStatus = { [weak self] text in Task { @MainActor in self?.status = text } }
        conn.onClose = { [weak self] text in
            Task { @MainActor in
                guard let self, !self.ending else { return }
                self.finish(message: text, release: true)
            }
        }
        conn.onGamepadSlots = { [weak self] slots in
            Task { @MainActor in self?.input.setSlots(slots) }
        }
        conn.onRumble = { [weak self] pad, strong, weak, ms in
            Task { @MainActor in self?.input.rumble(slot: pad, strong: strong, weak: weak, ms: ms) }
        }
        input.attach { [weak conn] text in conn?.send(text) }
        conn.start()
    }

    /// Each local controller gets its own player: take a gamepad slot per controller, up to four.
    private func joinRoom(_ host: String) {
        guard let room = RoomConnection.make(baseURL: client.baseURL, roomHost: host) else { return }
        self.room = room
        room.setControllerCount(input.controllerNames.count)
        input.onCountChange = { [weak room] count in room?.setControllerCount(count) }
        room.start()
    }

    private func leaveRoom() {
        input.onCountChange = nil
        room?.stop()
        room = nil
    }

    private func startHeartbeat(_ launch: RommClient.LaunchingSession) {
        heartbeatTask = Task { [client] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                do {
                    let s = try await client.heartbeat(launch)
                    if let t = s.termination {
                        await MainActor.run { self.finish(message: "Session ended: \(t.message ?? t.reason ?? "")", release: false) }
                        return
                    }
                } catch {
                    NSLog("heartbeat failed: \(error.localizedDescription)")
                }
            }
        }
    }

    func handleMenu(_ action: MenuInput) {
        guard !ending else { return }
        switch action {
        case .open: menuOpen = true
        case .back: menuOpen = false
        case .up: if menuOpen { menuSelection = 0 }
        case .down: if menuOpen { menuSelection = 1 }
        case .confirm:
            guard menuOpen else { return }
            if menuSelection == 0 { menuOpen = false } else { exit() }
        }
    }

    /// Saves and releases the container, then returns to the library.
    func exit() {
        finish(message: nil, release: true)
    }

    /// Saves and releases the container and waits for it, for use when the app quits.
    func exitAndWait() async {
        guard !ending else { return }
        ending = true
        runTask?.cancel()
        heartbeatTask?.cancel()
        input.menuOpen = false
        input.detach()
        leaveRoom()
        if let launch, (try? await client.saveAndExit(launch)) != nil { Self.remember(nil) }
        connection?.stop()
        audio?.stop()
    }

    private func finish(message: String?, release: Bool) {
        guard !ending else { return }
        ending = true
        status = "Saving and exiting…"
        menuOpen = false
        saving = release && launch != nil
        runTask?.cancel()
        heartbeatTask?.cancel()
        input.menuOpen = false
        input.detach()
        leaveRoom()
        let launch = self.launch
        if !release { Self.remember(nil) }   // the server already ended it
        Task {
            if release, let launch {
                do {
                    try await client.saveAndExit(launch)
                    Self.remember(nil)
                } catch {
                    NSLog("save-and-exit: \(error.localizedDescription)")
                }
            }
            connection?.stop()
            audio?.stop()
            onEnded?(message)
        }
    }
}
