import SwiftUI
import CoreImage
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
import SwiftDraw
typealias PlatformImage = UIImage
#endif

// One codebase for macOS, iPadOS, iOS and tvOS. Everything that differs between them lives here.

enum Platform {
    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif
    #if os(macOS)
    static let isMac = true
    #else
    static let isMac = false
    #endif

    #if os(iOS)
    /// iPhone gets RomM's phone layout (bottom tab bar, stacked pages); iPad keeps the desktop layout.
    static let isPhone = UIDevice.current.userInterfaceIdiom == .phone
    #else
    static let isPhone = false
    #endif

    /// The layout is drawn in desktop points; a TV is watched from across the room, so tvOS draws it larger.
    /// 1920 / 1.5 = 1280 points of layout, close to the Mac window.
    #if os(tvOS)
    static let uiScale: CGFloat = 1.5
    #else
    static let uiScale: CGFloat = 1
    #endif

    /// Shown in RomM's device list, e.g. "Nick's MacBook Pro" or "Apple TV".
    @MainActor static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.name
        #endif
    }

    /// What to call this device in sign-in text.
    @MainActor static var deviceKind: String {
        #if os(macOS)
        "Mac"
        #elseif os(tvOS)
        "Apple TV"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// How to open the pause menu here.
    static var pauseHint: String {
        #if os(macOS)
        "Press Esc, or hold Start + Select (or Home) on your controller, for the pause menu while playing."
        #elseif os(tvOS)
        "Press Back on the Siri Remote, or hold Start + Select (or Home) on your controller, for the pause menu while playing."
        #else
        "Tap the pause button, or hold Start + Select (or Home) on your controller, for the pause menu while playing."
        #endif
    }

    /// Decodes PNG, JPEG, WebP and SVG (RomM's platform icons and backgrounds are SVG).
    static func image(from data: Data) -> PlatformImage? {
        #if os(macOS)
        return NSImage(data: data)
        #else
        if let image = UIImage(data: data) { return image }
        guard let svg = SVG(data: data) else { return nil }
        let longest = max(svg.size.width, svg.size.height, 1)
        return svg.rasterize(scale: max(2, 512 / longest))
        #endif
    }
}

/// A design size scaled for the platform (see `Platform.uiScale`).
@inline(__always) func px(_ v: CGFloat) -> CGFloat { v * Platform.uiScale }

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

extension PlatformImage {
    var aspect: CGFloat { size.width / max(size.height, 1) }
}

// MARK: Input differences

extension View {
    /// Pointer hover on Mac and iPad. On Apple TV, focus plays this role (see `tvButton`).
    @ViewBuilder func hover(_ perform: @escaping (Bool) -> Void) -> some View {
        #if os(tvOS)
        self
        #else
        onHover(perform: perform)
        #endif
    }

    /// Click or tap. On Apple TV, selection goes through `tvButton` instead.
    @ViewBuilder func tap(_ action: @escaping () -> Void) -> some View {
        #if os(tvOS)
        self
        #else
        onTapGesture(perform: action)
        #endif
    }

    /// On Apple TV, makes the whole view one focusable button that reports focus like hover.
    /// On Mac, iPhone and iPad, makes it a stop for controller browsing (see `PadNavigator`).
    @ViewBuilder func tvButton(focus: @escaping (Bool) -> Void, play: (() -> Void)? = nil,
                               action: @escaping () -> Void) -> some View {
        #if os(tvOS)
        Button(action: action) { self }.buttonStyle(FocusReportingStyle(onFocus: focus))
        #else
        padItem(play: play, focus: focus, action: action)
        #endif
    }

    /// Return / Escape and menu shortcuts where there's a keyboard.
    @ViewBuilder func shortcut(_ kind: ShortcutKind) -> some View {
        #if os(tvOS)
        self
        #else
        switch kind {
        case .confirm: keyboardShortcut(.defaultAction)
        case .cancel: keyboardShortcut(.cancelAction)
        case .back: keyboardShortcut("[", modifiers: .command)
        }
        #endif
    }

    /// Esc on Mac, the Menu/Back button on Apple TV. iPhone and iPad have neither; they use on-screen buttons.
    /// Pass nil to let the button do its default (on Apple TV, leave the app from the top level).
    @ViewBuilder func exitCommand(_ action: (() -> Void)?) -> some View {
        #if os(iOS)
        self
        #else
        onExitCommand(perform: action)
        #endif
    }

    /// A tooltip where there's a pointer.
    @ViewBuilder func tooltip(_ text: String) -> some View {
        #if os(tvOS)
        self
        #else
        help(text)
        #endif
    }

    /// Lets text be selected and copied where that's possible.
    @ViewBuilder func selectableText() -> some View {
        #if os(tvOS)
        self
        #else
        textSelection(.enabled)
        #endif
    }

    /// The Mac's small progress spinner.
    @ViewBuilder func smallControl() -> some View {
        #if os(macOS)
        controlSize(.small)
        #else
        self
        #endif
    }

    /// Hides the iPhone home indicator while a game is on screen.
    @ViewBuilder func persistentSystemOverlaysHiddenWhilePlaying() -> some View {
        #if os(iOS)
        persistentSystemOverlays(.hidden)
        #else
        self
        #endif
    }

    /// Apple TV's focus look for custom buttons: lifted, with a soft violet glow.
    func tvFocusLift() -> some View { modifier(TVFocusLift()) }
}

enum ShortcutKind { case confirm, cancel, back }

/// True when the window is narrower than RomM's "sm-and-down" breakpoint (960 pt): tabs move to a bottom bar.
private struct CompactNavKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var compactNav: Bool {
        get { self[CompactNavKey.self] }
        set { self[CompactNavKey.self] = newValue }
    }
}

private struct TVFocusLift: ViewModifier {
    #if os(tvOS)
    @Environment(\.isFocused) private var focused
    #endif
    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .scaleEffect(focused ? 1.08 : 1)
            .shadow(color: RTheme.primary.opacity(focused ? 0.55 : 0), radius: focused ? 18 : 0)
            .brightness(focused ? 0.06 : 0)
            .animation(RTheme.motionMed, value: focused)
        #else
        content
        #endif
    }
}

#if os(tvOS)
/// A button style that draws nothing itself and tells the label whether it has focus.
struct FocusReportingStyle: ButtonStyle {
    let onFocus: (Bool) -> Void
    func makeBody(configuration: Configuration) -> some View {
        FocusReader(onFocus: onFocus) { configuration.label }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }

    private struct FocusReader<Label: View>: View {
        @Environment(\.isFocused) private var focused
        let onFocus: (Bool) -> Void
        @ViewBuilder var label: Label
        var body: some View {
            label.onChange(of: focused, initial: true) { _, f in onFocus(f) }
        }
    }
}
#endif

/// A QR code, drawn crisp at any size (Apple TV sign-in: scan to approve on a phone).
struct QRCode: View {
    let text: String

    var body: some View {
        if let image = Self.make(text) {
            Image(decorative: image, scale: 1).interpolation(.none).resizable()
                .padding(px(8)).background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: px(8)))
        }
    }

    private static func make(_ text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
