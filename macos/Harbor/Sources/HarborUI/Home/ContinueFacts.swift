import HarborKit
import Observation
import SwiftUI

/// What Continue Watching's cards say of their titles besides where they were left: the episode's
/// name, the story, the logo, how many episodes came out since. Asked for a whole row at a time and
/// kept, so the next launch has it at once.
@MainActor
@Observable
final class ContinueFacts {
    struct Fact: Codable, Equatable { var episode: String?; var story: String?; var logo: String?; var fresh = 0; var at = 0; var since = "" }

    private var known: [String: Fact] = [:]
    /// Who watched what last, of the account.
    private var watchers: [String: String] = [:]
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let store = FileStore("continue-facts")

    init(app: AppModel) { self.app = app }

    private static func key(_ i: ContinueItem) -> String { "\(i.title.id)|\(i.videoId)" }

    private static func said(_ s: String?) -> String? { s.flatMap { $0.isEmpty ? nil : $0 } }

    func fact(_ i: ContinueItem) -> Fact? { app.active?.syncId == owner ? known[Self.key(i)] : nil }

    func watcher(_ i: ContinueItem) -> Profile? {
        guard let p = app.active, app.profiles.count > 1 else { return nil }
        return WatchedBy.onCard(watchers[i.title.id], active: p, profiles: app.profiles, settings: app.settings)
    }

    /// Whoever plays a title is the last to have watched it.
    func played(_ r: PlaybackRequest) {
        guard let p = app.active, app.profiles.count > 1, !r.isChannel, !r.isPlaylistFilm, !AppModel.isCloudFile(r.title.id), watchers[r.title.id] != p.syncId else { return }
        watchers[r.title.id] = p.syncId
        let vault = app.vault, watching = app.watching, id = r.title.id, who = p.syncId, t = nowMs()
        Task {
            do { _ = try await vault.recordWatchedBy(who, title: id, at: t) } catch where isPhoneLocked(error) {
                watching.owe("by \(id)") { do { _ = try await vault.recordWatchedBy(who, title: id, at: t) } catch { return !mayPassLater(error) }; return true }
            } catch {}
        }
    }

    func learn(_ items: [ContinueItem]) async {
        guard let p = app.active else { return }
        if owner != p.syncId {
            known = store.string(p.syncId).flatMap { try? JSONDecoder().decode([String: Fact].self, from: Data($0.utf8)) } ?? [:]
            owner = p.syncId
        }
        // The page comes first.
        guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
        if app.profiles.count > 1 {
            let read = await app.vault.watchedBy()
            if read != watchers { withAnimation(app.reads) { watchers = read } }
        }
        let now = nowMs()
        let places = Dictionary((app.privateWatching ? await app.vault.privatePlaces(p.syncId) : app.library).map { ($0.id, $0) }) { a, _ in a }
        let stale = items.filter { i in
            !LocalFile.isOwnId(i.title.id) && known[Self.key(i)].map { now - $0.at > 21_600_000 || $0.since != places[i.title.id]?.state?.lastWatched ?? "" } ?? true
        }
        guard !stale.isEmpty else { return }
        var found: [String: Fact] = [:]
        for some in stride(from: 0, to: stale.count, by: 4).map({ stale[$0..<min($0 + 4, stale.count)] }) {
            let shows = await app.showPages(some.filter { !$0.title.isMovie }.map { places[$0.title.id] ?? LibItem(id: $0.title.id, name: $0.title.name, type: "series", poster: $0.title.poster) })
            for i in some {
                guard let m = i.title.isMovie ? try? await app.meta(i.title) : shows[i.title.id] else { continue }
                let video = m.videos.first { $0.id == i.videoId } ?? m.videos.first { $0.season == i.season && $0.episode == i.episode }
                found[Self.key(i)] = Fact(episode: i.title.isMovie ? nil : Self.said(video?.title ?? video?.name), story: Self.said(m.description), logo: m.logo,
                                          fresh: places[i.title.id].map { NewEpisodes.fresh($0, m.videos, now: now) } ?? 0, at: now, since: places[i.title.id]?.state?.lastWatched ?? "")
            }
            guard !Task.isCancelled, app.active?.syncId == p.syncId else { return }
        }
        let keep = Set(items.map(Self.key))
        withAnimation(app.reads) { known = known.filter { keep.contains($0.key) }.merging(found) { _, b in b } }
        if let data = try? JSONEncoder().encode(known) { store.set(String(decoding: data, as: UTF8.self), for: p.syncId) }
    }
}
