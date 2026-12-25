import HarborKit
import ImageIO
import SwiftUI

extension ShelfRow {
    /// The type of a row whose cards are folders.
    static let folders = "folders"
    var isFolders: Bool { type == Self.folders }
    var isTitles: Bool { !isGroups && !isFolders }
}

extension AppModel {
    func sourceShelves() -> [ShelfRow] {
        guard browse?.isKid == false else { return [] }
        return homeArrangement.sources.map { s in
            ShelfRow(id: s.key, title: s.title, addon: nil, type: ShelfRow.folders, items: s.folders.map { TitleRef(id: $0.id, type: ShelfRow.folders, name: $0.title) }, key: s.key)
        }
    }

    func folder(_ source: String, _ id: String) -> SourceFolder? { homeArrangement.sources.first { $0.id == source }?.folders.first { $0.id == id } }

    /// What a folder's list is called: the addon's own name for its catalogue, where that is known.
    func name(_ s: SourceFolder.Source, in f: SourceFolder) -> String {
        if case .catalogue(let addon, let type, let id) = s.list, let c = AddonCatalogue.of(browse?.descriptors ?? []).first(where: { $0.addonId == addon && $0.type == type && $0.catalogId == id }) { return c.name }
        return s.title ?? f.title
    }

    func grid(_ s: SourceFolder.Source) -> GridModel? {
        guard let b = browse, let p = active, let g = b.browsing.grid(of: s, addons: b.descriptors, trackers: trackers, profile: p.syncId) else { return nil }
        return GridModel(g)
    }

    /// Several lists have a page with all of them; one opens at once, or it is said what it needs.
    func open(_ f: SourceFolder, of source: String, from rect: CGRect?) {
        let all = f.sources, origin = rect.map { PageOrigin(rect: $0, art: f.cover, aspect: f.isPoster ? 1.5 : 9 / 16) }
        if browse?.hasKey == false, all.allSatisfy(\.list.needsKey) {
            return desk.tell(tr("Missing TMDB Key"), tr("This section relies on TMDB discovery features.") + "\n\n" + tr("Please add your TMDB API key in the Library & Metadata settings to view this folder."))
        }
        guard all.count == 1 else { return open(.folder(source, f.id), from: origin) }
        if case .catalogue(let addon, _, _) = all[0].list, browse?.descriptors.contains(where: { $0["manifest"]?["id"]?.string == addon }) == false {
            return desk.tell(tr("Addon not installed"), tr("This section depends on the addon") + " " + addon + ".\n\n" + tr("You must install this addon in your Stremio account first so Harbor can fetch its works."))
        }
        open(.folderList(source, f.id, all[0].id), from: origin)
    }
}
