import SwiftUI

// Native versions of RomM's frontend components (rommapp/romm frontend/src, AGPL-3.0).
// Sizes, colors and states follow the RomM source; each type names the component it mirrors.

// MARK: BackgroundArt.vue

/// Fixed full-window art, blurred 28px at 45% brightness, scaled 1.08, under RomM's two-gradient overlay.
/// Crossfades over 0.7s when the art changes.
struct BackgroundArt: View {
    let url: URL?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RTheme.bg
                RemoteImage(url: url) { Color.clear }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .scaleEffect(1.08)
                    .blur(radius: px(28))
                    .brightness(-0.55 * 0.5)      // ≈ CSS brightness(0.45) on mid-tones
                    .opacity(0.9)
                    .id(url)
                    .transition(.opacity)
                // linear-gradient(to right, bg 72% 0%, bg 30% 55%, bg 55% 100%)
                LinearGradient(stops: [
                    .init(color: RTheme.bg.opacity(0.72), location: 0),
                    .init(color: RTheme.bg.opacity(0.30), location: 0.55),
                    .init(color: RTheme.bg.opacity(0.55), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
                // linear-gradient(to bottom, bg 10% 0%, bg 0% 35%, bg 70% 72%, bg 92% 100%)
                LinearGradient(stops: [
                    .init(color: RTheme.bg.opacity(0.10), location: 0),
                    .init(color: RTheme.bg.opacity(0.0), location: 0.35),
                    .init(color: RTheme.bg.opacity(0.70), location: 0.72),
                    .init(color: RTheme.bg.opacity(0.92), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 0.7), value: url)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: Brand

/// RomMCast's app mark: the icon's rounded square, scaled.
struct RomMCastMark: View {
    var size: CGFloat
    var body: some View {
        Image("RomMCastMark").resizable().interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }
}

/// "RomMCast" set thin and airy: white "RomM", "Cast" in the logo's neon gradient.
struct RomMCastWordmark: View {
    var size: CGFloat
    static let neon = LinearGradient(colors: [Color(hex: 0x4FC3FF), Color(hex: 0xB44BFF), Color(hex: 0xFF5FA2), Color(hex: 0xFF9A4D)],
                                     startPoint: .leading, endPoint: .trailing)
    var body: some View {
        HStack(spacing: 0) {
            Text("RomM").foregroundStyle(.white)
            Text("Cast").foregroundStyle(Self.neon)
        }
        .font(.system(size: size, weight: .light))
        .kerning(size * 0.04)
        .fixedSize()
    }
}

// MARK: BottomNav.vue (phones)

struct BottomNav: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                let selected = model.tab == tab && model.path.isEmpty
                Button { model.path = []; model.tab = tab } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon).font(.system(size: 18, weight: .medium))
                        Text(tab.rawValue).font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(selected ? RTheme.primary : RTheme.fgMuted)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
            }
        }
        .padding(.horizontal, 8)
        .background {
            ZStack(alignment: .top) {
                Rectangle().fill(.ultraThinMaterial).overlay(RTheme.glassBar)
                Rectangle().fill(RTheme.border).frame(height: 1)
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: AppNav.vue

struct NavBar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.compactNav) private var compact
    var scrolled = false

    private func bar(labels: Bool) -> some View {
        HStack(spacing: px(16)) {
            HStack {
                Button { model.path = []; model.tab = .home } label: {
                    HStack(spacing: px(12)) {
                        RomMCastMark(size: px(44))
                        if labels { RomMCastWordmark(size: px(26)) }
                    }
                }
                .buttonStyle(.plain)
                .tooltip("Home")
                Spacer(minLength: px(0))
            }
            .frame(minWidth: compact ? nil : px(labels ? 190 : 44), maxWidth: .infinity)

            // On narrow screens RomM moves these to a bottom bar (BottomNav).
            if !compact { SegmentedTabs(labels: labels).fixedSize() }

            HStack(spacing: px(10)) {
                Spacer(minLength: px(0))
                ControllerPill(compact: true)
                UserMenu()
            }
            .frame(minWidth: compact ? nil : px(200), maxWidth: .infinity)
        }
    }

    var body: some View {
        // RomM's grid: 1fr | auto | 1fr, so the tabs stay centered; labels always shown, as in RomM on desktop.
        bar(labels: true)
        .padding(.leading, Platform.isMac ? 78 : RTheme.rowPad)    // clear the Mac's traffic lights
        .padding(.trailing, RTheme.rowPad)
        .frame(height: RTheme.navHeight)
        .background {
            ZStack(alignment: .bottom) {
                Rectangle().fill(.ultraThinMaterial).overlay(RTheme.glassBar)
                Rectangle().fill(RTheme.border).frame(height: px(1))
            }
            .opacity(scrolled ? 1 : 0)
            .animation(RTheme.motionMed, value: scrolled)
            .ignoresSafeArea()
        }
    }
}

/// RSegmentedControl variant="tab" with AppNav's violet-tint indicator.
private struct SegmentedTabs: View {
    @EnvironmentObject var model: AppModel
    var labels = true
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: px(2)) {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                TabItem(tab: tab, selected: model.tab == tab && model.path.isEmpty, labels: labels, ns: indicator) {
                    model.path = []
                    model.tab = tab
                }
            }
        }
        .padding(px(4))
        .background(Capsule().fill(RTheme.surface))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(RTheme.borderStrong))
        .animation(RTheme.motionMed, value: model.tab)
    }

    private struct TabItem: View {
        let tab: AppModel.Tab
        let selected: Bool
        let labels: Bool
        let ns: Namespace.ID
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: px(6)) {
                    Image(systemName: tab.icon).font(.system(size: px(13), weight: .medium)).frame(width: px(16))
                    if labels { Text(tab.rawValue).font(.system(size: px(13.5), weight: .medium)) }
                }
                .foregroundStyle(selected ? RTheme.primary : (hovering ? RTheme.fg : RTheme.fgSecondary))
                .padding(.horizontal, px(labels ? 22 : 14))
                .frame(minHeight: px(34))
                .tooltip(tab.rawValue)
                .background {
                    if selected {
                        // color-mix(brand-primary 14%, surface)
                        Capsule().fill(RTheme.primary.opacity(0.14)).background(Capsule().fill(RTheme.surface))
                            .matchedGeometryEffect(id: "indicator", in: ns)
                    } else if hovering {
                        Capsule().fill(RTheme.surfaceHover)
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .hover { hovering = $0 }
            .padItem(glow: true, focus: { hovering = $0 }, action: action)
        }
    }
}

struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1)
            .animation(RTheme.motionFast, value: configuration.isPressed)
            .tvFocusLift()
    }
}

/// UserMenu.vue trigger: 38px pill, 30px avatar, username, chevron.
struct UserMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.compactNav) private var compact
    @State private var hovering = false

    var body: some View {
        Menu {
            Section("Account") {
                if let user = model.user { Text(user.username) }
                if let host = model.client?.baseURL.host() { Text(host) }
            }
            Divider()
            Button("Reload Library") { Task { await model.loadLibrary() } }
            Button("Sign Out") { model.signOut() }
        } label: {
            HStack(spacing: px(8)) {
                Avatar(size: px(30))
                if !compact {
                    Text(model.user?.username ?? "Account").font(.system(size: px(13), weight: .medium)).foregroundStyle(RTheme.fg)
                    Image(systemName: "chevron.down").font(.system(size: px(10), weight: .semibold)).foregroundStyle(RTheme.fgMuted)
                }
            }
            .padding(.leading, px(3)).padding(.trailing, compact ? 3 : px(12))
            .frame(height: RTheme.navPillHeight)
            .background(Capsule().fill(hovering ? RTheme.surfaceHover : RTheme.surface))
            .overlay(Capsule().strokeBorder(RTheme.borderStrong))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .hover { hovering = $0 }
    }
}

struct Avatar: View {
    @EnvironmentObject var model: AppModel
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(RTheme.avatarGradient)
            if let path = model.user?.avatar_path, !path.isEmpty,
               let url = model.client?.url(forPath: "/assets/romm/assets/\(path)") {
                RemoteImage(url: url) { initial }.clipShape(Circle())
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.5)).foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
    }

    private var initial: some View {
        Text(String(model.user?.username.prefix(1).uppercased() ?? "?"))
            .font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white)
    }
}

/// Not in RomM: shows which controller this app will send to the game.
struct ControllerPill: View {
    @EnvironmentObject var model: AppModel
    /// Icon only (name in the tooltip), for the nav bar.
    var compact = false

