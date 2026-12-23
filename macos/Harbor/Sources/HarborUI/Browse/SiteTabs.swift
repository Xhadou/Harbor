import HarborKit
import Observation
import SwiftUI

/// What My Library shows of PublicMetaDB and Letterboxd (publicmetadb-tab.tsx, letterboxd-tab.tsx).
@MainActor
@Observable
final class SiteLists {
    private(set) var lists: [PmdbList] = []
    /// The list shown, which needn't be the one "Add to PMDB" goes to.
    private(set) var list: PmdbList?
    private(set) var usual: String?
    private(set) var items: [PmdbListItem] = []
    /// Another list is being read.
    private(set) var turning = false
    private(set) var films: [LibraryEntry] = []

    @ObservationIgnored let desk: SiteDesk
    @ObservationIgnored private let profile: String
    @ObservationIgnored private var picking: Task<Void, Never>?

    init(_ desk: SiteDesk, profile: String) { self.desk = desk; self.profile = profile }

    /// The list titles go to is gone, or can't be seen any more.
    var usualGone: Bool { usual.map { u in !lists.contains { $0.id == u } } ?? false }
    var isUsual: Bool { list.map { l in usual.map { $0 == l.id } ?? l.isWatchlist } ?? false }

    func readPublicMeta() async throws -> () -> Void {
        let site = desk.publicMeta
        let all = try await site.lists(profile, anew: true), usual = await site.usual(profile)
        let shown = all.first { $0.id == list?.id } ?? (usual == nil ? all.first(where: \.isWatchlist) : all.first { $0.id == usual })
        let items = if let shown { try await site.items(profile, of: shown.id) } else { [PmdbListItem]() }
        return { self.lists = all; self.usual = usual; self.list = shown; self.items = items }
    }

    func readLetterboxd() async throws -> () -> Void {
        let found = try await desk.letterboxd.watchlist(profile, desk.choice)
        return { self.films = found }
    }

    func pick(_ l: PmdbList, failed: @escaping () -> Void) {
        guard l != list else { return }
        let before = (list, items)
        withAnimation(Motion.quick) { list = l; turning = true }
        picking?.cancel()
        picking = Task {
            do {
                let found = try await desk.publicMeta.items(profile, of: l.id)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.quick) { items = found; turning = false }
            } catch {
                guard !Task.isCancelled else { return }
                withAnimation(Motion.quick) { (list, items) = before; turning = false }
                failed()
            }
        }
    }

    func makeUsual() {
        guard let l = list else { return }
        withAnimation(Motion.quick) { usual = l.isWatchlist ? nil : l.id }
        let u = usual, site = desk.publicMeta, p = profile
        Task { await site.setUsual(p, u) }
    }

    func remove(_ id: String, failed: @escaping (String) -> Void) {
        guard let l = list, let x = items.first(where: { $0.saved.id == id }) else { return }
        let before = items
        withAnimation(Motion.quick) { items.removeAll { $0.id == x.id } }
        Task {
            do { try await desk.publicMeta.put(profile, PmdbTarget(tmdb: x.tmdb, isMovie: x.isMovie), on: false, list: l.id) } catch {
                withAnimation(Motion.quick) { if list == l { items = before } }
                failed((error as? PmdbFailure ?? .remove).words)
            }
        }
    }
}

extension LibraryTab {
    /// Whether the profile has the tab at all; those of the trackers are told by their sign-ins.
    @MainActor func offered(_ s: BrowseSession) -> Bool {
        switch self {
        case .publicMeta: !s.isKid && s.lists.sites.desk.publicMetaState.connected
        case .letterboxd: s.lists.sites.desk.letterboxdOn
        case .torbox, .local, .servers, .groups: !s.isKid
        default: true
        }
    }
}

/// Which of the lists on PublicMetaDB is shown, and whether titles go to it.
struct PublicMetaControls: View {
    let model: AppModel
    let sites: SiteLists
    let again: () -> Void

    var body: some View {
        Menu {
            ForEach(sites.lists) { l in
                Toggle(name(l), isOn: Binding(get: { sites.list?.id == l.id }, set: { on in if on { sites.pick(l) { model.say(tr(PmdbFailure.read.words), "exclamationmark.triangle") } } }))
            }
        } label: { MenuPill(text: sites.list.map(\.name) ?? tr("Unavailable list"), on: false) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .disabled(sites.lists.isEmpty)
        if sites.list != nil {
            Button(sites.isUsual ? tr("Default list") : tr("Set as default"), systemImage: sites.isUsual ? "checkmark" : "pin") { sites.makeUsual() }
                .buttonStyle(PillButton(large: true)).disabled(sites.isUsual)
                .help(tr("\"Add to PMDB\" saves to your default list. Browsing another list does not change it."))
        }
        Button(action: again) { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(PillButton(large: true)).accessibilityLabel(tr("Refresh PublicMetaDB lists")).help(tr("Refresh PublicMetaDB lists"))
    }

    private func name(_ l: PmdbList) -> String {
        let usual = sites.usual.map { $0 == l.id } ?? l.isWatchlist
        return l.name + (usual ? " · " + tr("Default") : "")
    }
}
