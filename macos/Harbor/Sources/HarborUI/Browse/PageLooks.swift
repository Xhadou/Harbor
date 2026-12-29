import HarborKit
import SwiftUI

// Discover, Movies, Shows and Anime in the order the profile likes (page-rows.ts,
// anime-customization.ts, catalog/customize-bar.tsx, settings/mac-page-layout-section.tsx).

extension AppModel {
    static let arrangeable: [Place] = [.home, .movies, .shows, .anime, .discover]

    func pageRows(_ place: Place) -> PageRows {
        guard let p = active else { return PageRows() }
        if place == .anime { return PageRows(json: center.animeDoc.map(JSON.object)) }
        return center.pageLooks["\(p.syncId).\(place.rawValue)"] ?? PageRows.load(store, page: place.rawValue, profile: p.syncId)
    }

    /// Anime's arrangement goes with the profile; the others stay on this Mac.
    func arrangePage(_ place: Place, among all: [String], _ change: @escaping @Sendable (PageRows) -> PageRows) {
        guard let p = active else { return }
        guard place == .anime else {
            let next = change(pageRows(place))
            next.save(store, page: place.rawValue, profile: p.syncId)
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { center.pageLooks["\(p.syncId).\(place.rawValue)"] = next }
            return
        }
        let edit: @Sendable (JSON.Object) -> JSON.Object = { PageRows.changing($0) { change($0.splitting(among: all)) } }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { center.animeDoc = edit(center.animeDoc ?? JSON.Object()) }
        let vault = vault, ids = settingsSharers(profiles, of: p.syncId), before = center.homeSaving, center = center
        center.homeSaving = Task {
            await before?.value
            for id in ids {
                do { _ = try await vault.writeAnime(id, change: edit) } catch { center.say(tr("Couldn't save the change. Try again."), bad: true) }
            }
        }
    }

    /// Opens a page ready to be arranged.
    func beginArranging(_ place: Place) {
        if place == .home { arranging = true } else { center.arranging = place }
        backToPlace(place)
        closeSettings()
    }
}
