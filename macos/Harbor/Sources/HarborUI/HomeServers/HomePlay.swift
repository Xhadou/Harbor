import HarborKit
import HarborPlayer
import SwiftUI

/// A home server's copy as it is played.
public struct HomePlay: Hashable, Sendable {
    var copy: ServerCopy
    var playback: ServerPlayback

    /// "Plex · Living Room · Direct play".
    @MainActor var line: String { "\(copy.connection.provider.label) · \(copy.connection.name) · \(playback.direct ? tr("Direct play") : tr("Transcode"))" }

    /// Tells mpv what to send along for this file, and nothing for any other.
    @MainActor static func hand(_ home: HomePlay?, to player: Player) {
        player.command(["change-list", "http-header-fields", "clr", ""])
        for (k, v) in home?.playback.headers ?? [:] where !(k + v).contains(where: \.isNewline) { player.command(["change-list", "http-header-fields", "append", "\(k): \(v)"]) }
    }
}

extension PlaybackRequest {
    @MainActor mutating func take(_ h: HomePlay) {
        home = h
        url = h.playback.url
        addon = h.copy.connection.name
        bingeGroup = nil
        sourceLabel = h.line
        hdr = HeldCopy.server(h.copy).parsed.hdrFormat?.rawValue
    }

    /// The file that plays goes on into this episode.
    func holds(_ v: Video) -> Bool {
        guard let home, let end = home.copy.version.episodeEnd ?? home.copy.item.identity.episodeEnd, let s = home.copy.version.season ?? home.copy.item.identity.season else { return false }
        return v.season == s && v.episode <= end
    }

    /// What names the source: a link, or a server's copy without the way in. The only one to keep.
    var kept: String { home?.copy.address ?? url }
}

extension AppModel {
    // MARK: What there is at home

    /// The files of what is asked for that are at home already: each server's, in the order the
    /// servers were connected.
    func held(_ r: SourcesRequest) async -> [HeldCopy] {
        guard let p = active, !servers.enabled.isEmpty, let identity = identity(r) else { return [] }
        await servers.settled()
        guard active?.syncId == p.syncId else { return [] }
        let items = servers.items, on = servers.enabled
        return await Task.detached(priority: .userInitiated) { items.matching(identity).copies(on).map(HeldCopy.server) }.value
    }

    /// As the servers know it: by any id it has, and the episode.
    func identity(_ r: SourcesRequest) -> ServerIdentity? {
        let n = asked(r)
        if !r.title.isMovie, n.season == nil || n.episode == nil { return nil }
        let ids = ids(r.title)
        return ids.isEmpty ? nil : ServerIdentity(ids: ids, season: r.title.isMovie ? nil : n.season, episode: r.title.isMovie ? nil : n.episode)
    }

    func ids(_ t: TitleRef) -> [String] { [t.id, browse?.ids.tmdb(t.id), browse?.ids.imdb(t.id)].compactMap { $0 }.filter { $0.hasPrefix("tt") || $0.hasPrefix("tmdb:") } }

    // MARK: Play

    /// Play where the title may be at home too: there, online, or a question, as the profile has it
    /// (playback-policy.ts). `carriesOn`: Continue Watching, which goes back to the link it was on.
    func atHome(_ r: SourcesRequest, carriesOn: Bool = false, else online: @escaping @MainActor () -> Void) {
        guard playbackPlace != .online, !servers.enabled.isEmpty else { return online() }
        if carriesOn, flag("rememberLastStream"), let last = lastSource(r.title), last.videoId == r.videoId, !ServerCopy.isAddress(last.url) { return online() }
        fits(r.title) { [self] in
            Task {
                let copies = await held(r).compactMap { if case .server(let c) = $0 { c } else { nil } }
                switch playbackPlace.decide(local: 0, copies: copies, preferred: setting("preferredMediaServerId")?.string) {
                case .online, .local: online()
                case .server(let c): _ = await play(.server(c), for: r)
                case .choose: chooseCopy(of: r, copies.map(HeldCopy.server), online: online)
                }
            }
        }
    }

    /// Plays a copy at home. False when it can't be, which has then been said.
    @discardableResult
    func play(_ copy: HeldCopy, for r: SourcesRequest, meta known: Meta? = nil) async -> Bool {
        guard let p = active else { return false }
        async let details = known == nil ? soon(r.title) : known
        do {
            let request: PlaybackRequest
            switch copy {
            case .server(let c):
                let startMs = await startMs(r, c)
                let home = try await servers.open(c, startMs: startMs ?? 0)
                var made = PlaybackRequest(title: r.title, meta: await details, videoId: r.videoId, url: "", startMs: startMs)
                made.take(home)
                request = made
            }
            guard active?.syncId == p.syncId else { return false }
            desk.drop()
            // On a turn of its own, or the window's bar stays over the player.
            try? await Task.sleep(for: .milliseconds(30))
            start(request)
            return true
        } catch {
            let e = error as? ServerError ?? .unreachable
            say(e == .unreachable ? tr("Server unavailable") : e.text, "exclamationmark.triangle")
            return false
        }
    }

