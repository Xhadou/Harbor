import AppKit
import HarborKit
import SwiftUI

extension TitleModel {
    /// How it stands on the trackers the profile has connected; asked again each time the page is come back to.
    func track(_ model: AppModel) async {
        async let lists: Void = trackLists(model)
        async let sites: Void = trackSites(model)
        _ = await (lists, sites)
    }

    private func trackLists(_ model: AppModel) async {
        guard let m = meta, let b = model.browse, !b.isKid else { return }
        await b.lists.connect()
        let talks = model.flag(isAnime ? "showAnilistComments" : "showTraktComments")
        if !talks { withAnimation(Motion.quick) { talk = nil; threads = nil } }
        guard talks || !b.lists.connected.isEmpty else { return withAnimation(Motion.quick) { standing = nil } }
        if trackedIds == nil { trackedIds = await b.browsing.trackedIds(of: m, facts: extras?.facts) }
        if talks, talk == nil, threads == nil {
            withAnimation(Motion.quick) {
                if isAnime { threads = b.lists.lists.aniListThreads(trackedIds!).map(ThreadsModel.init) } else { talk = b.lists.lists.traktComments(trackedIds!).map(CommentsModel.init) }
            }
        }
        guard !b.lists.connected.isEmpty else { return withAnimation(Motion.quick) { standing = nil } }
        let found = await b.lists.lists.standing(trackedIds!)
        if changing.isEmpty { withAnimation(Motion.quick) { standing = found } }
    }

    /// Shown at once, and put back where the service refuses. `status` nil: off the list.
    func put(_ status: TrackedStatus?, on t: Tracker, _ model: AppModel) {
        guard let lists = model.browse?.lists.lists, let was = standing, let before = was.on[t], changing.insert(t).inserted else { return }
        withAnimation(Motion.quick) { standing?.on[t]?.status = status }
        Task {
            defer { changing.remove(t) }
            do {
                var now = before
                if let status { now = try await lists.put(was, on: t, status) } else {
                    try await lists.takeOff(was, t)
                    now.status = nil; now.entry = 0; now.progress = 0
                }
                withAnimation(Motion.quick) {
                    standing?.on[t] = now
                    if !was.ids.isMovie, now.status != nil { standing?.canDrop = true }
                }
            } catch {
                withAnimation(Motion.quick) { standing?.on[t] = before }
                model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
            }
        }
    }
}

/// A round button on the artwork, with a menu under it.
struct RoundMenu: View {
    let id: CardID
    let nav: CardNav
    let symbol: String
    let label: String
    let items: () -> [MenuButton.MenuItem]
    @State private var opener = MenuOpener()

    var body: some View {
        let press = { opener.open(items(), under: true) }
        let _ = nav.pressing(id, press)
        Button(action: press) {
            Image(systemName: symbol).font(.system(size: 14.5, weight: .semibold)).frame(width: CGFloat(38).fitted, height: CGFloat(38).fitted).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .background(MenuAnchor(opener: opener))
        .lift(nav.lit(id).on, width: 80)
        .onHover { nav.hover(id, $0) }
        .help(label).accessibilityLabel(label)
        .id(id.key)
    }
}

@MainActor private enum TrackerArt {
    static let files: [Tracker: String] = [.mal: "mal", .aniList: "anilist", .simkl: "simkl", .trakt: "trakt"]

    /// The service's own mark, the size a menu wants.
    static func small(_ t: Tracker) -> NSImage? { files[t].flatMap { small("\($0).png") } }
    static var publicMeta: NSImage? { small("publicmetadb.svg") }

    private static func small(_ file: String) -> NSImage? {
        guard let art = BundledArt.image("services/\(file)"), let i = art.copy() as? NSImage else { return nil }
        i.size = NSSize(width: 15, height: 15)
        return i
    }
}

@MainActor private func statuses(_ title: TitleModel, _ t: Tracker, _ model: AppModel) -> [MenuButton.MenuItem] {
    let now = title.standing?.on[t]?.status
    return TitleStanding.choices(t, isMovie: title.ref.isMovie).map { s in .init(title: Words.current.text(s.label), on: s == now) { if s != now { title.put(s, on: t, model) } } }
        + [.line, .init(title: tr("Remove from list"), danger: true) { title.put(nil, on: t, model) }]
}

/// "Add to MAL", or how it stands there with the rest in a menu (add-to-mal-button.tsx).
struct MalButton: View {
    let model: AppModel
    let title: TitleModel
    let nav: CardNav
    @State private var opener = MenuOpener()
    @Environment(\.compactActions) private var compact

