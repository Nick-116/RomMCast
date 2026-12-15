import Foundation
import GameController
import CoreHaptics
import os
#if os(macOS)
import IOKit.hid
#endif

private let log = Logger(subsystem: "com.werhle.RomCast", category: "controllers")

/// A controller's state in the W3C "standard gamepad" layout, which Selkies expects:
/// buttons 0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 6 LT, 7 RT, 8 Back, 9 Start, 10 LS, 11 RS,
/// 12 Up, 13 Down, 14 Left, 15 Right, 16 Guide; axes 0 LX, 1 LY, 2 RX, 3 RY (down = +1).
struct PadState: Equatable {
    var buttons = [Double](repeating: 0, count: 17)
    var axes = [Double](repeating: 0, count: 4)
}

/// What the controller does while the pause menu is open.
enum MenuInput { case open, up, down, confirm, back }

/// Watches every controller and forwards them to Selkies as `js,` messages.
///
/// - Xbox, PlayStation, Switch Pro / Joy-Con pairs and MFi pads come through Apple's GameController framework.
/// - On macOS, any other USB or Bluetooth HID gamepad is read directly and mapped with SDL's GameControllerDB,
///   falling back to the common HID layout.
/// - With one player slot (the usual case) every controller drives that player; whichever you touch takes over.
///   If the server grants several slots, controllers are assigned to them in the order they connected.
/// - Holding Start + Select, or Home, opens the pause menu; while it's open, input drives the menu.
final class GamepadInput {
    static let menuHold: TimeInterval = 0.6

    /// Called on the main thread when the primary controller changes (its name) or the last one leaves (nil).
    var onControllerChange: ((String?) -> Void)?
    /// Called on the main thread for pause-menu input.
    var onMenuInput: ((MenuInput) -> Void)?
    /// Called with (now, before) for every controller change while no game is streaming,
    /// so the library can be browsed with a controller.
    var onBrowseInput: ((PadState, PadState) -> Void)?
    /// True while the pause menu has the controllers. Opening it releases everything held in the game.
    var menuOpen = false {
        didSet {
            guard menuOpen != oldValue else { return }
            if menuOpen { releaseAll(); rumbler.stopAll() } else { syncAfterMenu() }
        }
    }

    /// The most recently connected or used controller.
    private(set) var controllerName: String? {
        didSet { if controllerName != oldValue { onControllerChange?(controllerName) } }
    }
    /// Every connected controller's name, in connection order.
    var controllerNames: [String] { order.compactMap { pads[$0]?.name } }
    /// Called on the main thread with the number of connected controllers whenever it changes.
    var onCountChange: ((Int) -> Void)?

    private struct Pad { var name: String; var state = PadState() }
    private var pads: [String: Pad] = [:]
    private var order: [String] = []
    /// Controllers that can rumble, by id, and the one last used (which drives a single-slot stream).
    private var gcControllers: [String: GCController] = [:]
    private var activeID: String?
    private let rumbler = Rumbler()

    /// Stream state.
    private var send: ((String) -> Void)?
    private var slots: [Int] = [0]                  // 0-based Selkies gamepad indices we may drive
    private var lastSent: [Int: PadState] = [:]     // per slot
    private var announced: Set<Int> = []
    private var comboWork: DispatchWorkItem?
    private var remoteMoved = false
    private var started = false
    private var heartbeat: Timer?
    private var observers: [NSObjectProtocol] = []
    #if os(macOS)
    private let hid = HIDGamepads()
    #endif

    // MARK: Lifecycle

