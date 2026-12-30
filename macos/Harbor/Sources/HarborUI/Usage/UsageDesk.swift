import Foundation
import HarborEngine
import HarborKit
import Observation
import SwiftUI

/// What Harbor fetched and sent on this device (HarborKit `UsageBook`), gathered from the `Meter` and the torrent
/// engine and kept in a file beside the app's others. It never leaves the device: not with the account, a backup, a
/// report or a log.
@MainActor
@Observable
final class UsageDesk {
    @ObservationIgnored private unowned let app: AppModel
    /// What everything of the app counts into.
    @ObservationIgnored let meter: Meter
    /// What the torrent engine has moved since the program started.
    @ObservationIgnored private let traffic: @MainActor () async -> [TorrentEngine.Traffic]
    @ObservationIgnored private let file: URL
    private(set) var book: UsageBook
    /// The day the sums are shown for.
    private(set) var today: String
    private var kept: MobileLimit
    @ObservationIgnored private var written: UsageBook?
    /// What a torrent is fetched for, by its hash.
    @ObservationIgnored private var films: [String: Meter.Label] = [:]
    @ObservationIgnored private var saves: [String: Meter.Label] = [:]
    @ObservationIgnored private var round: Task<Void, Never>?
    @ObservationIgnored private var watches: [any NSObjectProtocol] = []
    /// One file after the other, off the main thread.
    private static let writing = DispatchQueue(label: "harbor.usage.writing", qos: .utility)

    static let every = Duration.seconds(30)
    private static let limitKey = "usage.mobileLimitGb", thenKey = "usage.atLimit"

