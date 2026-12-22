import Foundation

/// The subtitle against others of its kind for the same film: what most sources agree on is the film's
/// text, and their times where they agree (autosync/consensus.ts).
struct SyncConsensus {
    struct Peer: Sendable {
        var url = "", source = "user"
        var lang: String?
        var format: SubtitleFile.Format?
        var downloads = 0.0
        var exact = false
        fileprivate var lines: [(text: String, at: Double)]
        fileprivate var shingles: Set<String>
        var isOwn: Bool { url.isEmpty }

        /// nil with too few lines to compare by.
        init?(_ cues: [SubCue], lang: String?) {
            guard cues.count >= 20 else { return nil }
            lines = cues.compactMap { c in
                guard c.start.isFinite else { return nil }
                let t = SyncWords.line(SyncConsensus.breaks.replacingAll(in: c.text, with: " "), lang)
                return t.length >= 3 ? (t, c.start) : nil
            }
            guard lines.count >= 20 else { return nil }
            self.lang = lang
            let words = lines.map(\.text).joined(separator: " ").split(separator: " ")
            shingles = Set(words.count < 3 ? words.map(String.init) : (0...(words.count - 3)).map { words[$0..<($0 + 3)].joined(separator: " ") })
        }

        fileprivate var trust: Double { (exact ? 1_000_000 : 0) + downloads + (source == "opensubtitles" || source == "addon" ? 2 : 1) }

        /// Lines said once, whose time therefore says something.
        fileprivate var once: [String: Double] {
            var count: [String: Int] = [:], out: [String: Double] = [:]
            for l in lines { count[l.text, default: 0] += 1; out[l.text] = l.at }
            return out.filter { count[$0.key] == 1 }
        }
    }

    private static let breaks = JSRegex(#"\n+"#)
    private struct Cluster { var members: [Peer]; var hasOwn: Bool; var sources: Set<String> }

    private static func alike(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let both = a.count <= b.count ? a.count(where: b.contains) : b.count(where: a.contains)
        return Double(both) / Double(a.count + b.count - both)
    }

    static func judge(_ own: Peer, _ others: [Peer]) -> SyncOthers {
        let unknown = SyncOthers(verdict: .unknown, agreement: 0), answering = Set(others.map(\.source)).count
        guard others.count >= 2 else { return unknown }
        var clusters: [Cluster] = []
        for p in [own] + others {
            if let i = clusters.firstIndex(where: { $0.members.contains { alike($0.shingles, p.shingles) >= 0.2 } }) {
                clusters[i].members.append(p)
                if !p.isOwn { clusters[i].sources.insert(p.source) }
            } else { clusters.append(Cluster(members: [p], hasOwn: p.isOwn, sources: p.isOwn ? [] : [p.source])) }
        }
        var most = clusters[0]
        for c in clusters.dropFirst() where c.sources.count > most.sources.count || c.sources.count == most.sources.count && c.members.count > most.members.count { most = c }
        let peers = most.members.filter { !$0.isOwn }
        if answering < 2 {
            // One source's several files still say something of the lines, when they agree with this one.
            guard most.hasOwn, peers.count >= 2 else { return unknown }
            return SyncOthers(verdict: .right, agreement: Double(peers.count) / Double(others.count), anchors: reference(peers, apart: false).flatMap { anchors(own, $0) })
        }
        guard most.sources.count >= 2 else { return unknown }
        let agreement = Double(most.sources.count) / Double(answering)
        guard most.hasOwn else {
            let b = peers.stableSorted({ -$0.trust })[0]
            return SyncOthers(verdict: .wrong, best: SyncSwap(url: b.url, format: b.format ?? .srt, lang: b.lang, source: b.source), agreement: agreement)
        }
        return SyncOthers(verdict: .right, agreement: agreement, anchors: reference(peers, apart: true).flatMap { anchors(own, $0) })
    }

    /// A file whose times another bears out.
    private static func reference(_ peers: [Peer], apart: Bool) -> Peer? {
        let ranked = peers.stableSorted({ -$0.trust }), times = ranked.map(\.once)
        for i in ranked.indices {
            for j in ranked.indices where j != i && (apart ? ranked[j].source != ranked[i].source : ranked[j].url != ranked[i].url) {
                let d = times[i].compactMap { l, t in times[j][l].map { t - $0 } }.filter { abs($0) <= 90 }
                guard d.count >= 6 else { continue }
                let mid = d.sorted()[d.count / 2]
                if d.map({ abs($0 - mid) }).sorted()[d.count / 2] <= 0.6 { return ranked[i] }
            }
        }
        return nil
    }

    private static func anchors(_ own: Peer, _ other: Peer) -> [SyncAnchor]? {
        let at = other.once, seen = own.once
        // In the file's order, so that equal times keep it.
        let all = own.lines.compactMap { l in seen[l.text].flatMap { t in at[l.text].map { SyncAnchor(t, $0) } } }.stableSorted({ $0.source })
        guard all.count >= 6 else { return nil }
        let step = max(1, Double(all.count) / 200)
        let out = stride(from: 0, to: Double(all.count), by: step).map { all[Int($0)] }
        return out.count >= 6 ? out : nil
    }

    /// The languages to look in: the subtitle's first.
    static func languages(_ film: SyncRequest) -> [String] {
        var seen = Set<String>()
        return ([film.subtitleLang ?? ""] + film.languages + film.preferredLangs).map { SubLang.normalize($0) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    let film: SyncRequest
    var search: @Sendable ([String]) async -> [OnlineSubtitle]
    var fetch: @Sendable (OnlineSubtitle) async -> ReadySubtitle?

    func run() async -> SyncOthers? {
        guard let own = Peer(film.cues, lang: film.subtitleLang ?? film.languages.first) else { return nil }
        let want = SubLang.normalize(film.languages.first), fetch = fetch
        let found = (await search(Self.languages(film))).filter { want.isEmpty || SubLang.normalize($0.lang) == want }.prefix(10)
        var peers = [Peer?](repeating: nil, count: found.count)
        await withTaskGroup(of: (Int, Peer?).self) { group in
            for (i, s) in found.enumerated() where !s.url.isEmpty && !SubLang.isOffer(s.lang) {
                group.addTask {
                    (i, await OnlineSubtitles.within(9) {
                        guard let r = await fetch(s), var p = Peer(r.cues, lang: s.lang) else { return nil }
                        p.url = s.url; p.source = s.source.rawValue; p.format = r.format; p.downloads = s.downloads ?? 0; p.exact = s.exactFile == true
                        return p
                    })
                }
            }
            for await (i, p) in group { peers[i] = p }
        }
        return Self.judge(own, peers.compactMap(\.self))
    }
}