    /// Starts watching controllers; safe to call more than once.
    func start() {
        guard !started else { return }
        started = true
        GCController.shouldMonitorBackgroundEvents = true
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil,
                                                                queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.watch(c) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil,
                                                                queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.remove(Self.id(of: c)) }
        })
        GCController.controllers().forEach(watch)
        GCController.startWirelessControllerDiscovery {}
        #if os(macOS)
        hid.isHandledElsewhere = { name in
            GCController.controllers().contains { $0.extendedGamepad != nil && $0.vendorName == name }
        }
        hid.onConnect = { [weak self] id, name in self?.add(id, name: name) }
        hid.onDisconnect = { [weak self] id in self?.remove(id) }
        hid.onState = { [weak self] id, state in self?.update(id, state) }
        hid.start()
        #endif
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            for slot in self.announced { self.send?("js,h,\(slot)") }
        }
    }

    /// Connects to a stream; input flows until `detach()`.
    func attach(send: @escaping (String) -> Void) {
        self.send = send
        lastSent = [:]
        announced = []
    }

    /// Plays the game's rumble on the controller driving that Selkies gamepad.
    /// With one slot that's the controller used last; with several, the one assigned to the slot.
    func rumble(slot: Int, strong: Double, weak: Double, ms: Double) {
        guard send != nil, !menuOpen else { return }
        let id: String?
        if multiSlot {
            id = order.first { slotFor($0) == slot }
        } else {
            guard slots.first == slot else { return }
            id = activeID ?? order.last(where: { gcControllers[$0] != nil })
        }
        guard let id, let controller = gcControllers[id] else { return }
        rumbler.play(controller, strong: strong, weak: weak, seconds: ms / 1000)
    }

    /// Disconnects from the stream but keeps watching controllers.
    func detach() {
        rumbler.stopAll()
        for slot in announced { send?("js,d,\(slot)") }
        announced = []
        send = nil
    }

    /// The server's player slots for this client (0-based). One slot is the usual case.
    func setSlots(_ newSlots: [Int]) {
        let newSlots = newSlots.isEmpty ? [0] : newSlots
        guard newSlots != slots else { announceAll(); return }
        for slot in announced { send?("js,d,\(slot)") }
        announced = []
        lastSent = [:]
        slots = newSlots
        announceAll()
    }

    // MARK: Controllers

    private static func id(of c: GCController) -> String { "gc-\(ObjectIdentifier(c).hashValue)" }

    private func watch(_ controller: GCController) {
        #if os(tvOS)
        if controller.extendedGamepad == nil, let remote = controller.microGamepad { watchRemote(remote); return }
        #endif
        guard let pad = controller.extendedGamepad else { return }
        let id = Self.id(of: controller)
        let name = controller.vendorName ?? controller.productCategory
        gcControllers[id] = controller
        add(id, name: name)
        pad.valueChangedHandler = { [weak self] gp, _ in self?.update(id, Self.state(from: gp)) }
        update(id, Self.state(from: pad))
    }

    private func add(_ id: String, name: String) {
        guard pads[id] == nil else { return }
        log.notice("controller connected: \(name, privacy: .public)")
        pads[id] = Pad(name: name)
        order.append(id)
        controllerName = name
        announceAll()
        onCountChange?(order.count)
    }

    private func remove(_ id: String) {
        if let c = gcControllers.removeValue(forKey: id) { rumbler.forget(c) }
        if activeID == id { activeID = nil }
        guard let pad = pads.removeValue(forKey: id) else { return }
        log.notice("controller disconnected: \(pad.name, privacy: .public)")
        let slot = slotFor(id)
        order.removeAll { $0 == id }
        if let slot, multiSlot, announced.contains(slot) {
            send?("js,d,\(slot)")
            announced.remove(slot)
            lastSent[slot] = nil
        }
        controllerName = order.last.flatMap { pads[$0]?.name }
        if order.isEmpty { releaseAll() }
        onCountChange?(order.count)
    }

    private var multiSlot: Bool { slots.count > 1 }

    /// Which Selkies gamepad a controller drives.
    private func slotFor(_ id: String) -> Int? {
        guard multiSlot else { return slots[0] }
        guard let i = order.firstIndex(of: id), i < slots.count else { return nil }
        return slots[i]
    }

    private func update(_ id: String, _ state: PadState) {
        guard var pad = pads[id] else { return }
        let previous = pad.state
        guard state != previous else { return }
        pad.state = state
        pads[id] = pad
        if state.buttons.contains(where: { $0 > 0.5 }) {
            if controllerName != pad.name { controllerName = pad.name }
            activeID = id
        }

        watchMenuCombo(id, state, previous)
        if menuOpen {
            navigateMenu(state, previous)
            return
        }
        if send == nil { onBrowseInput?(state, previous); return }
        guard let slot = slotFor(id) else { return }
        if !announced.contains(slot) { announce(slot, name: pad.name) }
        let last = lastSent[slot] ?? PadState()
        for i in 0..<state.buttons.count where state.buttons[i] != last.buttons[i] {
            send?("js,b,\(slot),\(i),\(Self.fmt(state.buttons[i]))")
        }
        for i in 0..<state.axes.count where state.axes[i] != last.axes[i] {
            send?("js,a,\(slot),\(i),\(Self.fmt(state.axes[i]))")
        }
        lastSent[slot] = state
    }

    private func announceAll() {
        guard send != nil else { return }
        if multiSlot {
            for id in order { if let slot = slotFor(id), let pad = pads[id], !announced.contains(slot) { announce(slot, name: pad.name) } }
        } else if let name = controllerName, !announced.contains(slots[0]) {
            announce(slots[0], name: name)
        }
    }

    private func announce(_ slot: Int, name: String) {
        guard send != nil else { return }
        send?("js,c,\(slot),\(Data(name.utf8).base64EncodedString()),4,17")
        announced.insert(slot)
    }

    // MARK: Pause menu

    #if os(tvOS)
    /// The Siri Remote: Back opens and closes the pause menu; the clickpad moves and selects in it.
    /// (It isn't a game controller, so it never sends input to the game.)
    private func watchRemote(_ remote: GCMicroGamepad) {
        remote.reportsAbsoluteDpadValues = false
        remote.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self, pressed, self.send != nil || self.menuOpen else { return }
            self.onMenuInput?(self.menuOpen ? .back : .open)
        }
        remote.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed, self?.menuOpen == true { self?.onMenuInput?(.confirm) }
        }
        remote.dpad.yAxis.valueChangedHandler = { [weak self] _, value in
            guard let self, self.menuOpen else { return }
            if value > 0.6, !self.remoteMoved { self.remoteMoved = true; self.onMenuInput?(.up) }
            else if value < -0.6, !self.remoteMoved { self.remoteMoved = true; self.onMenuInput?(.down) }
            else if abs(value) < 0.2 { self.remoteMoved = false }
        }
    }
    #endif

    private static func comboHeld(_ s: PadState) -> Bool {
        (s.buttons[8] > 0.5 && s.buttons[9] > 0.5) || s.buttons[16] > 0.5
    }

    private func watchMenuCombo(_ id: String, _ state: PadState, _ previous: PadState) {
        let held = Self.comboHeld(state)
        guard held != Self.comboHeld(previous) else { return }
        comboWork?.cancel()
        comboWork = nil
        guard held else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let pad = self.pads[id], Self.comboHeld(pad.state) else { return }
            self.onMenuInput?(self.menuOpen ? .back : .open)
        }
        comboWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.menuHold, execute: work)
    }

    private func navigateMenu(_ s: PadState, _ p: PadState) {
        func pressed(_ i: Int) -> Bool { s.buttons[i] > 0.5 && p.buttons[i] <= 0.5 }
        if pressed(12) || (s.axes[1] < -0.6 && p.axes[1] >= -0.6) { onMenuInput?(.up) }
        if pressed(13) || (s.axes[1] > 0.6 && p.axes[1] <= 0.6) { onMenuInput?(.down) }
        if pressed(0) { onMenuInput?(.confirm) }
        if pressed(1) { onMenuInput?(.back) }
    }

    /// Lets go of every button and centers the sticks in the game.
    private func releaseAll() {
        for (slot, last) in lastSent where announced.contains(slot) {
            for i in 0..<last.buttons.count where last.buttons[i] != 0 { send?("js,b,\(slot),\(i),0") }
            for i in 0..<last.axes.count where last.axes[i] != 0 { send?("js,a,\(slot),\(i),0") }
        }
        lastSent = [:]
    }

    /// After the menu closes, treat what's held now as already sent so it isn't replayed into the game.
    private func syncAfterMenu() {
        for id in order {
            if let slot = slotFor(id), let pad = pads[id] { lastSent[slot] = pad.state }
        }
    }

    // MARK: Helpers

    private static func fmt(_ v: Double) -> String {
        let r = (v * 1000).rounded() / 1000
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    private static func state(from p: GCExtendedGamepad) -> PadState {
        var s = PadState()
        let b: [GCControllerButtonInput?] = [
            p.buttonA, p.buttonB, p.buttonX, p.buttonY, p.leftShoulder, p.rightShoulder,
            p.leftTrigger, p.rightTrigger, p.buttonOptions, p.buttonMenu,
            p.leftThumbstickButton, p.rightThumbstickButton,
            p.dpad.up, p.dpad.down, p.dpad.left, p.dpad.right, p.buttonHome,
        ]
        for (i, button) in b.enumerated() { s.buttons[i] = Double(button?.value ?? 0) }
        s.axes = [Double(p.leftThumbstick.xAxis.value), Double(-p.leftThumbstick.yAxis.value),
                  Double(p.rightThumbstick.xAxis.value), Double(-p.rightThumbstick.yAxis.value)]
        return s
    }
}

