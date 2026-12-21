/// How a profile arranged a page's rows (page-rows.ts): the order, what is hidden, what is renamed.
/// Kept on the device as the Mac keeps it, one document a page.
public struct PageRows: Hashable, Sendable {
    public var order: [String]
    public var hidden: [String]
    public var renamed: [String: String]

    public init(order: [String] = [], hidden: [String] = [], renamed: [String: String] = [:]) {
        self.order = order; self.hidden = hidden; self.renamed = renamed
    }

    /// `harbor.pageRows.<page>`, or `animeRows` of the profile's settings: the shape is the same.
    public init(json: JSON?) {
        self.init(
            order: json?["order"]?.array?.compactMap(\.string) ?? [], hidden: json?["hidden"]?.array?.compactMap(\.string) ?? [],
            renamed: Dictionary((json?["renamed"]?.object ?? JSON.Object()).compactMap { k, v in v.string.map { (k, $0) } }) { $1 })
    }

    public var json: JSON {
        .object([
            "order": .array(order.map(JSON.string)), "hidden": .array(hidden.map(JSON.string)),
            "renamed": .object(JSON.Object(renamed.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })),
        ])
    }

    public static func load(_ store: Store, page: String, profile: String) -> PageRows {
        PageRows(json: store.string(key(page, profile)).flatMap { try? JSON(parsing: $0) })
    }

    public func save(_ store: Store, page: String, profile: String) { store.set(json.serialized, for: Self.key(page, profile)) }

    private static func key(_ page: String, _ profile: String) -> String { "pageRows.\(profile).\(page)" }

    public var changed: Bool { !order.isEmpty || !hidden.isEmpty || !renamed.isEmpty }

    /// The rows in the order they are shown. One the profile's order has never seen goes after the
    /// row it follows on the page as made, not to the bottom.
    public func ordered(_ available: [String]) -> [String] {
        let all = Set(available)
        var out = order.filter(all.contains)
        var seen = Set(out)
        var at = 0
        for k in available {
            if seen.contains(k) {
                if let i = out.firstIndex(of: k) { at = i + 1 }
                continue
            }
            out.insert(k, at: at)
            seen.insert(k)
            at += 1
        }
        return out
    }

    public func moved(_ key: String, by delta: Int, among available: [String]) -> PageRows {
        var next = ordered(available)
        guard let i = next.firstIndex(of: key), next.indices.contains(i + delta) else { return self }
        next.swapAt(i, i + delta)
        var c = self
        c.order = next
        return c
    }

    public func togglingHidden(_ key: String) -> PageRows {
        var c = self
        if hidden.contains(key) { c.hidden.removeAll { $0 == key } } else { c.hidden.append(key) }
        return c
    }

    /// A blank name gives the row its own back.
    public func renaming(_ key: String, to name: String) -> PageRows {
        var c = self
        c.renamed[key] = name.trimmed.nilIfBlank
        return c
    }

    /// The rows as this arrangement shows them; `includeHidden` while the page is being edited.
    public func arranged(_ rows: [BrowseRow], includeHidden: Bool = false) -> [BrowseRow] {
        let shown = rows.filter { includeHidden || !hidden.contains($0.key) }.map { r -> BrowseRow in
            var r = r
            if let name = renamed[r.key] { r.title = name }
            return r
        }
        if order.isEmpty { return shown }
        let byKey = Dictionary(shown.map { ($0.key, $0) }) { a, _ in a }
        return ordered(shown.map(\.key)).compactMap { byKey[$0] }
    }
}