    var body: some View {
        let connected = model.controllerName != nil
        HStack(spacing: px(7)) {
            Image(systemName: connected ? "gamecontroller.fill" : "gamecontroller").font(.system(size: px(14)))
            if !compact {
                Text(model.controllerName ?? "No controller").font(.system(size: px(12), weight: .medium)).lineLimit(1)
            }
        }
        .overlay(alignment: .topTrailing) {
            Circle().fill(connected ? RTheme.success : RTheme.fgFaint).frame(width: px(7), height: px(7))
                .overlay(Circle().strokeBorder(RTheme.bg, lineWidth: px(1.5)))
                .offset(x: compact ? 4 : -2, y: px(-3))
                .opacity(compact ? 1 : 0)
        }
        .foregroundStyle(connected ? RTheme.fgSecondary : RTheme.fgFaint)
        .padding(.horizontal, compact ? 0 : 12)
        .frame(width: compact ? RTheme.navPillHeight : nil, height: RTheme.navPillHeight)
        .background(Capsule().fill(RTheme.surface))
        .overlay(Capsule().strokeBorder(RTheme.borderStrong))
        .tooltip(model.controllerName.map { "\($0) connected" } ?? "No controller connected")
    }
}

// MARK: RTag / RChip

/// RTag x-small: 1px 7px padding, 10.5px/500, radius 6, surface fill, strong border.
struct RTag: View {
    let text: String
    var large = false

    var body: some View {
        Text(text)
            .font(.system(size: large ? 12 : 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(RTheme.fgSecondary)
            .padding(.horizontal, large ? 10 : 7).padding(.vertical, large ? 4 : 2)
            .background(RoundedRectangle(cornerRadius: RTheme.radiusChip).fill(RTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: RTheme.radiusChip).strokeBorder(RTheme.borderStrong))
    }
}

// MARK: CardRow.vue

/// A titled, horizontally scrolling row with RomM's head (icon, title, count) and edge arrows.
struct CardRow<Content: View>: View {
    let icon: String
    let title: String
    var count: Int?
    var gap: CGFloat = 12
    @ViewBuilder var content: () -> Content
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: px(0)) {
            HStack(spacing: px(10)) {
                Image(systemName: icon).font(.system(size: px(16))).frame(width: px(20)).opacity(0.6)
                Text(title).font(.system(size: px(14.5), weight: .semibold)).tracking(px(0.15))
                if let count { RTag(text: "\(count)") }
            }
            .foregroundStyle(RTheme.fgSecondary)
            .padding(.horizontal, RTheme.rowPad)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: gap) {
                        Color.clear.frame(width: px(0)).id("start")
                        content()
                        Color.clear.frame(width: px(0)).id("end")
                    }
                    .padding(.horizontal, RTheme.rowPad)
                    .padding(.top, px(16)).padding(.bottom, px(20))
                }
                .overlay {
                    if hovering {
                        HStack {
                            RowArrow(icon: "chevron.left") { withAnimation(RTheme.motionMed) { proxy.scrollTo("start", anchor: .leading) } }
                            Spacer()
                            RowArrow(icon: "chevron.right") { withAnimation(RTheme.motionMed) { proxy.scrollTo("end", anchor: .trailing) } }
                        }
                        .padding(.horizontal, px(8))
                        .transition(.opacity)
                    }
                }
            }
        }
        .padding(.bottom, 22 - 20)
        .hover { h in withAnimation(RTheme.motionFast) { hovering = h } }
    }
}

private struct RowArrow: View {
    let icon: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: px(14), weight: .semibold))
                .foregroundStyle(hovering ? RTheme.overlayFg : RTheme.overlayFgSecondary)
                .frame(width: px(40), height: px(40))
                .background(RoundedRectangle(cornerRadius: px(8)).fill(Color.black.opacity(hovering ? 0.88 : 0.78)))
        }
        .buttonStyle(PressScale(scale: 0.96))
        .hover { hovering = $0 }
    }
}

// MARK: GameCard.vue + GameCover + CardFlags + CoverArtPip + RecommendationReason

struct GameCard: View {
    @EnvironmentObject var model: AppModel
    let rom: RommClient.Rom
    var height: CGFloat = RTheme.cardArtHeight
    /// Continue-playing cards show the latest screenshot with the box art as a pip.
    var screenshot = false
    var reason: String?
    /// Caps how wide very wide box art can get (phone grid columns).
    var maxWidth: CGFloat?
    @State private var hovering = false
    @State private var artWidth: CGFloat = RTheme.cardArtHeight * 0.6667

