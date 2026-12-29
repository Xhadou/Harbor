import HarborKit
import SwiftUI

/// Notes what the profile does with titles, which its Discover is made from: each profile's apart,
/// kids' too, on this Mac alone (discover/store.ts).
@MainActor
final class TasteDesk {
    /// Another number: something was learnt.
    private(set) var turn = 0
    private unowned let app: AppModel
    private var who: String?
    private var book = TasteBook(nil)
    private var saving: Task<Void, Never>?
    /// What the film that is playing has already taught.
    private var taught: Set<String> = []

    init(app: AppModel) { self.app = app }

    private func enter() -> Bool {
        guard let p = app.active?.syncId else { return false }
        if who != p { flush(); who = p; book = TasteBook(app.store.string(TasteBook.key(p))); taught = [] }
        return true
    }

    var taste: Taste { enter() ? book.taste() : Taste() }

    /// Without `makeup`, by the genres and the year its card says.
    func note(_ t: TitleRef, as id: String? = nil, _ kind: TasteBook.Kind, _ makeup: TitleMakeup? = nil) {
        guard enter() else { return }
        let genres = t.genres.isEmpty ? book.makeup(of: t.id)?.genres ?? [] : t.genres
        book.track(id ?? t.id, kind, makeup ?? TitleMakeup(genres: genres, releaseInfo: t.releaseInfo))
        turn += 1
        saving?.cancel()
        saving = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            self?.flush()
        }
    }

    /// Once for each title played, and once more when it was seen to its end.
    func played(_ r: PlaybackRequest, done: Bool) {
        let kind = done ? TasteBook.Kind.watched : .play
        guard enter(), taught.insert("\(r.title.id)|\(kind.rawValue)").inserted else { return }
        note(r.title, kind)
    }

    /// Another film plays: what it teaches is counted anew.
    func began() { taught = [] }

    /// A title's page told what it is made of; the viewer staying on it says more than opening it did.
    func reads(_ t: TitleRef, as id: String, _ makeup: TitleMakeup) async {
        note(t, as: id, .open, makeup)
        guard (try? await Task.sleep(for: .seconds(8))) != nil else { return }
        note(t, as: id, .dwell, makeup)
    }

    /// A back-up was put back: what is known is read again.
    func reread() { saving?.cancel(); saving = nil; who = nil; turn += 1 }

    /// At once: the profile leaves, or the app does.
    func flush() {
        guard saving != nil, let who else { return }
        saving?.cancel()
        saving = nil
        app.store.set(book.text(), for: TasteBook.key(who))
    }
}