#if os(macOS)
/// Reads USB/Bluetooth HID gamepads that Apple's GameController framework doesn't handle,
/// numbering buttons, axes and hats the way SDL does on macOS so GameControllerDB mappings apply.
final class HIDGamepads {
    var onConnect: ((String, String) -> Void)?
    var onDisconnect: ((String) -> Void)?
    var onState: ((String, PadState) -> Void)?
    /// Returns true when GameController already provides a controller with this name.
    var isHandledElsewhere: ((String) -> Bool)?

    /// Vendors whose pads GameController handles (Microsoft, Sony, Nintendo).
    private static let gcVendors: Set<Int> = [0x045E, 0x054C, 0x057E]
    private static let axisUsages: [(Int, Int)] = [
        (kHIDPage_GenericDesktop, kHIDUsage_GD_X), (kHIDPage_GenericDesktop, kHIDUsage_GD_Y),
        (kHIDPage_GenericDesktop, kHIDUsage_GD_Z), (kHIDPage_GenericDesktop, kHIDUsage_GD_Rx),
        (kHIDPage_GenericDesktop, kHIDUsage_GD_Ry), (kHIDPage_GenericDesktop, kHIDUsage_GD_Rz),
        (kHIDPage_GenericDesktop, kHIDUsage_GD_Slider), (kHIDPage_GenericDesktop, kHIDUsage_GD_Dial),
        (kHIDPage_GenericDesktop, kHIDUsage_GD_Wheel), (kHIDPage_Simulation, kHIDUsage_Sim_Accelerator),
        (kHIDPage_Simulation, kHIDUsage_Sim_Brake), (kHIDPage_Simulation, kHIDUsage_Sim_Throttle),
        (kHIDPage_Simulation, kHIDUsage_Sim_Rudder),
    ]