    var body: some View {
        let id = CardID(row: "top", item: "mal"), status = title.standing?.on[.mal]?.status
        let press = { status == nil ? title.put(.planned, on: .mal, model) : opener.open(statuses(title, .mal, model), under: true) }
        let _ = nav.pressing(id, press)
        Button(action: press) {
            HStack(spacing: compact ? 5 : 8) {
                if let mark = BundledArt.image("services/mal.png") { Image(nsImage: mark).resizable().frame(width: 17, height: 17).clipShape(.rect(cornerRadius: 4)) }
                if !compact { Text(status.map { Words.current.text($0.label) } ?? tr("Add to MAL")).contentTransition(.opacity) }
                Image(systemName: status == nil ? "plus" : "chevron.down").font(.system(size: status == nil ? 12 : 10, weight: .bold)).contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, compact ? CGFloat(11).fitted : 0)
        }
        .buttonStyle(OnArtButton())
        .background(MenuAnchor(opener: opener))
        .compositingGroup()
        .lift(nav.lit(id).on, width: 160)
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: status)
        .help(status == nil ? tr("Add {title} to MyAnimeList", ["title": title.ref.name]) : "MyAnimeList")
        .id(id.key)
    }
}

/// What else can be done with the title (hero-action-overflow.tsx, its Mac layout).
struct MoreButton: View {
    let model: AppModel
    let title: TitleModel
    let nav: CardNav
    @State private var reminding = false

    var body: some View {
        RoundMenu(id: CardID(row: "top", item: "more"), nav: nav, symbol: "ellipsis", label: tr("More actions")) { items }
            .popover(isPresented: $reminding, arrowEdge: .bottom) { ReminderForm(desk: model.extras.reminders, title: title.ref) { reminding = false } }
    }

    private var items: [MenuButton.MenuItem] {
        let t = title.ref
        var out: [MenuButton.MenuItem] = []
        if let session = model.browse {
            let mine = session.mine.map { c in
                let there = c.contains(t.id)
                return MenuButton.MenuItem(title: c.name, on: there) { model.put(t, in: c, !there) }
            }
            out.append(.init(title: tr("Add to collection"), image: symbol("rectangle.stack.badge.plus"),
                             children: [.init(title: tr("New collection"), image: symbol("plus")) { model.editing = CollectionDraft(adding: t) }] + (mine.isEmpty ? [] : [.line]) + mine))
        }
        if !t.isMovie {
            let on = model.extras.reminders.all[t.id] != nil
            out.append(.init(title: on ? tr("Reminder on") : tr("Remind me"), image: symbol(on ? "alarm.fill" : "alarm")) { reminding = true })
        } else if model.canDownload, let m = title.meta {
            let button = DownloadPress(model: model, title: t, videoId: m.id), d = button.item
            let (words, mark) = switch d?.status {
            case .downloading, .paused: (tr("Downloading {pct}%  ·  cancel", ["pct": Int((d?.ratio ?? 0) * 100)]), "xmark")
            case .done: (tr("Saved offline"), "checkmark")
            case .error, .interrupted: (tr("Retry download"), "arrow.clockwise")
            default: (tr("Download for offline"), "arrow.down.to.line")
            }
            out.append(.init(title: words, image: symbol(mark), action: button.press))
        }
        out.append(.init(title: tr("Share as link"), image: symbol("link")) { model.copyLink(t) })
        var theirs: [MenuButton.MenuItem] = []
        if let p = title.pmdb {
            let list = ["list": p.list ?? tr("Watchlist")]
            theirs.append(.init(title: p.on ? tr("Remove from {list} on PMDB", list) : tr("Add to {list} on PMDB", list), image: TrackerArt.publicMeta) { title.togglePublicMeta(model) })
        }
        guard let s = title.standing else { return out + (theirs.isEmpty ? [] : [.line] + theirs) }
        for (tracker, add) in [(Tracker.simkl, tr("Add to Simkl")), (.aniList, tr("Add to AniList"))] {
            guard let x = s.on[tracker] else { continue }
            if let status = x.status {
                theirs.append(.init(title: "\(tracker.label)  ·  \(Words.current.text(status.label))", image: TrackerArt.small(tracker), children: statuses(title, tracker, model)))
            } else { theirs.append(.init(title: add, image: TrackerArt.small(tracker)) { title.put(.planned, on: tracker, model) }) }
        }
        if s.marksOnTrakt { theirs.append(.init(title: tr("Mark watched on Trakt"), image: TrackerArt.small(.trakt)) { markOnTrakt(s.ids) }) }
        if s.canDrop { theirs.append(.init(title: tr("Drop show"), image: symbol("nosign"), danger: true) { model.askToDrop(t, s) { Task { await title.refresh(model); await title.track(model) } } }) }
        return out + (theirs.isEmpty ? [] : [.line] + theirs)
    }

