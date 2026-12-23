import HarborKit
import SwiftUI

extension AppModel {
    /// Off Continue Watching at once; back again where it couldn't be saved.
    func removeFromContinue(_ item: ContinueItem) {
        guard let p = active, let at = home.continueWatching.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(reads) { _ = home.continueWatching.remove(at: at) }
        home.keep(p.syncId)
        forgetAtTrackers(item)
        Task {
            let done = await forgetPlace(names(item.title.id), videoId: item.videoId)
            guard active?.syncId == p.syncId else { return }
            if done == false { say(tr("Removed on this device. Stremio synchronization is pending."), "clock.arrow.circlepath") }
            guard done == nil else { return }
            if !home.continueWatching.contains(where: { $0.id == item.id }) {
                withAnimation(reads) { home.continueWatching.insert(item, at: min(at, home.continueWatching.count)) }
                home.keep(p.syncId)
            }
            say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
        }
    }

    // MARK: Dropping a show

    /// Finds out whether a tracker has the show, for its card's menu; nothing is asked while none is connected.
    func askDroppable(_ t: TitleRef) {
        guard let b = browse, !b.isKid, !t.isMovie, b.menuAsks("drop \(t.id)") else { return }
        Task {
            await b.lists.connect()
            guard !b.lists.connected.isEmpty, let m = try? await meta(t) else { return }
            let s = await b.lists.lists.standing(await b.browsing.trackedIds(of: m, facts: nil)), now = s.canDrop ? s : nil
            if b.droppable[t.id] != now { b.droppable[t.id] = now }
        }
    }

    /// Asks first (drop-show-confirm-modal.tsx), and says what each tracker made of it.
    func askToDrop(_ t: TitleRef, _ standing: TitleStanding, done: @escaping () -> Void = {}) {
        desk.ask { close in DropDialog(model: self, title: t, standing: standing, done: done, close: close) }
    }

    /// Nil when all of it was done, else what was and the lines that say what wasn't.
    fileprivate func drop(_ t: TitleRef, _ standing: TitleStanding) async -> DropDialog.Left? {
        guard let p = active, let lists = browse?.lists.lists else { return .init(wrong: [tr("Couldn't save. Check your internet connection and try again.")]) }
        var ids = names(t.id)
        for id in [standing.ids.imdb, standing.ids.kitsu.map { "kitsu:\($0)" }, standing.ids.mal.map { "mal:\($0)" }, standing.ids.aniList.map { "anilist:\($0)" }] { if let id, !ids.contains(id) { ids.append(id) } }
        guard await forgetPlace(ids, dropped: true) != nil else { return .init(wrong: [tr("Couldn't save. Check your internet connection and try again.")]) }
        withAnimation(reads) { home.continueWatching.removeAll { ids.contains($0.title.id) } }
        home.keep(p.syncId)
        let outcomes = await lists.drop(standing)
        let wrong = outcomes.filter { $0.result != .dropped }
        guard !wrong.isEmpty else { return nil }
        let did = outcomes.filter { $0.result == .dropped }.map(\.tracker.label)
        return .init(done: did.isEmpty ? nil : tr("Dropped on: {services}", ["services": did.joined(separator: ", ")]), wrong: wrong.map { o in
            o.result == .failed ? tr("{service} didn't confirm the change.", ["service": o.tracker.label]) : tr("{service} doesn't have this title.", ["service": o.tracker.label])
        })
    }
}

private struct DropDialog: View {
    let model: AppModel
    let title: TitleRef
    let standing: TitleStanding
    let done: () -> Void
    let close: () -> Void
    @State private var busy = false
    @State private var left: Left?

    struct Left {
        var done: String?
        var wrong: [String]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DialogText(title: tr("Drop show?"), text: tr("\"{title}\" will be removed from Continue Watching and marked Dropped on connected trackers that support it.", ["title": title.name]))
            if let left {
                VStack(alignment: .leading, spacing: 6) {
                    if let done = left.done { Text(done).foregroundStyle(Theme.inkMuted) }
                    ForEach(left.wrong, id: \.self) { Text($0).foregroundStyle(Theme.danger) }
                }
                .font(Typeface.body).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(left == nil ? tr("common.cancel") : tr("Close"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : left == nil ? tr("Drop show") : tr("Try again"), action: go)
                    .buttonStyle(SettingButtonStyle(danger: true)).keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .frame(width: 420)
    }

    private func go() {
        busy = true
        Task {
            let what = await model.drop(title, standing)
            busy = false
            done()
            if let what { withAnimation(Motion.quick) { left = what } } else {
                close()
                model.say(tr("Dropped {title}", ["title": title.name]), "nosign")
            }
        }
    }
}
