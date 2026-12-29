import HarborKit
import Observation
import SwiftUI

/// The month the Calendar shows and what comes out in it, kept while the profile is in use.
@MainActor
@Observable
final class CalendarModel {
    enum State: Equatable { case loading, ready, failed(BrowseFailure) }

    private(set) var year: Int
    private(set) var month: Int
    private(set) var state = State.loading
    private(set) var releases: [Release] = []
    /// Whether the last change went to a later month, for the way it moves.
    private(set) var forward = true
    var source: CalendarSource
    var kind = ReleaseFilter.Kind.all
    var onlySaved = false
    var dubbed = false
    /// Weakly, as `PeopleModel` has it: whatever waits for an answer keeps the session until it is done.
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private let clock: BrowseClock
    @ObservationIgnored private var calendar: ReleaseCalendar?
    @ObservationIgnored private var kept: [String: [Release]] = [:]
    @ObservationIgnored private var asked = ""
    @ObservationIgnored private var settings: JSON.Object?
    @ObservationIgnored private var filtering: Task<Void, Never>?

    init(_ session: BrowseSession) {
        self.session = session
        settings = session.settings
        source = CalendarSource(settings: session.settings)
        clock = session.browsing.clock
        let now = clock.wall()
        (year, month) = (now.year, now.month)
    }

    var key: String { "\(source)|\(year)-\(month)|\(dubbed && source == .anime)" }
    var isNow: Bool { let n = clock.wall(); return n.year == year && n.month == month }

    func go(_ by: Int) {
        forward = by > 0
        let m = year * 12 + month - 1 + by
        withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion)) {
            (year, month) = (m / 12, m % 12 + 1)
            settle()
        }
    }

    func today() { let n = clock.wall(); let by = (n.year * 12 + n.month) - (year * 12 + month); if by != 0 { go(by) } }

    /// What is known of the month already stands at once.
    private func settle() {
        releases = kept[key] ?? []
        state = kept[key] == nil ? .loading : .ready
    }

    func load(again: Bool = false) async {
        guard let session else { return }
        let key = key
        if asked != key { withAnimation(Motion.quick) { settle() } }
        asked = key
        if kept[key] != nil, !again { return }
        if again { withAnimation(Motion.quick) { state = .loading } }
        do {
            if calendar == nil {
                async let trakt = session.trackers.live(session.profile.syncId, .trakt)
                async let simkl = session.trackers.live(session.profile.syncId, .simkl)
                calendar = ReleaseCalendar(browsing: session.browsing, settings: settings, trakt: await trakt, simkl: await simkl, appVersion: AppModel.version)
            }
            if source == .library, session.libraryState == .loading { await session.loadLibrary() }
            let list = try await calendar!.month(year, month, from: source, library: session.library, dubbed: dubbed) { [weak self] part in
                Task { @MainActor in
                    guard let self, self.key == key, self.state == .loading, !part.isEmpty else { return }
                    withAnimation(Motion.quick) { self.releases = part }
                }
            }
            kept[key] = list
            guard self.key == key else { return }
            withAnimation(Motion.quick) { releases = list; state = .ready }
        } catch is CancellationError {
        } catch {
            guard self.key == key else { return }
            withAnimation(Motion.quick) { state = .failed((error as? BrowseFailure) ?? .unreachable) }
        }
    }

    /// The custom calendar's filters changed: what it had is asked for anew, what stands there staying until then.
    func chosen(_ settings: JSON.Object?) {
        self.settings = settings
        calendar = nil
        kept = kept.filter { !$0.key.hasPrefix("custom|") }
        guard source == .custom else { return }
        filtering?.cancel()
        filtering = Task {
            // Several in a row are one question.
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            await load(again: true)
        }
    }

    /// The library changed: its calendar is made again.
    func libraryChanged() { kept = kept.filter { !$0.key.hasPrefix("library|") } }

    var shown: [Release] { ReleaseFilter(kind, onlySaved: saved)(releases) }
    func count(_ k: ReleaseFilter.Kind) -> Int { ReleaseFilter(k, onlySaved: saved)(releases).count }
    private var saved: [LibraryEntry]? { onlySaved && source != .library ? session?.library.saved ?? [] : nil }
}

enum CalendarNames {
    static func shown(_ s: String) -> String { Words.current.text(s) }
    static let keys = [trKey("My library"), trKey("All upcoming"), trKey("My Trakt"), trKey("Trakt anticipated"), trKey("My Simkl"), trKey("Simkl premieres"), trKey("Custom")]
}
