import SwiftUI

/// RomM's sign-in look: purple and peach shapes behind a glass card, with RomMCast's own mark.
struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            // RomM's AuthLayout background: auth_background.svg, unblurred (shapes drawn until it loads).
            RemoteImage(url: model.defaultArt) { AuthBackground() }.ignoresSafeArea()
            VStack(spacing: px(22)) {
                VStack(spacing: px(12)) {
                    RomMCastMark(size: px(80))
                        .shadow(color: RTheme.primary.opacity(0.35), radius: px(16))
                    RomMCastWordmark(size: px(34))
                }

                if let pairing = model.pairing {
                    pairingContent(pairing)
                } else {
                    serverContent
                }
            }
            .padding(.vertical, px(32)).padding(.horizontal, px(24))
            .frame(width: Platform.isPhone ? 350 : px(440))
            .background(RoundedRectangle(cornerRadius: RTheme.radiusLg).fill(RTheme.authCard))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: RTheme.radiusLg))
            .shadow(color: .black.opacity(0.7), radius: px(30), y: px(20))
        }
        .preferredColorScheme(.dark)
    }

    private var serverContent: some View {
        VStack(spacing: px(18)) {
            VStack(spacing: px(6)) {
                Text("Connect to your RomM server").font(.system(size: RTheme.fontXl, weight: .bold))
                Text("Enter your RomM server's address. You'll approve this \(Platform.deviceKind) from RomM, so your password never leaves RomM.")
                    .font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgMuted)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: px(10)) {
                Image(systemName: "server.rack").foregroundStyle(RTheme.fgFaint)
                TextField("https://romm.example.com", text: $model.serverText)
                    .textFieldStyle(.plain)
                    .onSubmit { model.beginSignIn() }
            }
            .font(.system(size: RTheme.fontMd))
            .padding(.horizontal, px(12)).frame(height: px(40))
            .overlay(alignment: .bottom) { Rectangle().fill(RTheme.borderStrong).frame(height: px(1)) }

            Button { model.beginSignIn() } label: {
                Label("Continue", systemImage: "arrow.right.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(FlatPrimaryButton())
            .shortcut(.confirm)
        }
    }

    private func pairingContent(_ pairing: RommClient.DeviceInit) -> some View {
        VStack(spacing: px(18)) {
            VStack(spacing: px(6)) {
                Text("Approve this \(Platform.deviceKind)").font(.system(size: RTheme.fontXl, weight: .bold))
                Text("Open RomM, sign in, and approve this code.")
                    .font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgMuted)
            }
            Text(pairing.user_code)
                .font(.system(size: px(44), weight: .bold, design: .monospaced))
                .tracking(px(4))
                .foregroundStyle(RTheme.primaryHover)
                .selectableText()
                .padding(.vertical, px(12)).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: RTheme.radiusLg).fill(RTheme.surface))
            #if os(tvOS)
            // No browser on Apple TV: scan with a phone to open RomM's approval page.
            if let url = model.approvalURL() {
                HStack(spacing: px(16)) {
                    QRCode(text: url.absoluteString).frame(width: px(120), height: px(120))
                    Text("Scan with your phone, or open \(url.host() ?? "RomM") and enter the code.")
                        .font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            #else
            if let url = model.approvalURL() {
                Button { openURL(url) } label: {
                    Label("Open RomM to Approve", systemImage: "arrow.up.right.square").frame(maxWidth: .infinity)
                }
                .buttonStyle(FlatPrimaryButton())
                .shortcut(.confirm)
            }
            #endif
            HStack(spacing: px(8)) {
                ProgressView().smallControl()
                Text("Waiting for approval…").font(.system(size: RTheme.fontSm)).foregroundStyle(RTheme.fgMuted)
                Spacer()
                Button("Cancel") { model.cancelSignIn() }
                    .buttonStyle(.plain)
                    .font(.system(size: RTheme.fontSm, weight: .semibold))
                    .foregroundStyle(RTheme.primary)
            }
        }
    }
}

/// Approximates RomM's auth_background.svg: purple field, deep-purple blob top left, peach blob bottom right.
struct AuthBackground: View {
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Color(hex: 0x553E98)
                Ellipse().fill(Color(hex: 0x371F69))
                    .frame(width: w * 0.85, height: h * 1.1)
                    .rotationEffect(.degrees(-28))
                    .offset(x: -w * 0.36 + (drift ? 30 : -30), y: -h * 0.42 + (drift ? 8 : -8))
                Ellipse().fill(Color(hex: 0xF0A08A))
                    .frame(width: w * 0.7, height: h * 0.95)
                    .rotationEffect(.degrees(-30))
                    .offset(x: w * 0.42 + (drift ? -40 : 25), y: h * 0.5 + (drift ? 8 : -8))
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// RButton flat primary, full width: px(40)px, radius 8, #7459e3, 14px/500.
struct FlatPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: px(14), weight: .medium))
            .foregroundStyle(.white)
            .frame(height: px(40))
            .background(RoundedRectangle(cornerRadius: px(8)).fill(RTheme.primarySolid))
            .overlay(RoundedRectangle(cornerRadius: px(8)).fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0)))
            .tvFocusLift()
    }
}
