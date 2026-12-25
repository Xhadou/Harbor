import HarborKit
import SwiftUI
import UserNotifications

/// One notice iOS is to give: an episode or a season that comes out later.
struct PlannedNotice: Equatable, Sendable {
    let id: String
    let show: String
    let title: String
    let words: String
    let at: Date
    let link: String
    let sounds: Bool
}

@MainActor
enum ReminderPlan {
    /// iOS holds 64 of an app's; the rest are planned once some of these have been given.
    static let most = 48
    /// An addon that knows only the day says midnight; nobody is woken for that.
    static let morning = 9

    /// What this reminder is for among what is still to come. Several out at the same moment are one notice.
    static func notices(_ r: Reminder, _ videos: [Video], now: Date = .now, calendar: Calendar = .current) -> [PlannedNotice] {
        let coming = videos.compactMap { v in v.released.flatMap { moment($0, calendar) }.flatMap { $0 > now ? (v, $0) : nil } }
        return Dictionary(grouping: coming) { $0.1 }.sorted { $0.key < $1.key }.compactMap { at, all in
            let episodes = all.map(\.0).filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
            guard let first = episodes.first else { return nil }
            let words: String
            if r.seasons, let opens = episodes.first(where: { $0.episode == 1 }) { words = tr("Season {n} has started", ["n": opens.season]) }
            else if !r.episodes { return nil }
            else if episodes.count == 1 { words = tr("S{s} E{e} is out now", ["s": first.season, "e": first.episode]) }
            else { words = tr("{n} new episodes are out", ["n": episodes.count]) }
            return PlannedNotice(id: "reminder|\(r.id)|\(first.season)x\(first.episode)", show: r.id, title: r.name, words: words, at: at, link: SharedTitle(type: "series", id: r.id).address, sounds: r.tone != .silent)
        }
    }

    /// The nearest of them all.
    static func nearest(_ all: [PlannedNotice]) -> [PlannedNotice] { Array(all.sorted { $0.at < $1.at }.prefix(most)) }

    private static func moment(_ iso: String, _ calendar: Calendar) -> Date? {
        if let ms = ISODate.instantMs(iso), !iso.contains("T00:00:00") { return Date(timeIntervalSince1970: Double(ms) / 1000) }
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: morning))
    }
}

/// Where notices are handed over; iOS, but in tests.
@MainActor
protocol NoticeBox: AnyObject {
    /// Nil: never asked.
    func allowed() async -> Bool?
    func ask() async -> Bool
    /// In place of those that wait, but for these shows', of which nothing could be learned just now.
    func put(_ all: [PlannedNotice], of profile: String, keeping: Set<String>) async
    /// The profile whose notices wait there, also from before the app was last closed.
    func whose() async -> String?
    /// Planned and given ones alike.
    func empty() async
}

/// Plans the reminders of the profile that is in, ahead: a phone app isn't running when an episode comes out. Whoever
/// else comes in, or nobody, the ones there are taken back.
@MainActor
@Observable
final class RemindersAhead {
    /// iOS was asked, and says no.
    private(set) var refused = false
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let box: any NoticeBox
    @ObservationIgnored private let find: (Reminder) async -> [Video]?
    @ObservationIgnored private var planning: Task<Void, Never>?
    @ObservationIgnored private var planned = Date.distantPast
    @ObservationIgnored private var known: [String: [Video]] = [:]

    init(app: AppModel, box: any NoticeBox, find: ((Reminder) async -> [Video]?)? = nil) {
        self.app = app; self.box = box
        // Through the model, which gives a child only what its age may see.
        self.find = find ?? { [weak app] r in (try? await app?.meta(TitleRef(id: r.id, type: "series", name: r.name)))?.videos }
    }

    /// The reminders are others now, or another's.
    func plan() {
        let before = planning
        before?.cancel()
        let who = app.active?.syncId, all = who == nil ? [] : app.extras.reminders.list
        let another = who == last.who && all.count > last.count
        last = (who, all.count)
        planning = Task {
            // The one before may still be handing over, and clears up after itself.
            await before?.value
            guard let who, !all.isEmpty else { return await box.empty() }
            // Another's go at once; one's own stay until the next are known.
            if await box.whose() != who { await box.empty() }
            var ok = await box.allowed()
            if ok == nil { ok = await box.ask() }
            refused = ok != true
            if refused, another, !Task.isCancelled { app.desk.offer(tr("Notifications are off for Harbor"), "bell.slash", action: tr("Open Settings")) { System.openNoticeSettings() } }
            guard ok == true, !Task.isCancelled else { return }
            var out: [PlannedNotice] = [], silent = Set<String>()
            for r in all {
                if let videos = await find(r) { known[r.id] = videos }
                guard !Task.isCancelled, app.active?.syncId == who else { return }
                if let videos = known[r.id] { out += ReminderPlan.notices(r, videos) } else { silent.insert(r.id) }
            }
            await box.put(ReminderPlan.nearest(out), of: who, keeping: silent)
            // Left while they were handed over: nobody's may stay.
            if Task.isCancelled || app.active?.syncId != who { return await box.empty() }
            planned = .now
        }
    }

    /// Others are on the account now. Whose notices wait may have been deleted from another device, with nobody in here since.
    func profilesChanged() {
        let before = planning, there = Set(app.profiles.map(\.syncId))
        guard !there.isEmpty else { return }
        planning = Task {
            await before?.value
            if let who = await box.whose(), !there.contains(who) { await box.empty() }
        }
    }

