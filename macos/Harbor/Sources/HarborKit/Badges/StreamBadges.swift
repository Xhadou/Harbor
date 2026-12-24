import Foundation

/// Badges of one's own on the sources (stream-badges.ts): rules matched against a source's name, and
/// pictures for the built-in ones. Kept as the released app keeps it, `harbor.streamBadges.v1`.
public struct StreamBadges: Equatable, Sendable {
    public struct Rule: Equatable, Sendable, Identifiable {
        /// As it was kept: fields not known here stay.
        public private(set) var doc: JSON.Object
        public init?(_ j: JSON) {
            guard let o = j.object, o["id"]?.string != nil, o["name"]?.string != nil, o["pattern"]?.string != nil else { return nil }
            doc = o
        }
        /// As "Add rule" makes one.
        public init(id: String, name: String, pattern: String, image: String? = nil) {
            doc = ["id": .string(id), "name": .string(name), "pattern": .string(pattern), "enabled": true, "tagStyle": "filled"]
            if let image { doc["image"] = .string(image) } else { doc["tagColor"] = "var(--color-raised)"; doc["textColor"] = "var(--color-ink)" }
        }
        public var id: String { doc["id"]?.string ?? "" }
        public var name: String { doc["name"]?.string ?? "" }
        public var pattern: String { doc["pattern"]?.string ?? "" }
        public var on: Bool { get { doc["enabled"]?.bool ?? false } set { doc["enabled"] = .bool(newValue) } }
        public var image: String? { doc.content("image") }
        /// `#RRGGBB`, with its opacity last where it has one; nil where only the web could read it.
        public var fill: String? { outlined ? nil : StreamBadges.color(doc["tagColor"]?.string) }
        public var ink: String? { StreamBadges.color(doc["textColor"]?.string) }
        public var line: String? { style == "filled" ? nil : StreamBadges.color(doc["borderColor"]?.string ?? doc["tagColor"]?.string) }
        private var style: String { doc["tagStyle"]?.string ?? "filled" }
        private var outlined: Bool { style == "outlined" || style == "bordered" }
    }

    public struct Imported: Equatable, Sendable {
        public var remapped = 0, rules = 0, skipped = 0
        public init(remapped: Int = 0, rules: Int = 0, skipped: Int = 0) { self.remapped = remapped; self.rules = rules; self.skipped = skipped }
        public var nothing: Bool { remapped == 0 && rules == 0 }
    }

    public static let key = "harbor.streamBadges.v1"
    public private(set) var overrides: JSON.Object = [:]
    public var rules: [Rule] = []

    public init() {}