    var body: some View {
        VStack(spacing: px(7)) {
            ZStack {
                NaturalImage(url: screenshot ? model.screenshotURL(rom) : model.coverURL(rom), height: height,
                             defaultAspect: screenshot ? 4 / 3 : 0.6667, minAspect: 0.5,
                             maxAspect: maxWidth.map { min(2.0, $0 / height) } ?? 2.0) {
                    CoverPlaceholder(title: rom.title)
                }
                .background(GeometryReader { g in Color.clear.preference(key: WidthKey.self, value: g.size.width) })

                chrome
            }
            .background(RTheme.coverPlaceholder)
            .clipShape(RoundedRectangle(cornerRadius: RTheme.radiusArt))
            .shadow(color: .black.opacity(hovering ? 0.6 : 0), radius: px(15), y: px(8))
            .scaleEffect(hovering ? 1.05 : 1)
            .tap { model.open(.game(rom)) }

            VStack(spacing: px(4)) {
                Text(rom.title)
                    .font(.system(size: RTheme.fontSm))
                    .foregroundStyle(hovering ? RTheme.fg : RTheme.fgSecondary)
                    .lineLimit(1).truncationMode(.tail)
                if let reason {
                    HStack(spacing: px(3)) {
                        Image(systemName: "play.fill").font(.system(size: px(8))).offset(y: px(-1))
                        Text(reason).lineLimit(1)
                    }
                    .font(.system(size: px(10.5), weight: .medium))
                    .foregroundStyle(RTheme.fgFaint)
                }
            }
            .frame(width: artWidth)
        }
        .onPreferenceChange(WidthKey.self) { artWidth = $0 }
        .hover { h in
            hovering = h
            model.hoverCard(model.coverURL(rom), h)
        }
        .tvButton(focus: { f in
            hovering = f
            model.hoverCard(model.coverURL(rom), f)
        }, play: { model.play(rom) }, action: { model.open(.game(rom)) })
        .animation(.easeOut(duration: 0.18), value: hovering)
    }

    @ViewBuilder private var chrome: some View {
        // Hover scrim: black 45% → 10% → 10% → 60%
        LinearGradient(stops: [
            .init(color: .black.opacity(0.45), location: 0), .init(color: .black.opacity(0.10), location: 0.35),
            .init(color: .black.opacity(0.10), location: 0.55), .init(color: .black.opacity(0.60), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .opacity(hovering ? 1 : 0)
        .allowsHitTesting(false)

        // Play CTA (emphasized white circle)
        if hovering && !Platform.isTV {   // on Apple TV, select opens the game; Play is on its page
            PlayCircle { model.play(rom) }
                .tooltip("Play \(rom.title)")
                .transition(.opacity)
        }

        // Platform icon top-right; flags bottom-left; cover pip bottom-right.
        VStack {
            HStack {
                Spacer()
                RemoteImage(url: model.platformIconURL(rom.platform_slug), contentMode: .fit) { Color.clear }
                    .frame(width: px(16), height: px(16))
                    .padding(px(3))
                    .background(Circle().fill(RTheme.scrimStrong))
                    .overlay(Circle().strokeBorder(RTheme.overlayBorder))
            }
            Spacer()
            HStack(alignment: .bottom) {
                CardFlags(rom: rom).opacity(hovering ? 0 : 1)
                Spacer()
                if screenshot {
                    RemoteImage(url: model.coverURL(rom, large: false)) { RTheme.coverPlaceholder }
                        .frame(width: px(55), height: px(55) / 0.6667)
                        .clipShape(RoundedRectangle(cornerRadius: px(4)))
                        .overlay(RoundedRectangle(cornerRadius: px(4)).strokeBorder(RTheme.overlayBorder, lineWidth: px(1.5)))
                        .shadow(color: .black.opacity(0.45), radius: px(4), y: px(2))
                        .opacity(hovering ? 0 : 1)
                        .offset(x: px(1), y: px(1))
                }
            }
        }
        .padding(px(7))
        .allowsHitTesting(false)
    }

    private struct WidthKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }
}

/// The emphasized 40px white Play circle on cards.
struct PlayCircle: View {
    var size: CGFloat = 40
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill").font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(RTheme.emphasisFg)
                .frame(width: size, height: size)
                .background(Circle().fill(hovering ? RTheme.emphasisBgHover : RTheme.emphasisBg))
                .offset(y: hovering ? -1 : 0)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .hover { hovering = $0 }
    }
}

/// CardFlags.vue: one chip of region flags, one of language flags, up to 3 each.
struct CardFlags: View {
    let rom: RommClient.Rom

