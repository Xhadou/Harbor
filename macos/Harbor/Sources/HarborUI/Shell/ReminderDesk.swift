import Foundation
import HarborKit
import Observation

/// The active profile's reminders: looks at its shows a few times a day while Harbor runs, and says
/// when an episode or a season has come out (reminders-runner.tsx).
@MainActor
@Observable
final class ReminderDesk {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let store: ReminderStore
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var round: Task<Void, Never>?
    private(set) var all: [String: Reminder] = [:]
    /// Shows with news since the Calendar was last open.
    private(set) var unseen: [String] = []

    /// The phone isn't running when an episode comes out: it plans its notices ahead, and is told here when there is
    /// something else to plan. Nil: news is said when it is seen.
    @ObservationIgnored var changed: (() -> Void)?

    static let first = Duration.seconds(25), every = Duration.seconds(6 * 60 * 60)

    init(app: AppModel) {
        self.app = app
        store = ReminderStore(app.store)
    }

    var list: [Reminder] { all.values.sorted { $0.createdAt > $1.createdAt } }

    /// A profile came in.
    func turn(to p: Profile?) {
        guard p?.syncId != profile else { return }
        round?.cancel()
        profile = p?.syncId
        all = profile.map(store.all) ?? [:]
        unseen = profile.map(store.unseen) ?? []
        changed?()
        guard let mine = profile else { return }
        round = Task { [weak self] in
            var wait = Self.first
            while !Task.isCancelled {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self, profile == mine else { return }
                await look(mine)
                wait = Self.every
            }
        }
    }

    func set(_ r: Reminder) {
        let was = all[r.id] != nil
        all[r.id] = r
        keep()
        app.say(was ? tr("Reminder updated") : tr("Reminder set"), "alarm")
        Task {
            if changed == nil { await app.notices.ask() }
            // What is out already isn't news: note it now, while the answer is at hand.
            if r.seenKeys == nil, let mine = profile { await look(mine, only: r.id) }
        }
    }

    /// Looks now and not when it is next due.
    func lookNow() {
        guard let mine = profile else { return }
        Task { await look(mine) }
    }

    func remove(_ id: String) {
        guard all.removeValue(forKey: id) != nil else { return }
        keep()
        if unseen.contains(id) { mark(unseen.filter { $0 != id }) }
        app.say(tr("Reminder removed"), "alarm")
    }

    func clearUnseen() { if !unseen.isEmpty { mark([]) } }

    private func keep() { if let profile { store.keep(all, profile) }; changed?() }
    private func mark(_ ids: [String]) { unseen = ids; if let profile { store.keepUnseen(ids, profile) } }

    private func look(_ mine: String, only: String? = nil) async {
        for id in all.keys.sorted() where only == nil || id == only {
            guard let r = all[id], let meta = try? await app.meta(TitleRef(id: r.id, type: "series", name: r.name)) else { continue }
            // Changed or taken off while the addon answered.
            guard profile == mine, var now = all[id] else { continue }
            let news = now.look(at: meta.videos)
            if now != all[id] { all[id] = now; store.keep(all, mine) }
            if let news { tell(now, news) }
        }
    }

    private func tell(_ r: Reminder, _ news: Reminder.News) {
        let words = switch news {
        case .season(let n): tr("Season {n} has started", ["n": n])
        case .episode(let s, let e): tr("S{s} E{e} is out now", ["s": s, "e": e])
        case .episodes(let n): tr("{n} new episodes are out", ["n": n])
        }
        log.info("a reminder had news")
        if changed == nil {
            play(r.tone)
            app.notices.tell(r.name, words, about: SharedTitle(type: "series", id: r.id))
            if app.inView { app.say("\(r.name): \(words)", "alarm") }
        }
        if !unseen.contains(r.id) { mark(unseen + [r.id]) }
    }

    func play(_ tone: Reminder.Tone) {
        guard let data = ReminderTone.wave(tone) else { return }
        System.play(data)
    }
}
