import HarborKit
import SwiftUI

/// The TV guide in the search's panel (guide-modal.tsx): what is on, without going to Live TV.
struct SearchGuide: View {
    let model: AppModel
    let search: SearchModel
    let live: LiveModel
    let browse: LiveBrowse
    let nav: CardNav
    let active: Bool
    let width: CGFloat
    @State private var details: ChannelLook?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Text(tr("TV Guide")).font(Typeface.title).foregroundStyle(Theme.ink).lineLimit(1)
                if live.channelSources.count > 1 {
                    SortMenu(options: live.channelSources.map { ($0.id, $0.name) }, value: Binding(get: { live.activeId ?? "" }, set: { live.select($0) }), symbol: nil).transition(.opacity)
                }
                Spacer(minLength: 12)
                Button { search.stepBack() } label: { Label(tr("Close"), systemImage: "xmark") }.buttonStyle(PillButton(large: true))
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, 22)
            inside.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(Motion.quick, value: live.phase)
        .animation(Motion.quick, value: browse.shown.isEmpty)
        .sheet(item: $details) { d in ChannelDetails(live: live, channel: d.channel, slot: d.slot) { details = nil }.panelHost() }
        .task {
            live.appear()
            live.over = browse
            browse.find()
            if !live.known { await live.readSources() }
        }
        .onDisappear {
            live.disappear()
            if live.over === browse { live.over = nil }
        }
        // The film or channel that starts from here isn't left under a guide.
        .onChange(of: model.playback?.id) { _, now in if now != nil { search.leaveGuide() } }
    }

    @ViewBuilder private var inside: some View {
        if live.known, live.channelSources.isEmpty {
            note("tv", tr("No Live TV playlists yet"), tr("Add an M3U or Xtream playlist in Settings → Live TV to use the guide."))
        } else if case .failed(let why) = live.phase {
            ScrollView { LiveFailureView(failure: why, retry: { live.load(force: true) }) }.keys(self).transition(.opacity)
        } else if live.lineup == nil {
            ProgressView().controlSize(.regular).frame(maxWidth: .infinity, maxHeight: .infinity).keys(self).transition(.opacity)
        } else if live.lineup?.channels.isEmpty == true {
            note("tv", tr("No channels"), tr("This playlist hasn't been loaded yet, or it has no channels."))
        } else {
            LiveGridView(model: model, live: live, browse: browse, nav: nav, width: width, active: active && details == nil, focused: $focused,
                         escape: { search.escape(model) }, details: { details = ChannelLook(channel: $0, slot: $1) })
                .transition(.opacity)
        }
    }

    private func note(_ symbol: String, _ title: String, _ text: String) -> some View {
        ScrollView { PageNote(symbol: symbol, title: title, text: text) }.keys(self).transition(.opacity)
    }

    fileprivate func keyed(_ content: some View) -> some View { content.cardKeys(nav, focused: $focused, when: active && details == nil, model: model, escape: { search.escape(model) }) }
}

private extension View {
    func keys(_ g: SearchGuide) -> some View { g.keyed(self) }
}
