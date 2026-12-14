import SwiftUI

/// RomM's dark-theme design tokens (from rommapp/romm frontend/src/styles/tokens.css, AGPL-3.0).
enum RTheme {
    // Colors
    static let bg = Color(hex: 0x07070F)
    static let panel = Color(red: 16 / 255, green: 12 / 255, blue: 28 / 255, opacity: 0.97)
    static let surface = Color.white.opacity(0.07)
    static let surfaceHover = Color.white.opacity(0.12)
    static let elevated = Color.white.opacity(0.045)
    static let border = Color.white.opacity(0.07)
    static let borderStrong = Color.white.opacity(0.15)
    static let fg = Color.white
    static let fgSecondary = Color.white.opacity(0.83)
    static let fgMuted = Color.white.opacity(0.55)
    static let fgFaint = Color.white.opacity(0.45)
    static let primary = Color(hex: 0x8B74E8)
    /// RomMCast brand accent (the logo's signal arcs).
    static let peach = Color(hex: 0xF4B8A2)
    static let primaryHover = Color(hex: 0xA18FFF)
    static let primaryPressed = Color(hex: 0x6043C8)
    static let primarySolid = Color(hex: 0x7459E3)
    static let secondary = Color(hex: 0x9E8CD6)
    static let accent = Color(hex: 0xE1A38D)
    static let gold = Color(hex: 0xFFD700)
    static let overlayFg = Color.white.opacity(0.95)
    static let overlayFgSecondary = Color.white.opacity(0.85)
    static let overlayMuted = Color.white.opacity(0.7)
    static let overlayBorder = Color.white.opacity(0.12)
    static let overlayBorderStrong = Color.white.opacity(0.25)
    static let scrimSoft = Color.black.opacity(0.55)
    static let scrimStrong = Color.black.opacity(0.78)
    static let emphasisBg = Color.white
    static let emphasisBgHover = Color(hex: 0xE6E6E6)
    static let emphasisFg = Color(hex: 0x111117)
    static let fgFaintText = Color.white.opacity(0.45)
    static let glassBar = Color(hex: 0x07070F, opacity: 0.78)
    static let authCard = Color(hex: 0x0D1117, opacity: 0.65)
    static let success = Color(hex: 0x4ADE80)
    static let info = Color(hex: 0x93C5FD)
    static let danger = Color(hex: 0xFF5050)
    static let coverPlaceholder = Color(hex: 0x1A1A2E)
    static let coverPlaceholderBright = Color(hex: 0x252540)
    static let avatarGradient = LinearGradient(colors: [Color(hex: 0xA18FFF), Color(hex: 0x6043C8)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    // Auth background shapes
    static let authDeep = Color(hex: 0x2E1F5C)
    static let authMid = Color(hex: 0x553E98)
    static let authPeach = Color(hex: 0xF0A08A)

    // Sizes
    static let navHeight: CGFloat = px(58)
    static let navPillHeight: CGFloat = px(38)
    static var cardArtHeight: CGFloat { Platform.isPhone ? 180 : px(237) }   // 158 / 0.6667, RomM's default card
    static let cardArtWidth: CGFloat = px(158)
    static let heroWidth: CGFloat = px(300)
    static let heroHeight: CGFloat = px(169)
    static var coverWidth: CGFloat { Platform.isPhone ? 150 : px(240) }
    static var rowPad: CGFloat { Platform.isPhone ? 16 : px(36) }

    // Radii
    static let radiusChip: CGFloat = px(6)
    static let radiusArt: CGFloat = px(8)
    static let radiusLg: CGFloat = px(10)
    static let radiusCard: CGFloat = px(14)
    static let radiusXl: CGFloat = px(20)

    // Type sizes
    static let fontSm: CGFloat = px(11.5)
    static let fontMd: CGFloat = px(13)
    static let fontLg: CGFloat = px(14.5)
    static let fontXl: CGFloat = px(17)
    static let font2xl: CGFloat = px(22)
    static let font3xl: CGFloat = px(32)
    static let font4xl: CGFloat = px(38)

    static let motionFast = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.15)
    static let motionMed = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// RomM's pill button: brand-primary fill for the main action, translucent surface otherwise.
struct RButtonStyle: ButtonStyle {
    var prominent = false
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        RButtonBody(configuration: configuration, prominent: prominent, large: large)
    }

    private struct RButtonBody: View {
        let configuration: ButtonStyle.Configuration
        let prominent: Bool
        let large: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: large ? RTheme.fontLg : RTheme.fontMd, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, px(large ? 26 : 16))
                .frame(height: px(large ? 46 : 34))
                .background(Capsule().fill(fill))
                .overlay(Capsule().strokeBorder(prominent ? .clear : RTheme.border))
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(RTheme.motionFast, value: configuration.isPressed)
                .hover { hovering = $0 }
                .tvFocusLift()
        }

        private var fill: Color {
            if prominent {
                return configuration.isPressed ? RTheme.primaryPressed : (hovering ? RTheme.primaryHover : RTheme.primarySolid)
            }
            return hovering ? RTheme.surfaceHover : RTheme.surface
        }
    }
}

/// A small rounded label, like RomM's RChip.
struct RChip: View {
    let text: String
    var icon: String?
    var tint: Color = RTheme.surface

    var body: some View {
        HStack(spacing: px(5)) {
            if let icon { Image(systemName: icon).font(.system(size: px(10), weight: .semibold)) }
            Text(text).font(.system(size: RTheme.fontSm, weight: .medium))
        }
        .foregroundStyle(RTheme.fgSecondary)
        .padding(.horizontal, px(9))
        .frame(height: px(24))
        .background(RoundedRectangle(cornerRadius: RTheme.radiusChip).fill(tint))
        .overlay(RoundedRectangle(cornerRadius: RTheme.radiusChip).strokeBorder(RTheme.border))
    }
}

/// Section heading used above RomM's horizontal shelves.
struct RSectionHeader: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: px(8)) {
            Text(title).font(.system(size: RTheme.fontXl, weight: .bold)).foregroundStyle(RTheme.fg)
            if let count { Text("\(count)").font(.system(size: RTheme.fontMd)).foregroundStyle(RTheme.fgFaint) }
            Spacer()
        }
    }
}
