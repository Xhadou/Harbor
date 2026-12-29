import Foundation

/// How an addon is drawn when its own picture isn't there (addon-logo.tsx), and who else hosts it.
public enum AddonLooks {
    private static let known: [(file: String, id: JSRegex, name: JSRegex)] = [
        ("torrentio", "torrentio", "torrentio"),
        ("torbox", "^tb-|torbox", #"\btorbox\b"#),
        ("realdebrid", "^rd-|real.?debrid", "real.?debrid"),
        ("alldebrid", "^ad-|alldebrid", "all.?debrid"),
        ("premiumize", "^pm-|premiumize", "premiumize"),
        ("debridlink", "^dl-|debrid.?link", "debrid.?link"),
        ("comet", "comet", #"^comet\b"#),
        ("mediafusion", "mediafusion", "mediafusion"),
        ("aiostreams", "aiostreams", "aio.?streams"),
        ("opensubtitles", "opensubtitles", "opensubtitles"),
        ("anime-kitsu", "anime-kitsu", "anime.?kitsu"),
        ("streaming-catalogs", "streaming-catalogs", "streaming.catalog"),
        ("easynews", "easynews", "easy.?news"),
        ("local-files", #"^org\.stremio\.local$|local.?files"#, #"^local files\b"#),
    ].map { ($0, JSRegex($1, "i"), JSRegex($2, "i")) }

    /// The picture of a well-known one, by the name of its file in the app.
    public static func file(id: String, name: String) -> String? {
        known.first { $0.id.test(id) || $0.name.test(name) }?.file
    }

    /// Its pictures, best first: its own, then the app's. MediaFusion's own is a banner.
    public static func pictures(id: String, name: String, logo: String?, at place: (String) -> String?) -> [String] {
        let packed = file(id: id, name: name), ours = packed.flatMap(place)
        if packed == "mediafusion", let ours { return [ours] }
        return [logo, ours].compactMap { $0 }
    }

    /// A picture much wider or taller than a square is shown whole where there is room for it. In a small
    /// place it would be a thin line, and the letter stands in.
    public static func fits(width: Int, height: Int, size: Double) -> Bool {
        guard size < 56, width > 0, height > 0 else { return true }
        return Double(max(width, height)) / Double(min(width, height)) <= 1.5
    }

    public static func letter(_ name: String) -> String { String(name.trimmed.prefix(1)).uppercased().isEmpty ? "?" : String(name.trimmed.prefix(1)).uppercased() }

    private static let colours: [(UInt32, UInt32)] = [
        (0xF97373, 0xB53B3B), (0x7EB6FF, 0x3A6FB8), (0x9D7AF6, 0x5D3EC1), (0x5AD6A4, 0x2C8C66),
        (0xF4B85A, 0xA76F1F), (0xEC78C9, 0xA83A8A), (0x5AD0D6, 0x1F7A85), (0xC0C8D4, 0x5E6677),
    ]

    /// Always the same two for the same addon.
    public static func colours(id: String, name: String) -> (from: UInt32, to: UInt32) {
        let seed = !id.isEmpty ? id : !name.isEmpty ? name : "?"
        let h = seed.utf16.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
        return colours[Int(h % UInt32(colours.count))]
    }

    // MARK: Hosted elsewhere

    private static let hosted: [(slug: String, words: [String])] = [
        ("comet", ["comet"]), ("mediafusion", ["mediafusion"]), ("aiostreams", ["aiostreams"]), ("aiometadata", ["aiometadata"]), ("stremthru", ["stremthru"]),
        ("jackettio", ["jackettio"]), ("nuvio-streams", ["nuviostreams", "nuvio"]), ("streamvix", ["streamvix"]), ("webstreamr", ["webstreamr"]), ("tvvoo", ["tvvoo"]),
        ("plexio", ["plexio"]), ("usenet-streamer", ["usenetstreamer"]), ("chillibridge", ["chillibridge"]), ("mediastorm-4k", ["mediastorm"]),
        ("rpdb", ["rpdb", "ratingposterdb"]), ("youriptv", ["youriptv"]), ("agregarr", ["agregarr"]),
    ]

    /// Where the same addon can be had ready-hosted (elfhosted.ts).
    public static func hostedElsewhere(id: String, name: String, url: String) -> URL? {
        func tokens(_ s: String) -> [String] { s.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init) }
        let folded = [id, name].map { tokens($0).joined() }, u = URLComponents(string: url)
        let parts = tokens(id) + tokens(name) + tokens(u.map { "\($0.host ?? "") \($0.path)" } ?? url)
        let hit = hosted.first { p in p.words.contains { w in folded.contains(w) || parts.contains { $0 == w || (w.count >= 5 && $0.hasPrefix(w)) } } }
        return hit.flatMap { URL(string: "https://store.elfhosted.com/product/\($0.slug)/") }
    }
}