    var body: some View {
        let regions = (rom.regions ?? []).compactMap(Flags.region).prefix(3)
        let languages = (rom.languages ?? []).compactMap(Flags.language).prefix(3)
        HStack(spacing: px(4)) {
            if !regions.isEmpty { chip(regions.joined()) }
            if !languages.isEmpty { chip(languages.joined()) }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.system(size: px(12)))
            .padding(.horizontal, px(5)).padding(.vertical, px(2))
            .background(Capsule().fill(RTheme.scrimSoft))
            .overlay(Capsule().strokeBorder(RTheme.overlayBorder))
    }
}

// MARK: Tile.vue (platform row tile)

struct PlatformTile: View {
    @EnvironmentObject var model: AppModel
    let platform: RommClient.Platform
    var width: CGFloat? = 150
    @State private var hovering = false

    var body: some View {
        VStack(spacing: px(12)) {
            RemoteImage(url: model.platformIconURL(platform.slug), contentMode: .fit) {
                Image(systemName: "gamecontroller").font(.system(size: px(36))).foregroundStyle(RTheme.fgFaint)
            }
            .frame(width: px(72), height: px(72))
            .opacity(hovering ? 1 : 0.9)
            .scaleEffect(hovering ? 1.05 : 1)
            VStack(spacing: px(3)) {
                Text(platform.title)
                    .font(.system(size: px(12), weight: .semibold)).lineSpacing(2)
                    .foregroundStyle(RTheme.fgSecondary).multilineTextAlignment(.center).lineLimit(2)
                Text("\(platform.rom_count) \(platform.rom_count == 1 ? "game" : "games")")
                    .font(.system(size: px(11))).foregroundStyle(RTheme.fgMuted)
            }
        }
        .padding(.top, px(24)).padding(.horizontal, px(16)).padding(.bottom, px(18))
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .background(RoundedRectangle(cornerRadius: RTheme.radiusCard).fill(hovering ? RTheme.surface : RTheme.elevated))
        .overlay(RoundedRectangle(cornerRadius: RTheme.radiusCard).strokeBorder(hovering ? RTheme.borderStrong : RTheme.border))
        .contentShape(Rectangle())
        .tap { model.open(.platform(platform)) }
        .hover { hovering = $0 }
        .tvButton(focus: { hovering = $0 }, action: { model.open(.platform(platform)) })
        .animation(RTheme.motionFast, value: hovering)
    }
}

// MARK: Home widgets (WidgetCard.vue)

struct WidgetCard<Content: View, Action: View>: View {
    let title: String
    var width: CGFloat? = 220
    @ViewBuilder var action: () -> Action
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            Text(title.uppercased()).font(.system(size: px(10.5), weight: .bold)).tracking(px(0.84))
                .foregroundStyle(RTheme.fgMuted)
            content()
        }
        .padding(px(16))
        .frame(width: Platform.isPhone ? nil : width.map { px($0) }, height: px(128), alignment: .topLeading)
        .frame(maxWidth: Platform.isPhone ? .infinity : nil)
        .background(RoundedRectangle(cornerRadius: RTheme.radiusLg).fill(RTheme.elevated))
        .overlay(RoundedRectangle(cornerRadius: RTheme.radiusLg).strokeBorder(RTheme.border))
        .overlay(alignment: .topTrailing) { action().padding(px(10)) }
    }
}

struct RandomPickWidget: View {
    @EnvironmentObject var model: AppModel
    @State private var hoverName = false

