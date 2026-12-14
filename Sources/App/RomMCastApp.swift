import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@main
struct RomMCastApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() { Migration.run() }

    var body: some Scene {
        #if os(macOS)
        WindowGroup("RomMCast") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: px(1120), minHeight: px(640))   // room for RomM's full nav bar
                .preferredColorScheme(.dark)
                .onAppear { delegate.model = model }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: px(1320), height: px(840))
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Sign Out") { model.signOut() }
                    .disabled(model.screen == .signIn)
            }
            CommandGroup(after: .toolbar) {
                Button("Reload Library") { Task { await model.loadLibrary() } }
                    .keyboardShortcut("r")
                    .disabled(model.screen != .library)
            }
        }
        #else
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            // iOS and tvOS suspend a backgrounded app's connections, so save and hand the container back first.
            guard phase == .background, model.player != nil else { return }
            #if os(iOS)
            var task = UIBackgroundTaskIdentifier.invalid
            task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task) }
            Task { @MainActor in
                await model.prepareToQuit()
                UIApplication.shared.endBackgroundTask(task)
            }
            #else
            Task { @MainActor in await model.prepareToQuit() }
            #endif
        }
        #endif
    }
}

#if os(macOS)
/// Saves and releases a running game when the app quits, so the container isn't left claimed.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.player != nil else { return .terminateNow }
        Task { @MainActor in
            await model.prepareToQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

#endif

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            RTheme.bg.ignoresSafeArea()
            switch model.screen {
            case .signIn: SignInView()
            case .library: LibraryView()
            case .playing:
                if let player = model.player { PlayerView(session: player) }
            }
        }
        .foregroundStyle(RTheme.fg)
        .overlay(alignment: .top) {
            if let toast = model.controllerToast {
                ControllerToast(text: toast, connected: model.controllerName != nil)
                    .padding(.top, model.screen == .library ? RTheme.navHeight + 8 : 24)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(RTheme.motionMed, value: model.controllerToast)
        .alert("Something went wrong", isPresented: Binding(get: { model.error != nil },
                                                            set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
}

/// RomM-style toast: dark panel with a colored status icon.
struct ControllerToast: View {
    let text: String
    let connected: Bool

    var body: some View {
        HStack(spacing: px(10)) {
            Image(systemName: connected ? "gamecontroller.fill" : "gamecontroller")
                .font(.system(size: px(15), weight: .semibold))
                .foregroundStyle(connected ? RTheme.success : RTheme.accent)
            Text(text).font(.system(size: RTheme.fontMd, weight: .semibold))
        }
        .foregroundStyle(RTheme.fg)
        .padding(.horizontal, px(16)).frame(height: px(40))
        .background(Capsule().fill(RTheme.panel))
        .overlay(Capsule().strokeBorder(RTheme.borderStrong))
        .shadow(color: .black.opacity(0.5), radius: px(16), y: px(8))
    }
}