    /// The title's episodes, for the next one; a server at home plays without the internet too.
    func soon(_ t: TitleRef) async -> Meta? {
        await withTaskGroup(of: Meta?.self) { group in
            group.addTask { try? await self.meta(t) }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Where it was left, here or on the server, whichever was later.
    private func startMs(_ r: SourcesRequest, _ c: ServerCopy) async -> Int? {
        let here = r.startMs ?? resumeMs(r.title, videoId: r.videoId)
        guard flag("resumePlayback"), c.connection.readsProgress, let there = c.item.progress else { return here }
        let own = await place(of: r.title)
        return there.startMs(own: own.flatMap { r.title.isMovie || $0.state?.videoId == r.videoId ? $0.mtimeMs : nil }) ?? here
    }

    /// The next episode from the server this one came from.
    func nextAtHome(after req: PlaybackRequest, _ next: Video) async -> PlaybackRequest? {
        guard let now = req.home else { return nil }
        let r = SourcesRequest(title: req.title, videoId: next.id, episode: next)
        for case .server(let c) in await held(r) where c.connection.id == now.copy.connection.id {
            guard let home = try? await servers.open(c, startMs: 0) else { return nil }
            var out = PlaybackRequest(title: req.title, meta: req.meta, videoId: next.id, url: "")
            out.take(home)
            remember(out)
            return out
        }
        return nil
    }

    func homeReporter(for r: PlaybackRequest) -> HomeReporter? {
        guard servers.enabled.contains(where: \.writesProgress) || r.home?.playback.sessionId != nil else { return nil }
        return HomeReporter(servers: servers, home: r.home, identity: identity(SourcesRequest(title: r.title, videoId: r.videoId)), point: point(r.title.id))
    }
}

/// Tells the servers that have what is playing how far it got, wherever it is played from, and ends
/// a server's conversion with it (progress-sync.ts).
@MainActor
final class HomeReporter {
    private let servers: HomeServers
    private let home: HomePlay?
    private var identity: ServerIdentity?
    private var reports: ServerReports

    init(servers: HomeServers, home: HomePlay?, identity: ServerIdentity?, point: Double?) {
        self.servers = servers; self.home = home; self.identity = identity
        // One file of two episodes is told of both.
        if let end = home.flatMap({ $0.copy.version.episodeEnd ?? $0.copy.item.identity.episodeEnd }) { self.identity?.episodeEnd = end }
        reports = ServerReports(point: point)
    }

    /// The server's own subtitles for the file. True when there are some.
    func addSubtitles(to player: Player) -> Bool {
        let list = home?.playback.subtitles ?? []
        for s in list { if let url = s.url { player.addSubtitle(url, select: false, title: s.title ?? "", lang: s.language) } }
        return !list.isEmpty
    }

    func tick(_ positionMs: Int, _ durationMs: Int, paused: Bool, ended: Bool) {
        guard let what = reports.tick(positionMs, durationMs, paused: paused, ended: ended, now: nowMs()) else { return }
        Task { await say(what, positionMs) }
    }

    func left(_ positionMs: Int, _ durationMs: Int) {
        let what = reports.left(positionMs, durationMs), servers = servers, home = home, before = servers.leaving
        servers.leaving = Task {
            await before?.value
            if let what { await say(what, positionMs) }
            if let home, let session = home.playback.sessionId {
                try? await servers.way.adapter(home.copy.connection).stop(home.copy.connection, home.copy.item, session: session, positionMs: positionMs)
            }
        }
    }

    private func say(_ what: ServerReports.Say, _ positionMs: Int) async {
        guard let identity else { return }
        let told = Dictionary(servers.enabled.filter(\.writesProgress).map { ($0.id, $0) }) { a, _ in a }, items = servers.items, way = servers.way
        guard !told.isEmpty else { return }
        await Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for item in items.told(identity) {
                    guard let c = told[item.connectionId] else { continue }
                    group.addTask {
                        let a = way.adapter(c)
                        // A server that doesn't take it hears the next one.
                        if what == .watched { try? await a.setWatched(c, item, true) } else { try? await a.report(c, item, positionMs: positionMs) }
                    }
                }
            }
        }.value
    }
}

// MARK: In the player (home-server-quality-control.tsx)

struct HomeQualityMenu: View {
    let model: PlayerModel
    let home: HomePlay

    var body: some View {
        let now = home.playback.quality
        Menu {
            Section(tr("Home server quality")) {
                ForEach(ServerQuality.allCases, id: \.self) { q in
                    Toggle(tr(q.label), isOn: Binding(get: { q == now }, set: { _ in model.switchHome(q) }))
                }
            }
        } label: {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 18, weight: .medium)).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(tr("Home server quality")) · \(tr(now.label))")
        .accessibilityLabel("\(tr("Home server quality")): \(tr(now.label))")
    }
}

extension PlayerModel {
    /// The same file in another quality, from where it is; the server keeps to that from now on.
    func switchHome(_ quality: ServerQuality) {
        guard let app, let home = request.home, home.playback.quality != quality else { return }
        let videoId = request.videoId, at = state.positionMs
        Task {
            do {
                let next = try await app.servers.open(home.copy, quality: quality, startMs: at)
                guard request.home == home, request.videoId == videoId else { return }
                app.servers.change(home.copy.connection) { $0.quality = quality }
                var r = request
                r.take(next)
                r.startMs = state.positionMs
                load(r, paused: state.paused)
            } catch { tell("\((error as? ServerError ?? .unreachable).text) \(tr("Original quality remains available."))") }
        }
    }
}