    @ObservationIgnored private var last: (who: String?, count: Int) = (nil, 0)

    /// Back in front: new dates may be known, and what iOS lets the app do may have changed.
    func returned() async {
        let was = refused
        if !app.extras.reminders.all.isEmpty { refused = await box.allowed() == false }
        if (was && !refused) || Date.now.timeIntervalSince(planned) > 6 * 3600 { plan(); app.extras.reminders.lookNow() }
    }

    func settled() async { await planning?.value }
}

@MainActor
final class SystemNotices: NoticeBox {
    /// Only a real app has one; tests aren't.
    private let center = Bundle.main.bundlePath.hasSuffix(".app") ? UNUserNotificationCenter.current() : nil

    func allowed() async -> Bool? {
        switch await center?.notificationSettings().authorizationStatus { case .notDetermined: nil; case .denied, nil: false; default: true }
    }

    func ask() async -> Bool { (try? await center?.requestAuthorization(options: [.alert, .sound])) ?? false }

    func put(_ all: [PlannedNotice], of profile: String, keeping: Set<String>) async {
        let old = await center?.pendingNotificationRequests().filter { r in Self.mine(r.identifier) && !keeping.contains { r.identifier.hasPrefix("reminder|\($0)|") } } ?? []
        center?.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier))
        for n in all {
            let c = UNMutableNotificationContent()
            c.title = n.title; c.body = n.words; c.userInfo = ["link": n.link, "profile": profile]; c.threadIdentifier = n.link
            if n.sounds { c.sound = .default }
            let at = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: n.at)
            try? await center?.add(UNNotificationRequest(identifier: n.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
        }
    }

    func whose() async -> String? { await center?.pendingNotificationRequests().lazy.compactMap { $0.content.userInfo["profile"] as? String }.first }

    func empty() async {
        guard let center else { return }
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter(Self.mine))
        center.removeDeliveredNotifications(withIdentifiers: await center.deliveredNotifications().map(\.request.identifier).filter(Self.mine))
    }

    private static func mine(_ id: String) -> Bool { id.hasPrefix("reminder|") }
}

extension System {
    /// Harbor's own page of notices in iOS's Settings.
    static func openNoticeSettings() { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } }
}

/// "Remind me" in a show's menu.
struct ReminderItem: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app

    /// The reminder there is, also where it was set under the show's other number.
    static func known(_ t: TitleRef, _ app: AppModel) -> Reminder? {
        let all = app.extras.reminders.all
        return all[t.id] ?? app.browse?.ids.imdb(t.id).flatMap { all[$0] }
    }

    var body: some View {
        let on = Self.known(title, app)
        Button(on == nil ? tr("Remind me") : tr("Reminder on"), systemImage: on == nil ? "bell" : "bell.fill") {
            let desk = app.extras.reminders
            if let on { return desk.remove(on.id) }
            guard let b = app.browse else { return }
            Task {
                let t = await b.resolved(title)
                if app.browse === b { desk.set(Reminder(id: t.id, name: title.name, poster: title.poster)) }
            }
        }
    }
}

/// The shows the profile is told about.
struct RemindersSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let desk = app.extras.reminders, list = desk.list
        NavigationStack {
            List {
                if app.extras.ahead.refused, !list.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(tr("Notifications are off for Harbor"), systemImage: "bell.slash").font(.headline)
                        Text(tr("iOS won't show your reminders until you allow them in its Settings.")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        Button(tr("Open Settings")) { System.openNoticeSettings() }.buttonStyle(.glass)
                    }
                    .padding(.vertical, 6)
                }
                ForEach(list) { r in line(r) }
            }
            .overlay { if list.isEmpty { Nothing(symbol: "bell", title: tr("No reminders yet"), text: tr("Swipe a show in the calendar, or choose Remind me on its page, and you'll hear when an episode is out.")) } }
            .animation(Motion.open, value: list.map(\.id))
            .navigationTitle(tr("Reminders")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), systemImage: "checkmark") { dismiss() }.tint(.white).foregroundStyle(.black) } }
        }
        .presentationBackground(Theme.surface).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).preferredColorScheme(.dark)
    }

    private func line(_ r: Reminder) -> some View {
        let desk = app.extras.reminders
        func set(_ change: (inout Reminder) -> Void) { var n = r; change(&n); desk.set(n) }
        return HStack(spacing: 14) {
            Art(url: r.poster, side: 72).frame(width: 48, height: 72).clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: r.name).font(.body.weight(.semibold)).lineLimit(2)
                Text(TitleLine.joined([r.episodes ? tr("Episodes") : tr("New seasons"), r.tone == .silent ? tr("Silent") : nil])).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
            Menu(tr("Options"), systemImage: "ellipsis") {
                Toggle(tr("Every episode"), isOn: Binding { r.episodes } set: { on in set { $0.episodes = on; if !on { $0.seasons = true } } })
                Toggle(tr("New seasons"), isOn: Binding { r.seasons } set: { on in set { $0.seasons = on; if !on { $0.episodes = true } } })
                Toggle(tr("Sound"), isOn: Binding { r.tone != .silent } set: { on in set { $0.tone = on ? .chime : .silent } })
                Divider()
                Button(tr("Remove"), systemImage: "trash", role: .destructive) { desk.remove(r.id) }
            }
            .labelStyle(.iconOnly).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(.rect)
        }
        .swipeActions { Button(tr("Remove"), systemImage: "trash", role: .destructive) { desk.remove(r.id) }.tint(.red) }
    }
}