    init(app: AppModel, meter: Meter = .shared, file: URL = AppPaths.support.appending(path: "usage.json"), traffic: (@MainActor () async -> [TorrentEngine.Traffic])? = nil) {
        self.app = app; self.meter = meter; self.file = file
        self.traffic = traffic ?? { [unowned app] in await app.extras.traffic() }
        let today = UsageBook.day(Date())
        self.today = today
        // One that makes no sense is begun anew.
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(UsageBook.self, from: $0) }
        book = read ?? UsageBook(since: today)
        written = read
        kept = MobileLimit(gigabytes: app.store.string(Self.limitKey).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }, then: app.store.string(Self.thenKey).flatMap(MobileLimit.Then.init) ?? .ask)
    }

    // MARK: Reading

    /// Whether the open profile may see this page and Storage: a child has neither.
    var mayBeSeen: Bool { app.active.map { !$0.kid } ?? false }

    /// The device's, whoever it was.
    func sum(_ period: UsageBook.Period) -> UsageBook.Sum { book.sum(period, today: today) }

    /// What the open profile's films and shows cost, the most first. Nobody else's, not even that there are any.
    func titles(_ period: UsageBook.Period) -> [UsageBook.TitleUse] {
        guard mayBeSeen, let who = app.active?.syncId else { return [] }
        return book.titles(period, today: today, profile: who)
    }

    /// The day counting began.
    var since: Date? {
        let p = book.since.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// For a page that shows the numbers: they follow for as long as this runs (`.task { await usage.follow() }`).
    func follow() async {
        while !Task.isCancelled {
            await gather()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Counting begins again from today.
    func reset() async {
        await gather()
        book.reset(today: today)
        write()
    }

    // MARK: The mobile limit

    /// How much may come over the mobile network in a month, and what happens then. Kept for this device.
    var limit: MobileLimit {
        get { kept }
        set {
            guard newValue != kept else { return }
            kept = newValue
            if let g = newValue.gigabytes, g > 0 { app.store.set(String(g), for: Self.limitKey) } else { app.store.remove(Self.limitKey) }
            app.store.set(newValue.then.rawValue, for: Self.thenKey)
            // Another limit is another thing to be told of.
            book.toldNear = nil; book.toldOver = nil
        }
    }

    /// This month's bytes over the mobile network, and how they stand to the limit.
    var mobile: Int64 { sum(.month).mobile }
    var limitState: MobileLimit.State { limit.state(mobile) }

    /// What a film that is about to start meets: nil where it may play as ever, on Wi-Fi too.
    var stops: MobileLimit.Then? { waitsForWifi ? limit.then : nil }

    /// At the limit, downloads that start by themselves do so on Wi-Fi.
    var waitsForWifi: Bool { meter.mobile && limitState == .over }

    /// `.near` or `.over`, each once a month: the caller tells the viewer.
    func news() -> MobileLimit.State? {
        let state = limitState, month = String(today.prefix(7))
        switch state {
        case .over where book.toldOver != month: book.toldOver = month; book.toldNear = month
        case .near where book.toldNear != month: book.toldNear = month
        default: return nil
        }
        write()
        return state
    }

    // MARK: Who something is for

    private func use(_ t: TitleRef, _ quality: String?, for who: String?) -> Meter.Use? {
        // Of a child, only that something was watched.
        guard !t.id.isEmpty, let who, app.profiles.first(where: { $0.syncId == who }).map({ !$0.kid }) ?? (app.active?.kid == false) else { return nil }
        return Meter.Use(id: t.id, name: t.name, poster: t.poster, profile: who, quality: quality)
    }

    /// What this film is counted as, from this source.
    func label(_ r: PlaybackRequest, _ s: OpenedSource) -> Meter.Label {
        let live = r.isLive || r.isChannel
        var l = Meter.Label(live ? .live : .film, use(r.title, live ? nil : r.source?.resolution.rawValue, for: app.active?.syncId))
        if let t = s.torrent {
            l.source = .engine
            films[t.infoHash.lowercased()] = l
        } else if s.proxy != nil {
            // An address of its own only for a film that never had one (YouTube).
            let from = r.source?.stream.url.flatMap(URL.init)
            l.source = from.map(meter.takes) ?? true ? .proxy : .address
        }
        return l
    }

    func label(_ d: DownloadItem) -> Meter.Label { Meter.Label(.download, use(TitleRef(d), d.release?.resolution, for: d.saver)) }

    /// A torrent that is saved. One that is watched as well counts as watched meanwhile.
    func saves(_ infoHash: String, for d: DownloadItem) { saves[infoHash.lowercased()] = label(d) }

    // MARK: Gathering

    /// Counts from now on, and keeps the book.
    func start() {
        guard round == nil else { return }
        meter.watchNetwork()
        round = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.every)
                guard let self, !Task.isCancelled else { return }
                await gather()
                forgetGone()
                write()
            }
        }
        #if os(iOS)
        // Nobody says whether it comes back from there.
        for n in [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            watches.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.flush() } })
        }
        #endif
    }

    /// Before another account's Harbor takes this one's place.
    func leave() {
        round?.cancel(); round = nil
        watches.forEach(NotificationCenter.default.removeObserver); watches = []
        flush()
    }

    /// Everything counted since the last time goes into the book.
    func gather() async {
        for t in await traffic() {
            let hash = t.infoHash.lowercased(), played = app.extras.opener.holds(t.infoHash) || app.extras.opener.holds(hash)
            meter.torrent(hash, received: t.received, sent: t.sent, as: (played ? films[hash] : nil) ?? saves[hash] ?? films[hash] ?? .init(.other))
        }
        take()
    }

    private func take() {
        let now = UsageBook.day(Date())
        var next = book
        for (line, title) in meter.take() { next.add(line, named: title) }
        if now != today { today = now }
        next.fold(today: now)
        if next != book { book = next }
    }

    /// Titles of profiles that are gone. Not while another account's things are put away here: its profiles come back with it.
    private func forgetGone() {
        let there = Set(app.profiles.map(\.syncId))
        guard !there.isEmpty, app.owner.away.isEmpty else { return }
        for who in Set(book.lines.compactMap(\.profile)).subtracting(there) { book.forget(profile: who) }
    }

    /// Now, and the file is there when this returns: before the app goes to the background or quits.
    func flush() {
        take()
        write()
        Self.writing.sync {}
    }

    private func write() {
        guard book != written, !(written == nil && book.lines.isEmpty && book.toldNear == nil && book.toldOver == nil) else { return }
        app.extras.downloads.keepCounted()
        let book = book, file = file
        written = book
        Self.writing.async {
            guard let data = try? JSONEncoder().encode(book) else { return }
            try? data.write(to: file, options: .atomic)
            // It says what was watched: for this user's eyes only, and in no backup.
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            var f = file, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? f.setResourceValues(v)
        }
    }
}
