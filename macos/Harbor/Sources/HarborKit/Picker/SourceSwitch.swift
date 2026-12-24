import Foundation

// The sources of what plays, to change to another one (player/stream-switcher.tsx, filters-menu.tsx), and an
// episode's by addon (episode-panel/streams-view.tsx).

/// A source the trust checks left out, and their reason as they gave it.
public struct FlaggedSource: Sendable, Hashable {
    public var source: ScoredStream
    public var reason: String
}

extension ParsedStream {
    /// It is a link already, or somebody holds the torrent.
    public var isInstant: Bool {
        stream.url != nil || cached.values.contains(true) || inLibrary.values.contains(true) || StreamCached.hasCachedMarker(stream)
    }
}

public struct SourceSwitch: Sendable, Hashable {
    public enum Quality: String, Sendable, CaseIterable {
        case k4 = "4K UHD", p1080 = "1080p", p720 = "720p", p480 = "480p", sd = "SD", telecine = "Telecine", telesync = "Telesync", cam = "CAM"

        /// How it was filmed says more than how many lines it has.
        public init(_ p: ParsedStream) {
            switch p.source {
            case .cam: self = .cam
            case .ts, .hdts: self = .telesync
            case .tc: self = .telecine
            default:
                switch p.resolution {
                case .k4: self = .k4
                case .p1080: self = .p1080
                case .p720: self = .p720
                case .p480: self = .p480
                default: self = .sd
                }
            }
        }
    }

    public var quality: Quality?
    public var format: String?
    public var addon: String?
    public var cachedOnly = false
    public var languagesOnly = false
    public var showsFlagged = false

    public init(languagesOnly: Bool = false) { self.languagesOnly = languagesOnly }

    /// How many do something. `mode`: the profile's `streamMode`.
    public func active(mode: String?) -> Int {
        [mode == "addons" || mode == "p2p", quality != nil, format != nil, addon != nil, cachedOnly, languagesOnly, showsFlagged].count { $0 }
    }

    public struct Row: Sendable, Hashable, Identifiable {
        public var id: String
        public var source: ScoredStream
        /// Why it was left out, where it was.
        public var reason: String?
        public var isPlaying = false
    }

    public struct Listing: Sendable {
        public var rows: [Row] = []
        public var total = 0
        public var qualities: [(quality: Quality, count: Int)] = []
        public var formats: [SourceTable.Option] = []
        public var addons: [SourceTable.AddonCount] = []
        /// What each of the switches hides, or would.
        public var uncached = 0
        public var otherLanguages = 0
        public var flagged = 0
        public init() {}
    }

    /// `playing`: the source on now, by its key; it stands first whatever is chosen. `languages`: the profile's.
    /// `services`: it has a debrid service, without which nothing is said to be cached.
    public mutating func list(_ found: FoundSources, playing: String?, host: RoomSource? = nil, languages: [String], services: Bool, sort: SourceSort) -> Listing {
        var out = Listing()
        let kept = found.all.filter { !$0.parsed.stream.opensPage && !PickTrouble.isNzb($0.parsed.stream) }
        let reasons = Dictionary(found.flagged.map { ($0.source.rowKey, $0.reason) }) { a, _ in a }
        let all = showsFlagged ? kept + found.flagged.map(\.source) : kept
        out.flagged = found.flagged.count
        out.total = all.count
        let tally = Dictionary(grouping: all) { Quality($0.parsed) }
        out.qualities = Quality.allCases.compactMap { q in tally[q].map { (q, $0.count) } }
        let formats = Dictionary(grouping: all.compactMap { SourceTable.sourceGroup($0.parsed.source) }) { $0 }
        out.formats = SourceTable.order[.source]!.compactMap { f in formats[f].map { .init(value: f, count: $0.count) } }
        out.addons = Self.addons(all)
        // A choice that names nothing any more is let go.
        if !all.isEmpty {
            if let q = quality, tally[q] == nil { quality = nil }
            if let f = format, formats[f] == nil { format = nil }
            if let a = addon, !out.addons.contains(where: { $0.key == a }) { addon = nil }
        }
        let instant = all.filter(\.parsed.isInstant)
        out.uncached = services ? all.count - instant.count : 0
        var list = cachedOnly && services && !instant.isEmpty ? instant : all
        list = list.filter { s in
            (addon.map { s.instanceKey == $0 } ?? !Self.isShop(s.parsed.stream)) && (quality.map { Quality(s.parsed) == $0 } ?? true)
                && (format.map { SourceTable.sourceGroup(s.parsed.source) == $0 } ?? true)
        }
        if addon == nil, let host { list = host.nearest(list) }
        list = SourceDescription.sort(list, by: sort)
        let spoken = languages.isEmpty ? list : list.filter { Self.speaks($0.parsed, languages) }
        out.otherLanguages = list.count - spoken.count
        if languagesOnly { list = spoken }
        let now = playing.flatMap { key in all.first { $0.parsed.stream.sourceKey == key } }
        if let now { list = [now] + list.filter { $0.parsed.stream.sourceKey != playing } }
        var seen: [String: Int] = [:]
        out.rows = list.map { s in
            let key = s.rowKey, nth = seen[key, default: 0]
            seen[key] = nth + 1
            return Row(id: nth == 0 ? key : "\(key)|\(nth)", source: s, reason: reasons[key], isPlaying: s == now)
        }
        return out
    }

