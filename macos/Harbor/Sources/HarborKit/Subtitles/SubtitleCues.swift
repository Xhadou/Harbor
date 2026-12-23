import Foundation

/// One line of a subtitle, in seconds.
public struct SubCue: Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String

    public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
}

/// Reading and writing subtitle files (subtitles/parser.ts, serialize.ts).
public enum SubtitleFile {
    public enum Format: String, Sendable { case srt, vtt, ass, ssa, sub }

    /// What a saved one is called: its release or language, without what a file name can't hold.
    public static func saveName(_ title: String, ext: String) -> String {
        let base = String(String(title.isEmpty ? "subtitle" : title).map { "\\/:*?\"<>|".contains($0) ? "_" : $0 }.prefix(80))
        return base + "." + (ext.isEmpty ? "srt" : ext.lowercased())
    }

    public static func cues(_ raw: String, format: Format? = nil) -> [SubCue] {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n", options: .literal).replacingOccurrences(of: "\r", with: "\n", options: .literal)
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        let out: [SubCue] = switch format ?? detect(text) {
        case .vtt: vtt(text)
        case .ass, .ssa: ass(text)
        default: srt(text)
        }
        return stable(out)
    }

    /// Sorted by start; lines that start together keep the file's order.
    static func stable(_ cues: [SubCue]) -> [SubCue] {
        cues.enumerated().sorted { $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset }.map(\.element)
    }

