import Foundation

/// Which groups come first for this viewer (src/lib/iptv/group-relevance.ts).
public struct GroupRelevance: Sendable {
    private let region: Set<String>
    private let languages: [Set<String>?]

    public init(region: String, languages: [String]) {
        self.region = Set(Self.regions[region.uppercased()] ?? [])
        self.languages = languages.map { Self.words[$0.lowercased()].map(Set.init) }
    }

    public func score(_ group: String) -> Int {
        let t = Self.tokens(group)
        guard let head = t.first else { return 0 }
        if region.contains(head) { return 100 }
        if t.contains(where: region.contains) { return 80 }
        for (i, l) in languages.enumerated() {
            guard let l else { continue }
            if l.contains(head) { return 60 - i * 5 }
            if t.contains(where: l.contains) { return 45 - i * 5 }
        }
        return ["ENTERTAINMENT", "NEWS", "SPORTS", "MOVIES", "KIDS", "DOCUMENTARY"].contains(head) ? 5 : 0
    }

    public func sorted(_ groups: [String]) -> [String] {
        groups.map { ($0, score($0)) }.stableSorted { $0.1 != $1.1 ? $0.1 > $1.1 : JS.localeBefore($0.0, $1.0) }.map(\.0)
    }

    /// The channels by their groups' order; those without one last.
    public func sorted(_ channels: [LiveChannel]) -> [LiveChannel] {
        var byGroup: [String: [Int]] = [:]
        var none: [Int] = []
        for (i, ch) in channels.enumerated() { if let g = ch.group.given { byGroup[g, default: []].append(i) } else { none.append(i) } }
        return (sorted(Array(byGroup.keys)).flatMap { byGroup[$0]! } + none).map { channels[$0] }
    }

    private static let separators = Set(" \t\n\r|/_-:".unicodeScalars)
    private static func tokens(_ group: String) -> [String] {
        group.uppercased().unicodeScalars.split { separators.contains($0) || $0.properties.isWhitespace }
            .map { String(String.UnicodeScalarView($0.filter { $0.value >= 0x41 && $0.value <= 0x5A })) }.filter { !$0.isEmpty }
    }

    private static let regions: [String: [String]] = [
        "US": ["US", "USA", "UNITED STATES", "AMERICA", "AMERICAN"], "CA": ["CA", "CAN", "CANADA", "CANADIAN"],
        "GB": ["UK", "GB", "BRITAIN", "BRITISH", "ENGLAND", "ENGLISH"], "AU": ["AU", "AUS", "AUSTRALIA", "AUSTRALIAN"], "NZ": ["NZ", "NEW ZEALAND"],
        "IE": ["IE", "IRELAND", "IRISH"], "IN": ["IN", "INDIA", "INDIAN"], "FR": ["FR", "FRANCE", "FRENCH"], "DE": ["DE", "GERMANY", "DEUTSCH", "GERMAN"],
        "IT": ["IT", "ITALY", "ITALIAN"], "ES": ["ES", "SPAIN", "SPANISH"], "PT": ["PT", "PORTUGAL", "PORTUGUESE"], "BR": ["BR", "BRAZIL", "BRASIL"],
        "MX": ["MX", "MEXICO", "MEXICAN"], "NL": ["NL", "NETHERLANDS", "DUTCH"], "SE": ["SE", "SWEDEN", "SWEDISH"], "NO": ["NO", "NORWAY", "NORWEGIAN"],
        "DK": ["DK", "DENMARK", "DANISH"], "FI": ["FI", "FINLAND", "FINNISH"], "PL": ["PL", "POLAND", "POLISH"], "RU": ["RU", "RUSSIA", "RUSSIAN"],
        "TR": ["TR", "TURKEY", "TURKISH"], "JP": ["JP", "JAPAN", "JAPANESE"], "KR": ["KR", "KOREA", "KOREAN"], "CN": ["CN", "CHINA", "CHINESE"],
    ]
    private static let words: [String: [String]] = [
        "english": ["EN", "ENG", "ENGLISH", "US", "UK", "CA", "AU"], "spanish": ["ES", "ESP", "SPANISH", "ESPANOL", "LATINO"], "french": ["FR", "FRA", "FRENCH", "FRANCAIS"],
        "german": ["DE", "GER", "GERMAN", "DEUTSCH"], "italian": ["IT", "ITA", "ITALIAN", "ITALIANO"], "portuguese": ["PT", "POR", "PORTUGUESE", "BR", "BRAZIL"],
        "dutch": ["NL", "DUTCH", "NEDERLANDS"], "russian": ["RU", "RUS", "RUSSIAN"], "arabic": ["AR", "ARA", "ARABIC", "ARAB"], "turkish": ["TR", "TUR", "TURKISH"],
        "hindi": ["HI", "HIN", "HINDI", "INDIAN"], "japanese": ["JA", "JPN", "JAPANESE"], "korean": ["KO", "KOR", "KOREAN"], "chinese": ["ZH", "CHI", "CHINESE", "MANDARIN"],
        "polish": ["PL", "POL", "POLISH"], "swedish": ["SV", "SWE", "SWEDISH"], "norwegian": ["NO", "NOR", "NORWEGIAN"], "danish": ["DA", "DAN", "DANISH"], "finnish": ["FI", "FIN", "FINNISH"],
    ]
}

