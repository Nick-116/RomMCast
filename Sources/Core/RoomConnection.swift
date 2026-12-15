import Foundation

/// The streaming session's "room" socket, which RomM's web player uses to hand out gamepad slots.
///
/// Selkies drives one emulator player per gamepad slot, and the session's host starts with slot 1 only,
/// so every local controller would move the same character. The host may take more slots for itself
/// (`assign_slot` naming its own public id); Selkies then sends this client a list of slots and its
/// controllers drive them in order. This asks for one slot per connected controller, up to the server's cap.
///
/// Wire format (webstation broker `room.py` / `session.py`):
/// - URL `<room path>ws/room?token=<controller token>`.
/// - Server JSON `{"type":"state_update","viewers":[{"publicId","permission","slot",…},…]}`, host first;
///   `slot` is null, one number or a list (1-based).
/// - Client JSON `{"action":"assign_slot","viewer_public_id":<id>,"slot":<n>}` (host only).
final class RoomConnection: NSObject, URLSessionWebSocketDelegate {
    /// Slots the server knows of; the broker's default `BROKER_GAMEPAD_SLOTS`.
    static let maxSlots = 4

    private let url: URL
    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private let queue = DispatchQueue(label: "room.ws")

    // Touched only on `queue`.
    private var myID: String?
    private var mySlots: [Int] = []
    private var takenByOthers: Set<Int> = []
    private var wanted = 1
    private var requested: Int?

    init(url: URL) { self.url = url; super.init() }

    /// Builds the room URL from the room host RomM returns, e.g. `/streaming/?token=…`.
    static func make(baseURL: URL, roomHost: String) -> RoomConnection? {
        guard let room = URL(string: roomHost, relativeTo: baseURL)?.absoluteURL,
              var comps = URLComponents(url: room, resolvingAgainstBaseURL: false),
              let token = comps.queryItems?.first(where: { $0.name == "token" })?.value else { return nil }
        var path = comps.path
        if !path.hasSuffix("/") { path += "/" }
        comps.path = path + "ws/room"
        comps.queryItems = [URLQueryItem(name: "token", value: token)]
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        return comps.url.map(RoomConnection.init)
    }

    func start() {
        session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        receive()
    }

    func stop() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
    }

    /// How many local controllers want a player of their own.
    func setControllerCount(_ count: Int) {
        queue.async {
            self.wanted = max(1, min(count, Self.maxSlots))
            self.requestMoreIfNeeded()
        }
    }

    // MARK: Receive

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                NSLog("room socket closed: \(error.localizedDescription)")
            case .success(let message):
                if case .string(let text) = message { self.queue.async { self.handle(text) } }
                self.receive()
            }
        }
    }

    private func handle(_ text: String) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              obj["type"] as? String == "state_update",
              let members = obj["viewers"] as? [[String: Any]] else { return }
        guard let me = members.first(where: { $0["permission"] as? String == "controller" }) ?? members.first,
              let id = me["publicId"] as? String else { return }
        myID = id
        mySlots = Self.slots(me["slot"])
        takenByOthers = Set(members.filter { $0["publicId"] as? String != id }.flatMap { Self.slots($0["slot"]) })
        if let r = requested, mySlots.contains(r) || takenByOthers.contains(r) { requested = nil }
        requestMoreIfNeeded()
    }

    /// Asks for one more slot at a time; the next state update confirms it and asks for the next.
    private func requestMoreIfNeeded() {
        guard let myID, requested == nil, mySlots.count < wanted,
              let free = (1...Self.maxSlots).first(where: { !mySlots.contains($0) && !takenByOthers.contains($0) })
        else { return }
        requested = free
        NSLog("room: asking for gamepad slot \(free) (have \(mySlots), want \(wanted))")
        let frame: [String: Any] = ["action": "assign_slot", "viewer_public_id": myID, "slot": free]
        guard let data = try? JSONSerialization.data(withJSONObject: frame),
              let json = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(json)) { error in
            if let error { NSLog("room send failed: \(error.localizedDescription)") }
        }
    }

    private static func slots(_ value: Any?) -> [Int] {
        if let one = value as? Int { return [one] }
        if let many = value as? [Int] { return many }
        return []
    }
}
