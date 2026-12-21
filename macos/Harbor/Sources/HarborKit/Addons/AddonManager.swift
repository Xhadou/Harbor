import Foundation

/// A Stremio addon collection, changed as Stremio changes it: the whole list, in order, each
/// descriptor kept as it came so fields this app doesn't know survive the write. An addon is known
/// by its address, not its id: one addon can be installed twice with different options.
public enum AddonManager {
    public static let cinemetaId = "com.linvo.cinemeta"

    public static func urlOf(_ a: JSON.Object) -> String? { a.text("transportUrl") }
    public static func idOf(_ a: JSON.Object) -> String? { a.object("manifest")?.text("id") }
    public static func nameOf(_ a: JSON.Object) -> String { a.object("manifest")?.content("name") ?? "Addon" }

    /// Stremio's own protected addons, and Cinemeta, which every page of titles needs.
    public static func isProtected(_ a: JSON.Object) -> Bool {
        a.object("flags")?["protected"]?.looseBool == true || idOf(a).map({ $0.sameUnits(cinemetaId) }) == true
    }

    private static func hint(_ a: JSON.Object, _ k: String) -> Bool {
        a.object("manifest")?.object("behaviorHints")?[k]?.looseBool == true
    }

    public static func configurable(_ a: JSON.Object) -> Bool { hint(a, "configurable") || hint(a, "configurationRequired") }
    public static func needsSetup(_ a: JSON.Object) -> Bool { hint(a, "configurationRequired") }

    /// What the addon gives, in a few words: "Titles · Sources · Subtitles".
    public static func gives(_ a: JSON.Object) -> String {
        let names = Set((a.object("manifest")?.array("resources") ?? []).compactMap { r in r.text ?? r.object?.text("name") })
        let catalogs = !(a.object("manifest")?.array("catalogs") ?? []).isEmpty
        return [
            (catalogs || names.contains("catalog")) ? "Titles" : nil,
            names.contains("stream") ? "Sources" : nil,
            names.contains("subtitles") ? "Subtitles" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private static func index(of url: String, in list: [JSON.Object]) -> Int? {
        list.firstIndex { urlOf($0).map { $0.sameUnits(url) } == true }
    }

    /// Moves the addon at `url` one place up (`by` -1) or down (+1); at an end, nothing moves.
    public static func move(_ list: [JSON.Object], url: String, by: Int) -> [JSON.Object] {
        guard let i = index(of: url, in: list) else { return list }
        let j = i + by
        guard list.indices.contains(j) else { return list }
        var out = list
        out[i] = list[j]
        out[j] = list[i]
        return out
    }

    /// The list without the addon at `url`; nil when it can't be removed or isn't there.
    public static func remove(_ list: [JSON.Object], url: String, keepProtected: Bool = true) -> [JSON.Object]? {
        guard let i = index(of: url, in: list) else { return nil }
        if keepProtected && isProtected(list[i]) { return nil }
        var out = list
        out.remove(at: i)
        return out
    }

    /// `with` in the place of the addon at `url` (its options set again); a second copy of it elsewhere goes.
    public static func replace(_ list: [JSON.Object], url: String, with: JSON.Object) -> [JSON.Object] {
        guard let i = index(of: url, in: list) else { return list }
        let newUrl = urlOf(with)
        var out: [JSON.Object] = []
        for (j, a) in list.enumerated() {
            if j == i {
                out.append(with)
            } else if sameAddress(urlOf(a), newUrl) {
                continue
            } else {
                out.append(a)
            }
        }
        return out
    }

    private static func sameAddress(_ a: String?, _ b: String?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (a?, b?): a.sameUnits(b)
        default: false
        }
    }

    /// The list with `a` at its end, as Stremio adds one; nil when that address is installed already.
    public static func add(_ list: [JSON.Object], _ a: JSON.Object) -> [JSON.Object]? {
        let u = urlOf(a)
        return list.contains { sameAddress(urlOf($0), u) } ? nil : list + [a]
    }

    /// An addon's address as typed, pasted or sent from a phone, made into its manifest's:
    /// `stremio://` is https, an options page's address gives way to the manifest beside it.
    /// Nil when it isn't a web address.
    public static func normalise(_ input: String) -> String? {
        let raw = input.trimmed
        if raw.isEmpty || raw.unicodeScalars.contains(where: { $0.isKotlinWhitespace }) { return nil }
        var s: String
        if let rest = raw.droppingPrefixIgnoringCase("stremio://") {
            s = "https://" + rest
        } else if !raw.containsText("://") {
            s = "https://" + raw
        } else {
            s = raw
        }
        guard s.droppingPrefixIgnoringCase("https://") != nil || s.droppingPrefixIgnoringCase("http://") != nil else { return nil }
        var b = Array(s.utf8)
        b = droppingSuffix(b, ["/#/configure/", "/#/configure"])
        b = droppingSuffix(b, ["/configure/", "/configure"])
        while b.last == UInt8(ascii: "/") { b.removeLast() }
        if !endsInManifest(b) { b += Array("/manifest.json".utf8) }
        s = String(decoding: b, as: UTF8.self)
        let host = s.substringAfter("://").substringBefore("/").substringBefore("?")
        if !host.containsText(".") && !host.startsWith("127.0.0.1") && !host.startsWith("localhost") { return nil }
        return s
    }

    /// Where the addon's options are set: its own `/configure` page, without the path an installed
    /// addon is configured with, which can hold a key (Torrentio's debrid key) and goes to the phone.
    public static func configurePage(_ transportUrl: String) -> String {
        let scheme = transportUrl.substringBefore("://").lowercased()
        let host = transportUrl.substringAfter("://").substringBefore("/").substringBefore("?").substringBefore("#").substringAfterLast("@")
        return "\(scheme)://\(host)/configure"
    }

    /// A descriptor for a manifest fetched from `url`, as Stremio installs one; nil when it isn't an addon's.
    public static func descriptor(url: String, manifest: JSON.Object) -> JSON.Object? {
        if (manifest.text("id")?.isBlank ?? true) || (manifest.text("name")?.isBlank ?? true) { return nil }
        return [
            "transportUrl": .string(url),
            "transportName": .string("http"),
            "manifest": .object(manifest),
            "flags": .object(["official": .bool(false), "protected": .bool(false)]),
        ]
    }

    // `Regex("…$", IGNORE_CASE)` is ASCII-only and its `$` also stands before a final U+0085.
    private static let nextLine: [UInt8] = [0xC2, 0x85]

    private static func lowercased(_ b: ArraySlice<UInt8>) -> [UInt8] { b.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 } }