/// The viewer's own order over that (channel-order.ts).
public enum ChannelOrder {
    public static let mostWatchedMin = 3

    /// The pinned ones in the order they were pinned, then the most watched, then the rest.
    public static func channels(_ all: [LiveChannel], pinned: [String], plays: [String: Int]) -> [LiveChannel] {
        let rank = Dictionary(pinned.enumerated().map { ($1, $0) }) { $1 }
        var first: [LiveChannel] = [], watched: [(LiveChannel, Int)] = [], rest: [LiveChannel] = []
        for ch in all {
            if rank[ch.id] != nil { first.append(ch) } else if let n = plays[ch.id], n >= mostWatchedMin { watched.append((ch, n)) } else { rest.append(ch) }
        }
        if first.isEmpty, watched.isEmpty { return all }
        return first.stableSorted { rank[$0.id]! < rank[$1.id]! } + watched.stableSorted { $0.1 > $1.1 }.map(\.0) + rest
    }

    public static func groups(_ all: [String], _ prefs: GroupPrefs) -> [String] {
        let hidden = Set(prefs.hidden), rank = Dictionary(prefs.pinned.enumerated().map { ($1, $0) }) { $1 }
        let shown = all.filter { !hidden.contains($0) }
        return shown.filter { rank[$0] != nil }.stableSorted { rank[$0]! < rank[$1]! } + shown.filter { rank[$0] == nil }
    }
}

public struct GroupPrefs: Sendable, Hashable {
    public var pinned: [String] = []
    public var hidden: [String] = []
    public init(pinned: [String] = [], hidden: [String] = []) { self.pinned = pinned; self.hidden = hidden }

    /// Pinning shows a hidden group again, and hiding unpins it.
    public mutating func togglePin(_ g: String) {
        hidden.removeAll { $0 == g }
        if let i = pinned.firstIndex(of: g) { pinned.remove(at: i) } else { pinned.append(g) }
    }
    public mutating func toggleHidden(_ g: String) {
        pinned.removeAll { $0 == g }
        if let i = hidden.firstIndex(of: g) { hidden.remove(at: i) } else { hidden.append(g) }
    }
}

/// Searching names that may be in Arabic, where one word is written several ways (rtl.ts).
public enum ArabicText {
    static func isArabic(_ u: UInt16) -> Bool {
        (0x600...0x6FF).contains(u) || (0x750...0x77F).contains(u) || (0x8A0...0x8FF).contains(u) || (0xFB50...0xFDFF).contains(u) || (0xFE70...0xFEFF).contains(u)
    }
    public static func has(_ s: String) -> Bool { s.utf16.contains(where: isArabic) }

    public static func normalized(_ s: String) -> String {
        var out = [UInt16]()
        for u in s.precomposedStringWithCompatibilityMapping.utf16 {
            switch u {
            case 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF, 0x64B...0x652, 0x670, 0x640: continue
            case 0x623, 0x625, 0x622, 0x671: out.append(0x627)
            case 0x629: out.append(0x647)
            case 0x649, 0x626: out.append(0x64A)
            case 0x624: out.append(0x648)
            case 0x660...0x669, 0x6F0...0x6F9: out.append(0x30 + (u & 0xF))
            default:
                if JS.isWhiteSpace(u) { if out.last != 0x20 { out.append(0x20) } } else { out.append(u) }
            }
        }
        return JS.trim(JS.lowercased(String(decoding: out, as: UTF16.self)))
    }

    /// `needle` in lower case.
    public static func matches(_ text: String, _ needle: String) -> Bool {
        if JS.lowercased(text).utf8Contains(needle) { return true }
        if !has(text), !has(needle) { return false }
        return normalized(text).utf8Contains(normalized(needle))
    }
}

extension String {
    /// `includes`, unit by unit.
    func utf8Contains(_ other: String) -> Bool {
        if other.isEmpty { return true }
        var a = self, b = other
        return a.withUTF8 { h in b.withUTF8 { n in h.count >= n.count && memmem(h.baseAddress!, h.count, n.baseAddress!, n.count) != nil } }
    }
}
