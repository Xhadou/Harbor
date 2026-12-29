import Foundation
import HarborEngine
import HarborKit
import Observation

/// Shows on the viewer's Discord profile what Harbor is doing, when they asked for it
/// (use-discord-presence.ts, use-playback-presence.ts).
@MainActor
final class DiscordDesk {
    private unowned let app: AppModel
    private var rules = DiscordRules(settings: nil)
    private var playing: DiscordRules.Playing?
    private var browsing: DiscordRules.Browsing?
    private var party: Int?
    private var on = false
    private var told: DiscordRules.Shown?
    private var telling: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    func start() { look() }

    private func look() {
        withObservationTracking {
            rules = DiscordRules(settings: app.phase == .main ? app.settings : nil)
            // Off, nothing else is followed.
            browsing = rules.enabled ? place : nil
            party = rules.enabled && app.extras.party.joined ? app.extras.party.people.count : nil
        } onChange: { [weak self] in Task { @MainActor in self?.look() } }
        settle()
    }

    private var live: DiscordRules.Browsing {
        guard let l = app.extras.live else { return .home }
        if l.page.mode == .guide { return .init("Browsing the TV guide", state: "Live TV") }
        guard l.page.mode == .multiview else { return .init("Watching live TV", state: "Live TV") }
        let n = l.multi.filled
        return .init(n == 0 ? "Setting up Multiview" : n == 1 ? "Watching 1 stream at once" : "Watching \(n) streams at once", state: "Multiview")
    }

    private var place: DiscordRules.Browsing {
        if app.center.isOpen { return .init("Tweaking settings") }
        switch app.pages.last?.page {
        case .title(let t):
            guard !t.name.isEmpty else { return .home }
            return .init(title: t.name, year: t.releaseInfo, movie: t.isMovie, poster: t.poster)
        case .episode(let e): return .init(title: e.title.name, year: e.title.releaseInfo, movie: false, poster: e.title.poster)
        case .sources: return .init("Picking a stream")
        case .person(var p):
            if p.name.isEmpty, let met = app.browse?.met, met.number == p.number { p = met }
            return .init(person: p.name, photo: p.photo)
        case .award(let a): return .init(a)
        case .list(.filter(let f, let kind)): return .init(f, kind: kind)
        case .queue: return .init("Checking the queue")
        case .search, .list, .people, .saga, .collection, .editCollection, .addonCollection, .facts, .curated, .brands, .folder, .folderList: return .init("Browsing Discover")
        case .service(let s): return .init("Browsing \(s.name)")
        case .profile, .editProfile: return .init("Browsing their library")
        case .stats, .group, .groupList: return .init("Browsing their library")
        case .addon, .addonOrder: return .init("Browsing the addon store", state: "Stremio addons")
        case .sports: return .home
        case nil: break
        }
        return switch app.place {
        case .home, .kids, .catalogs, .sports: .home
        case .discover: .init("Browsing Discover")
        case .movies: .init("Browsing movies")
        case .shows: .init("Browsing shows")
        case .anime: .init("Browsing anime")
        case .live: live
        case .library, .collections, .downloads, .vod: .init("Browsing their library")
        case .calendar: .init("Checking the calendar")
        case .addons: .init("Browsing the addon store", state: "Stremio addons")
        }
    }

    /// From the player's tick.
    func follow(_ model: PlayerModel) {
        guard rules.enabled else { return }
        let r = model.request, year = r.title.releaseInfo.map { String($0.prefix(4)) }
        let next: DiscordRules.Playing? = !model.current || model.state.duration == nil || adult(r) ? nil : .init(
            title: r.title.name, episode: r.episode.map { e in "S\(e.season) E\(e.episode)" + (e.name ?? e.title).map { " · \($0)" }.orEmpty },
            year: year, poster: r.fromPlaylist ? nil : r.title.poster, still: r.fromPlaylist ? nil : r.episode?.thumbnail, paused: model.resting, at: model.at, duration: model.state.duration ?? 0)
        playing = next
        settle()
    }

    func stopped() { playing = nil; settle() }

    /// What an addon marked as adult plays is never shown.
    private func adult(_ r: PlaybackRequest) -> Bool {
        guard let name = r.addon else { return false }
        if PluginDesk.shared.isAdult(name) { return true }
        guard let all = app.browse?.descriptors else { return false }
        return all.contains { d in
            let m = d["manifest"]?.object
            return m?["name"]?.string == name && m?["behaviorHints"]?.object?["adult"]?.bool == true
        }
    }

    /// A burst of changes is told once.
    private func settle() {
        guard telling == nil, wants else { return }
        telling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            await self?.tell()
        }
    }

    private var wants: Bool {
        guard rules.enabled else { return on }
        let next = shown
        return !on || (next == nil ? told != nil : next!.differs(from: told))
    }

    private var shown: DiscordRules.Shown? { rules.shown(playing: playing, browsing: browsing, party: party, now: nowMs() / 1000) }

    private func tell() async {
        telling = nil
        let next = rules.enabled ? shown : nil
        guard rules.enabled != on || next != told else { return }
        guard let discord = (rules.enabled || on ? app.extras.engine() : nil)?.discord else { return }
        let turning = rules.enabled != on
        on = rules.enabled
        told = next
        do {
            if turning { try await discord.setEnabled(on) }
            guard on else { return }
            if let next { try await discord.show(.init(next)) } else { try await discord.clear() }
        } catch { log.warning("Discord not told: \(error.localizedDescription, privacy: .public)") }
    }
}

private extension Optional<String> {
    var orEmpty: String { self ?? "" }
}

private extension DiscordPresence.Activity {
    init(_ s: DiscordRules.Shown) {
        self.init(details: s.details, state: s.state)
        posterURL = s.poster
        posterText = s.posterText
        badgeURL = s.badge
        start = s.start.map { Date(timeIntervalSince1970: Double($0)) }
        end = s.end.map { Date(timeIntervalSince1970: Double($0)) }
        paused = s.paused
    }
}