    private static let vttHead = JSRegex(#"^WEBVTT"#, "i")
    private static let scriptInfo = JSRegex(#"\[Script Info\]"#, "i")
    private static let styles = JSRegex(#"^\[V4\+? Styles\]"#, "im")

    private static func detect(_ text: String) -> Format {
        let head = JS.trim(text.take(200))
        if vttHead.test(head) { return .vtt }
        return scriptInfo.test(head) || styles.test(text) ? .ass : .srt
    }

    private static let gaps = JSRegex(#"\n{2,}"#)
    private static let number = JSRegex(#"^\d+$"#)
    private static let srtTimes = JSRegex(#"(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})"#)
    private static let vttTimes = JSRegex(#"(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})"#)

    private static func blocks(_ text: String) -> [[String]] {
        gaps.split(text).map { $0.split(on: "\n").filter { !$0.isEmpty } }
    }

    private static func cue(_ g: [String?], _ lines: ArraySlice<String>) -> SubCue? {
        let body = lines.joined(separator: "\n")
        guard !body.isEmpty else { return nil }
        return SubCue(start: seconds(g[1], g[2], g[3], g[4]), end: seconds(g[5], g[6], g[7], g[8]), text: plain(body))
    }

    private static func srt(_ text: String) -> [SubCue] {
        blocks(text).compactMap { lines in
            guard lines.count >= 2 else { return nil }
            let at = number.test(JS.trim(lines[0])) ? 1 : 0
            guard let g = srtTimes.groups(lines[at]) else { return nil }
            return cue(g, lines[(at + 1)...])
        }
    }

    private static let vttTop = JSRegex(#"^WEBVTT[^\n]*\n+"#, "i")
    private static func vtt(_ text: String) -> [SubCue] {
        blocks(vttTop.replacingFirst(in: text, with: "")).compactMap { lines in
            guard let at = lines.firstIndex(where: { $0.contains("-->") }), let g = vttTimes.groups(lines[at]) else { return nil }
            return cue(g, lines[(at + 1)...])
        }
    }

    private static let assTime = JSRegex(#"(\d+):(\d{2}):(\d{2})\.(\d{1,3})"#)
    private static let events = JSRegex(#"\[Events\]"#, "i")
    private static func ass(_ text: String) -> [SubCue] {
        let h = JSHaystack(text)
        guard let from = events.firstMatch(h) else { return [] }
        var out: [SubCue] = []
        var format: [String]?
        func time(_ s: String) -> Double? { assTime.groups(s).map { seconds($0[1], $0[2], $0[3], $0[4]) } }
        for line in h.string(from.start..<h.count).split(on: "\n") {
            if line.startsWith("Format:") { format = line.removePrefix("Format:").split(on: ",").map { JS.lowercased(JS.trim($0)) }; continue }
            guard line.startsWith("Dialogue:"), let format,
                  let s = format.firstIndex(of: "start"), let e = format.firstIndex(of: "end"), let t = format.firstIndex(of: "text") else { continue }
            let raw = line.removePrefix("Dialogue:").split(on: ",")
            guard raw.count >= format.count else { continue }
            let parts = raw[..<(format.count - 1)].map(JS.trim) + [raw[(format.count - 1)...].joined(separator: ",")]
            guard let start = time(parts[s]), let end = time(parts[e]) else { continue }
            let body = assPlain(parts[t])
            if !body.isEmpty { out.append(SubCue(start: start, end: end, text: body)) }
        }
        return out
    }

    private static let braces = JSRegex(#"\{[^}]*\}"#), tags = JSRegex(#"<[^>]+>"#)

    private static func literal(_ s: String, _ pairs: [(String, String)]) -> String {
        pairs.reduce(s) { $0.contains($1.0) ? $0.replacingOccurrences(of: $1.0, with: $1.1, options: .literal) : $0 }
    }

    private static func assPlain(_ s: String) -> String {
        JS.trim(literal(braces.replacingAll(in: s, with: ""), [("\\N", "\n"), ("\\n", " "), ("\\h", " ")]))
    }

    private static func plain(_ s: String) -> String {
        literal(braces.replacingAll(in: tags.replacingAll(in: s, with: ""), with: ""),
                [("\\N", "\n"), ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")])
    }

    private static func seconds(_ h: String?, _ m: String?, _ s: String?, _ ms: String?) -> Double {
        func n(_ t: String?) -> Double { Double(t ?? "0") ?? 0 }
        return n(h) * 3600 + n(m) * 60 + n(s) + n(((ms ?? "") + "000").take(3)) / 1000
    }

    // MARK: Writing

    public static func srt(_ cues: [SubCue]) -> String {
        stable(cues).enumerated().map { "\($0 + 1)\n\(clock($1.start, ",")) --> \(clock($1.end, ","))\n\($1.text)" }.joined(separator: "\n\n") + "\n"
    }

    public static func vtt(_ cues: [SubCue]) -> String {
        "WEBVTT\n\n" + stable(cues).map { "\(clock($0.start, ".", short: true)) --> \(clock($0.end, ".", short: true))\n\($0.text)" }.joined(separator: "\n\n") + "\n"
    }

    private static func clock(_ sec: Double, _ dot: String, short: Bool = false) -> String {
        let ms = Int(JS.round(sec * 1000)), h = ms / 3_600_000
        let rest = String(format: "%02d:%02d\(dot)%03d", ms % 3_600_000 / 60_000, ms % 60_000 / 1000, ms % 1000)
        return short && h == 0 ? rest : String(format: "%02d:", h) + rest
    }
}

public extension SubtitleFile {
    /// The lines of a subtitle the player has open. Its format is nil where writing it again would lose
    /// something or it isn't known.
    static func opened(_ data: Data, name: String, codec: String?, lang: String?) -> (cues: [SubCue], format: Format?) {
        let ext = name.lowercased().firstMatch(of: /\.(srt|vtt|ass|ssa)(?:$|[?#\s])/).map { String($0.1) }, codec = codec?.lowercased() ?? ""
        let format = ext.flatMap(Format.init(rawValue:)) ?? (codec.contains("ass") ? .ass : codec.contains("ssa") ? .ssa : codec.contains("vtt") ? .vtt
            : codec.contains("subrip") || codec.contains("srt") ? .srt : nil)
        return (cues(SubtitleText(data, lang: lang).text, format: format), format)
    }

    static func written(_ cues: [SubCue], as format: Format) -> String { format == .vtt ? vtt(cues) : srt(cues) }
}