    private func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }

    private func markOnTrakt(_ ids: TrackedIds) {
        guard let lists = model.browse?.lists.lists else { return }
        Task {
            do { try await lists.watchedOnTrakt(ids); model.say(tr("Marked as watched"), "eye") } catch { model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
        }
    }
}

// MARK: When it comes out

@MainActor enum ReleaseWords {
    /// How long until then, for the button (upcoming-cta.tsx).
    static func soon(_ date: String?, today: String) -> String? {
        guard let d = ReleaseDates.days(to: date, today: today), d > 0 else { return nil }
        return switch d {
        case 1: tr("tomorrow")
        case ..<7: tr("in {d} days", ["d": d])
        case ..<14: tr("next week")
        case ..<60: tr("in {n}wks", ["n": Int((Double(d) / 7).rounded())])
        default: day(date)
        }
    }

    static func day(_ date: String?) -> String? {
        guard let date, let at = try? Date(date, strategy: .iso8601.year().month().day()) else { return nil }
        return at.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language), timeZone: .gmt))
    }
}

/// "Cinema release  US · 24 Dec 2026  Tomorrow" (movie-release-countdowns.tsx).
struct ReleaseLines: View {
    let releases: [ReleaseDates.Release]
    let today: String

    var body: some View {
        FlowLine(spacing: 24) {
            ForEach(releases, id: \.kind) { r in
                HStack(spacing: 8) {
                    Text(r.kind == .cinema ? tr("Cinema release") : tr("Digital release")).foregroundStyle(Theme.inkMuted)
                    Text("\(r.country) · \(ReleaseWords.day(r.date) ?? r.date)").foregroundStyle(Theme.inkSubtle)
                    if let n = ReleaseDates.days(to: r.date, today: today), n > 0 { Text(n == 1 ? tr("Tomorrow") : tr("In {n} days", ["n": n])).foregroundStyle(Theme.ink).monospacedDigit() }
                }
            }
        }
        .font(.system(size: 12.5, weight: .medium))
    }
}

/// A list that has the title; it opens it (accolade-badges.tsx).
struct AccoladePill: View {
    let accolade: Accolade
    let nav: CardNav
    let action: () -> Void

    var body: some View {
        let id = CardID(row: "accolades", item: accolade.id), lit = nav.lit(id).on
        let _ = nav.pressing(id, action)
        let own = accolade.badge.contains("{n}")
        Button(action: action) {
            Text(own ? Words.current.text(accolade.badge, ["n": String(accolade.number)]) : "\(Words.current.text(accolade.badge)) \(String(accolade.number))")
                .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink.opacity(lit ? 1 : 0.86))
                .padding(.horizontal, 9).frame(height: 21).background(Theme.ink.opacity(lit ? 0.22 : 0.12), in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: lit)
        .id(id.key)
    }
}
