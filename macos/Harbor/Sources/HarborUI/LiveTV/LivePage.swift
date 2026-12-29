import HarborKit
import SwiftUI

/// Live TV: its first page, all channels, the guide, or several at once (views/live.tsx).
struct LivePage: View {
    let model: AppModel
    let live: LiveModel
    @Bindable var browse: LiveBrowse
    @State private var nav = CardNav()
    @State private var size: CGSize = .zero
    @State private var details: ChannelLook?
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bare: Bool { browse.mode == .multiview && model.wide }
    private var active: Bool { model.pages.isEmpty && !searching && live.form == nil && live.removing == nil && details == nil }

    var body: some View {
        ZStack {
            if live.known, live.sources.isEmpty {
                if live.borrowed { BorrowedNote(model: model, live: live) } else { PlaylistWelcome(live: live) }
            } else if live.known {
                VStack(spacing: 0) {
                    if !bare { header.transition(.opacity.combined(with: .move(edge: .top))) }
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: live.sources.isEmpty)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: browse.mode)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: bare)
        .animation(Motion.quick, value: live.phase)
        .animation(Motion.quick, value: live.guideError)
        .modifier(PlaylistSheets(live: live))
        .sheet(item: $details) { ch in ChannelDetails(live: live, channel: ch.channel, slot: ch.slot) { details = nil }.panelHost() }
        .onAppear { live.appear() }
        .onDisappear { live.disappear() }
    }

    // MARK: Head

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeading(title: tr("nav.live")) { PillPicker(modes, value: $browse.mode) }
            HStack(spacing: 10) {
                PlaylistMenu(live: live)
                RefreshButton(live: live)
                if browse.mode != .multiview {
                    PageSearchField(prompt: live.lineup.map { tr("Search {n} channels", ["n": $0.channels.count.formatted()]) } ?? tr("Search channels"), text: $browse.query, focus: $searching)
                        .frame(maxWidth: 340)
                        .onSubmit { searching = false }
                        .onExitCommand { if browse.query.isEmpty { searching = false } else { browse.query = "" } }
                }
                Spacer(minLength: 0)
                if live.guideLoading {
                    HStack(spacing: 7) { ProgressView().controlSize(.small); Text(tr("Loading the guide")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }.transition(.opacity)
                }
                if model.active?.isPrimary == false { SharedChoice(model: model, live: live) }
            }
            .padding(.horizontal, Theme.pageInset)
            if let why = live.guideError, live.guide == nil {
                HStack(spacing: 10) {
                    Text(tr("EPG failed:")).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    Text(verbatim: why).foregroundStyle(Theme.inkMuted).lineLimit(1).help(why)
                    Spacer(minLength: 0)
                    Button(tr("Try again")) { live.loadGuide(force: true) }.buttonStyle(PillButton())
                    Button { live.guideError = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Dismiss"))
                }
                .font(Typeface.body)
                .padding(.leading, 16).padding(.trailing, 8).frame(height: 44)
                .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
                .padding(.horizontal, Theme.pageInset)
                .transition(.opacity)
            }
        }
        .padding(.bottom, 14)
    }

    private var modes: [(value: LiveBrowse.Mode, label: String)] { [(.home, tr("Home")), (.grid, tr("Grid")), (.guide, tr("TV guide")), (.multiview, tr("Multiview"))] }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if browse.mode == .multiview {
            // Of every playlist: whether the one that is shown came through doesn't matter here.
            MultiviewPage(model: model, desk: live.multi, active: active, focused: $focused, escape: browse.goBack).transition(.opacity)
        } else { channels }
    }

    @ViewBuilder private var channels: some View {
        switch live.phase {
        case .loading:
            LivePlaceholder(width: size.width).transition(.opacity)
        case .failed(let why):
            ScrollView { LiveFailureView(failure: why, retry: { live.load(force: true) }, edit: live.borrowed || live.active == nil ? nil : { live.form = live.active.map { PlaylistDraft(form: PlaylistForm($0), of: $0) } }) }.transition(.opacity)
        case .ready:
            Group {
                switch browse.mode {
                case .home:
                    LiveHomeView(model: model, live: live, nav: nav, width: size.width, active: active, focused: $focused, details: { details = ChannelLook(channel: $0) })
                case .grid, .guide, .multiview:
                    LiveGridView(model: model, live: live, browse: browse, nav: nav, width: size.width, active: active, focused: $focused, details: { details = ChannelLook(channel: $0, slot: $1) })
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
        }
    }
}

private struct RefreshButton: View {
    let live: LiveModel

    var body: some View {
        Button { live.load(force: true) } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(live.refreshing ? 360 : 0))
                .animation(live.refreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: live.refreshing)
        }
        .buttonStyle(PillButton(large: true))
        .disabled(live.refreshing)
        .help(live.playlist.map { tr("Last updated {ago}", ["ago": LiveWords.ago($0.fetchedAt, live.now)]) } ?? tr("Refresh playlist"))
        .accessibilityLabel(tr("Refresh playlist"))
    }
}

/// Whose playlists a profile watches: the primary's, or its own.
struct SharedChoice: View {
    let model: AppModel
    let live: LiveModel

    var body: some View {
        if let main = model.primary {
            Segments(options: [(false, tr("Use {name}'s", ["name": main.name])), (true, tr("Use my own"))], picked: !live.borrowed) { own in
                Task { await model.useOwn(LivePlaylists.key, own); await live.readSources() }
            }
        }
    }
}

struct BorrowedNote: View {
    let model: AppModel
    let live: LiveModel

    var body: some View {
        VStack(spacing: 0) {
            PageNote(symbol: "antenna.radiowaves.left.and.right", title: tr("No playlist"), text: tr("This profile uses {name}'s playlists, and there are none yet.", ["name": model.primary?.name ?? ""]),
                     action: (tr("Use my own"), { Task { await model.useOwn(LivePlaylists.key, true); await live.readSources() } }))
        }
        .frame(maxHeight: .infinity)
    }
}

/// Cards' places while a playlist is on its way for the first time.
private struct LivePlaceholder: View {
    let width: CGFloat

    var body: some View {
        let g = GridFit(width: width - Theme.pageInset * 2)
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: GridFit.gap) {
                    ForEach(0..<g.columns, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 10) {
                            RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface).frame(width: g.cell, height: ChannelCard.picture(g.cell))
                            Capsule().fill(Theme.elevated.opacity(0.7)).frame(width: g.cell * 0.6, height: 10)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// How many channel cards stand side by side, and how wide.
struct GridFit: Equatable {
    static let gap: CGFloat = 18, line: CGFloat = 26
    let columns: Int
    let cell: CGFloat

    init(width: CGFloat, target: CGFloat = 212) {
        let w = max(width, 200)
        columns = max(2, Int(((w + Self.gap) / (target + Self.gap)).rounded()))
        cell = ((w - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)).rounded(.down)
    }

    func row(follows: Bool) -> CGFloat { ChannelCard.height(cell, follows: follows) + Self.line }
}

/// What the details are open on.
struct ChannelLook: Identifiable {
    var channel: LiveChannel
    var slot: GuideSlot?
    var id: String { "\(channel.id)|\(slot?.startMs ?? 0)" }
}
