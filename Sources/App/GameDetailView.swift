import SwiftUI

/// RomM's GameDetails view: cover column, header (title, meta line, tags), action row, tabs.
/// The page's background art becomes the game's cover.
struct GameDetailView: View {
    @EnvironmentObject var model: AppModel
    let rom: RommClient.Rom
    @State private var tab = "Overview"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(0)) {
                BackButton().padding(.top, px(20))
                // Phones stack the cover above the details.
                let layout = Platform.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                              : AnyLayout(HStackLayout(alignment: .top, spacing: px(52)))
                layout {
                    cover.padding(.top, Platform.isPhone ? 16 : px(40))
                    VStack(alignment: .leading, spacing: px(0)) {
                        header.padding(.top, px(24))
                        actions.padding(.top, px(6)).padding(.bottom, px(4))
                        tabs.padding(.top, px(14)).padding(.bottom, px(16))
                        overview
                    }
                    .frame(maxWidth: px(900), alignment: .leading)
                }
            }
            .padding(.horizontal, RTheme.rowPad)
            .padding(.bottom, px(32))
        }
        .onAppear { model.viewArt = model.coverURL(rom) }
        .onDisappear { model.viewArt = nil }
    }

    private var cover: some View {
        RemoteImage(url: model.coverURL(rom)) { CoverPlaceholder(title: rom.title) }
            .frame(width: RTheme.coverWidth, height: RTheme.coverWidth / 0.6667)
            .clipShape(RoundedRectangle(cornerRadius: RTheme.radiusLg))
            .shadow(color: .black.opacity(0.8), radius: px(24), y: px(24))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            Text(rom.title)
                .font(.system(size: Platform.isPhone ? 28 : px(38), weight: .heavy)).tracking(px(-0.76))
                .foregroundStyle(RTheme.fg)
                .shadow(color: .black.opacity(0.5), radius: px(10), y: px(2))
                .fixedSize(horizontal: false, vertical: true)
            metaLine
            tags
        }
    }

    private var metaLine: some View {
        WrapLayout(spacing: px(10)) {
            if let platform = model.platform(for: rom) {
                Button { model.open(.platform(platform)) } label: {
                    HStack(spacing: px(6)) {
                        RemoteImage(url: model.platformIconURL(platform.slug), contentMode: .fit) { Color.clear }
                            .frame(width: px(16), height: px(16))
                        Text(platform.title)
                    }
                }
                .buttonStyle(.plain)
            }
            if let year = rom.releaseYear {
                Text("·").opacity(0.3)
                Text(String(year))
            }
            if let emu = model.emulators[rom.platform_slug] {
                Text("·").opacity(0.3)
                Text("Streams with \(emu)")
            }
        }
        .font(.system(size: px(13.5)))
        .foregroundStyle(RTheme.fgSecondary)
    }

    private var tags: some View {
        WrapLayout(spacing: px(6)) {
            ForEach(rom.regions ?? [], id: \.self) { DetailTag(text: "\(Flags.region($0) ?? "") \($0)", tint: RTheme.info) }
            ForEach(rom.languages ?? [], id: \.self) { DetailTag(text: "\(Flags.language($0) ?? "") \($0)", tint: RTheme.primary) }
            ForEach(rom.metadatum?.genres ?? [], id: \.self) { DetailTag(text: $0, tint: nil) }
        }
    }

    private var actions: some View {
        HStack(spacing: px(10)) {
            PlayButton { model.play(rom) }
                .shortcut(.confirm)
            ControllerPill()
        }
        .padding(.top, px(12))
    }

    private var tabs: some View {
        HStack(spacing: px(0)) {
            ForEach(["Overview"], id: \.self) { name in
                VStack(spacing: px(0)) {
                    Text(name).font(.system(size: px(13), weight: .medium))
                        .foregroundStyle(tab == name ? RTheme.fg : RTheme.fgMuted)
                        .padding(.horizontal, px(18)).padding(.vertical, px(8))
                    RoundedRectangle(cornerRadius: px(2)).fill(tab == name ? RTheme.primary : .clear).frame(height: px(2))
                }
                .fixedSize()
            }
            Spacer()
        }
        .overlay(alignment: .bottom) { Rectangle().fill(RTheme.borderStrong).frame(height: px(1)) }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if let summary = rom.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: px(14.5))).lineSpacing(6)
                    .foregroundStyle(RTheme.fgSecondary)
                    .selectableText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: px(32)) {
                if let rating = rom.metadatum?.average_rating, rating > 0 {
                    Stat(value: String(format: "%.0f", rating), label: "Rating")
                }
                if let players = rom.metadatum?.player_count, !players.isEmpty { Stat(value: players, label: "Players") }
                if let year = rom.releaseYear { Stat(value: String(year), label: "Released") }
            }
            Text(Platform.pauseHint)
                .font(.system(size: px(11.5))).foregroundStyle(RTheme.fgFaint)
        }
    }
}

/// RTag small: 2px 9px, 11.5px, radius 6, tinted by tone.
private struct DetailTag: View {
    let text: String
    let tint: Color?

    var body: some View {
        Text(text).font(.system(size: px(11.5), weight: .medium))
            .foregroundStyle(tint ?? RTheme.fgSecondary)
            .padding(.horizontal, px(9)).padding(.vertical, px(2))
            .background(RoundedRectangle(cornerRadius: px(6)).fill((tint ?? .white).opacity(tint == nil ? 0.07 : 0.14)))
            .overlay(RoundedRectangle(cornerRadius: px(6)).strokeBorder((tint ?? .white).opacity(tint == nil ? 0.15 : 0.3)))
    }
}

/// GameActionButton large, emphasized: 44px white pill, 14px/600, play icon.
struct PlayButton: View {
    let action: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: px(8)) {
                Image(systemName: "play.fill").font(.system(size: px(15)))
                Text("Play").font(.system(size: px(14), weight: .semibold))
            }
            .foregroundStyle(RTheme.emphasisFg)
            .padding(.horizontal, px(24)).frame(height: px(44))
            .background(Capsule().fill(hovering ? RTheme.emphasisBgHover : RTheme.emphasisBg))
            .offset(y: hovering ? -1 : 0)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .hover { hovering = $0 }
        // With a controller on Mac, iPhone and iPad, the highlight lands on Play when the page opens.
        .padItem(preferred: true, glow: true, focus: { hovering = $0 }, action: action)
        #if os(tvOS)
        // On TV, land on Play when the page opens.
        .focused($focused)
        .task { try? await Task.sleep(for: .milliseconds(150)); focused = true }
        #endif
    }
}

/// Lays chips out in rows that wrap.
struct FlowChips<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { WrapLayout(spacing: px(8)) { content() } }
}

struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + (rowSpacing ?? spacing) * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + (rowSpacing ?? spacing)
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, sub) in subviews.enumerated() {
            let size = sub.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
