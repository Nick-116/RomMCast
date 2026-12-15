import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Browsing the library with a game controller on Mac, iPhone and iPad.
/// (Apple TV's focus engine already does this, so there it's switched off.)
///
/// Cards, tiles and buttons register their on-screen frames with `padItem`. The D-pad or left stick
/// moves a highlight to the nearest item in that direction, A opens it, B goes back, LB/RB switch tabs,
/// and Start plays the highlighted game. Mouse, trackpad and touch keep working: the highlight appears
/// when the controller is used and goes away as soon as the pointer or a finger is.
@MainActor
final class PadNavigator: ObservableObject {
    enum Direction { case up, down, left, right }

    struct Item {
        var frame: CGRect
        var action: () -> Void
        var play: (() -> Void)?
        var focus: (Bool) -> Void
        var preferred: Bool
    }

    /// The library's area on screen, and how much of its top the nav bar covers.
    var viewport: CGRect = .zero
    var topInset: CGFloat = 0
    var scrollTo: ((UUID) -> Void)?
    var back: (() -> Void)?
    var switchTab: ((Int) -> Void)?

    private var items: [UUID: Item] = [:]
    private var current: UUID?
    private var active = false
    private var running = false
    private var held: Direction?
    private var repeatTask: Task<Void, Never>?
    private var restartWork: DispatchWorkItem?
    #if os(macOS)
    private var monitor: Any?
    #endif

    // MARK: Lifecycle

    func start() {
        guard !Platform.isTV, !running else { return }
        running = true
        #if os(macOS)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            self?.pointerUsed()
            return event
        }
        #endif
    }

    func stop() {
        running = false
        endRepeat()
        clear()
        active = false
        #if os(macOS)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        #endif
    }

    /// The mouse, trackpad or a finger was used: hide the highlight until the controller is used again.
    func pointerUsed() {
        guard active else { return }
        active = false
        endRepeat()
        clear()
    }

    // MARK: Items

    func register(_ id: UUID, _ item: Item) {
        items[id] = item
        if active, item.preferred, current == nil || items[current!]?.preferred != true { select(id) }
    }

    func moved(_ id: UUID, _ frame: CGRect) { items[id]?.frame = frame }

    func unregister(_ id: UUID) {
        items[id] = nil
        guard current == id else { return }
        current = nil
        // The page changed under the highlight: put it back on the new page once it has laid out.
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.active, self.current == nil else { return }
            self.selectStart()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    // MARK: Input

    /// A controller changed (state now, state before), with no game streaming.
    func handle(_ s: PadState, _ p: PadState) {
        guard running, isFrontmost else { return }
        func pressed(_ i: Int) -> Bool { s.buttons[i] > 0.5 && p.buttons[i] <= 0.5 }

        let direction: Direction? =
            s.buttons[12] > 0.5 || s.axes[1] < -0.6 ? .up :
            s.buttons[13] > 0.5 || s.axes[1] > 0.6 ? .down :
            s.buttons[14] > 0.5 || s.axes[0] < -0.6 ? .left :
            s.buttons[15] > 0.5 || s.axes[0] > 0.6 ? .right : nil
        let anyPress = direction != nil || (0...11).contains { pressed($0) }

        // The first touch only shows where the highlight is.
        if !active {
            guard anyPress else { return }
            active = true
            if current == nil { selectStart() }
            if let direction { beginRepeat(direction, initialMove: false) }
            return
        }

        if direction != held {
            endRepeat()
            if let direction { beginRepeat(direction, initialMove: true) }
        }
        if pressed(0), let id = current { items[id]?.action() }
        if pressed(1) { back?() }
        if pressed(4) { switchTab?(-1) }
        if pressed(5) { switchTab?(1) }
        if pressed(9), let id = current, let play = items[id]?.play { play() }
    }

    private var isFrontmost: Bool {
        #if os(macOS)
        NSApp.isActive
        #elseif os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        false
        #endif
    }

    /// Moves once, then keeps moving while the direction is held.
    private func beginRepeat(_ direction: Direction, initialMove: Bool) {
        held = direction
        if initialMove { move(direction) }
        repeatTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            while !Task.isCancelled {
                self?.move(direction)
                try? await Task.sleep(for: .milliseconds(110))
            }
        }
    }

    private func endRepeat() {
        held = nil
        repeatTask?.cancel()
        repeatTask = nil
    }

    // MARK: Moving

    private func select(_ id: UUID?) {
        guard id != current else { return }
        if let old = current { items[old]?.focus(false) }
        current = id
        guard let id, let item = items[id] else { return }
        item.focus(true)
        var visible = viewport
        visible.origin.y += topInset
        visible.size.height -= topInset
        if !visible.contains(item.frame) { scrollTo?(id) }
    }

    private func clear() {
        if let old = current { items[old]?.focus(false) }
        current = nil
    }

    /// The page's preferred item (Play on a game page), else the first item at the top left of the content.
    private func selectStart() {
        if let preferred = items.first(where: { $0.value.preferred })?.key { select(preferred); return }
        let content = items.filter { $0.value.frame.minY >= viewport.minY + topInset - 1 && $0.value.frame.minY < viewport.maxY }
        let pool = content.isEmpty ? items : content
        let first = pool.min { a, b in
            let ra = (a.value.frame.minY / 40).rounded(), rb = (b.value.frame.minY / 40).rounded()
            return ra != rb ? ra < rb : a.value.frame.minX < b.value.frame.minX
        }
        select(first?.key)
    }

    private func move(_ direction: Direction) {
        guard let id = current, let from = items[id]?.frame else { selectStart(); return }
        var best: (id: UUID, score: CGFloat)?
        for (other, item) in items where other != id {
            let to = item.frame
            guard to.width > 0, to.height > 0 else { continue }
            let dx = to.midX - from.midX, dy = to.midY - from.midY
            let along: CGFloat, across: CGFloat
            switch direction {
            case .right:
                guard to.minX >= from.midX, dx > 1, overlapsVertically(from, to) else { continue }
                along = dx; across = abs(dy)
            case .left:
                guard to.maxX <= from.midX, dx < -1, overlapsVertically(from, to) else { continue }
                along = -dx; across = abs(dy)
            case .down:
                guard to.minY >= from.midY, dy > 1 else { continue }
                along = dy; across = abs(dx)
            case .up:
                guard to.maxY <= from.midY, dy < -1 else { continue }
                along = -dy; across = abs(dx)
            }
            let score = along + across * 2
            if best == nil || score < best!.score { best = (other, score) }
        }
        if let best { select(best.id) }
    }

    /// Left and right stay within the same row.
    private func overlapsVertically(_ a: CGRect, _ b: CGRect) -> Bool {
        min(a.maxY, b.maxY) - max(a.minY, b.minY) > min(a.height, b.height) * 0.3
    }
}

