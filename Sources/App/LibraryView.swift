import SwiftUI

/// The signed-in app: RomM's background art and nav bar over Home, Platforms, Collections, Search,
/// and platform, collection and game pages.
struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @State private var scrolled = false

    var body: some View {
        GeometryReader { geo in
            let compact = !Platform.isMac && !Platform.isTV && (Platform.isPhone || geo.size.width < 960)
            ScrollViewReader { proxy in
                page(compact: compact).environment(\.compactNav, compact)
                    .environment(\.padNavigator, Platform.isTV ? nil : model.pad)
                    .onAppear { startPad(geo.frame(in: .global), proxy) }
                    .onChange(of: geo.frame(in: .global)) { _, frame in model.pad.viewport = frame }
                    .onDisappear { model.pad.stop() }
                    #if os(iOS)
                    // A tap hands control back to touch and hides the controller highlight.
                    .simultaneousGesture(TapGesture().onEnded { model.pad.pointerUsed() })
                    #endif
            }
        }
    }

    private func startPad(_ frame: CGRect, _ proxy: ScrollViewProxy) {
        let pad = model.pad
        pad.viewport = frame
        pad.topInset = RTheme.navHeight
        pad.scrollTo = { id in withAnimation(RTheme.motionMed) { proxy.scrollTo(id, anchor: .center) } }
        pad.back = { [weak model] in model?.back() }
        pad.switchTab = { [weak model] step in
            guard let model else { return }
            let tabs = AppModel.Tab.allCases
            let i = tabs.firstIndex(of: model.tab) ?? 0
            model.path = []
            model.tab = tabs[(i + step + tabs.count) % tabs.count]
        }
        pad.start()
    }

    private func page(compact: Bool) -> some View {
        ZStack(alignment: .top) {
            BackgroundArt(url: model.backgroundArt)
            Group {
                switch model.path.last {
                case .game(let rom): GameDetailView(rom: rom).id(rom.id)
                case .platform(let platform): PlatformView(platform: platform).id(platform.id)
                case .collection(let c): CollectionView(collection: c).id(c.id)
                case nil:
                    switch model.tab {
                    case .home: HomeView(scrolled: $scrolled)
                    case .platforms: PlatformsIndexView()
                    case .collections: CollectionsIndexView()
                    case .search: SearchView()
                    }
                }
            }
            .padding(.top, RTheme.navHeight)
            .transition(.opacity)
            NavBar(scrolled: scrolled || !(model.path.isEmpty && model.tab == .home))
        }
        .animation(RTheme.motionMed, value: model.path)
        .animation(RTheme.motionMed, value: model.tab)
        .safeAreaInset(edge: .bottom, spacing: 0) { if compact { BottomNav() } }
        // At the top level the Apple TV remote's Back leaves the app, as tvOS users expect.
        .exitCommand(model.path.isEmpty ? nil : { model.back() })
    }
}

// MARK: Home.vue

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var scrolled: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(6)) {
                if model.platforms.isEmpty {
                    EmptyLibrary()
                } else {
                    if Platform.isPhone {
                        // Phones: the two cards share the width instead of scrolling off the edge.
                        HStack(spacing: px(12)) {
                            RandomPickWidget()
                            LibraryStatsWidget()
                        }
                        .padding(.horizontal, RTheme.rowPad).padding(.top, px(16)).padding(.bottom, px(24))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: px(14)) {
                                RandomPickWidget()
                                LibraryStatsWidget()
                            }
                            .padding(.horizontal, RTheme.rowPad).padding(.top, px(16)).padding(.bottom, px(24))
                        }
                    }

                    if !model.recent.isEmpty {
                        CardRow(icon: "play.fill", title: "Continue playing", count: model.recent.count) {
                            ForEach(model.recent) { GameCard(rom: $0, screenshot: true) }
                        }
                    }
                    if !model.recommended.isEmpty {
                        CardRow(icon: "lightbulb", title: "Recommended for you", count: model.recommended.count) {
                            ForEach(model.recommended, id: \.rom.id) { rec in
                                GameCard(rom: rec.rom, reason: rec.seed_rom_name)
                            }
                        }
                    }
                    if !model.recentlyAdded.isEmpty {
                        CardRow(icon: "sparkles", title: "Recently added", count: model.recentlyAdded.count) {
                            ForEach(model.recentlyAdded) { GameCard(rom: $0) }
                        }
                    }
                    CardRow(icon: "gamecontroller", title: "Platforms", count: model.platforms.count, gap: 16) {
                        ForEach(model.platforms) { PlatformTile(platform: $0) }
                    }
                    if !model.collections.isEmpty {
                        CardRow(icon: "bookmark", title: "Collections", count: model.collections.count, gap: 16) {
                            ForEach(model.collections) { CollectionTile(collection: $0) }
                        }
                    }
                }
            }
            .padding(.top, px(16))
            .padding(.bottom, px(48))
            .background(GeometryReader { g in
                Color.clear.preference(key: ScrollKey.self, value: g.frame(in: .named("home")).minY)
            })
        }
        .coordinateSpace(name: "home")
        .onPreferenceChange(ScrollKey.self) { y in scrolled = y < -4 }
    }

    private struct ScrollKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }
}

