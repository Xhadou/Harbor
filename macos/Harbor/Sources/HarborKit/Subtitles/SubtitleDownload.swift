import CryptoKit
import Foundation

/// Why a subtitle could not be used.
public enum SubtitleProblem: Error, Equatable, Sendable {
    case unreachable, tooLarge, badArchive, noSubtitle, unreadable, noLines
    /// An add-on that translates on demand is still at it.
    case translating
    /// Its service gives no more for now.
    case limited
}

/// What is known of a subtitle before it is fetched: which file of a season's archive it means and
/// how its bytes read.
public struct SubtitleHints: Sendable {
    public var format: SubtitleFile.Format?
    public var encoding: String?
    public var lang: String?
    public var season: Int?
    public var episode: Int?
    public var release: String?
    public var file: String?
    public var duration: Double?

    public init(format: SubtitleFile.Format? = nil, encoding: String? = nil, lang: String? = nil, season: Int? = nil, episode: Int? = nil,
                release: String? = nil, file: String? = nil, duration: Double? = nil) {
        self.format = format; self.encoding = encoding; self.lang = lang; self.season = season; self.episode = episode
        self.release = release; self.file = file; self.duration = duration
    }
}

/// A subtitle ready to show: decoded, checked, out of its archive.
public struct ReadySubtitle: Sendable {
    public var format: SubtitleFile.Format
    public var cues: [SubCue]
    public var text: String
    public var encoding: String
    public var name: String
    public var fromArchive: Bool
}

/// Fetching and reading an online subtitle (subtitles/prepare.ts).
public struct SubtitleDownload: Sendable {
    public static let networkLimit = 12 << 20
    let http: any SubtitleHTTP
    let keys: SubtitleKeys

    public init(http: any SubtitleHTTP = URLSessionSubtitleHTTP(), keys: SubtitleKeys = .init()) { self.http = http; self.keys = keys }