    private final class Device {
        let id: String
        let name: String
        let mapping: ControllerMapping
        var buttonIndex: [IOHIDElementCookie: Int] = [:]
        var axisIndex: [IOHIDElementCookie: Int] = [:]
        var hatIndex: [IOHIDElementCookie: Int] = [:]
        var buttons: [Bool]
        var axes: [Double]
        var hats: [Int]

        init(id: String, name: String, mapping: ControllerMapping, buttons: Int, axes: Int, hats: Int) {
            self.id = id; self.name = name; self.mapping = mapping
            self.buttons = Array(repeating: false, count: buttons)
            self.axes = Array(repeating: 0, count: axes)
            self.hats = Array(repeating: 0, count: hats)
        }
    }

    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice: Device] = [:]

    func start() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [[String: Int]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_GamePad],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Joystick],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_MultiAxisController],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(m, match as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, device in
            Unmanaged<HIDGamepads>.fromOpaque(ctx!).takeUnretainedValue().added(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, device in
            Unmanaged<HIDGamepads>.fromOpaque(ctx!).takeUnretainedValue().removed(device)
        }, ctx)
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, value in
            Unmanaged<HIDGamepads>.fromOpaque(ctx!).takeUnretainedValue().handle(value)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    func stop() {
        if let manager { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }
        manager = nil
    }

    private static func prop<T>(_ d: IOHIDDevice, _ key: String) -> T? {
        IOHIDDeviceGetProperty(d, key as CFString) as? T
    }

    private func added(_ device: IOHIDDevice) {
        let vendor: Int = Self.prop(device, kIOHIDVendorIDKey) ?? 0
        let product: Int = Self.prop(device, kIOHIDProductIDKey) ?? 0
        let name: String = Self.prop(device, kIOHIDProductKey) ?? "Gamepad"
        if Self.gcVendors.contains(vendor) || isHandledElsewhere?(name) == true { return }

        let known = ControllerDB.mapping(vendor: vendor, product: product)
        let mapping = known ?? (vendor == 0x2DC8 ? .eightBitDo(name: name) : .generic(name: name))

        // Number elements like SDL's macOS backend: buttons by usage, axes by usage, hats in order.
        let elements = (IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement]) ?? []
        let inputs = elements.filter {
            let t = IOHIDElementGetType($0)
            return t == kIOHIDElementTypeInput_Button || t == kIOHIDElementTypeInput_Misc || t == kIOHIDElementTypeInput_Axis
        }
        var seen = Set<String>()
        func unique(_ e: IOHIDElement) -> Bool {
            seen.insert("\(IOHIDElementGetUsagePage(e))-\(IOHIDElementGetUsage(e))").inserted
        }
        func key(_ e: IOHIDElement) -> Int { Int(IOHIDElementGetUsagePage(e)) << 16 | Int(IOHIDElementGetUsage(e)) }
        let buttons = inputs.filter { Int(IOHIDElementGetUsagePage($0)) == kHIDPage_Button }
            .sorted { IOHIDElementGetUsage($0) < IOHIDElementGetUsage($1) }.filter(unique)
        let axes = inputs.filter { e in
            Self.axisUsages.contains { $0.0 == Int(IOHIDElementGetUsagePage(e)) && $0.1 == Int(IOHIDElementGetUsage(e)) }
        }
        .sorted { key($0) < key($1) }
        .filter(unique)
        let hats = inputs.filter {
            Int(IOHIDElementGetUsagePage($0)) == kHIDPage_GenericDesktop && Int(IOHIDElementGetUsage($0)) == kHIDUsage_GD_Hatswitch
        }

        let id = "hid-\(Unmanaged.passUnretained(device).toOpaque())"
        let d = Device(id: id, name: name, mapping: mapping, buttons: buttons.count, axes: axes.count, hats: hats.count)
        for (i, e) in buttons.enumerated() { d.buttonIndex[IOHIDElementGetCookie(e)] = i }
        for (i, e) in axes.enumerated() { d.axisIndex[IOHIDElementGetCookie(e)] = i }
        for (i, e) in hats.enumerated() { d.hatIndex[IOHIDElementGetCookie(e)] = i }
        devices[device] = d
        let summary = String(format: "%@ %04x:%04x, %d buttons, %d axes, %d hats, %@ mapping", name, vendor, product,
                             buttons.count, axes.count, hats.count, known != nil ? "database" : "built-in")
        log.notice("HID gamepad: \(summary, privacy: .public)")
        onConnect?(id, name)
    }

    private func removed(_ device: IOHIDDevice) {
        guard let d = devices.removeValue(forKey: device) else { return }
        onDisconnect?(d.id)
    }

    private func handle(_ value: IOHIDValue) {
        let el = IOHIDValueGetElement(value)
        guard let d = devices[IOHIDElementGetDevice(el)] else { return }
        let cookie = IOHIDElementGetCookie(el)
        let raw = IOHIDValueGetIntegerValue(value)
        let lo = IOHIDElementGetLogicalMin(el), hi = IOHIDElementGetLogicalMax(el)

        if let i = d.buttonIndex[cookie] {
            d.buttons[i] = raw != 0
        } else if let i = d.axisIndex[cookie] {
            d.axes[i] = hi > lo ? (Double(raw - lo) / Double(hi - lo)) * 2 - 1 : 0
        } else if let i = d.hatIndex[cookie] {
            // 0 = up, clockwise in 45° steps (8 positions) or 90° (4); out of range = centered.
            // SDL hat mask: 1 up, 2 right, 4 down, 8 left.
            let positions = Int(hi - lo + 1)
            let step = Int(raw - lo)
            if step < 0 || step >= positions || positions < 4 {
                d.hats[i] = 0
            } else {
                let eighth = positions >= 8 ? step : step * 2
                d.hats[i] = [1, 1 | 2, 2, 2 | 4, 4, 4 | 8, 8, 8 | 1][eighth % 8]
            }
        } else {
            return
        }
        onState?(d.id, Self.state(d))
    }

    /// Applies the device's mapping to its raw inputs.
    private static func state(_ d: Device) -> PadState {
        var s = PadState()
        func read(_ source: ControllerMapping.Source) -> Double {
            switch source {
            case .button(let i): return i < d.buttons.count && d.buttons[i] ? 1 : 0
            case .hat(let h, let mask): return h < d.hats.count && d.hats[h] & mask != 0 ? 1 : 0
            case .axis(let i, let half, let inverted):
                guard i < d.axes.count else { return 0 }
                var v = d.axes[i]
                if inverted { v = -v }
                switch half {
                case .full: return v
                case .positive: return max(v, 0)
                case .negative: return max(-v, 0)
                }
            }
        }
        for (target, source) in d.mapping.bindings {
            if let b = ControllerMapping.buttonIndex[target] {
                var v = read(source)
                let isTrigger = b == 6 || b == 7
                if case .axis(_, .full, _) = source {
                    // A full-range axis runs -1…1: a trigger maps it to 0…1, a button is pressed past halfway.
                    v = isTrigger ? (v + 1) / 2 : (v > 0.5 ? 1 : 0)
                } else if case .axis = source, !isTrigger {
                    v = v > 0.5 ? 1 : 0
                }
                s.buttons[b] = max(s.buttons[b], (v * 1000).rounded() / 1000)
            } else if let a = ControllerMapping.axisIndex[target] {
                let v = read(source)
                s.axes[a] = abs(v) < 0.08 ? 0 : (v * 1000).rounded() / 1000
            }
        }
        return s
    }
}
#endif


