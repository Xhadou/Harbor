import HarborKit
import SwiftUI

extension AppModel {
    func connected(_ t: Tracker) -> Bool { center.connections[t]?.connected == true }
    /// MyAnimeList needs an app of this build's own; without one there is nothing to connect with.
    func offers(_ t: Tracker) -> Bool { t != .mal || !BrowserSignIn.malClientId.isEmpty || connected(.mal) }

    /// "2 of 6 connected", once one is.
    var trackersConnected: String? {
        let all = SettingsCatalog.trackerTabs.filter { $0.shown(self) }, on = all.count { $0.dot(self) }
        return on == 0 ? nil : tr("{n} of {total} connected", ["n": on, "total": all.count])
    }
}

extension Tracker {
    var logo: String { "services/\(name).\(self == .trakt ? "svg" : "png")" }

    var home: String {
        switch self {
        case .trakt: "https://trakt.tv"
        case .simkl: "https://simkl.com"
        case .mal: "https://myanimelist.net"
        case .aniList: "https://anilist.co"
        }
    }

    func page(of name: String) -> URL? {
        guard let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.!~*'()"))) else { return nil }
        return switch self {
        case .trakt: URL(string: "https://trakt.tv/users/\(n)")
        case .simkl: URL(string: "https://simkl.com/\(n)")
        case .mal: URL(string: "https://myanimelist.net/profile/\(n)")
        case .aniList: URL(string: "https://anilist.co/user/\(n)")
        }
    }
}

/// Copies the profile's library to Trakt's watchlist, or Trakt's into the library (watchlist-sync.tsx).
/// Lives with the session, so it goes on while another tab is looked at. What runs holds the session itself: a
/// profile switched meanwhile would leave it without one.
@MainActor
@Observable
final class WatchlistMover {
    enum Way { case out, back }
    enum Now: Equatable { case idle, reading(Way), moving(String), done(String, good: Bool) }

    private(set) var now = Now.idle
    @ObservationIgnored private unowned let browse: BrowseSession

    init(_ browse: BrowseSession) { self.browse = browse }

    var busy: Bool { switch now { case .idle, .done: false; default: true } }

    private func turn(_ next: Now) { withAnimation(Motion.quick) { now = next } }
    func dismiss() { turn(.idle) }

    private func failed(_ e: Error) {
        let w = WatchlistMove.words(e)
        turn(.done(tr(w.text, ["n": w.n]), good: false))
    }

    /// `asks`: whether whoever pressed it is still there to be asked, once the list is read.
    func export(_ center: SettingsCenter, asks: @escaping () -> Bool = { true }) {
        guard !busy else { return }
        turn(.reading(.out))
        Task { [browse] in
            guard let mine = try? await browse.ownLibrary().load() else { return turn(.done(tr("Couldn't read your watchlist. Try again."), good: false)) }
            let plan = WatchlistMove(mine.saved.map { e in (id: e.ids.first { $0.hasPrefix("tt") } ?? e.id, type: e.item.type) })
            if plan.count == 0 {
                return turn(.done(plan.anime > 0 ? tr("Nothing to send. All {n} watchlist items are anime, which Trakt can't track.", ["n": plan.anime])
                    : tr("Your watchlist is empty, nothing to send."), good: false))
            }
            turn(.idle)
            guard asks() else { return }
            var text = tr("Add {n} titles from your Harbor watchlist to Trakt? Trakt skips any it already has.", ["n": plan.count])
            if plan.anime > 0 { text += "\n" + tr("{n} anime titles will be left out (Trakt has no IDs for them).", ["n": plan.anime]) }
            center.confirm(tr("Export to Trakt"), text, tr("Continue"), danger: false) { [self] in Task { await send(plan, browse) } }
        }
    }

    private func send(_ plan: WatchlistMove, _ browse: BrowseSession) async {
        turn(.moving(tr("Sending to Trakt…")))
        do {
            let sent = try await browse.lists.lists.export(plan)
            var bits = [tr("Sent {n} to Trakt", ["n": sent])]
            if plan.anime > 0 { bits.append(tr("skipped {n} anime", ["n": plan.anime])) }
            if plan.count > sent { bits.append(tr("{n} not matched", ["n": plan.count - sent])) }
            turn(.done(bits.joined(separator: " · "), good: true))
            await browse.readElsewhere(again: true)
        } catch { failed(error) }
    }

    func bring(_ center: SettingsCenter, asks: @escaping () -> Bool = { true }) {
        guard !busy else { return }
        turn(.reading(.back))
        Task { [browse] in
            do {
                let found = try await browse.lists.lists.traktWatchlist().compactMap(\.meta)
                if found.isEmpty { return turn(.done(tr("Your Trakt watchlist is empty, nothing to import."), good: false)) }
                turn(.idle)
                guard asks() else { return }
                center.confirm(tr("Import from Trakt"), tr("Add {n} titles from your Trakt watchlist to Harbor?", ["n": found.count]), tr("Continue"), danger: false) { [self] in Task { await keep(found, browse) } }
            } catch { failed(error) }
        }
    }

    private func keep(_ found: [Meta], _ browse: BrowseSession) async {
        turn(.moving(tr("Importing {done} / {total}", ["done": 0, "total": found.count])))
        do {
            let n = try await browse.ownLibrary(changing: true).add(found) { done, all in
                await MainActor.run { self.now = .moving(tr("Importing {done} / {total}", ["done": done, "total": all])) }
            }
            browse.app.libraryChanged()
            Task { await browse.loadLibrary() }
            turn(.done(tr("Added {n} to your Harbor watchlist", ["n": n]), good: true))
        } catch is TitleLibrary.Locked {
            turn(.done(tr("Something went wrong. Try again."), good: false))
        } catch { turn(.done(tr("Couldn't read your watchlist. Try again."), good: false)) }
    }
}