private struct EmptyLibrary: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: px(14)) {
            if model.loading {
                ProgressView().controlSize(.large)
                Text("Loading your library…").foregroundStyle(RTheme.fgMuted)
            } else {
                Image(systemName: "gamecontroller").font(.system(size: px(72))).foregroundStyle(RTheme.primary)
                    .shadow(color: RTheme.primary.opacity(0.5), radius: px(24))
                Text("Nothing to stream yet").font(.system(size: px(22), weight: .bold))
                Text("Turn on emulator streaming in RomM and add games for a streaming platform.")
                    .foregroundStyle(RTheme.fgMuted)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, px(120))
    }
}

// MARK: PlatformsIndex.vue

struct PlatformsIndexView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                PageHeader(title: "Platforms", count: model.platforms.count)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: px(16))], alignment: .leading, spacing: px(16)) {
                    ForEach(model.platforms) { PlatformTile(platform: $0, width: nil) }
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(60))
        }
    }
}

// MARK: Gallery PlatformHead / InfoPanel

struct PlatformView: View {
    @EnvironmentObject var model: AppModel
    let platform: RommClient.Platform

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(8)) {
                BackButton().padding(.top, px(20))
                let phone = Platform.isPhone
                let header = phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: px(16)))
                                   : AnyLayout(HStackLayout(alignment: .center, spacing: px(40)))
                header {
                    RemoteImage(url: model.platformIconURL(platform.slug), contentMode: .fit) { Color.clear }
                        .frame(width: px(phone ? 104 : 148), height: px(phone ? 104 : 148))
                        .frame(width: phone ? nil : px(200), height: phone ? nil : px(188))
                    VStack(alignment: .leading, spacing: px(0)) {
                        Text(platform.title).font(.system(size: px(phone ? 26 : 32), weight: .heavy)).tracking(px(-0.8))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: px(7)) {
                            InfoChip(text: "Playable", icon: "play.circle.fill", iconColor: RTheme.success)
                            if let emu = model.emulators[platform.slug] { InfoChip(text: emu, icon: "dot.radiowaves.left.and.right") }
                        }
                        .padding(.top, px(12)).padding(.bottom, px(22))
                        HStack(spacing: px(32)) {
                            Stat(value: "\(platform.rom_count)", label: "Games")
                        }
                    }
                }
                .padding(.vertical, px(Platform.isPhone ? 16 : 28))
                Rectangle().fill(RTheme.borderStrong).frame(height: px(1)).padding(.bottom, px(16))

                if let roms = model.romsByPlatform[platform.id] {
                    CardGallery(roms: roms)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, px(60))
                        .task { await model.loadRoms(platform) }
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(60))
        }
    }
}

/// RChip small translucent, radius 20.
struct InfoChip: View {
    let text: String
    var icon: String?
    var iconColor: Color = RTheme.fgSecondary

    var body: some View {
        HStack(spacing: px(5)) {
            if let icon { Image(systemName: icon).font(.system(size: px(11))).foregroundStyle(iconColor) }
            Text(text).font(.system(size: px(11), weight: .medium))
        }
        .foregroundStyle(RTheme.fgSecondary)
        .padding(.horizontal, px(10)).frame(height: px(24))
        .background(RoundedRectangle(cornerRadius: px(20)).fill(RTheme.surface))
    }
}

/// Stat.vue: 22px/700 value over a 10px uppercase label.
struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: px(3)) {
            Text(value).font(.system(size: px(22), weight: .bold)).monospacedDigit()
            Text(label.uppercased()).font(.system(size: px(10), weight: .bold)).tracking(px(0.8)).foregroundStyle(RTheme.fgMuted)
        }
    }
}

