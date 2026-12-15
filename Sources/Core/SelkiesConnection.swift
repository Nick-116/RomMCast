import Foundation

/// One Selkies 2.3 WebSocket stream: auth, settings, video/audio demux, frame acks, and input.
///
/// Wire format (from the Selkies protocol docs and the stock web client):
/// - URL `<room path>stream/api/websockets`, token as subprotocol `selkies.token.<base64url>`.
/// - Text from server: `MODE …`, `AUTH_SUCCESS,{role,slot}`, JSON objects with a `type` field.
/// - Binary from server, tagged by byte 0: 0x04 full video frame (12-byte header), 0x03 JPEG stripe, 0x01 Opus.
/// - Client must send `CLIENT_FRAME_ACK <id> <heldMs> <sentMs> <bytes>` at least once a second.
final class SelkiesConnection: NSObject, URLSessionWebSocketDelegate {
    struct VideoFrame {
        let frameID: UInt16
        let codec: UInt8      // 1 H.264, 2 VP8, 3 VP9, 4 AV1, 5 H.265
        let isKey: Bool
        let width: Int
        let height: Int
        let payload: Data     // Annex B for H.264
    }

    var onVideo: ((VideoFrame) -> Void)?
    var onAudio: ((Data) -> Void)?
    var onStatus: ((String) -> Void)?
    var onClose: ((String) -> Void)?
    /// Called with the 0-based gamepad index once the server assigns this client a slot.
    var onGamepadSlots: (([Int]) -> Void)?
    /// Force feedback from the game: Selkies gamepad index (0-based), strong and weak motor (0...1), duration in ms.
    var onRumble: ((Int, Double, Double, Double) -> Void)?