    public init(_ text: String?) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object else { return }
        overrides = o["overrides"]?.object ?? [:]
        rules = (o["rules"]?.array ?? []).compactMap(Rule.init)
    }

    private var body: JSON.Object { ["overrides": .object(overrides), "rules": .array(rules.map { .object($0.doc) })] }
    public var text: String { JSON.object(body).serialized }
    /// To share: read by the released app and by this one.
    public var export: String { JSON.object((JSON(dictionaryLiteral: ("app", "harbor"), ("version", 1)).object ?? [:]).merging(body)).serialized }

    // MARK: Pictures for the built-in ones

    public func art(_ kind: String) -> String? { overrides[kind]?.object?.content("image") }
    public func hides(_ kind: String) -> Bool { overrides[kind]?.object?["hidden"]?.bool ?? false }
    public var changed: [String] { Self.kinds.filter { art($0) != nil || hides($0) } }
    public mutating func putBack(_ kind: String) { overrides[kind] = nil }
    public mutating func hide(_ kind: String) { overrides[kind] = ["hidden": true] }

    /// Swaps pictures only. How many it had.
    @discardableResult public mutating func apply(art: [String: String]) -> Int {
        let real = art.filter { !$0.value.isEmpty }
        for (k, v) in real { overrides[k] = ["image": .string(v)] }
        return real.count
    }

    // MARK: Matching

    public static func expression(_ pattern: String) -> NSRegularExpression? {
        var options: NSRegularExpression.Options = .caseInsensitive
        for m in pattern.matches(of: /\(\?-?([a-zA-Z]+)\)/) {
            if m.1.contains("s") { options.insert(.dotMatchesLineSeparators) }
            if m.1.contains("m") { options.insert(.anchorsMatchLines) }
        }
        let plain = pattern.replacing(/\(\?-?[a-zA-Z]+\)/, with: "").replacing(/\(\?-?[a-zA-Z]+:/, with: "(?:")
        return try? NSRegularExpression(pattern: plain, options: options)
    }

    public static func text(_ s: AddonStream) -> String {
        [s.name, s.title, s.description, s.behaviorHints?.filename ?? s.behaviorHints?.fileName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// At most six, in the list's order.
    public func matching(_ text: String, compiled: (String) -> NSRegularExpression? = Self.expression) -> [Rule] {
        guard !text.isEmpty else { return [] }
        let all = NSRange(text.startIndex..., in: text)
        var out: [Rule] = []
        for r in rules where r.on && out.count < 6 && compiled(r.pattern)?.firstMatch(in: text, range: all) != nil { out.append(r) }
        return out
    }

    // MARK: Taking in

    public enum Failure: Error { case notJSON }

    public mutating func take(_ text: String) throws -> Imported {
        guard let j = Self.parse(text) else { throw Failure.notJSON }
        return take(j)
    }

    mutating func take(_ j: JSON) -> Imported {
        guard let o = j.object else { return Imported(skipped: 1) }
        if o["overrides"]?.object != nil || (o["rules"]?.array != nil && o["filters"]?.array == nil) {
            let own = o["overrides"]?.object ?? [:], new = (o["rules"]?.array ?? []).compactMap(Rule.init), ids = Set(new.map(\.id))
            overrides = overrides.merging(own)
            rules = rules.filter { !ids.contains($0.id) } + new
            return Imported(remapped: own.count, rules: new.count)
        }
        guard let filters = o["filters"]?.array else { return Imported(skipped: 1) }
        var out = Imported(), new: [Rule] = [], gone = Set<String>()
        for f in filters {
            guard let f = f.object, f["isEnabled"]?.bool != false else { out.skipped += 1; continue }
            let name = f.content("name"), image = f.content("imageURL"), id = "nuvio-\(f["id"]?.string ?? name ?? "")"
            if let kind = name.flatMap(Self.alias), let image {
                overrides[kind] = ["image": .string(image)]
                gone.insert(id)
                out.remapped += 1
            } else if let name, let pattern = f.content("pattern") {
                let style = f["tagStyle"]?.string ?? ""
                var doc: JSON.Object = ["id": .string(id), "name": .string(name), "pattern": .string(pattern), "enabled": true,
                                        "tagStyle": .string(["filled", "outlined", "bordered", "filled and bordered"].contains(style) ? style : "filled")]
                if let image { doc["image"] = .string(image) }
                for k in ["tagColor", "textColor", "borderColor"] { doc[k] = f[k] }
                if let r = Rule(.object(doc)) { new.append(r); gone.insert(id); out.rules += 1 }
            } else { out.skipped += 1 }
        }
        rules = rules.filter { !gone.contains($0.id) } + new
        return out
    }

    /// Badge files are often written by hand: line breaks inside text and forgotten commas are mended.
    static func parse(_ raw: String) -> JSON? {
        let src = raw.hasPrefix("\u{feff}") ? String(raw.dropFirst()) : raw
        if let j = try? JSON(parsing: src) { return j }
        var out = "", inside = false, escaped = false
        for c in src.unicodeScalars {
            if inside {
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inside = false } else if c.value < 0x20 {
                    out += c == "\n" ? "\\n" : c == "\t" ? "\\t" : c == "\r" ? "\\r" : ""
                    continue
                }
            } else if c == "\"" { inside = true }
            out.unicodeScalars.append(c)
        }
        if let j = try? JSON(parsing: out) { return j }
        let mended = out.replacing(/("(?:[^"\\]|\\.)*"|true|false|null|-?\d[\d.eE+-]*)(\s*\n\s*)"/) { "\($0.1),\($0.2)\"" }
        return try? JSON(parsing: mended)
    }

    /// Android writes its colours opacity first.
    static func color(_ s: String?) -> String? {
        guard let hex = s?.trimmed, hex.wholeMatch(of: /#[0-9a-fA-F]{3,8}/) != nil else { return nil }
        return hex.count == 9 ? "#\(hex.dropFirst(3))\(hex.dropFirst().prefix(2))" : hex
    }

    // MARK: What the app itself can tell of a source

    /// The built-in badge a name stands for: "Dolby Vision" → "dv".
    public static func alias(_ name: String) -> String? { aliases[name.trimmed.lowercased().replacing(/[^A-Za-z0-9_+.:\s\-]/, with: "").trimmed] }

    public static func label(_ kind: String) -> String { labels[kind] ?? kind }
    /// What a release of this name would be marked with (preview.tsx).
    public static func kinds(ofName name: String) -> [String] {
        var s = AddonStream(addonId: "", addonName: "")
        s.title = name
        return kinds(of: ScoredStream(parsed: StreamParser.parse(s), score: 0, reasons: [], tier: .rough))
    }

    public static func kinds(of s: ScoredStream) -> [String] {
        let p = s.parsed
        var out: [String] = []
        let captured: String? = switch p.source { case .cam: "cam"; case .ts, .hdts: "telesync"; case .tc: "telecine"; default: nil }
        if let captured { out.append(captured) } else {
            switch trust(s) {
            case .none: out.append("no-label")
            case .some(false): out.append("unknown")
            case .some(true):
                switch p.resolution {
                case .k4: out.append("4k-uhd")
                case .p1080: out.append("1080p")
                case .p720: out.append("720p")
                case .p480: out.append(p.source == .dvdRip ? "dvd" : "480p")
                case .sd: out.append(p.source == .dvdRip ? "dvd" : "sd")
                }
            }
            if p.remux { out.append("remux") } else {
                switch p.source {
                case .bluRay, .bdRip: out.append("bluray")
                case .webDL, .webRip, .hdRip: out.append("webdl")
                case .hdtv: out.append("hdtv")
                default: break
                }
            }
        }
        if p.codec == .hevc { out.append("hevc") } else if p.codec == .av1 { out.append("av1") }
        switch p.hdrFormat { case .dv, .dvHDR10: out.append("dv"); case .hdr10Plus: out.append("hdr10-plus"); case .hdr10: out.append("hdr10"); case .hlg: out.append("hlg"); case nil: break }
        switch p.audio.codec {
        case .atmos: out.append("atmos")
        case .trueHD: out.append("truehd")
        case .dtsHDMA: out.append("dts-hd")
        case .dts: out.append("dts")
        case .ddPlus: out.append("ddp")
        case .flac: out.append("flac")
        case .aac: out.append("aac")
        default: if p.audio.channels == 1 { out.append("mono") }
        }
        if let e = p.edition?.uppercased() { if let k = [("IMAX", "imax"), ("EXTENDED", "extended"), ("REMASTERED", "remastered")].first(where: { e.contains($0.0) })?.1 { out.append(k) } }
        if p.repackIteration > 0 { out.append("repack") }
        return out
    }

    /// Whether what it says of itself holds; nil where it says nothing.
    private static func trust(_ s: ScoredStream) -> Bool? {
        let p = s.parsed
        if p.resolution == .sd, p.source == .other, p.codec == .other, p.hdrFormat == nil, p.audio.codec == .other { return nil }
        let doubts: Set = ["fresh-soft-flag", "fresh-prerelease-soft", "fresh-prebluray-suspect", "size-mismatch", "title-says-hires-filename-says-cam"]
        if s.reasons.contains(where: { $0.signal.hasPrefix("fresh-fake-") || doubts.contains($0.signal) }) { return false }
        let direct = p.stream.url?.isEmpty == false && p.stream.infoHash?.isEmpty != false
        return !((p.resolution == .k4 || p.resolution == .p1080) && p.size == nil && p.source == .other && !direct)
    }
}
