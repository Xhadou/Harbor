import HarborKit
import SwiftUI

// What the shared app model leaves to the app it runs in, as the phone does it.

extension AppModel {
    var isRightToLeft: Bool { Words.languages.first { $0.code == language }?.isRightToLeft == true }
    static func entrySound(_ syncId: String) -> String { "entrySound.\(syncId)" }

    /// In as `p`, from the picker or straight from another profile.
    func comeIn(_ p: Profile, from: CGRect? = nil, _ entry: ProfileEntry? = nil) {
        guard phase == .main else { return enter(p) }
        dropFilm()
        searching = false
        withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) {
            stepOut()
            enter(p)
        }
    }

    /// The account changed hands: what was the other person's is put away, and the app begins anew without
    /// being closed (`PhoneRoot` makes a new model).
    func openAfresh() { NotificationCenter.default.post(name: .harborAfresh, object: nil) }

    /// A phone's icon is the system's to change.
    func wearIcon() {}

    func chooseCopy(of r: SourcesRequest, _ copies: [HeldCopy], poster: String? = nil, saving: Bool = false, online: (@MainActor () -> Void)? = nil) {
        desk.copies = CopyQuestion(request: r, copies: copies, saving: saving, online: online)
    }

    /// Files on this device that no list knows aren't looked for.
    func onDisk(_ r: SourcesRequest) async -> [LocalFile] { [] }
}

extension LocalFile { var isThere: Bool { FileManager.default.fileExists(atPath: path) } }

extension Notification.Name { static let harborAfresh = Notification.Name("harborAfresh") }

/// The Mac covers its window with a profile's light on the way in; the phone moves as the system does.
struct ProfileEntry {
    var commitAt = 0.0, endAt = 0.0
    static let change = ProfileEntry()
}
enum EntryLight { nonisolated static func prepare() {} }

/// A crash is told to the system, which the phone shares with its maker only when asked to.
@MainActor final class TroubleDesk {
    static let shared = TroubleDesk()
    let crash: Never? = nil
    func playerLog() -> PlayerLog { PlayerLog(AppPaths.support.appending(path: PlayerLog.name)) }
}