/// Plays dual-motor rumble on GameController haptics: the strong (low-frequency) motor on the left handle and the
/// weak (high-frequency) motor on the right, like Xbox and PlayStation pads. Pads without handle motors get one
/// combined effect. Controllers without haptics (most generic HID pads on the Mac) are skipped.
private final class Rumbler {
    private struct Motors { var strong: CHHapticEngine?; var weak: CHHapticEngine?; var both: CHHapticEngine? }
    private var motors: [ObjectIdentifier: Motors] = [:]
    private var players: [ObjectIdentifier: [CHHapticAdvancedPatternPlayer]] = [:]

    func play(_ controller: GCController, strong: Double, weak: Double, seconds: Double) {
        let key = ObjectIdentifier(controller)
        stop(key)
        let duration = min(max(seconds, 0), 5)
        guard duration > 0, strong > 0.01 || weak > 0.01, let m = motors(for: controller) else { return }
        var started: [CHHapticAdvancedPatternPlayer] = []
        if let both = m.both {
            if let p = Self.start(both, intensity: max(strong, weak), sharpness: weak > strong ? 0.7 : 0.2, duration: duration) {
                started.append(p)
            }
        } else {
            if strong > 0.01, let e = m.strong, let p = Self.start(e, intensity: strong, sharpness: 0.1, duration: duration) {
                started.append(p)
            }
            if weak > 0.01, let e = m.weak, let p = Self.start(e, intensity: weak, sharpness: 0.8, duration: duration) {
                started.append(p)
            }
        }
        players[key] = started
    }

