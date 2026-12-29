import Foundation

/// The player layouts a viewer keeps by name, one of them on for each style of bar
/// (player-chrome-profiles.ts). Kept and exported as the released app writes them.
public struct LayoutProfiles: Equatable, Sendable {
    public typealias Style = PlayerLayout.Style

    public struct Profile: Identifiable, Equatable, Sendable {
        public let id: String
        public var name: String
        public let style: Style
        var fields: JSON.Object
        public var config: JSON.Object? { fields["config"]?.object }
        public var layout: PlayerLayout { PlayerLayout(json: fields["config"], style: style) ?? .standard(style) }
    }

    public enum Fault: Error, Equatable {
        case notJSON, notALayout, noConfig, version(String), tooLarge(String)

        public var words: (String, [String: String]) {
            switch self {
            case .notJSON: (trKey("Not valid JSON. The file may be corrupted."), [:])
            case .notALayout: (trKey("File is not a Harbor layout profile."), [:])
            case .noConfig: (trKey("Profile file has no chrome config."), [:])
            case .version(let v): (trKey("Unsupported profile version ({version}). Update Harbor or use an older profile."), ["version": v])
            case .tooLarge(let mb): (trKey("Profile data is too large ({mb} MB). Remove unused custom icons or delete an old profile, then try again."), ["mb": mb])
            }
        }
    }

    /// Where a profile's are kept.
    public static func key(_ profile: String) -> String { "player.layouts.\(profile)" }

    public private(set) var list: [Profile] = []
    private var active: [String: String] = [:]
    static let most = 4_800_000

    public init(json: JSON?) {
        for item in json?["profiles"]?.array ?? [] {
            guard let o = item.object, let id = o.string("id"), let name = o.string("name") else { continue }
            list.append(Profile(id: id, name: name, style: o.string("themeId").flatMap(Style.init) ?? .standard, fields: o))
        }
        for (k, v) in json?["active"]?.object ?? [:] { if let id = v.string { active[k] = id } }
    }

    public var json: JSON {
        var on = JSON.Object()
        for (k, v) in active.sorted(by: { $0.key < $1.key }) { on[k] = .string(v) }
        return ["profiles": .array(list.map { .object($0.fields) }), "active": .object(on)]
    }

    public func of(_ style: Style) -> [Profile] { list.filter { $0.style == style } }
    public func current(_ style: Style) -> Profile? { active[style.rawValue].flatMap { id in list.first { $0.id == id } } }
    public func layout(_ style: Style) -> PlayerLayout { current(style)?.layout ?? .standard(style) }

    /// Writes a change into the one that is on; the first change makes one.
    public mutating func keep(_ layout: PlayerLayout, first name: String, now: Date = .now) throws(Fault) {
        guard let i = list.firstIndex(where: { $0.id == active[layout.style.rawValue] }) else {
            if layout != .standard(layout.style) { try add(name, layout, now: now) }
            return
        }
        guard list[i].layout != layout else { return }
        var next = self
        next.list[i].fields["config"] = layout.json(over: list[i].fields["config"]?.object)
        next.list[i].fields["modifiedAt"] = Self.ms(now)
        try next.fits()
        self = next
    }

    public mutating func add(_ name: String, _ layout: PlayerLayout, over: JSON.Object? = nil, now: Date = .now) throws(Fault) {
        let id = "p_" + String(Int(now.timeIntervalSince1970 * 1000), radix: 36) + "_" + String(Int.random(in: 0..<78_364_164_096), radix: 36)
        let name = free(name, layout.style)
        var next = self
        next.list.append(Profile(id: id, name: name, style: layout.style, fields: [
            "id": .string(id), "name": .string(name), "themeId": .string(layout.style.rawValue), "config": layout.json(over: over),
            "createdAt": Self.ms(now), "modifiedAt": Self.ms(now),
        ]))
        next.active[layout.style.rawValue] = id
        try next.fits()
        self = next
    }

    public mutating func pick(_ id: String) { if let p = list.first(where: { $0.id == id }) { active[p.style.rawValue] = id } }

    public mutating func rename(_ id: String, to name: String, now: Date = .now) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].name = free(name, list[i].style, except: id)
        list[i].fields["name"] = .string(list[i].name)
        list[i].fields["modifiedAt"] = Self.ms(now)
    }

    /// Another of its style takes its place, if there is one.
    public mutating func remove(_ id: String) {
        guard let p = list.first(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        if active[p.style.rawValue] == id { active[p.style.rawValue] = of(p.style).first?.id }
    }

    // MARK: As a file

    public func export(_ id: String) -> String? {
        guard let p = list.first(where: { $0.id == id }) else { return nil }
        return JSON.object(["harborProfileVersion": 1, "name": .string(p.name), "themeId": .string(p.style.rawValue), "config": p.fields["config"] ?? .object(JSON.Object())]).serialized
    }

    public static func fileName(_ p: Profile) -> String { "harbor-\(p.style.rawValue)-\(p.name.replacing(/[^a-zA-Z0-9._-]+/, with: "-")).json" }

    /// Adds the layout of a file and puts it on; returns the style it is for.
    public mutating func take(_ text: String, unnamed: String) throws(Fault) -> Style {
        guard let json = try? JSON(parsing: text) else { throw .notJSON }
        guard let o = json.object else { throw .notALayout }
        if let v = o["harborProfileVersion"], v.double != 1 { throw .version(v.text ?? "?") }
        guard let config = o["config"]?.object else { throw .noConfig }
        let style = o.string("themeId").flatMap(Style.init) ?? .standard
        let name = (o.string("name") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Its icons are checked as they are read; anything that isn't a picture stays out.
        let layout = PlayerLayout(json: .object(config), style: style) ?? .standard(style)
        try add(name.isEmpty ? unnamed : name, layout, over: config)
        return style
    }

    private func free(_ name: String, _ style: Style, except: String? = nil) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines), used = Set(of(style).filter { $0.id != except }.map { $0.name.lowercased() })
        let plain = base.isEmpty ? "Untitled" : base
        if !used.contains(plain.lowercased()) { return plain }
        return (2...).lazy.map { "\(plain) (\($0))" }.first { !used.contains($0.lowercased()) }!
    }

    private func fits() throws(Fault) {
        let bytes = json.serialized.utf16.count * 2
        if bytes > Self.most { throw .tooLarge(String(format: "%.2f", Double(bytes) / 1_048_576)) }
    }

    private static func ms(_ d: Date) -> JSON { JSON(Int(d.timeIntervalSince1970 * 1000)) }
}