    var body: some View {
        WidgetCard(title: "Random pick") {
            Button { Task { await model.shuffleRandomPick() } } label: {
                Image(systemName: "dice").font(.system(size: px(15))).foregroundStyle(RTheme.fgSecondary)
                    .frame(width: px(32), height: px(32)).contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .tooltip("Pick another")
        } content: {
            if let rom = model.randomPick {
                HStack(alignment: .top, spacing: px(10)) {
                    NaturalImage(url: model.coverURL(rom, large: false), height: px(70)) { RTheme.coverPlaceholder }
                        .clipShape(RoundedRectangle(cornerRadius: px(4)))
                    VStack(alignment: .leading, spacing: px(4)) {
                        Text(rom.title).font(.system(size: px(12.5), weight: .semibold)).lineSpacing(1).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(hoverName ? RTheme.primary : RTheme.fg)
                            .hover { hoverName = $0 }
                        HStack(spacing: px(5)) {
                            RemoteImage(url: model.platformIconURL(rom.platform_slug), contentMode: .fit) { Color.clear }
                                .frame(width: px(14), height: px(14))
                            Text(rom.platform_display_name ?? rom.platform_slug).font(.system(size: px(11))).lineLimit(1)
                        }
                        .foregroundStyle(RTheme.fgMuted)
                        Spacer(minLength: px(0))
                        HStack(spacing: px(6)) {
                            if let year = rom.releaseYear { Text(String(year)).font(.system(size: px(11))).foregroundStyle(RTheme.fgMuted) }
                            if let region = rom.regions?.first {
                                Text(Flags.region(region) ?? region).font(.system(size: px(11)))
                                    .fixedSize()
                                    .padding(.horizontal, px(7)).frame(height: px(20))
                                    .background(Capsule().fill(RTheme.surface))
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .tap { model.open(.game(rom)) }
                    .tvButton(focus: { hoverName = $0 }, play: { model.play(rom) }, action: { model.open(.game(rom)) })
                }
            } else {
                Spacer()
            }
        }
    }
}

struct LibraryStatsWidget: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        WidgetCard(title: "Library stats") { EmptyView() } content: {
            VStack(spacing: px(6)) {
                row("Games", icon: "opticaldisc", value: model.stats?.ROMS)
                row("Platforms", icon: "gamecontroller", value: model.stats?.PLATFORMS)
                row("Favorites", icon: "heart", value: model.collections.first(where: { $0.is_favorite == true })?.rom_count ?? 0)
            }
        }
    }

    private func row(_ label: String, icon: String, value: Int?) -> some View {
        HStack {
            HStack(spacing: px(5)) {
                Image(systemName: icon).font(.system(size: px(10)))
                Text(label)
            }
            .foregroundStyle(RTheme.fgMuted)
            Spacer()
            Text(value.map(String.init) ?? "–").fontWeight(.bold).monospacedDigit().foregroundStyle(RTheme.fg)
        }
        .font(.system(size: px(12.5)))
    }
}

// MARK: PageHeader.vue

struct PageHeader: View {
    let title: String
    var count: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: px(16)) {
            HStack(alignment: .center, spacing: px(12)) {
                Text(title).font(.system(size: px(32), weight: .heavy)).tracking(px(-0.8)).foregroundStyle(RTheme.fg)
                if let count { RTag(text: "\(count)", large: true) }
            }
            .padding(.bottom, px(8))
            Rectangle().fill(RTheme.border).frame(height: px(1))
        }
        .padding(.top, px(32))
    }
}

struct BackButton: View {
    @EnvironmentObject var model: AppModel
    @State private var hovering = false

    var body: some View {
        Button { model.back() } label: {
            HStack(spacing: px(6)) {
                Image(systemName: "chevron.left").font(.system(size: px(11), weight: .bold))
                Text("Back")
            }
            .font(.system(size: px(13), weight: .medium))
            .foregroundStyle(hovering ? RTheme.fg : RTheme.fgSecondary)
            .padding(.horizontal, px(12)).frame(height: px(32))
            .background(Capsule().fill(hovering ? RTheme.surfaceHover : RTheme.surface))
            .overlay(Capsule().strokeBorder(RTheme.borderStrong))
        }
        .buttonStyle(PressScale())
        .hover { hovering = $0 }
        .padItem(glow: true, focus: { hovering = $0 }, action: { model.back() })
        .shortcut(.back)
    }
}

/// Packs cards in rows like RomM's gallery: fixed height, natural widths, 12px gap, 18px row spacing.
struct CardGallery: View {
    let roms: [RommClient.Rom]

    var body: some View {
        if Platform.isPhone {
            // Phones: two even columns.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: px(10)), GridItem(.flexible(), spacing: px(10))],
                      alignment: .center, spacing: px(18)) {
                ForEach(roms) { GameCard(rom: $0, height: 136, maxWidth: 186).frame(maxWidth: .infinity) }
            }
        } else {
            WrapLayout(spacing: px(12), rowSpacing: px(18)) {
                ForEach(roms) { GameCard(rom: $0) }
            }
        }
    }
}
