import CZlib
import Foundation

/// Pictures of one's own for the prizes (award-icons.ts): packs by link or file, and single ones
/// set by hand, which come first. Kept as the released app keeps it, `harbor.awardpacks.v1`.
public struct AwardIconPacks: Equatable, Sendable, Codable {
    public struct Pack: Equatable, Sendable, Codable, Identifiable {
        public var name: String
        public var author: String?
        public var version: String?
        public var description: String?
        /// By award: an address, or the picture itself.
        public var icons: [String: String]
        public var id: String { name }
        public init(name: String, author: String? = nil, icons: [String: String]) { self.name = name; self.author = author; self.icons = icons }
    }
    public static let key = "harbor.awardpacks.v1"
    public var packs: [Pack] = []
    public var custom: [String: String] = [:]

    public init() {}

    /// What was kept, one unreadable part of it leaving the rest.
    public init(_ text: String?) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object else { return }
        packs = (o["packs"]?.array ?? []).compactMap(Self.pack)
        custom = Self.strings(o["custom"])
    }

    private static func strings(_ j: JSON?) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in j?.object ?? [:] { if let s = v.string { out[k] = s } }
        return out
    }

    /// A pack's own file; nil where it isn't one.
    public static func pack(_ j: JSON) -> Pack? {
        guard let o = j.object, let name = o.content("name"), o["icons"]?.object != nil else { return nil }
        var p = Pack(name: name, author: o.content("author"), icons: strings(o["icons"]))
        p.version = o.content("version")
        p.description = o.content("description")
        return p
    }

    public var text: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }

    public func icon(_ award: String) -> String? { custom[award] ?? packs.reversed().lazy.compactMap { $0.icons[award].flatMap { $0.isEmpty ? nil : $0 } }.first }

    /// One of the same name is taken over.
    public mutating func install(_ p: Pack) { packs.removeAll { $0.name == p.name }; packs.append(p) }

    // MARK: Which award a file is for

    static func plain(_ s: String) -> String {
        s.trimmed.lowercased().replacing("&", with: " and ").replacing(/[^a-z0-9]+/, with: "_").trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    private static let names: [String: String] = {
        var out: [String: String] = [:]
        func add(_ name: String, _ key: String) { let n = plain(name); if !n.isEmpty, out[n] == nil { out[n] = key } }
        for g in groups { for (key, label) in g.items { add(key, key); for part in label.split(separator: "/") { add(String(part), key) } } }
        for (n, k) in [
            ("aoty", "anime_of_the_year"), ("movie_of_the_year", "best_film"), ("film_of_the_year", "best_film"), ("best_movie", "best_film"), ("best_soundtrack", "best_score"),
            ("best_voice", "best_va"), ("best_voice_acting", "best_va"), ("va_performance", "best_va"), ("character_of_the_year", "best_character"), ("television", "best_tv"),
            ("ova_of_the_year", "best_ova"), ("short_of_the_year", "best_short"),
        ] { add(n, k) }
        return out
    }()

    /// "Best Soundtrack.png" → "best_score"
    public static func award(file: String) -> String? {
        let base = file.split(separator: "/").last.map(String.init) ?? file
        return names[plain(base.replacing(/\.[^.]+$/, with: ""))]
    }

    public static let groups: [(title: String, items: [(key: String, label: String)])] = [
        ("Film & TV", [
            ("oscar", "Academy Award"), ("emmy", "Emmy"), ("golden_globe", "Golden Globe"), ("bafta", "BAFTA"), ("bafta_tv", "BAFTA Television"), ("sag", "SAG Award"),
            ("critics_choice", "Critics' Choice"), ("cannes", "Cannes"), ("venice", "Venice"), ("berlin", "Berlinale"), ("annie", "Annie Award"),
            ("spirit", "Spirit Award"), ("saturn", "Saturn Award"), ("cesar", "César Award"), ("goya", "Goya Award"), ("blue_dragon", "Blue Dragon"),
            ("baeksang", "Baeksang"), ("bifa", "BIFA"),
        ]),
        ("Anime award bodies", [
            ("crunchyroll", "Crunchyroll Anime Awards"), ("taaf", "Tokyo Anime Award Festival"), ("jmaf", "Japan Media Arts Festival"), ("r_anime", "r/anime Awards"),
            ("animation_kobe", "Animation Kobe"),
        ]),
        ("Anime detail-page logos", [
            ("crunchyroll_logo", "Crunchyroll (detail logo)"), ("taaf_logo", "TAAF (detail logo)"), ("jmaf_logo", "JMAF (detail logo)"),
            ("r_anime_logo", "r/anime (detail logo)"), ("animation_kobe_logo", "Animation Kobe (detail logo)"),
        ]),
        ("Anime categories", [
            ("anime_of_the_year", "Anime of the Year"), ("best_film", "Film / Movie of the Year"), ("best_continuing_series", "Best Continuing Series"),
            ("best_new_series", "Best New Series"), ("best_original_anime", "Best Original Anime"), ("best_animation", "Best Animation"),
            ("best_director", "Best Director"), ("best_action", "Best Action"), ("best_adventure", "Best Adventure"), ("best_fantasy", "Best Fantasy"),
            ("best_isekai", "Best Isekai"), ("best_drama", "Best Drama"), ("best_comedy", "Best Comedy"), ("best_romance", "Best Romance"),
            ("best_slice_of_life", "Best Slice of Life"), ("best_suspense", "Best Suspense"), ("best_background_art", "Best Background Art"),
            ("best_character_design", "Best Character Design"), ("best_cinematography", "Best Cinematography"), ("best_art_direction", "Best Art Direction"),
            ("best_score", "Best Score / Soundtrack"), ("best_song", "Best Anime Song"), ("best_opening", "Best Opening"), ("best_ending", "Best Ending"),
            ("best_boy", "Best Boy"), ("best_girl", "Best Girl"), ("best_protagonist", "Best Protagonist"), ("best_antagonist", "Best Antagonist"),
            ("best_character", "Character of the Year"), ("best_couple", "Best Couple"), ("best_fight", "Best Fight"), ("best_va", "Best VA Performance"),
            ("must_protect", "Must Protect Character"), ("global_impact", "Global Impact"), ("heartwarming_scene", "Most Heartwarming Scene"), ("best_cgi", "Best CGI"),
            ("best_main_character", "Best Main Character"), ("best_supporting", "Best Supporting"), ("best_short", "Short of the Year"), ("best_tv", "Television Award"),
            ("best_ova", "OVA of the Year"), ("grand_prize", "Grand Prize"), ("excellence", "Excellence Prize"), ("new_face", "New Face Award"),
        ]),
    ]
}

