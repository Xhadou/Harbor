import Foundation

/// The rest of the ports: other people's subtitles for the film, asked the way the player's own search asks.
public struct SyncOutside: Sendable {
    public var prefs: SubtitleSourcePrefs
    public var online: OnlineSubtitles
    public var addons: [Addon]
    public var download: SubtitleDownload
    public var hash: SyncHash?
    public var crowd: SyncCrowd?
    public var query: SubtitleQuery
    public var film: ReleaseTags

    public init(prefs: SubtitleSourcePrefs, online: OnlineSubtitles, addons: [Addon], download: SubtitleDownload, hash: SyncHash?, crowd: SyncCrowd?, query: SubtitleQuery, film: ReleaseTags) {
        self.prefs = prefs; self.online = online; self.addons = addons; self.download = download; self.hash = hash; self.crowd = crowd; self.query = query; self.film = film
    }

    public func fill(_ p: inout SyncPorts, engine: any SyncEngine) {
        let me = self
        if prefs.openSubtitles, let hash {
            p.hash = { f in
                await OnlineSubtitles.within(4) {
                    let h: String? = if let known = f.hash { known } else { try? await engine.hash(f).hash }
                    guard let h else { return nil }
                    return await hash.look(f, hash: h)
                }
            }
        }
        p.swapCues = { s in
            let c = (try? await me.open(s))?.cues.filter { $0.start.isFinite && $0.end.isFinite && $0.end > $0.start } ?? []
            return c.count >= 4 ? c : nil
        }
        if let crowd { p.crowd = { f in await OnlineSubtitles.within(3) { await crowd.look(f) } } }
        p.others = { f in
            await SyncConsensus(film: f, search: { langs in await me.search(langs, 9) }, fetch: { try? await me.fetch($0, f) }).run()
        }
    }

    /// Whether a subtitle in the film's own language may be looked for.
    func pivot(_ film: SyncRequest, _ ports: SyncPorts) -> SyncPivot {
        let found = Found()
        return SyncPivot(film: film, ports: ports, search: { lang in
            let all = await search([lang], 8)
            let c = all.enumerated().map { ($0.element, SyncPivot.Candidate($0.element, fit: self.film.fit($0.element.release ?? ""), index: $0.offset)) }
            await found.set(Dictionary(c.map { ($0.1.id, $0.0) }) { a, _ in a })
            return c.map(\.1)
        }, fetch: { c in
            guard let s = await found.all[c.id], let r = try? await fetch(s, film) else { return nil }
            return SyncPivot.Prepared(cues: r.cues, healthy: SyncPivot.isHealthy(r.cues, s.lang, text: r.text))
        })
    }

    private actor Found { var all: [String: OnlineSubtitle] = [:]; func set(_ a: [String: OnlineSubtitle]) { all = a } }

    private func search(_ langs: [String], _ limit: Double) async -> [OnlineSubtitle] {
        var q = query
        q.langs = langs
        let last = Last()
        let run = online.run(q, addons: addons, film: film, timeout: limit)
        // What has answered by then is compared, instead of nothing.
        _ = await OnlineSubtitles.within(limit) { for await all in run { await last.set(all) }; return true }
        return await last.all
    }

    private actor Last { var all: [OnlineSubtitle] = []; func set(_ a: [OnlineSubtitle]) { all = a } }

    private func fetch(_ s: OnlineSubtitle, _ f: SyncRequest) async throws -> ReadySubtitle {
        let format = s.format.flatMap { SubtitleFile.Format(rawValue: $0) }
        let hints = SubtitleHints(format: format, encoding: s.encoding, lang: s.lang, season: f.season, episode: f.episode, release: s.release, file: s.rawFilename, duration: f.duration)
        return try await download.fetch(s.url, hints, trusted: s.localTrusted == true)
    }

    /// A better subtitle the sync named.
    public func open(_ s: SyncSwap) async throws -> ReadySubtitle {
        let at: String? = if let hash { await hash.address(s.url) } else if s.url.hasPrefix("os:file:") { nil } else { s.url }
        guard let at else { throw SubtitleProblem.unreachable }
        return try await download.fetch(at, SubtitleHints(format: s.format, lang: s.lang))
    }
}

public extension SyncRun {
    /// The whole of it: the usual ways, and the way over another language where that is on.
    static func whole(_ film: SyncRequest, engine: any SyncEngine, outside: SyncOutside?, speechLang: String?, pivot: Bool, tryHarder: Bool, mayApply: Bool,
                      missingModel: (@Sendable (String) -> Void)? = nil) async -> SyncOutcome {
        var ports = SyncListening(engine, missingModel: missingModel).ports(for: film, speechLang: speechLang)
        outside?.fill(&ports, engine: engine)
        let usual = await SyncRun(film, ports, tryHarder: tryHarder, mayApply: mayApply).run()
        guard pivot, let outside, !Task.isCancelled, SyncPivot.isEligible(film), shouldPivot(usual) else { return usual }
        return SyncPivot.better(usual, await outside.pivot(film, ports).run())
    }
}