// MARK: Collections

struct CollectionsIndexView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                PageHeader(title: "Collections", count: model.collections.count)
                if model.collections.isEmpty {
                    VStack(spacing: px(10)) {
                        Image(systemName: "bookmark").font(.system(size: px(40))).foregroundStyle(RTheme.fgFaint)
                        Text("No collections yet").font(.system(size: px(17), weight: .semibold))
                        Text("Create collections in RomM's web app; they'll show up here.")
                            .font(.system(size: px(13))).foregroundStyle(RTheme.fgMuted)
                    }
                    .frame(maxWidth: .infinity).padding(.top, px(80))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: px(16))], alignment: .leading, spacing: px(20)) {
                        ForEach(model.collections) { CollectionTile(collection: $0) }
                    }
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(60))
        }
    }
}

struct CollectionTile: View {
    @EnvironmentObject var model: AppModel
    let collection: RommClient.Collection
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: px(10)) {
            ZStack {
                RTheme.coverPlaceholder
                if let path = collection.path_cover_large ?? collection.path_cover_small {
                    RemoteImage(url: model.client?.url(forPath: path)) { Color.clear }
                } else {
                    Image(systemName: "bookmark").font(.system(size: px(20))).foregroundStyle(RTheme.fgFaint)
                }
            }
            .frame(width: px(150), height: px(150) * 188 / 140)
            .clipShape(RoundedRectangle(cornerRadius: RTheme.radiusLg))
            .shadow(color: .black.opacity(hovering ? 0.6 : 0.2), radius: hovering ? 15 : 4, y: hovering ? 8 : 2)
            .scaleEffect(hovering ? 1.05 : 1)
            VStack(alignment: .leading, spacing: px(2)) {
                Text(collection.name).font(.system(size: px(12.5), weight: .semibold)).foregroundStyle(RTheme.fgSecondary).lineLimit(1)
                Text("\(collection.rom_count ?? 0) games").font(.system(size: px(11))).foregroundStyle(RTheme.fgMuted)
            }
        }
        .frame(width: px(150))
        .contentShape(Rectangle())
        .tap { model.open(.collection(collection)) }
        .hover { hovering = $0 }
        .tvButton(focus: { hovering = $0 }, action: { model.open(.collection(collection)) })
        .animation(RTheme.motionFast, value: hovering)
    }
}

struct CollectionView: View {
    @EnvironmentObject var model: AppModel
    let collection: RommClient.Collection

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(16)) {
                BackButton().padding(.top, px(20))
                PageHeader(title: collection.name, count: model.collectionRoms[collection.id]?.count)
                if let roms = model.collectionRoms[collection.id] {
                    CardGallery(roms: roms)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, px(60))
                        .task { await model.loadCollection(collection) }
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(60))
        }
    }
}

// MARK: Search

struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(16)) {
                PageHeader(title: "Search", count: model.searchText.isEmpty ? nil : model.searchResults.count)
                HStack(spacing: px(8)) {
                    Image(systemName: "magnifyingglass").font(.system(size: px(13))).foregroundStyle(RTheme.fgMuted)
                    TextField("Search games", text: $model.searchText)
                        .textFieldStyle(.plain).font(.system(size: px(13)))
                        .focused($focused)
                        .onChange(of: model.searchText) { model.runSearch() }
                    if !model.searchText.isEmpty {
                        Button { model.searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(RTheme.fgFaint)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, px(12))
                .frame(width: px(360), height: px(40))
                .background(RoundedRectangle(cornerRadius: px(8)).fill(RTheme.elevated))
                .overlay(RoundedRectangle(cornerRadius: px(8))
                    .strokeBorder(focused ? RTheme.primary : (hovering ? RTheme.borderStrong : RTheme.border)))
                .background(RoundedRectangle(cornerRadius: px(8)).stroke(RTheme.primary.opacity(focused ? 0.22 : 0), lineWidth: px(6)))
                .hover { hovering = $0 }
                .padding(.vertical, px(8))

                if model.searching {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, px(40))
                } else if !model.searchText.isEmpty && model.searchResults.isEmpty {
                    Text("No games match “\(model.searchText)”.").foregroundStyle(RTheme.fgMuted).padding(.top, px(20))
                } else {
                    CardGallery(roms: model.searchResults)
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(60))
        }
        .onAppear { focused = true }
    }
}