    /// Most first; two of one name say which service they are set up with.
    private static func addons(_ list: [ScoredStream]) -> [SourceTable.AddonCount] {
        let names = SourceTable.addonNames(list)
        var out: [SourceTable.AddonCount] = []
        for s in list {
            if let i = out.firstIndex(where: { $0.key == s.instanceKey }) { out[i].count += 1 } else { out.append(.init(key: s.instanceKey, name: names[s.instanceKey] ?? "", count: 1)) }
        }
        return StreamScoring.stableSorted(out) { Double($1.count - $0.count) }
    }

    /// Where a film can be bought: only seen when it is asked for.
    private static func isShop(_ s: AddonStream) -> Bool { "\(s.addonId) \(s.addonName)".lowercased().contains("watchhub") }

    /// What names no language may have any.
    public static func speaks(_ p: ParsedStream, _ languages: [String]) -> Bool {
        let own = p.audioLanguages
        if own.isEmpty || own.contains("Multi") { return true }
        return own.contains { l in languages.contains { l.lowercased().hasPrefix($0.lowercased()) } }
    }

    // MARK: By addon

    public struct Group: Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String
        public var rows: [Row]
        public var instant: Int
    }

    /// An episode's sources under the addons that gave them: whoever has most that start at once first, then most.
    public static func groups(_ list: [ScoredStream]) -> [Group] {
        var out: [Group] = [], seen: [String: Int] = [:]
        for s in list {
            let id = s.parsed.stream.addonId, key = s.rowKey, nth = seen[key, default: 0]
            seen[key] = nth + 1
            let row = Row(id: nth == 0 ? key : "\(key)|\(nth)", source: s)
            let i = out.firstIndex { $0.id == id } ?? { out.append(.init(id: id, name: s.parsed.stream.addonName.isEmpty ? id : s.parsed.stream.addonName, rows: [], instant: 0)); return out.count - 1 }()
            out[i].rows.append(row)
            if s.parsed.isInstant { out[i].instant += 1 }
        }
        return StreamScoring.stableSorted(out) { Double($0.instant != $1.instant ? $1.instant - $0.instant : $1.rows.count - $0.rows.count) }
    }
}

/// A sound's language as a flag, where it has a country (flag.tsx), and as two letters.
public enum LanguageMark {
    private static let countries = [
        "English": "GB", "Italian": "IT", "Russian": "RU", "Hindi": "IN", "Spanish": "ES", "Spanish (Latin America)": "ES", "Korean": "KR", "Japanese": "JP",
        "Chinese": "CN", "Chinese (Simplified)": "CN", "Portuguese": "PT", "Portuguese (Brazil)": "BR", "German": "DE", "French": "FR", "Turkish": "TR", "Arabic": "SA",
        "Czech": "CZ", "Danish": "DK", "Finnish": "FI", "Hebrew": "IL", "Hungarian": "HU", "Dutch": "NL", "Norwegian": "NO", "Polish": "PL", "Romanian": "RO", "Swedish": "SE",
        "Thai": "TH", "Ukrainian": "UA", "Vietnamese": "VN", "Indonesian": "ID", "Greek": "GR", "Tamil": "IN", "Telugu": "IN", "Malayalam": "IN", "Kannada": "IN", "Bengali": "BD",
        "Marathi": "IN", "Gujarati": "IN", "Punjabi": "IN", "Urdu": "PK", "Odia": "IN", "Assamese": "IN", "Nepali": "NP", "Sinhala": "LK", "Malay": "MY", "Filipino": "PH",
        "Burmese": "MM", "Khmer": "KH", "Lao": "LA", "Persian": "IR", "Pashto": "AF", "Azerbaijani": "AZ", "Georgian": "GE", "Armenian": "AM", "Kazakh": "KZ", "Uzbek": "UZ",
        "Bulgarian": "BG", "Serbian": "RS", "Croatian": "HR", "Bosnian": "BA", "Slovak": "SK", "Slovenian": "SI", "Lithuanian": "LT", "Latvian": "LV", "Estonian": "EE",
        "Icelandic": "IS", "Irish": "IE", "Maltese": "MT", "Albanian": "AL", "Macedonian": "MK", "Belarusian": "BY", "Swahili": "TZ", "Amharic": "ET", "Afrikaans": "ZA",
        "Hausa": "NG", "Yoruba": "NG", "Igbo": "NG", "Zulu": "ZA",
    ]

    public static func flag(_ language: String) -> String? { countries[language].flatMap(Countries.flag) }

    /// "EN, DE" for the switch that keeps only those.
    public static func short(_ languages: [String]) -> String {
        var seen = Set<String>()
        return languages.map { AutoChoice.code($0).uppercased() }.filter { seen.insert($0).inserted }.joined(separator: ", ")
    }
}

extension ScoredStream: SourceSortable {
    public var size: Double? { parsed.size }
    public var seeders: Double? { parsed.seeders }
}
