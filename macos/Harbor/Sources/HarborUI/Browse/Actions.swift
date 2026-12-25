import HarborKit
import SwiftUI

/// What cards, their menus and the pages of Browse ask of the app.
extension AppModel {
    var reads: Animation { Motion.pick(Motion.quick, reduce: reduceMotion) }

    func say(_ text: String, _ symbol: String) {
        let s = Saying(text: text, symbol: symbol)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { saying = s }
        System.announce(text)
        Task {
            try? await Task.sleep(for: .seconds(3))
            if saying == s { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { saying = nil } }
        }
    }

    // MARK: Titles

    /// Play on a card, a group or the top of a page: a film, or the show's episode the viewer is at,
    /// from where it was left. A show nobody lists the episodes of opens its page.
    func playTitle(_ t: TitleRef) {
        guard let b = browse else { return }
        if t.members != nil { return open(t) }
        let who = active?.syncId
        Task {
            let r = await whatPlays(await b.resolved(t))
            guard isStillIn(who) else { return }
            guard let r else { return open(t) }
            launch(r)
        }
    }

    private func whatPlays(_ t: TitleRef) async -> SourcesRequest? {
        if t.isMovie { return SourcesRequest(title: t, videoId: t.id, startMs: resumeMs(t, videoId: t.id)) }
        guard let m = try? await meta(t) else { return nil }
        let place = await place(of: t, imdb: m.imdbId)
        guard let v = opening(m, t, place: place, watched: await watched(m, place: place).episodes)?.episode else { return nil }
        return SourcesRequest(title: t, videoId: v.id, episode: v, startMs: resumeMs(t, videoId: v.id))
    }

    /// Whoever asked for something is in still: what was looked up meanwhile opens nothing under another profile,
    /// nor behind the picker.
    func isStillIn(_ who: String?) -> Bool { who == active?.syncId && phase == .main }

    /// How it went, to whoever asked for it.
    func say(_ text: String, _ symbol: String, to who: String?) { if isStillIn(who) { say(text, symbol) } }

    /// Play's word on a card: whether it carries on from a place.
    func playWord(_ t: TitleRef) -> String { isPartWay(t) ? tr("Resume") : tr("Play") }

    /// Begun, and carried on with when it is played.
    func isPartWay(_ t: TitleRef) -> Bool {
        let ids = names(t.id)
        return home.continueWatching.contains { ids.contains($0.title.id) && $0.upNext != true } && flag("resumePlayback")
    }

    func save(_ t: TitleRef, _ on: Bool) {
        guard let b = browse else { return }
        let who = active?.syncId
        Task {
            let slow = b.early ? saysItLoads() : nil
            let answer = await b.save(t, on)
            slow?.cancel()
            switch answer {
            case .done:
                if on, active?.syncId == who { extras.taste.note(t, .watchlist) }
                say(on ? tr("Added to watchlist") : tr("Removed from watchlist"), on ? "bookmark.fill" : "bookmark", to: who)
            case .locked: say(tr(System.cannotWrite), "lock", to: who)
            case .failed: say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle", to: who)
            }
        }
    }

    /// "Mark as watched" on a film's card.
    func markFilm(_ t: TitleRef, _ on: Bool) {
        guard let b = browse, let w = presser else { return }
        Task {
            let known = await b.resolved(t)
            let m = Meta(id: known.id, type: known.type, name: known.name, poster: known.poster)
            if await !setWatched(m, video: nil, on: on, by: w) { say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle", to: w.profile.syncId) }
        }
    }

    /// "Mark released episodes as watched" on a show's card.
    func markShow(_ t: TitleRef, _ on: Bool) {
        guard let b = browse, let w = presser else { return }
        let who = w.profile.syncId
        Task {
            guard let m = try? await meta(t, by: w) else { return say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle", to: who) }
            if await setShowWatched(m, on: on, by: w) {
                b.showsSeen[t.id] = on
                // A film's card says so by itself; a show's has nothing that changes.
                say(on ? tr("Marked as watched") : tr("Marked as unwatched"), on ? "eye" : "eye.slash", to: who)
            } else { say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle", to: who) }
        }
    }

    /// Finds out whether all of a show that is out was watched, for its card's menu.
    func askSeen(_ t: TitleRef) {
        guard let b = browse, b.menuAsks("seen \(t.id)") else { return }
        Task {
            guard let m = try? await meta(t) else { return }
            let out = releasedEpisodes(m.videos, now: nowMs()), seen = await watched(m, place: await place(of: t, imdb: m.imdbId)).episodes
            let all = !out.isEmpty && out.allSatisfy { seen.contains("\($0.season):\($0.episode)") }
            if b.showsSeen[t.id] != all { b.showsSeen[t.id] = all }
        }
    }

    /// The link the released app shares, which opens the title in Harbor.
    func copyLink(_ t: TitleRef) {
        Task {
            let known = await browse?.resolved(t) ?? t
            copy(link: SharedTitle(type: known.type, id: known.id).address)
        }
    }

    func copy(link: String) {
        System.copy(link) ? say(tr("Link copied"), "link") : say(tr("Could not copy to the clipboard."), "exclamationmark.triangle")
    }

    // MARK: Collections

    func put(_ t: TitleRef, in c: TitleCollection, _ on: Bool) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            _ = on ? try b.collections.add(.init(ref: t), to: c.id) : try b.collections.remove(t.id, from: c.id)
            withAnimation(reads) { b.reloadCollections() }
            collectionsOnHome()
            say(on ? tr("Added to \"{name}\"", ["name": c.name]) : tr("Removed from \"{name}\"", ["name": c.name]), "rectangle.stack")
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }

    func edit(_ c: TitleCollection) { open(.editCollection(CollectionDraft(c, pages: browse?.collectionRows.pages(with: c.id) ?? []))) }

    /// A new one, begun with a title or with none.
    func make(adding t: TitleRef? = nil) { open(.editCollection(CollectionDraft(adding: t))) }

    /// Puts it on a page as a row of its own, or takes it off.
    func show(_ c: TitleCollection, on page: CollectionRows.Page, _ on: Bool) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            _ = try b.collectionRows.set(c.id, on: page, on, known: b.mine.map(\.id))
            collectionsOnHome()
            b.refresh([page])
            let name = CollectionWords.page(page)
            say(on ? tr("Added to {page}", ["page": name]) : tr("Removed from {page}", ["page": name]), "rectangle.stack")
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }

    func delete(_ c: TitleCollection) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            try b.collections.delete(c.id)
            b.collectionRows.purge(c.id)
            if pages.last?.page == .collection(c.id) { back() }
            withAnimation(reads) { b.reloadCollections() }
            collectionsOnHome()
            b.refresh([.movies, .shows, .anime])
            say(tr("Collection deleted"), "trash")
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }
}

/// A short word on what just happened, at the bottom of the window for a moment.
public struct Saying: Hashable, Sendable {
    var id = UUID()
    var text: String
    var symbol: String
}
