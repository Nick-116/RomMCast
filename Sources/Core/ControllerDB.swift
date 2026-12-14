import Foundation

/// Controller mappings in SDL's GameControllerDB format (github.com/mdqinc/SDL_GameControllerDB, zlib license).
///
/// A line looks like `GUID,Name,a:b0,b:b1,leftx:a0,dpup:h0.1,lefttrigger:+a2,...,platform:Mac OS X,`.
/// Only "Mac OS X" lines are used, because button and axis numbers depend on the OS's HID backend.
/// Entries are matched on USB vendor and product IDs, read from the GUID.
struct ControllerMapping {
    /// Where one standard input comes from on the device.
    enum Source: Equatable {
        case button(Int)
        case axis(Int, half: Half, inverted: Bool)
        case hat(Int, mask: Int)
    }
    enum Half { case full, positive, negative }

    let name: String
    /// Standard target name (`a`, `leftx`, `dpup`, …) → source.
    let bindings: [String: Source]

    /// Standard gamepad button index for each SDL button name (W3C layout, as Selkies expects).
    static let buttonIndex: [String: Int] = [
        "a": 0, "b": 1, "x": 2, "y": 3, "leftshoulder": 4, "rightshoulder": 5,
        "lefttrigger": 6, "righttrigger": 7, "back": 8, "start": 9, "leftstick": 10, "rightstick": 11,
        "dpup": 12, "dpdown": 13, "dpleft": 14, "dpright": 15, "guide": 16,
    ]
    static let axisIndex: [String: Int] = ["leftx": 0, "lefty": 1, "rightx": 2, "righty": 3]

    init(name: String, bindings: [String: Source]) {
        self.name = name
        self.bindings = bindings
    }

    /// Parses the fields after GUID and name.
    init?(name: String, fields: [Substring]) {
        var map: [String: Source] = [:]
        for field in fields {
            let kv = field.split(separator: ":", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = String(kv[0]), value = String(kv[1])
            guard Self.buttonIndex[key] != nil || Self.axisIndex[key] != nil,
                  let source = Self.parseSource(value) else { continue }
            map[key] = source
        }
        guard !map.isEmpty else { return nil }
        self.init(name: name, bindings: map)
    }

    private static func parseSource(_ raw: String) -> Source? {
        var s = Substring(raw)
        var half = Half.full
        if s.first == "+" { half = .positive; s = s.dropFirst() } else if s.first == "-" { half = .negative; s = s.dropFirst() }
        var inverted = false
        if s.last == "~" { inverted = true; s = s.dropLast() }
        guard let kind = s.first else { return nil }
        let rest = s.dropFirst()
        switch kind {
        case "b": return Int(rest).map { .button($0) }
        case "a": return Int(rest).map { .axis($0, half: half, inverted: inverted) }
        case "h":
            let parts = rest.split(separator: ".")
            guard parts.count == 2, let hat = Int(parts[0]), let mask = Int(parts[1]) else { return nil }
            return .hat(hat, mask: mask)
        default: return nil
        }
    }

    /// Fallback for gamepads the database doesn't know: the common HID / DirectInput layout,
    /// with axes X/Y left stick, Z/Rz right stick, hat as D-pad.
    static func generic(name: String) -> ControllerMapping {
        ControllerMapping(name: name, bindings: [
            "a": .button(0), "b": .button(1), "x": .button(2), "y": .button(3),
            "leftshoulder": .button(4), "rightshoulder": .button(5), "lefttrigger": .button(6), "righttrigger": .button(7),
            "back": .button(8), "start": .button(9), "leftstick": .button(10), "rightstick": .button(11), "guide": .button(12),
            "leftx": .axis(0, half: .full, inverted: false), "lefty": .axis(1, half: .full, inverted: false),
            "rightx": .axis(2, half: .full, inverted: false), "righty": .axis(3, half: .full, inverted: false),
            "dpup": .hat(0, mask: 1), "dpright": .hat(0, mask: 2), "dpdown": .hat(0, mask: 4), "dpleft": .hat(0, mask: 8),
        ])
    }

    /// 8BitDo pads in Bluetooth (Android/"D-input") mode share one layout; used when the exact model is missing.
    static func eightBitDo(name: String) -> ControllerMapping {
        ControllerMapping(name: name, bindings: [
            "a": .button(0), "b": .button(1), "x": .button(3), "y": .button(4),
            "leftshoulder": .button(6), "rightshoulder": .button(7), "lefttrigger": .button(8), "righttrigger": .button(9),
            "back": .button(10), "start": .button(11), "guide": .button(12), "leftstick": .button(13), "rightstick": .button(14),
            "leftx": .axis(0, half: .full, inverted: false), "lefty": .axis(1, half: .full, inverted: false),
            "rightx": .axis(2, half: .full, inverted: false), "righty": .axis(3, half: .full, inverted: false),
            "dpup": .hat(0, mask: 1), "dpright": .hat(0, mask: 2), "dpdown": .hat(0, mask: 4), "dpleft": .hat(0, mask: 8),
        ])
    }
}

/// The loaded database: the bundled file, then the user's own overrides.
enum ControllerDB {
    /// Users can add or override mappings here (same format, e.g. lines copied from SDL2 Gamepad Tool).
    static var userFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RomMCast/gamecontrollerdb.txt")
    }

    private static let table: [UInt32: ControllerMapping] = {
        var table: [UInt32: ControllerMapping] = [:]
        var sources: [URL] = []
        if let bundled = Bundle.main.url(forResource: "gamecontrollerdb", withExtension: "txt") { sources.append(bundled) }
        sources.append(userFile)
        for url in sources {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                guard !line.hasPrefix("#"), line.contains("platform:Mac OS X") else { continue }
                let fields = line.split(separator: ",", omittingEmptySubsequences: true)
                guard fields.count > 2, let key = key(fromGUID: String(fields[0])),
                      let mapping = ControllerMapping(name: String(fields[1]), fields: Array(fields.dropFirst(2))) else { continue }
                table[key] = mapping        // later lines (and the user file) win
            }
        }
        return table
    }()

    static var count: Int { table.count }

    static func mapping(vendor: Int, product: Int) -> ControllerMapping? {
        table[UInt32(vendor & 0xFFFF) << 16 | UInt32(product & 0xFFFF)]
    }

    /// SDL GUID: bus (2 bytes LE), CRC (2), vendor (2 LE), 0 (2), product (2 LE), 0 (2), version (2), driver (2).
    static func key(fromGUID guid: String) -> UInt32? {
        guard guid.count == 32 else { return nil }
        let bytes = stride(from: 0, to: 32, by: 2).compactMap { i -> UInt8? in
            let start = guid.index(guid.startIndex, offsetBy: i)
            return UInt8(guid[start..<guid.index(start, offsetBy: 2)], radix: 16)
        }
        guard bytes.count == 16 else { return nil }
        let vendor = UInt32(bytes[4]) | UInt32(bytes[5]) << 8
        let product = UInt32(bytes[8]) | UInt32(bytes[9]) << 8
        guard vendor != 0 || product != 0 else { return nil }
        return vendor << 16 | product
    }
}