// MARK: Registering items

private struct PadNavigatorKey: EnvironmentKey { static let defaultValue: PadNavigator? = nil }
extension EnvironmentValues {
    var padNavigator: PadNavigator? {
        get { self[PadNavigatorKey.self] }
        set { self[PadNavigatorKey.self] = newValue }
    }
}

extension View {
    /// Makes this view a stop for controller browsing on Mac, iPhone and iPad.
    /// `focus` is told when the highlight arrives and leaves (cards reuse their hover look);
    /// `glow` adds a violet glow for things with no hover look of their own.
    func padItem(preferred: Bool = false, glow: Bool = false, play: (() -> Void)? = nil,
                 focus: @escaping (Bool) -> Void = { _ in }, action: @escaping () -> Void) -> some View {
        modifier(PadItem(preferred: preferred, glow: glow, play: play, focus: focus, action: action))
    }
}

private struct PadItem: ViewModifier {
    @Environment(\.padNavigator) private var nav
    let preferred: Bool
    let glow: Bool
    let play: (() -> Void)?
    let focus: (Bool) -> Void
    let action: () -> Void
    @State private var id = UUID()
    @State private var lit = false

    func body(content: Content) -> some View {
        if Platform.isTV || nav == nil {
            content
        } else {
            content
                .shadow(color: RTheme.primary.opacity(glow && lit ? 0.85 : 0), radius: glow && lit ? px(12) : 0)
                .overlay {
                    if glow && lit {
                        Capsule().strokeBorder(RTheme.primary.opacity(0.9), lineWidth: px(2)).allowsHitTesting(false)
                    }
                }
                .animation(RTheme.motionFast, value: lit)
                .id(id)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { register(g.frame(in: .global)) }
                        .onChange(of: g.frame(in: .global)) { _, frame in nav?.moved(id, frame) }
                })
                .onDisappear { nav?.unregister(id) }
        }
    }

    private func register(_ frame: CGRect) {
        let focus = self.focus
        let lit = $lit
        nav?.register(id, .init(frame: frame, action: action, play: play,
                                focus: { on in lit.wrappedValue = on; focus(on) }, preferred: preferred))
    }
}