/// The files in a .zip.
public enum ZipFile {
    /// Nothing larger than `most` is unpacked, nor more than `count` files.
    public static func entries(_ data: Data, most: Int = 8 << 20, count: Int = 500) -> [(name: String, data: Data)] {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // The directory at the end says where each file is.
        guard b.count > 22, let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1).first(where: { u32($0) == 0x0605_4B50 }) else { return [] }
        var at = u32(end + 16), out: [(String, Data)] = []
        for _ in 0..<min(u16(end + 10), count) {
            guard at + 46 <= b.count, u32(at) == 0x0201_4B50 else { break }
            let method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24), n = u16(at + 28), local = u32(at + 42)
            guard at + 46 + n <= b.count else { break }
            let name = String(decoding: b[(at + 46)..<(at + 46 + n)], as: UTF8.self)
            at += 46 + n + u16(at + 30) + u16(at + 32)
            guard !name.hasSuffix("/"), !name.hasPrefix("__MACOSX"), !name.contains("/."), size <= most, local + 30 <= b.count, u32(local) == 0x0403_4B50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + packed <= b.count else { continue }
            let body = b[start..<(start + packed)]
            if method == 0 { out.append((name, Data(body))) } else if method == 8, let d = inflated(Array(body), size) { out.append((name, d)) }
        }
        return out
    }

    private static func inflated(_ packed: [UInt8], _ size: Int) -> Data? {
        var s = z_stream(), packed = packed, out = [UInt8](repeating: 0, count: max(size, 1))
        guard inflateInit2_(&s, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&s) }
        let done = packed.withUnsafeMutableBufferPointer { i in
            out.withUnsafeMutableBufferPointer { o in
                s.next_in = i.baseAddress
                s.avail_in = uInt(i.count)
                s.next_out = o.baseAddress
                s.avail_out = uInt(o.count)
                return inflate(&s, Z_FINISH)
            }
        }
        return done == Z_STREAM_END ? Data(out.prefix(Int(s.total_out))) : nil
    }
}
