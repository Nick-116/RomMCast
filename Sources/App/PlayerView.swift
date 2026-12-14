import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: PlayerSession

    var body: some View {
        #if os(tvOS)
        // Keep controller buttons in the game: otherwise tvOS treats B as Back and leaves the stream.
        GameInputHost { content.environmentObject(model) }
            .ignoresSafeArea()
        #else
        content
        #endif
    }

    private var content: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoLayerView(layer: session.video.layer).ignoresSafeArea()

            #if os(iOS)
            if session.showingVideo && !session.menuOpen {
                // Touch has no Esc key: a small pause button, top corner.
                Button { session.menuOpen = true } label: {
                    Image(systemName: "pause.fill").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(RTheme.borderStrong))
                }
                .buttonStyle(PressScale())
                .opacity(0.75)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(16)
            }
            #endif

            if !session.showingVideo {
                LoadingScreen(session: session)
                    .transition(.opacity)
            }

            if session.menuOpen {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .tap { session.menuOpen = false }
                VStack(alignment: .leading, spacing: px(18)) {
                    HStack(spacing: px(14)) {
                        RemoteImage(url: model.coverURL(session.rom)) { CoverPlaceholder(title: session.rom.title) }
                            .frame(width: px(60), height: px(90))
                            .clipShape(RoundedRectangle(cornerRadius: px(6)))
                        VStack(alignment: .leading, spacing: px(4)) {
                            Text("PAUSED").font(.system(size: px(10.5), weight: .bold)).tracking(px(0.8))
                                .foregroundStyle(RTheme.secondary)
                            Text(session.rom.title).font(.system(size: RTheme.fontXl, weight: .bold))
                                .lineLimit(2)
                        }
                    }
                    ControllerPill()
                    VStack(spacing: px(10)) {
                        Button { session.menuOpen = false } label: {
                            Label("Resume", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(RButtonStyle(prominent: session.menuSelection == 0))
                        .shortcut(.cancel)
                        .hover { if $0 { session.menuSelection = 0 } }
                        Button { session.exit() } label: {
                            Label("Save and Exit", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(RButtonStyle(prominent: session.menuSelection == 1))
                        .hover { if $0 { session.menuSelection = 1 } }
                    }
                    .onKeyPress(.upArrow) { session.menuSelection = 0; return .handled }
                    .onKeyPress(.downArrow) { session.menuSelection = 1; return .handled }
                    .onKeyPress(.return) { session.handleMenu(.confirm); return .handled }
                    Text("A select  ·  B resume  ·  hold Start + Select or Home to open")
                        .font(.system(size: px(10.5))).foregroundStyle(RTheme.fgFaint)
                }
                .padding(px(24))
                .frame(width: px(340))
                .background(RoundedRectangle(cornerRadius: RTheme.radiusCard).fill(RTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: RTheme.radiusCard).strokeBorder(RTheme.borderStrong))
                .shadow(color: .black.opacity(0.7), radius: px(40), y: px(20))
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }

            if session.saving {
                SavingOverlay(session: session)
                    .transition(.opacity)
            }
        }
        .animation(RTheme.motionMed, value: session.saving)
        .animation(RTheme.motionMed, value: session.menuOpen)
        .animation(RTheme.motionMed, value: session.showingVideo)
        .exitCommand { session.menuOpen.toggle() }
        .persistentSystemOverlaysHiddenWhilePlaying()
        .focusable()
        .focusEffectDisabled()
    }
}

/// Shown after Save and Exit while RomM saves the game, so a slow save doesn't look like a freeze.
private struct SavingOverlay: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: PlayerSession
    @State private var spin = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: px(18)) {
                ZStack {
                    Circle().stroke(RTheme.borderStrong, lineWidth: px(4))
                    Circle().trim(from: 0, to: 0.28)
                        .stroke(RomMCastWordmark.neon, style: StrokeStyle(lineWidth: px(4), lineCap: .round))
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spin)
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: px(20), weight: .semibold))
                        .foregroundStyle(RTheme.fgMuted)
                }
                .frame(width: px(64), height: px(64))
                VStack(spacing: px(6)) {
                    Text("Saving…").font(.system(size: RTheme.fontXl, weight: .bold))
                    Text("Saving your progress to RomM. This can take a few seconds.")
                        .font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgMuted)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, px(32)).padding(.vertical, px(28))
            .frame(maxWidth: px(320))
            .background(RoundedRectangle(cornerRadius: RTheme.radiusCard).fill(RTheme.panel))
            .overlay(RoundedRectangle(cornerRadius: RTheme.radiusCard).strokeBorder(RTheme.borderStrong))
            .shadow(color: .black.opacity(0.7), radius: px(40), y: px(20))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Saving your game")
        .onAppear { spin = true }
    }
}

/// Shown while RomM starts the container: blurred cover art, the cover, and progress.
private struct LoadingScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: PlayerSession

    var body: some View {
        ZStack {
            RTheme.bg
            RemoteImage(url: model.coverURL(session.rom)) { Color.clear }
                .blur(radius: px(70)).opacity(0.5)
                .clipped()
            VStack(spacing: px(22)) {
                RemoteImage(url: model.coverURL(session.rom)) { CoverPlaceholder(title: session.rom.title) }
                    .frame(width: px(180), height: px(270))
                    .clipShape(RoundedRectangle(cornerRadius: RTheme.radiusLg))
                    .shadow(color: .black.opacity(0.8), radius: px(24), y: px(20))
                Text(session.rom.title).font(.system(size: RTheme.font2xl, weight: .heavy))
                HStack(spacing: px(10)) {
                    ProgressView().smallControl()
                    Text(session.status).font(.system(size: RTheme.fontMd)).foregroundStyle(RTheme.fgMuted)
                }
                Text(Platform.pauseHint).font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgFaint)
                    .multilineTextAlignment(.center).padding(.horizontal, px(40))
            }
        }
        .ignoresSafeArea()
    }
}

/// Hosts the AVSampleBufferDisplayLayer that shows decoded frames.
#if os(macOS)
struct VideoLayerView: NSViewRepresentable {
    let layer: CALayer

    func makeNSView(context: Context) -> NSView {
        let view = LayerHostView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.hosted = layer
        view.layer?.addSublayer(layer)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class LayerHostView: NSView {
        var hosted: CALayer?
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hosted?.frame = bounds
            CATransaction.commit()
        }
    }
}
#else
struct VideoLayerView: UIViewRepresentable {
    let layer: CALayer

    func makeUIView(context: Context) -> UIView {
        let view = LayerHostView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.hosted = layer
        view.layer.addSublayer(layer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class LayerHostView: UIView {
        var hosted: CALayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hosted?.frame = bounds
            CATransaction.commit()
        }
    }
}
#endif

#if os(tvOS)
import GameController

/// Hosts the player inside a GCEventViewController with controller UI interaction off, so every controller
/// button (and the Siri Remote) reaches the GameController framework instead of tvOS's focus and Back handling.
struct GameInputHost<Content: View>: UIViewControllerRepresentable {
    @ViewBuilder var content: Content

    func makeUIViewController(context: Context) -> GCEventViewController {
        let host = GCEventViewController()
        host.controllerUserInteractionEnabled = false
        let child = UIHostingController(rootView: content)
        child.view.backgroundColor = .black
        host.addChild(child)
        child.view.frame = host.view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(child.view)
        child.didMove(toParent: host)
        return host
    }

    func updateUIViewController(_ host: GCEventViewController, context: Context) {
        (host.children.first as? UIHostingController<Content>)?.rootView = content
    }
}
#endif
