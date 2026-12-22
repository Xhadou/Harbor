import AppKit
import HarborKit
import SwiftUI

/// A short word on what just happened, at the bottom of the window for a moment.
public struct Saying: Hashable, Sendable {
    var id = UUID()
    var text: String
    var symbol: String
}

/// What cards, their menus and the pages of Browse ask of the app.
extension AppModel {
    var reads: Animation { Motion.pick(Motion.quick, reduce: reduceMotion) }

    func say(_ text: String, _ symbol: String) {
        let s = Saying(text: text, symbol: symbol)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { saying = s }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        Task {
            try? await Task.sleep(for: .seconds(3))
            if saying == s { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { saying = nil } }
        }
    }

    // MARK: Titles

    /// Play on a card or a group: a film's sources, a show's page, which knows the episode.
    func playTitle(_ t: TitleRef) {
        if t.isMovie, let b = browse {
            Task {
                let known = await b.resolved(t)
                showSources(SourcesRequest(title: known, videoId: known.id, startMs: resumeMs(known, videoId: known.id)))
            }
        } else { open(t) }
    }

    func save(_ t: TitleRef, _ on: Bool) {
        guard let b = browse else { return }
        Task {
            switch await b.save(t, on) {
            case .done: say(on ? tr("Saved to your library.") : tr("Removed from your library"), on ? "bookmark.fill" : "bookmark")
            case .locked: say(tr("Nothing was changed: this Mac can't write to your account right now. Sign in to Harbor again, then try once more."), "lock")
            case .failed: say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
            }
        }
    }

    /// "Mark as watched" on a film's card.
    func markFilm(_ t: TitleRef, _ on: Bool) {
        guard let b = browse else { return }
        Task {
            let known = await b.resolved(t)
            let m = Meta(id: known.id, type: known.type, name: known.name, poster: known.poster)
            if await !setWatched(m, video: nil, on: on) { say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle") }
        }
    }

    /// The link the released app shares, which opens the title in Harbor.
    func copyLink(_ t: TitleRef) {
        Task {
            let known = await browse?.resolved(t) ?? t
            var plain = CharacterSet.alphanumerics
            plain.insert(charactersIn: "-_.!~*'()")
            let id = known.id.addingPercentEncoding(withAllowedCharacters: plain) ?? known.id
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("harbor://detail/\(known.type)/\(id)", forType: .string)
            say(tr("Link copied"), "link")
        }
    }

    // MARK: Collections

    func put(_ t: TitleRef, in c: TitleCollection, _ on: Bool) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            _ = on ? try b.collections.add(.init(ref: t), to: c.id) : try b.collections.remove(t.id, from: c.id)
            withAnimation(reads) { b.reloadCollections() }
            say(on ? tr("Added to \"{name}\"", ["name": c.name]) : tr("Removed from \"{name}\"", ["name": c.name]), "rectangle.stack")
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }

    func edit(_ c: TitleCollection) { editing = CollectionDraft(c, pages: browse?.collectionRows.pages(with: c.id) ?? []) }

    func delete(_ c: TitleCollection) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            try b.collections.delete(c.id)
            b.collectionRows.purge(c.id)
            if pages.last?.page == .collection(c.id) { back() }
            withAnimation(reads) { b.reloadCollections() }
            b.refresh([.movies, .shows, .anime])
            say(tr("Collection deleted"), "trash")
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }
}

struct SayingView: View {
    let saying: Saying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label(saying.text, systemImage: saying.symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .fixedSize(horizontal: false, vertical: true)
            .glassEffect(.regular, in: .capsule)
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 28)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 24)))
    }
}