#if DEBUG || HARBOR_DEV
/// For test runs in the simulator: `HARBOR_DEV_USER` and `HARBOR_DEV_PASSWORD` sign in to a service given with
/// `HARBOR_SERVICE_URL`, `HARBOR_DEV_WHO` picks the profile, `HARBOR_DEV_OPEN` opens a page ("discover", "continue", "series/tt0903747", "people",
/// "person/6384/Keanu Reeves", "saga/2344/The Matrix", "calendar", "collections", "downloads", "history", "watchlist", "settings/addons", "row"),
/// `HARBOR_DEV_MOVES` scrolls ("9:y160 11:y0 13:x200": seconds after the start, and how far down, or aside, the page's first row then is),
/// `HARBOR_DEV_PLAY` plays there and then, from addresses or torrent hashes set apart by commas, each giving way to the
/// next ("movie/tt0133093/tt0133093 http://127.0.0.1:8977/plain/show.mkv"), from the second in `HARBOR_DEV_AT`, `HARBOR_DEV_LANGUAGE` sets the language, and `HARBOR_DEV_SCAN` is what the camera sees (TvSetup/CodeCamera).
@MainActor
enum DevRun {
    static func begin(_ app: AppModel) {
        let e = app.environment
        guard e[HarborEnvironment.serviceVariable] != nil, e["HARBOR_DEV_USER"] != nil || e["HARBOR_DEV_WHO"] != nil else { return }
        for m in e["HARBOR_DEV_MOVES"]?.split(separator: " ") ?? [] {
            guard let (_, at, way, far) = m.wholeMatch(of: /(\d+):([xy])(\d+)/)?.output, let at = Int(at), let far = Int(far) else { continue }
            Task { try? await Task.sleep(for: .seconds(at)); scroll(aside: way == "x", to: CGFloat(far)) }
        }
        Task {
            if app.phase == .signIn, let name = e["HARBOR_DEV_USER"], let word = e["HARBOR_DEV_PASSWORD"] {
                if case .refused = await app.signIn(username: name, password: word) { _ = await app.signUp(username: name, password: word, again: word) }
                app.arrive()
            }
            if app.phase == .who, let who = e["HARBOR_DEV_WHO"], let p = app.profiles.first(where: { $0.name == who }) ?? app.profiles.first { app.enter(p) }
            // `HARBOR_DEV_CARD` deals the swipeable cards of Home's first row of titles.
            if e["HARBOR_DEV_CARD"] != nil {
                for _ in 0..<300 where app.home.rows.first(where: \.isTitles) == nil { try? await Task.sleep(for: .milliseconds(100)) }
                if let r = app.home.rows.first(where: \.isTitles), let first = r.items.first {
                    try? await Task.sleep(for: .seconds(2))
                    Way.shared.deals(DeckSource(row: r.id, titles: { r.items }), at: first.id)
                }
            }
            let film = e["HARBOR_DEV_PLAY"]?.split(separator: " ", maxSplits: 1).map(String.init) ?? []
            guard let path = film.first ?? e["HARBOR_DEV_OPEN"] else { return }
            for _ in 0..<200 where app.phase != .main || app.browse == nil { try? await Task.sleep(for: .milliseconds(50)) }
            let parts = path.split(separator: "/").map(String.init)
            if path == "people" { return app.open(.people) }
            // "row": the first of Home's rows of titles, in full.
            if path == "row" {
                for _ in 0..<300 where app.home.rows.first(where: \.isTitles) == nil { try? await Task.sleep(for: .milliseconds(100)) }
                if let r = app.home.rows.first(where: \.isTitles) { app.open(.list(.home(r.id, title: r.title))) }
                return
            }
            if path == "continue" { return app.open(.list(.home(OwnList.again(.titles), title: tr("Continue Watching")))) }
            if path == "history" || path == "watchlist" { return Way.shared.open(path == "history" ? LibraryTab.history : .saved) }
            if let place = Place(rawValue: path), [.calendar, .collections, .downloads].contains(place) { return app.backToPlace(place) }
            if parts[0] == "settings" { Way.shared.settings = .init(page: parts.count > 1 ? parts[1] : nil); return }
            if parts.count == 1 { Way.shared.tab = PhoneTab(rawValue: parts[0]) ?? .home; return }
            if parts[0] == "person" { return app.open(.person(PersonRef(number: Int(parts[1]) ?? 0, name: parts.last ?? "", photo: nil))) }
            if parts[0] == "saga" { return app.open(.saga(Saga(id: Int(parts[1]) ?? 0, name: parts.last ?? ""))) }
            var title = TitleRef(id: parts[1], type: parts[0], name: "")
            let meta = try? await app.meta(title)
            if let meta { title = TitleRef(meta) }
            guard parts.count > 2 else { return app.open(title) }
            guard film.count > 1 else { return app.showSources(SourcesRequest(title: title, videoId: parts[2], episode: meta?.videos.first { $0.id == parts[2] })) }
            let all = film[1].split(separator: ",").map { (from: Substring) -> ScoredStream in
                var s = AddonStream(addonId: "dev", addonName: "Harbourlight")
                if from.hasPrefix("http") { s.url = String(from) } else { s.infoHash = String(from) }
                s.title = "The.Film.2024.1080p.WEB-DL.x265"
                return StreamScoring.score(StreamParser.parse(s), ScoreOptions(activeDebrids: []), clock: StreamClock(now: .now, year: 2026, timeZone: .current))
            }
            let r = SourcesRequest(title: title, videoId: parts[2], startMs: e["HARBOR_DEV_AT"].flatMap(Int.init).map { $0 * 1000 })
            app.play(all[0], for: r, meta: try? await app.meta(title), others: all.count > 1 ? Array(all.dropFirst()) : nil)
        }
    }

    /// Slowly enough to be looked at.
    private static func scroll(aside: Bool, to far: CGFloat) {
        func first(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, !s.isHidden, aside ? s.contentSize.width > s.bounds.width + 1 : s.contentSize.height > s.bounds.height + 1 { return s }
            return v.subviews.lazy.compactMap(first).first
        }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first, let s = first(window) else { return }
        var from = s.contentOffset
        let start = aside ? from.x : from.y, end = aside ? start + far : far
        Task {
            for i in 1...90 {
                let p = CGFloat(i) / 90, along = start + (end - start) * p * p * (3 - 2 * p)
                if aside { from.x = along } else { from.y = along }
                s.setContentOffset(from, animated: false)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}
#else
@MainActor enum DevRun { static func begin(_ app: AppModel) {} }
#endif
