import HarborKit
import SwiftUI

/// Tells Discord, Telegram or Notification Center what is about to come out: a look 90 seconds after
/// a profile comes in, then every half hour (webhook-loop-mount.tsx); every five minutes where a
/// rule waits for programmes on television.
@MainActor
@Observable
final class AlertDesk {
    @ObservationIgnored private unowned let app: AppModel
    private(set) var settings = AlertSettings(nil)
    private(set) var rules: [AlertRule] = []
    /// What the last test of each way said.
    private(set) var tested: [AlertWay: String] = [:]
    private(set) var sending: AlertWay?
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var round: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var others: [JSON] = []

    /// When the last look was, and whether one is going on.
    @ObservationIgnored private var looked: Date?
    @ObservationIgnored private var looking = false
    /// So many titles are told one by one.
    private static let most = 10

    init(app: AppModel) {
        self.app = app
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.back() } }
        // The network takes a moment to be there again.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.back(after: .seconds(5)) } }
    }

    func turn(to p: Profile?) {
        guard p?.syncId != profile else { return }
        round?.cancel()
        profile = p?.syncId
        settings = AlertSettings(nil); rules = []; tested = [:]
        guard let p, !p.kid else { return }
        looked = nil
        start(p, after: app.environment["HARBOR_DEV_ALERTS"].flatMap(Double.init).map { .seconds($0) } ?? .seconds(90))
    }

    private func start(_ p: Profile, after wait: Duration) {
        round?.cancel()
        round = Task { [weak self] in
            try? await Task.sleep(for: wait)
            while !Task.isCancelled {
                guard let self, profile == p.syncId else { return }
                looking = true
                await read()
                await look(p)
                looking = false
                looked = Date()
                try? await Task.sleep(for: every)
            }
        }
    }

    private var every: Duration { .seconds(rules.contains { $0.on && $0.event == .liveTvEvent } ? 300 : 1800) }

    /// Back in front, or the Mac awake again: a look that is overdue isn't waited for any longer
    /// (webhook-loop-mount.tsx `onFocus`).
    private func back(after wait: Duration = .zero) {
        guard let looked, !looking, Duration.seconds(Date().timeIntervalSince(looked)) > every, let p = app.active, p.syncId == profile else { return }
        start(p, after: wait)
    }

    /// As the account has them now.
    func read() async {
        guard let mine = profile, saving == nil else { return }
        let doc = await app.vault.sealedValue(mine, "webhooks")?.object, list = await app.vault.sealedValue(mine, "webhookRules")?.array ?? []
        guard profile == mine, saving == nil else { return }
        if settings.doc != doc ?? [:] { settings = AlertSettings(doc) }
        rules = list.compactMap(AlertRule.init)
        others = list.filter { AlertRule($0) == nil }
    }

    func change(_ edit: (inout AlertSettings) -> Void) {
        edit(&settings)
        keep("webhooks", .object(settings.doc))
    }

    func put(_ rule: AlertRule) {
        withAnimation(Motion.quick) { if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = rule } else { rules.append(rule) } }
        keepRules()
    }

    func remove(_ rule: AlertRule) {
        withAnimation(Motion.quick) { rules.removeAll { $0.id == rule.id } }
        keepRules()
    }

    private func keepRules() { keep("webhookRules", .array(rules.map { .object($0.doc) } + others)) }

    private func keep(_ field: String, _ value: JSON) {
        guard let mine = profile else { return }
        let before = saving, vault = app.vault
        let task = Task { [weak self] in
            await before?.value
            do { _ = try await vault.writeSealedValue(mine, field, value) } catch { self?.app.center.say(tr("Couldn't save the change. Try again."), bad: true) }
        }
        saving = task
        Task { await task.value; if saving == task { saving = nil } }
    }

    // MARK: Sending

    func test(_ way: AlertWay) {
        guard sending == nil, settings.ready(way) else { return }
        sending = way
        Task {
            let service = way == .discord ? "Discord" : way == .telegram ? "Telegram" : "macOS"
            let wrong = await send(way, AlertMessage(text: tr("Harbor test message ({service}). If you can read this, it's wired up.", ["service": service])))
            withAnimation(Motion.quick) {
                sending = nil
                tested[way] = wrong.map { "\(tr("Failed")) (\($0))" } ?? (way == .desktop ? tr("Sent. Check your notifications.") : tr("Sent. Check your channel."))
            }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(Motion.quick) { tested[way] = nil }
        }
    }

    /// Nil when it went out.
    private func send(_ way: AlertWay, _ m: AlertMessage) async -> String? {
        guard way == .desktop else { return await m.post(way, to: way == .discord ? settings.discord : settings.telegram, over: app.outside) }
        await app.notices.ask()
        guard !m.items.isEmpty else { app.notices.tell("Harbor", m.text, about: nil); return nil }
        for i in m.items.prefix(Self.most) {
            let day = i.id.hasPrefix("iptv:") ? tr("Starting soon") : Days.long(i.date) ?? i.date
            await app.notices.tell("\(i.mark) \(i.name)", [day, i.at.map(Days.time)].compactMap { $0 }.joined(separator: " · "), about: i.link, picture: i.picture)
        }
        if m.items.count > Self.most { app.notices.tell("Harbor", m.text, about: nil) }
        return nil
    }

    private func look(_ p: Profile) async {
        guard AlertWay.allCases.contains(where: settings.ready), let b = app.browse, app.active?.syncId == p.syncId else { return }
        let now = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        guard let year = now.year, let month = now.month, let day = now.day else { return }
        let today = String(format: "%04d-%02d-%02d", year, month, day)
        var memory = AlertMemory(app.store, profile: p.syncId, today: today)
        async let trakt = app.trackers.live(p.syncId, .trakt)
        async let simkl = app.trackers.live(p.syncId, .simkl)
        let calendar = ReleaseCalendar(browsing: b.browsing, settings: b.settings, trakt: await trakt, simkl: await simkl, appVersion: AppModel.version)
        if settings.sends(.library), b.libraryState == .loading { await b.loadLibrary() }
        let library = b.library
        let sent = await AlertRound(settings: settings, rules: rules, today: today).run(&memory, releases: { source, choices in
            let calendar = choices.map { ReleaseCalendar(browsing: b.browsing, settings: b.settings, choices: $0, appVersion: AppModel.version) } ?? calendar
            guard var list = try? await calendar.month(year, month, from: source, library: library) else { return nil }
            // The last days of a month look into the next.
            if day > 26, let more = try? await calendar.month(month == 12 ? year + 1 : year, month == 12 ? 1 : month + 1, from: source, library: library) { list += more }
            return list
        }, programs: { rule in await self.programs(rule, today: today) }, send: { way, m in await self.send(way, m) == nil })
        if sent > 0 { log.info("alerts sent for \(sent) titles") }
    }

    /// What starts within the rule's time on its channels.
    private func programs(_ rule: AlertRule, today: String) async -> [AlertItem] {
        guard let live = app.extras.live else { return [] }
        if live.playlist == nil { live.appear(); live.disappear() }
        for _ in 0..<30 where live.guide == nil { try? await Task.sleep(for: .seconds(1)) }
        guard let g = live.guide, let lineup = live.playlist else { return [] }
        let now = nowMs(), end = now + rule.leadMinutes * 60_000, only = Set(rule.channels)
        let channels = lineup.channels.filter { ch in
            (!rule.favoritesOnly || live.favoriteIds.isEmpty || live.favoriteIds.contains(ch.id)) && (only.isEmpty || only.contains(ch.id))
        }
        return channels.flatMap { ch in
            g.slots(ch).filter { $0.startMs >= now && $0.startMs <= end }.map { s in
                AlertItem(channel: ch.id, called: ch.name, logo: ch.logo, program: g.guide.title(s), about: "", startMs: s.startMs, date: today)
            }
        }
    }
}
