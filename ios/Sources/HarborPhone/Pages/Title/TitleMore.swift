import HarborKit
import SwiftUI

struct TitleShare: View {
    let desk: TitleDesk
    var body: some View {
        let t = desk.title.ref
        ShareLink(item: SharedTitle(type: t.type, id: desk.title.meta?.id ?? t.id).address) { Label(tr("Share"), systemImage: "square.and.arrow.up") }
    }
}

/// What else can be done with the title: marks, reminders, and the lists it can stand on.
struct TitleMore: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app

    private var title: TitleModel { desk.title }

    var body: some View {
        Menu {
            if title.meta != nil { marks }
            if !title.ref.isMovie { reminder }
            if let b = app.browse {
                Menu(tr("Add to collection"), systemImage: "rectangle.stack.badge.plus") {
                    Button(tr("New collection"), systemImage: "plus") { app.make(adding: title.ref) }
                    ForEach(b.mine) { c in
                        let there = c.contains(title.ref.id)
                        Toggle(c.name, isOn: Binding { there } set: { app.put(title.ref, in: c, $0) })
                    }
                }
            }
            trackers
        } label: { Label(tr("More"), systemImage: "ellipsis") }
    }

    @ViewBuilder private var marks: some View {
        if title.ref.isMovie {
            let seen = title.filmWatched
            Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") {
                guard let m = title.meta else { return }
                Task {
                    if await app.setWatched(m, video: nil, on: !seen) { withAnimation(Motion.quick) { title.filmWatched = !seen } } else { app.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
                }
            }
        } else {
            let out = releasedEpisodes(title.meta?.videos ?? [], now: nowMs()), seen = !out.isEmpty && out.allSatisfy { title.watched.contains("\($0.season):\($0.episode)") }
            if !out.isEmpty {
                Button(seen ? tr("Mark released episodes as unwatched") : tr("Mark released episodes as watched"), systemImage: seen ? "eye.slash" : "eye") { desk.episodes.mark(out, !seen, title, app) }
                Button(tr("Play a random episode"), systemImage: "shuffle") { if let v = EpisodeRules.random(title.meta?.videos ?? [], now: nowMs()) { desk.play(v, app) } }
            }
        }
    }

    private var reminder: some View {
        let desk = app.extras.reminders, t = title.ref, on = desk.all[t.id] != nil
        return Button(on ? tr("Reminder on") : tr("Remind me"), systemImage: on ? "bell.fill" : "bell") {
            if on { desk.remove(t.id); app.say(tr("Reminder removed"), "bell.slash") } else { desk.set(Reminder(id: t.id, name: t.name, poster: t.poster)); app.say(tr("Reminder set"), "bell") }
        }
    }

    // MARK: Trackers

    @ViewBuilder private var trackers: some View {
        if let p = title.pmdb {
            let list = ["list": p.list ?? tr("Watchlist")]
            Button(p.on ? tr("Remove from {list} on PMDB", list) : tr("Add to {list} on PMDB", list), systemImage: p.on ? "minus" : "plus") { title.togglePublicMeta(app) }
        }
        if let s = title.standing {
            ForEach([(Tracker.mal, tr("Add to MAL")), (.simkl, tr("Add to Simkl")), (.aniList, tr("Add to AniList"))], id: \.0) { t, add in
                if let x = s.on[t] {
                    if let now = x.status { Menu("\(t.label) · \(Words.current.text(now.label))", systemImage: "checkmark") { statuses(t, now) } } else {
                        Button(add, systemImage: "plus") { title.put(.planned, on: t, app) }
                    }
                }
            }
            if s.marksOnTrakt { Button(tr("Mark watched on Trakt"), systemImage: "eye") { markOnTrakt(s.ids) } }
            if s.canDrop { Button(tr("Drop show"), systemImage: "nosign", role: .destructive) { drop(s) } }
        }
    }

    @ViewBuilder private func statuses(_ t: Tracker, _ now: TrackedStatus) -> some View {
        Picker(t.label, selection: Binding { now } set: { if $0 != now { title.put($0, on: t, app) } }) {
            ForEach(TitleStanding.choices(t, isMovie: title.ref.isMovie), id: \.self) { Text(Words.current.text($0.label)).tag($0) }
        }
        .pickerStyle(.inline)
        Button(tr("Remove from list"), systemImage: "trash", role: .destructive) { title.put(nil, on: t, app) }
    }

    private func markOnTrakt(_ ids: TrackedIds) {
        guard let lists = app.browse?.lists.lists else { return }
        Task {
            do { try await lists.watchedOnTrakt(ids); app.say(tr("Marked as watched"), "eye") } catch { app.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
        }
    }

    private func drop(_ s: TitleStanding) {
        let t = title.ref
        app.desk.question = Question(title: tr("Drop show?"), text: tr("\"{title}\" will be removed from Continue Watching and marked Dropped on connected trackers that support it.", ["title": t.name]), action: tr("Drop show"), danger: true) {
            let left = await app.drop(t, s)
            await title.refresh(app); await title.track(app)
            if let left { app.desk.tell(tr("Drop show"), ([left.done].compactMap { $0 } + left.wrong).joined(separator: "\n")) } else { app.say(tr("Dropped {title}", ["title": t.name]), "nosign") }
        }
    }
}