    /// `trusted` is for a subtitle of an add-on on the viewer's own network.
    public func fetch(_ url: String, _ hints: SubtitleHints, trusted: Bool = false) async throws(SubtitleProblem) -> ReadySubtitle {
        guard trusted || SubtitleAddress.isSafe(url) || http.isStandIn else { throw .unreachable }
        let answer: SubtitleAnswer
        do {
            answer = try await http.get(keys.signed(url, headers: ["User-Agent": "Harbor"]), timeout: 15, limit: Self.networkLimit, local: trusted)
        } catch let p as SubtitleProblem { throw p } catch { throw .unreachable }
        guard answer.status != 429 else { throw .limited }
        guard answer.ok else { throw .unreachable }
        if let d = answer.header("content-disposition"), d.contains(/(?i)filename\s*=\s*"?(?:translating|click_to_translate)_/) { throw .translating }
        return try Self.read(answer.body, url: url, hints)
    }

    public static func read(_ data: Data, url: String, _ hints: SubtitleHints, minimum: Int = 2) throws(SubtitleProblem) -> ReadySubtitle {
        guard data.count <= networkLimit else { throw .tooLarge }
        var data = data
        if data.starts(with: [0x1F, 0x8B]) {
            guard let d = SubtitleArchive.inflate(data, window: 31, limit: SubtitleArchive.fileLimit) else { throw .badArchive }
            data = d
        }
        let zip = SubtitleArchive.isZip(data)
        guard zip || data.count <= SubtitleArchive.fileLimit else { throw .tooLarge }
        let files = zip ? try SubtitleArchive.entries(data) : [(hints.file ?? url, data)]
        var best: (ReadySubtitle, Int)?
        var readable = false, known = false
        for (name, bytes) in files {
            let t = SubtitleText(bytes, declared: hints.encoding, lang: hints.lang)
            guard t.healthy else { continue }
            readable = true
            guard let format = format(name, zip ? nil : hints.format, t.text) else { continue }
            known = true
            let cues = SubtitleFile.cues(t.text, format: format)
            guard isValid(cues, duration: hints.duration, minimum: minimum) else { continue }
            let score = score(name, hints)
            guard score > -10_000 else { continue }
            if best == nil || score > best!.1 || (score == best!.1 && name.isBefore(best!.0.name)) {
                best = (ReadySubtitle(format: format, cues: cues, text: t.text, encoding: t.encoding, name: name, fromArchive: zip), score)
            }
        }
        if let best { return best.0 }
        throw !readable ? .unreadable : known ? .noLines : .noSubtitle
    }

    private static let srtHead = JSRegex(#"\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->"#)
    private static func format(_ name: String, _ hint: SubtitleFile.Format?, _ text: String) -> SubtitleFile.Format? {
        if let hint, hint != .sub { return hint }
        if let f = SubtitleFile.Format(rawValue: SubtitleArchive.ext(name)), f != .sub { return f }
        let head = text.take(2000), low = head.lowercased()
        if JS.trim(low).hasPrefix("webvtt") { return .vtt }
        if low.contains("[script info]") || low.contains("[v4+ styles]") { return .ass }
        if low.contains("[v4 styles]") { return .ssa }
        return srtHead.test(head) ? .srt : nil
    }

    static func isValid(_ cues: [SubCue], duration: Double?, minimum: Int) -> Bool {
        guard cues.count >= minimum, let first = cues.first, let last = cues.last else { return false }
        guard cues.allSatisfy({ $0.start >= 0 && $0.end > $0.start && $0.end - $0.start <= 120 }) else { return false }
        if let duration, duration > 0, last.end > duration * 1.25 + 300 { return false }
        return last.end - first.start >= 1
    }

    // MARK: Which file of an archive

    private static let sxe = JSRegex(#"(?:^|[^a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?:[^a-z0-9]|$)"#, "i")
    private static let nxn = JSRegex(#"(?:^|[^0-9])(\d{1,2})x(\d{1,3})(?:[^0-9]|$)"#, "i")
    private static let words = JSRegex(#"[^\p{L}\p{N}]+"#, "u"), dashed = JSRegex(#"[^\p{L}\p{N}-]+"#, "u")
    private static let ending = JSRegex(#"\.[a-z0-9]{2,4}$"#, "i")

    private static func tokens(_ s: String?) -> Set<String> {
        Set(words.split(ending.replacingFirst(in: JS.lowercased(s ?? ""), with: "")).filter { $0.length >= 2 })
    }

    static func score(_ name: String, _ hints: SubtitleHints) -> Int {
        var score = 0
        if let s = hints.season, let e = hints.episode, let g = sxe.groups(name) ?? nxn.groups(name), let fs = g[1].flatMap({ Int($0) }), let fe = g[2].flatMap({ Int($0) }) {
            if fs != s || fe != e { return -10_000 }
            score += 300
        }
        let wanted = SubLang.normalize(hints.lang)
        if !wanted.isEmpty {
            let base = SubLang.base(wanted), full = SubLang.name(wanted).lowercased()
            let says = dashed.split(JS.lowercased(name)).contains { w in
                guard !w.isEmpty else { return false }
                let n = SubLang.normalize(w)
                return w == wanted || w == base || w == full || n == wanted || n == base
            }
            if says { score += 1000 }
        }
        let own = tokens(name)
        func overlap(_ other: Set<String>) -> Double {
            own.isEmpty || other.isEmpty ? 0 : Double(own.intersection(other).count) / Double(max(own.count, other.count))
        }
        score += Int(JS.round(overlap(tokens(hints.release)) * 180)) + Int(JS.round(overlap(tokens(hints.file)) * 220))
        let file = JS.lowercased(ending.replacingFirst(in: hints.file ?? "", with: ""))
        let last = name.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? name
        if !file.isEmpty, file == JS.lowercased(ending.replacingFirst(in: last, with: "")) { score += 500 }
        return score
    }
}