    private let url: URL
    private let token: String
    private let width: Int
    private let height: Int
    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var startedMedia = false
    private var startedAudio = false
    private var ackTimer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "selkies.ws")

    // Frame-ack bookkeeping (touched only on `queue`).
    private var lastFrameID: Int = -1
    private var lastFrameAt: TimeInterval = 0
    private var lastAckedID: Int = -2
    private var lastAckAt: TimeInterval = 0
    private var receivedBytes: Int = 0

    init(url: URL, token: String, width: Int = 1920, height: Int = 1080) {
        self.url = url
        self.token = token
        self.width = width
        self.height = height
        super.init()
    }

    /// Builds the stream URL from the room host RomM returns, e.g. `/streaming/?token=…`.
    static func make(baseURL: URL, roomHost: String) -> SelkiesConnection? {
        guard let room = URL(string: roomHost, relativeTo: baseURL)?.absoluteURL,
              var comps = URLComponents(url: room, resolvingAgainstBaseURL: false),
              let token = comps.queryItems?.first(where: { $0.name == "token" })?.value else { return nil }
        var path = comps.path
        if !path.hasSuffix("/") { path += "/" }
        comps.path = path + "stream/api/websockets"
        comps.queryItems = nil
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        guard let ws = comps.url else { return nil }
        return SelkiesConnection(url: ws, token: token)
    }

    func start() {
        session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        let protocols = ["selkies", "selkies.token." + Self.base64url(token)]
        let t = session.webSocketTask(with: url, protocols: protocols)
        t.maximumMessageSize = 64 * 1024 * 1024
        task = t
        onStatus?("Connecting to stream…")
        t.resume()
        receive()
        startAckTimer()
    }

    func stop() {
        ackTimer?.cancel()
        ackTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
    }

    func send(_ text: String) {
        task?.send(.string(text)) { error in
            if let error { NSLog("selkies send failed: \(error.localizedDescription)") }
        }
    }

    func requestKeyframe() { send("REQUEST_KEYFRAME") }

    /// Reads `{role, slot}`. "slot" is 1-based: one number, or a list when this client may drive several players.
    private func readSlots(_ json: Substring, event: String) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return }
        var slots: [Int] = []
        if let one = obj["slot"] as? Int { slots = [one] }
        if let many = obj["slot"] as? [Int] { slots = many }
        NSLog("selkies \(event): role=\(obj["role"] ?? "?") slots=\(slots)")
        let zeroBased = slots.filter { $0 >= 1 }.map { $0 - 1 }
        onGamepadSlots?(zeroBased.isEmpty ? [0] : zeroBased)
    }

    // MARK: Receive

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.onClose?("Stream disconnected: \(error.localizedDescription)")
            case .success(let message):
                switch message {
                case .string(let text): self.handleText(text)
                case .data(let data): self.handleBinary(data)
                @unknown default: break
                }
                self.receive()
            }
        }
    }

    private func handleText(_ text: String) {
        if text.hasPrefix("AUTH_SUCCESS,") {
            readSlots(text.dropFirst("AUTH_SUCCESS,".count), event: "auth ok")
            startMediaIfNeeded()
            return
        }
        // Sent when this client's gamepad slots change mid-session (e.g. after the room assigns more).
        if text.hasPrefix("ROLE_UPDATE,") {
            readSlots(text.dropFirst("ROLE_UPDATE,".count), event: "role update")
            return
        }
        if text.hasPrefix("MODE ") { return }
        if text.hasPrefix("{"), let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            let type = obj["type"] as? String ?? "?"
            if type == "system", let action = (obj["data"] as? [String: Any])?["action"] as? String,
               action.hasPrefix("rumble,") {
                // rumble,<gamepad>,<strong>,<weak>,<duration ms>, as the Selkies web client reads it.
                let v = action.split(separator: ",").dropFirst().map { Double($0) ?? 0 }
                if v.count >= 4 { onRumble?(Int(v[0]), v[1], v[2], v[3]) }
                return
            }
            if type == "server_settings" {
                startMediaIfNeeded()
                // Selkies ignores START_AUDIO until it has sent server_settings (the web client waits too).
                if !startedAudio { startedAudio = true; send("START_AUDIO") }
            }
            if !["stream_stats", "system_stats", "gpu_stats", "ping", "cursor", "latency_measurement"].contains(type) {
                NSLog("selkies msg: \(type)")
            }
            return
        }
        NSLog("selkies text: \(text.prefix(160))")
    }

    private func startMediaIfNeeded() {
        guard !startedMedia else { return }
        startedMedia = true
        let settings: [String: Any] = [
            "encoder": "h264enc",
            "framerate": 60,
            "manual_resolution": true,
            "manual_width": width,
            "manual_height": height,
            "video_fullcolor": false,
            "video_10bit": false,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: settings), let s = String(data: data, encoding: .utf8) {
            send("SETTINGS,\(s)")
        }
        send("START_VIDEO")
        onStatus?("Waiting for video…")
    }

    private func handleBinary(_ data: Data) {
        guard let tag = data.first else { return }
        queue.async { self.receivedBytes += data.count }
        switch tag {
        case 0x04:
            guard data.count > 12 else { return }
            let b = [UInt8](data.prefix(12))
            let kind = b[1] & 0x0F
            let frame = VideoFrame(
                frameID: UInt16(b[2]) << 8 | UInt16(b[3]),
                codec: b[1] >> 4,
                isKey: (kind & 0x07) == 1,
                width: Int(UInt16(b[6]) << 8 | UInt16(b[7])),
                height: Int(UInt16(b[8]) << 8 | UInt16(b[9])),
                payload: data.subdata(in: data.startIndex + 12 ..< data.endIndex)
            )
            queue.async {
                self.lastFrameID = Int(frame.frameID)
                self.lastFrameAt = Date().timeIntervalSince1970
            }
            onVideo?(frame)
        case 0x01:
            guard data.count > 2 else { return }
            let flags = data[data.startIndex + 1]
            let nRed = Int(flags & 0x7F)
            if nRed == 0 {
                onAudio?(data.subdata(in: data.startIndex + 2 ..< data.endIndex))
            } else {
                // RED: [2:6] pts, nRed 4-byte headers, 1 primary header byte, redundant blocks, then primary.
                let bytes = [UInt8](data)
                var offset = 6 + 4 * nRed + 1
                for i in 0..<nRed {
                    let h = 6 + 4 * i
                    guard h + 3 < bytes.count else { return }
                    let field = Int(bytes[h + 1]) << 16 | Int(bytes[h + 2]) << 8 | Int(bytes[h + 3])
                    offset += field & 0x3FF
                }
                if offset < bytes.count { onAudio?(Data(bytes[offset...])) }
            }
        case 0x07:
            break // padding
        default:
            break // JPEG stripes and other tags are not requested by this client
        }
    }

    // MARK: Frame acks

    private func startAckTimer() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.25, repeating: 0.25)
        t.setEventHandler { [weak self] in self?.sendAckIfDue() }
        t.resume()
        ackTimer = t
    }

    private func sendAckIfDue() {
        guard lastFrameID >= 0 else { return }
        let now = Date().timeIntervalSince1970
        guard lastFrameID != lastAckedID || now - lastAckAt >= 1.0 else { return }
        let held = max(0, Int((now - lastFrameAt) * 1000))
        send(String(format: "CLIENT_FRAME_ACK %d %d %.1f %d", lastFrameID, held, now * 1000, receivedBytes))
        lastAckedID = lastFrameID
        lastAckAt = now
    }

    // MARK: URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        NSLog("selkies open, protocol=\(`protocol` ?? "none")")
        onStatus?("Connected, signing in…")
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        let why = reason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let names: [Int: String] = [4000: "server shutting down", 4001: "invalid token", 4002: "token revoked",
                                    4029: "reconnecting too fast"]
        onClose?("Stream closed (\(closeCode.rawValue) \(names[closeCode.rawValue] ?? "")) \(why)")
    }

    static func base64url(_ s: String) -> String {
        Data(s.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
