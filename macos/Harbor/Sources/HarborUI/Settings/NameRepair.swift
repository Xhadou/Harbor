import HarborKit

extension AppModel {
    /// Once for each Stremio account on this Mac, some time after Home is there.
    func repairNamesOnce(_ key: String, _ library: [LibItem]) {
        guard let p = active, !p.kid else { return }
        let source = holder(p), client = client, stremio = stremio, store = store, vault = vault
        Task(priority: .utility) {
            guard let user = await vault.stremioLogin(source)?.user["_id"]?.string, store.string(LibraryRepair.namesKey(user)) == nil else { return }
            try? await Task.sleep(for: .seconds(20))
            _ = await stremio.repairNames(key, library) { item in
                guard item.id.hasPrefix("tt") || item.id.hasPrefix("kitsu:") else { return nil }
                return (try? await client.meta([], type: item.type == "movie" ? "movie" : "series", id: item.id, name: "", strict: true)).map { ($0.name, $0.poster) }
            }
            store.set("\(nowMs())", for: LibraryRepair.namesKey(user))
        }
    }
}
