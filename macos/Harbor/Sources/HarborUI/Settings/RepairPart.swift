import HarborKit
import SwiftUI

/// Settings › Advanced › Repair (library-repair-rows.tsx).
struct RepairPart: View {
    let model: AppModel
    @State private var key: String?
    @State private var library = Work.idle
    @State private var anime = Work.idle
    @State private var done: LibraryRepair?
    @State private var found: [JSON.Object]?
    @State private var removed: Int?

    private enum Work: Equatable {
        case idle
        case busy(String)
        case failed(String)
        var isBusy: Bool { if case .busy = self { true } else { false } }
    }

    var body: some View {
        SettingLines {
            SettingLine(id: "repair.library", title: tr("Repair library"), desc: aboutLibrary, press: repair) {
                if key != nil { Button(library.isBusy ? tr("Working…") : done == nil ? tr("Repair now") : tr("Run again"), action: repair).buttonStyle(.setting).disabled(library.isBusy) }
            }
            SettingLine(id: "repair.anime", title: key == nil ? tr("Repair anime library") : tr("Fix corrupted anime"), desc: aboutAnime, press: look) {
                if key != nil {
                    if let found, !found.isEmpty {
                        Button(anime.isBusy ? tr("Removing…") : tr("Remove {n}", ["n": found.count]), action: look).buttonStyle(.settingDanger).disabled(anime.isBusy)
                    } else {
                        Button(anime.isBusy ? tr("Scanning…") : anime == .idle && found == nil && removed == nil ? tr("Scan for corruption") : tr("Scan again"), action: look)
                            .buttonStyle(.setting).disabled(anime.isBusy)
                    }
                }
            }
        }
        .animation(Motion.quick, value: library)
        .animation(Motion.quick, value: anime)
        .task(id: model.active?.syncId) { if let p = model.active { key = await model.vault.stremioKey(model.holder(p)) } }
    }

    private var aboutLibrary: String {
        guard key != nil else { return tr("Sign in to Stremio first. The repair scans only the active profile's library.") }
        switch library {
        case .busy(let text): return text
        case .failed(let why): return tr("Failed: {error}", ["error": why])
        case .idle:
            guard let r = done else {
                return tr("Rewrites every library item to match Stremio's exact schema. Run once if your Stremio app started crashing after Harbor synced playback.")
            }
            if r.total == 0 { return tr("Library is empty. Nothing to repair.") }
            return tr("{repaired} fixed, {clean} already clean", ["repaired": r.repaired, "clean": r.clean]) + (r.beyond > 0 ? tr(", {n} unrepairable", ["n": r.beyond]) : "") + "."
        }
    }

    private func repair() {
        guard let key, !library.isBusy else { return }
        done = nil
        library = .busy(tr("Fetching library index…"))
        Task {
            do {
                let r = try await model.stremio.repairLibrary(key) { step in
                    await MainActor.run { library = .busy(Self.words(step)) }
                }
                library = .idle
                done = r
                if r.repaired > 0 { model.refreshHome() }
            } catch { library = .failed(Self.why(error)) }
        }
    }

    private static func words(_ s: LibraryRepair.Step) -> String {
        switch s {
        case .fetching(nil): tr("Fetching library index…")
        case .fetching(let n?): tr("Fetching {n} items…", ["n": n])
        case .checking(let n): tr("Checking {n} items…", ["n": n])
        case .found(let n): tr("{n} items need repair.", ["n": n])
        case .sending(let n, let all): tr("Pushing {pushed} of {total}…", ["pushed": n, "total": all])
        }
    }

    private static func why(_ e: Error) -> String { (e as? StremioRefused)?.message ?? tr("Could not reach Stremio right now. Try again in a moment.") }

    private var aboutAnime: String {
        guard key != nil else { return tr("Sign in to Stremio first. This scans the active profile's library.") }
        switch anime {
        case .busy(let text): return text
        case .failed(let why): return tr("Failed: {error}", ["error": why])
        case .idle: break
        }
        if let removed { return tr("Removed {n}. Rewatch and they re-add correctly.", ["n": removed]) }
        guard let found else {
            return tr("Finds anime saved under a movie or series id (which breaks Continue Watching and Trakt) and removes just those so they re-add correctly.")
        }
        if found.isEmpty { return tr("No issues found. Your anime library looks clean.") }
        return tr("Found {n}: {names}. These are saved under the wrong id, which breaks Continue Watching and Trakt marking.", ["n": found.count, "names": Self.names(found)])
    }

    private static func names(_ items: [JSON.Object]) -> String {
        items.prefix(4).map { $0["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? $0["_id"]?.string ?? "" }.joined(separator: ", ") + (items.count > 4 ? "…" : "")
    }

    /// Looks for them; with some found, asks to take them out.
    private func look() {
        guard let key, !anime.isBusy else { return }
        if let found, !found.isEmpty {
            model.center.confirm(tr("Remove {n}", ["n": found.count]),
                                 Self.names(found) + "\n" + tr("This deletes those entries from your library. Playing them again re-adds them."), tr("Remove {n}", ["n": found.count])) {
                anime = .busy(tr("Removing…"))
                do {
                    removed = try await model.stremio.takeOut(key, found)
                    self.found = nil
                    anime = .idle
                    model.refreshHome()
                } catch { anime = .failed(Self.why(error)) }
            }
            return
        }
        removed = nil
        found = nil
        anime = .busy(tr("Scanning your library…"))
        Task {
            do { found = try await model.stremio.misplacedAnime(key); anime = .idle } catch { anime = .failed(Self.why(error)) }
        }
    }
}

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
