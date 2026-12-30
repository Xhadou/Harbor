import Foundation

// Asking the installed addons and Cinemeta for titles, sources and subtitles (Data.kt `Stremio`'s
// catalog, meta, streams and subtitles). Sources come unranked in the addons' order: the Mac ranks
// them with StreamPipeline, not with the TV's device score.

public struct AddonClient: Sendable {
    let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTP()) { self.http = http }

    public func catalog(_ base: String, type: String, id: String, name: String? = nil) async throws -> [Meta] {
        let o = try await http.getObject(addonURL(base, "catalog/\(type)/\(id).json"))
        return (o["metas"]?.array ?? []).compactMap(Meta.init(json:)).from(base).collections(AddonCollections.isOne(type: type, id: id, name: name))
    }

    /// Meta from the addons that serve this id (TMDB-style library ids), anime-kitsu for a Kitsu
    /// id, then Harbor's own (`TitleService`); a `tmdb:` id that none serves is found there by its name.
    public func meta(_ addons: [Addon], type: String, id: String, name: String, strict: Bool = false, cinemeta: Bool? = nil) async throws -> Meta {
        var last: Error?, bare: Meta?
        for base in Stremio.metaBases(addons, type: type, id: id, strict: strict, cinemeta: cinemeta) {
            do {
                if let meta = try await base == Stremio.cinemeta && !strict ? title(type, id) : meta(at: base, type: type, id: id) {
                    // Cinemeta knows some titles by little more than their name: an addon may know them better.
                    guard cinemeta == true, base == Stremio.cinemeta, meta.poster == nil else { return meta }
                    bare = meta
                }
                last = unexpectedAnswer()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                last = error
            }
        }
        if let bare { return bare }
        if !strict, let search = Stremio.nameSearchPath(id: id, name: name) {
            let hits = (try? await titles(type, search)) ?? []
            if let hit = hits.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                return try await meta([], type: type, id: hit.id, name: "")
            }
        }
        throw last ?? unexpectedAnswer()
    }

    /// What one addon says of a title.
    func meta(at base: String, type: String, id: String) async throws -> Meta? {
        guard var m = try await http.getObject(addonURL(base, "meta/\(type)/\(id).json"))["meta"].flatMap(Meta.init(json:)) else { return nil }
        m.origin = Addon.origin(base)
        return m
    }

    /// Streams from every installed addon that serves this title, all asked at once, listed in the
    /// addons' order. One that fails gives none.
    public func streams(_ addons: [Addon], type: String, id: String) async -> [Stream] {
        await fromEach(addons.filter { $0.serves("stream", type: type, id: id) }) { addon in
            Stream.list(in: .object(try await http.getObject(addonURL(addon.base, "stream/\(type)/\(id).json"))), addon: addon.name)
        }
    }

    /// Subtitles from every installed addon that serves them for this title or episode, once per file.
    public func subtitles(_ addons: [Addon], type: String, id: String) async -> [AddonSubtitle] {
        let all = await fromEach(addons.filter { $0.serves("subtitles", type: type, id: id) }) { addon in
            AddonSubtitle.list(in: try await http.getObject(addonURL(addon.base, "subtitles/\(type)/\(id).json"))["subtitles"], addon: addon.name)
        }
        var seen = Set<String>()
        return all.filter { seen.insert($0.url).inserted }
    }

    private func fromEach<T: Sendable>(_ addons: [Addon], _ ask: @escaping @Sendable (Addon) async throws -> [T]) async -> [T] {
        await withTaskGroup(of: (Int, [T]).self) { group in
            for (i, addon) in addons.enumerated() {
                group.addTask {
                    do {
                        return (i, try await ask(addon))
                    } catch {
                        Log.data.info("\(addon.name, privacy: .public): \(Log.kind(error), privacy: .public)")
                        return (i, [])
                    }
                }
            }
            var answers = [[T]](repeating: [], count: addons.count)
            for await (i, list) in group { answers[i] = list }
            return answers.flatMap { $0 }
        }
    }
}

extension [Meta] {
    /// Listed by the addon at `base`.
    func from(_ base: String) -> [Meta] {
        guard let origin = Addon.origin(base) else { return self }
        return map { m in var m = m; m.origin = origin; return m }
    }
}
