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

/// The buttons beside a row's name while its page is arranged.
struct PageRowTools: View {
    let model: AppModel
    let nav: CardNav
    let place: Place
    let key: String
    let name: String
    /// What stands on the page now, and everything it could show.
    let shown: [String]
    let all: [String]

    var body: some View {
        let at = shown.firstIndex(of: key) ?? 0
        ArrangeTools(nav: nav, row: key, items: [
            .init(tool: .up, symbol: "chevron.up", label: tr("Move up"), off: at == 0) { move(to: shown[at - 1]) },
            .init(tool: .down, symbol: "chevron.down", label: tr("Move down"), off: at >= shown.count - 1) { move(to: shown[at + 1]) },
            .init(tool: .rename, symbol: "pencil", label: tr("Rename row"), action: rename),
            .init(tool: .hide, symbol: "eye.slash", label: tr("Hide row")) { [key] in model.arrangePage(place, among: all) { $0.showing(key, false) } },
        ])
    }

    private func move(to other: String) { model.arrangePage(place, among: all) { [key, all] in $0.placing(key, at: other, among: all) } }

    private func rename() {
        let model = model, place = place, key = key, own = name, all = all
        model.desk.ask { close in
            NameDialog(title: tr("Rename row"), placeholder: own, text: model.pageRows(place).renamed[key] ?? own, action: tr("common.save"), go: { typed in
                let name = typed.trimmingCharacters(in: .whitespaces) == own ? "" : typed
                model.arrangePage(place, among: all) { $0.renaming(key, to: name) }
            }, close: close, blankAllowed: true)
        }
    }
}

/// The end of a page that can be arranged: begins it, and while it goes on lists what is hidden.
struct ArrangeFoot: View {
    let nav: CardNav
    let on: Bool
    let begin: String
    let hidden: [(key: String, name: String)]
    let changed: Bool
    let turn: () -> Void
    let reset: () -> Void
    let show: (String) -> Void

    private static let row = "arrange", put = "arrange-hidden"
    static func lines(on: Bool, hidden: [String], changed: Bool) -> [CardNav.Line] {
        (on ? [.init(row: put, items: hidden)] : []) + [.init(row: row, items: ["turn"] + (on && changed ? ["reset"] : []))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if on, !hidden.isEmpty {
                Text(tr("Hidden")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    ScrollView(.horizontal) { HStack(spacing: 8) { chips } }.scrollIndicators(.never)
                }
            }
            HStack(spacing: 10) {
                Button(on ? tr("Done editing") : begin, systemImage: on ? "checkmark" : "slider.horizontal.3", action: turn).buttonStyle(.setting).reached(nav, CardID(row: Self.row, item: "turn"), turn)
                if on, changed { Button(tr("Reset"), action: reset).buttonStyle(.setting).reached(nav, CardID(row: Self.row, item: "reset"), reset).transition(.opacity) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .transition(.opacity)
    }

    private var chips: some View {
        ForEach(hidden, id: \.key) { h in Button(h.name, systemImage: "eye") { show(h.key) }.buttonStyle(.setting).help(tr("Show row")).reached(nav, CardID(row: Self.put, item: h.key)) { show(h.key) } }
    }
}

/// Settings › Appearance › Interface: where a page's rows begin to be arranged.
struct PageLayoutsPart: View {
    let model: AppModel

    var body: some View {
        SettingLines {
            ForEach(AppModel.arrangeable.filter(model.places.contains)) { p in
                SettingLine(id: "layout.\(p.rawValue)", title: p.title, press: { model.beginArranging(p) }) {
                    Button(tr("Customize")) { model.beginArranging(p) }.buttonStyle(.setting)
                }
            }
        }
    }
}