    func forget(_ controller: GCController) {
        let key = ObjectIdentifier(controller)
        stop(key)
        if let m = motors.removeValue(forKey: key) { [m.strong, m.weak, m.both].forEach { $0?.stop() } }
    }

    func stopAll() { players.keys.forEach(stop) }

    private func stop(_ key: ObjectIdentifier) {
        players.removeValue(forKey: key)?.forEach { try? $0.stop(atTime: CHHapticTimeImmediate) }
    }

    private func motors(for controller: GCController) -> Motors? {
        let key = ObjectIdentifier(controller)
        if let m = motors[key] { return m }
        guard let haptics = controller.haptics else { return nil }
        var m = Motors()
        let localities = haptics.supportedLocalities
        if localities.contains(.leftHandle), localities.contains(.rightHandle) {
            m.strong = Self.engine(haptics, .leftHandle)
            m.weak = Self.engine(haptics, .rightHandle)
        }
        if m.strong == nil || m.weak == nil { m = Motors(both: Self.engine(haptics, .default)) }
        guard m.both != nil || m.strong != nil else { return nil }
        motors[key] = m
        return m
    }

    private static func engine(_ haptics: GCDeviceHaptics, _ locality: GCHapticsLocality) -> CHHapticEngine? {
        guard let engine = haptics.createEngine(withLocality: locality) else { return nil }
        engine.playsHapticsOnly = true
        engine.resetHandler = { [weak engine] in try? engine?.start() }
        do { try engine.start() } catch {
            log.error("haptics engine failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return engine
    }

    private static func start(_ engine: CHHapticEngine, intensity: Double, sharpness: Float,
                              duration: Double) -> CHHapticAdvancedPatternPlayer? {
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(min(max(intensity, 0), 1))),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: 0, duration: duration)
        do {
            let player = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            return player
        } catch {
            try? engine.start()   // stopped engines (e.g. after the app was in the background) restart for next time
            return nil
        }
    }
}