    private static func droppingSuffix(_ b: [UInt8], _ forms: [String]) -> [UInt8] {
        let tail = b.suffix(2).elementsEqual(nextLine) ? nextLine : []
        let core = b.dropLast(tail.count)
        for f in forms {
            let w = Array(f.utf8)
            if core.count >= w.count, lowercased(core.suffix(w.count)) == w { return Array(core.dropLast(w.count)) + tail }
        }
        return b
    }

    private static func endsInManifest(_ b: [UInt8]) -> Bool {
        let w = Array("manifest.json".utf8)
        let lower = lowercased(b[...])
        guard lower.count >= w.count else { return false }
        for p in 0...(lower.count - w.count) where Array(lower[p..<(p + w.count)]) == w {
            var rest = Array(b[(p + w.count)...])
            if rest.isEmpty { return true }
            if rest.suffix(2).elementsEqual(nextLine) { rest.removeLast(2) }
            if rest.isEmpty { return true }
            if rest.first == UInt8(ascii: "?") && !containsNextLine(rest) { return true }
        }
        return false
    }

    private static func containsNextLine(_ b: [UInt8]) -> Bool {
        b.count >= 2 && (0..<(b.count - 1)).contains { b[$0] == nextLine[0] && b[$0 + 1] == nextLine[1] }
    }
}

private extension String {
    /// The text after a prefix that matches ignoring case, as Kotlin's `startsWith(ignoreCase = true)` does.
    func droppingPrefixIgnoringCase(_ prefix: String) -> String? {
        let n = prefix.utf16.count
        guard utf16.count >= n, String(decoding: Array(utf16.prefix(n)), as: UTF16.self).equalsIgnoringCase(prefix) else { return nil }
        return String(decoding: Array(utf16.dropFirst(n)), as: UTF16.self)
    }

    func containsText(_ s: String) -> Bool { find(s) != nil }

    private func find(_ s: String) -> Int? {
        let h = Array(utf8), n = Array(s.utf8)
        guard n.count <= h.count else { return nil }
        if n.isEmpty { return 0 }
        for i in 0...(h.count - n.count) where h[i] == n[0] && Array(h[i..<(i + n.count)]) == n { return i }
        return nil
    }

    func substringBefore(_ s: String) -> String {
        guard let i = find(s) else { return self }
        return String(decoding: Array(utf8.prefix(i)), as: UTF8.self)
    }

    func substringAfter(_ s: String) -> String {
        guard let i = find(s) else { return self }
        return String(decoding: Array(utf8.dropFirst(i + s.utf8.count)), as: UTF8.self)
    }
}
