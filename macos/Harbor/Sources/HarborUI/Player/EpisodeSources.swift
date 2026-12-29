import HarborKit
import SwiftUI

/// The sources of an episode beside the film, under the addons that gave them (streams-view.tsx): to play it from,
/// or to save it from.
struct EpisodeSources: View {
    let model: PlayerModel
    let list: SourceList
    let video: Video
    let title: TitleRef
    let meta: Meta?
    let saving: Bool
    let back: () -> Void
    @State private var opened: Set<String> = []
    @State private var touched = false
    @State private var fault: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                IconChip(icon: "chevron.backward", label: tr("Back"), action: back)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("S{s} E{e}", ["s": video.season, "e": video.episode])).font(Typeface.caption).foregroundStyle(.white.opacity(0.6))
                    Text(saving ? "\(tr("Download")) · \(video.label)" : video.label).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
            if let fault {
                Text(fault).font(Typeface.small).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.danger.opacity(0.14), in: .rect(cornerRadius: 10)).padding(.horizontal, 12).padding(.bottom, 10).transition(.opacity)
            }
            if list.groups.isEmpty { waiting } else { found }
        }
        .onAppear { list.group() }
        .onChange(of: list.desk.found.raw) { group() }
        .onChange(of: list.busy) { group() }
        .onDisappear { list.holding = false; list.stop() }
    }

    private func group() {
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) {
            list.group()
            if !touched, opened.isEmpty, let first = list.groups.first { opened = [first.id] }
        }
    }

    private var waiting: some View {
        VStack(spacing: 12) {
            if list.busy { ProgressView().controlSize(.small) }
            Text(list.busy ? tr("Searching sources…") : tr("No sources found for this episode.")).font(Typeface.body).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48).transition(.opacity)
    }

    private var found: some View {
        let n = list.groups.reduce(0) { $0 + $1.rows.count }, by = ["n": n, "count": list.groups.count]
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(n == 1 ? tr("{n} source across {count} addons", by) : tr("{n} sources across {count} addons", by)).contentTransition(.numericText())
                Spacer(minLength: 0)
                if list.busy { HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(tr("loading more…")) }.transition(.opacity) }
            }
            .font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 16).padding(.bottom, 8)
            ScrollView(.vertical) {
                LazyVStack(spacing: 6) { ForEach(list.groups) { g in group(g).transition(.opacity) } }
                    .padding(.horizontal, 10).padding(.bottom, 12)
            }
            .onHover { on in if on { list.holding = true } else if list.letGo() { group() } }
        }
        .transition(.opacity)
    }

    private func group(_ g: SourceSwitch.Group) -> some View {
        let open = opened.contains(g.id), n = g.rows.count
        return VStack(spacing: 2) {
            Button {
                touched = true
                withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { if open { opened.remove(g.id) } else { opened.insert(g.id) } }
            } label: {
                HStack(spacing: 11) {
                    SourceAddonMark(logo: list.logos[g.id], name: g.name).frame(width: 30, height: 30).background(.white.opacity(0.1)).clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text((n == 1 ? tr("{n} source", ["n": n]) : tr("{n} sources", ["n": n])) + (g.instant > 0 ? tr(" · {n} instant", ["n": g.instant]) : ""))
                            .font(Typeface.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6)).rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 10).frame(height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(g.rows) { r in
                    var r = r
                    let _ = (r.isPlaying = video.id == model.request.videoId && r.source.parsed.stream.sourceKey == model.request.url)
                    SwitchRow(model: model, list: list, row: r, grouped: true) { pick(r) }
                }
                .padding(.horizontal, 4)
                .transition(.opacity)
            }
        }
        .padding(.bottom, open ? 4 : 0)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.06)))
        .clipShape(.rect(cornerRadius: 12))
    }

    private func pick(_ r: SourceSwitch.Row) {
        if saving { return save(r) }
        model.app?.asking(r.source.parsed) { model.play(r.source, episode: video, of: title, meta: meta, key: r.id) }
    }

    // MARK: Saving it

    private func fail(_ why: String) { withAnimation(Motion.quick) { fault = why } }

    private func save(_ r: SourceSwitch.Row) {
        guard let app = model.app, model.connecting.now == nil else { return }
        let s = r.source.parsed, center = app.extras.downloads
        withAnimation(Motion.quick) { fault = nil }
        model.connecting.run(.init(key: r.id, video: video, saving: true)) {
            let desk = await app.extras.debrids.current(), torrent = TorrentSource(s.stream) != nil
            let peers = torrent && SourceRoute.ofDownload(s, held: SourceRoute.isHeld(s, by: desk.slugs), by: desk.slugs, torrents: app.extras.debrids.torrents) == .peers
            if peers, let now = model.opened?.torrent, now.infoHash.lowercased() == s.stream.infoHash?.lowercased() {
                return fail(tr("This torrent is already playing. Choose another source to avoid interrupting playback."))
            }
            if torrent, !peers, (try? await desk.link(s, episode: EpisodeHint(season: video.season, episode: video.episode))) == nil {
                if !Task.isCancelled { fail(tr("Couldn't prepare this download. Try another source.")) }
                return
            }
            guard !Task.isCancelled else { return }
            // Another one may have been begun meanwhile.
            if center.item(title: title.id, video: video.id)?.active != true, center.add(title, video: video, videoId: video.id, source: s) == nil {
                return fail(tr("Couldn't start this download. Try another source."))
            }
            model.tools.tell("\(tr("Added to downloads")) · \(NextAheadDesk.name(video))", for: 4)
            back()
        }
    }
}
