import Foundation

/// Plugins among the addons a search for sources asks (addon.ts).
extension Addon {
    static let pluginBase = "harbor-plugin://"

    public var isPlugin: Bool { base.hasPrefix(Self.pluginBase) }

    /// One for each plugin, or for each repository with all of its plugins behind it.
    public static func plugins(_ plugins: [InstalledPlugin], byRepo: Bool) -> [Addon] {
        func made(_ id: String, _ base: String, _ name: String, _ list: [InstalledPlugin]) -> Addon {
            Addon(base: base, name: name, resources: [.init(name: "stream", types: Set(list.flatMap(\.entry.types)).sorted(), prefixes: Set(list.flatMap(\.entry.idPrefixes)).sorted())], id: id)
        }
        guard byRepo else { return plugins.map { made($0.id, pluginBase + $0.id, $0.entry.name, [$0]) } }
        var order: [String] = []
        for p in plugins where !order.contains(p.repoUrl) { order.append(p.repoUrl) }
        return order.map { url in
            let list = plugins.filter { $0.repoUrl == url }, key = PluginRepo.key(url)
            return made("plugin-repo:\(key)", "\(pluginBase)repo/\(key)", list[0].repoName, list)
        }
    }

    public static func plugins(at base: String?, among all: [InstalledPlugin]) -> [InstalledPlugin] {
        guard let base, base.hasPrefix(pluginBase) else { return [] }
        let rest = String(base.dropFirst(pluginBase.count))
        return rest.hasPrefix("repo/") ? all.filter { PluginRepo.key($0.repoUrl) == rest.dropFirst(5) } : all.filter { $0.id == rest }
    }
}

extension PluginRequest {
    /// request.ts `buildPluginRequest`; `ids`: the video's own first, then the title's.
    public init(movie: Bool, ids: [String], title: String, year: Int?, season: Int?, episode: Int?) {
        let said = ids.lazy.compactMap(Self.episode).first
        self.init(movie: movie, id: ids.first ?? "", ids: ids, imdbId: Self.imdb(ids), tmdb: Self.tmdb(ids, tv: !movie), title: title, year: year,
                  season: movie ? nil : season ?? said?.season, episode: movie ? nil : episode ?? said?.episode)
    }

    /// Provider scripts go by TMDB's number: from TMDB where the profile has a key, else from Cinemeta.
    public mutating func findTmdb(_ tmdb: Tmdb, key: String?, client: AddonClient) async {
        guard self.tmdb == nil, let imdbId else { return }
        if let key, let hit = await tmdb.find(key, Meta(id: imdbId, type: movie ? "movie" : "series", name: title)), let id = Int(hit.id) {
            self.tmdb = .init(id: id, tv: hit.kind == "tv")
        } else if let id = await client.moviedbId(imdbId, movie: movie) {
            self.tmdb = .init(id: id, tv: !movie)
        }
    }
}

extension AddonClient {
    func moviedbId(_ imdb: String, movie: Bool) async -> Int? {
        let id = (try? await http.getObject("\(Stremio.cinemeta)/meta/\(movie ? "movie" : "series")/\(imdb).json"))?["meta"]?["moviedb_id"]?.int
        return id.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// A field of the form a plugin asks for (runtime.ts `normalizeField`).
public struct PluginField: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case header, info, toggle(Bool), text(placeholder: String, secret: Bool, usual: String), select([Option], usual: String)
    }
    public struct Option: Hashable, Sendable { public var value: String, label: String }

    public var key: String, label: String, about: String?, kind: Kind

    public static func read(_ j: JSON) -> [PluginField] { (j.array ?? j["fields"]?.array ?? []).compactMap(one) }

    private static func one(_ j: JSON) -> PluginField? {
        guard let o = j.object else { return nil }
        let type = o["type"]?.string ?? "", label = o["label"]?.string ?? "", key = o["key"]?.string ?? "", about = o["description"]?.string, name = label.isEmpty ? key : label
        if type == "header" || type == "info" { return label.isEmpty ? nil : PluginField(key: "", label: label, about: nil, kind: type == "info" ? .info : .header) }
        if key.isEmpty { return nil }
        func field(_ k: Kind) -> PluginField { PluginField(key: key, label: name, about: about, kind: k) }
        switch type {
        case "text": return field(.text(placeholder: o["placeholder"]?.string ?? "", secret: o["isPassword"] == true || o["secret"] == true, usual: o["defaultValue"]?.string ?? ""))
        case "select":
            let options = (o["options"]?.array ?? []).compactMap { r -> Option? in
                guard let value = r["value"]?.text, !value.isEmpty, r["value"] != .null else { return nil }
                return Option(value: value, label: r["label"]?.string ?? value)
            }
            let usual = o["defaultValue"].flatMap { $0 == .null ? nil : $0.text }
            return options.isEmpty ? nil : field(.select(options, usual: usual ?? options[0].value))
        case "toggle", "boolean", "checkbox": return field(.toggle(o["defaultValue"] == true))
        default: return nil
        }
    }

    /// What the form starts with, on top of what was saved.
    public static func filled(_ fields: [PluginField], _ saved: JSON.Object) -> JSON.Object {
        var out = saved
        for f in fields where !f.key.isEmpty && out[f.key] == nil {
            switch f.kind {
            case .toggle(let on): out[f.key] = .bool(on)
            case .text(_, _, let usual), .select(_, let usual): out[f.key] = .string(usual)
            default: break
            }
        }
        return out
    }
}
