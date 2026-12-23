import HarborKit
import HarborPlayer
import Observation
import SwiftUI

extension LiveModel {
    /// Channels of every playlist whose copy is on this Mac; nothing is fetched for a search.
    func search(_ query: String) async -> [ChannelHit] {
        let all = known ? sources : await app.trackers.playlists(profile.syncId) + Self.local(files, profile.syncId)
        var got: [(source: PlaylistSource, playlist: LivePlaylist)] = []
        for s in all where s.kind != .epg { if let p = await library.kept(s) { got.append((s, p)) } }
        let lists = got
        return await Task.detached(priority: .userInitiated) { ChannelSearch.find(query, in: lists) }.value
    }
}

/// The channels a search found (live-tv-row.tsx).
struct FoundChannels: View {
    static let row = "channels"
    let live: LiveModel
    let nav: CardNav
    let hits: [ChannelHit]
    let columns: Int
    let chosen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Live TV"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), alignment: .leading, spacing: 12) {
                ForEach(hits) { h in
                    CardButton(id: CardID(row: Self.row, item: h.id), nav: nav, press: { _ in chosen(); live.play(h.channel) }) { lit in
                        HStack(spacing: 14) {
                            ChannelLogo(channel: h.channel, width: 44, height: 34).frame(width: 52, height: 44).background(Theme.canvas.opacity(0.6), in: .rect(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Circle().fill(Theme.danger).frame(width: 6, height: 6)
                                    Text(verbatim: h.channel.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                }
                                Text(verbatim: h.note).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).frame(height: 64)
                        .background(Theme.surface.mix(with: Theme.raised, by: lit ? 1 : 0), in: .rect(cornerRadius: 12))
                        .contentShape(Rectangle())
                        .animation(Motion.quick, value: lit)
                    }
                    .accessibilityLabel(tr("Play {name}", ["name": h.channel.name]))
                    .contextMenu { Button(tr("Play channel"), systemImage: "play") { chosen(); live.play(h.channel) } }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
        .id(Self.row)
    }
}

/// The featured channel running without sound behind its words (live-hero.tsx). One attempt: a
/// provider that refuses has a picture instead. Many allow one connection, so it lets go as soon
/// as the page isn't looked at or something is played.
@MainActor
@Observable
final class ChannelPreview {
    private(set) var player: Player?
    private(set) var playing = false
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var refused = Set<String>()

    func show(_ ch: LiveChannel?) {
        close()
        guard let ch, !ch.url.isEmpty, !refused.contains(ch.id) else { return }
        watch = Task { [weak self] in
            // Paging through them connects to none.
            guard (try? await Task.sleep(for: .milliseconds(900))) != nil, let self else { return }
            let p = Player(PlayerConfiguration(extra: [
                ("mute", "yes"), ("sub-auto", "no"), ("aid", "no"), ("panscan", "1.0"),
                ("demuxer-max-bytes", "24MiB"), ("demuxer-max-back-bytes", "2MiB"), ("demuxer-readahead-secs", "8"), ("stream-buffer-size", "1MiB"),
            ]))
            for (k, v) in StreamSetup.options(StreamOpening(url: ch.url, headers: ch.headers, live: true, networkOnly: true)) { p.set(k, v) }
            p.load(ch.url)
            player = p
            let began = Date()
            while (try? await Task.sleep(for: .milliseconds(300))) != nil {
                let s = p.state
                if s.error != nil || s.ended || (!s.started && Date().timeIntervalSince(began) > 25) { refused.insert(ch.id); return close() }
                if s.started, !s.waiting, !playing { withAnimation(.easeInOut(duration: 0.5)) { playing = true } }
            }
        }
    }

    func close() {
        watch?.cancel(); watch = nil
        guard let gone = player else { return }
        player = nil; playing = false
        Task { await gone.shutdown() }
    }
}
