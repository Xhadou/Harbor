import HarborKit
import SwiftUI

// When what changed on another device is asked for: as Harbor is opened, and every half minute while Home is what is
// seen (home.tsx:405-431, 640-697). Both apps go by this. Each says in its own way when it is in front and Home shows.

@MainActor
struct ComingBack {
    /// By then the page is up, and what comes in moves something that is there.
    static let settles = Duration.milliseconds(600), every = Duration.seconds(30)
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// True once `read` is through; false where Harbor was left before that.
    func opened(_ read: () async -> Void) async -> Bool {
        guard (try? await sleep(Self.settles)) != nil, !Task.isCancelled else { return false }
        await read()
        return !Task.isCancelled
    }

    /// Until it is cancelled, as Home goes out of sight.
    func whileHomeShows(_ read: () async -> Void) async {
        while (try? await sleep(Self.every)) != nil, !Task.isCancelled { await read() }
    }
}

/// How far a page may change by itself just now.
enum Stillness {
    case free
    /// Its cards may say something new; which there are and where they stand stays.
    case inPlace
    /// Nothing may: a finger is on it, or it is moving.
    case all
}

extension ContinueItem {
    /// The cards that stand there, each with what is known of it now. `left`: where one that is out of the list was left.
    static func inPlace(_ shown: [ContinueItem], _ now: [ContinueItem], left: (ContinueItem) -> Int) -> [ContinueItem] {
        let known = Dictionary(now.map { ($0.id, $0) }) { a, _ in a }
        return shown.map { i in
            if let k = known[i.id] { return k }
            var i = i
            i.offsetMs = left(i)
            return i
        }
    }
}

extension AppModel {
    /// Home's own turn. A profile without Stremio has nothing there to ask.
    func homeTurn(beside: Bool = false) async {
        settleHome()
        if activeKey != nil, !privateWatching, watching.online { await readLibraryAgain(beside: beside) }
    }

    /// What came in while Home was held (`keepsStill`) is shown.
    func settleHome() {
        guard owesHome || owesRows || owesHero || owedEpisodes != nil, let p = active, phase == .main, !homeFills else { return }
        Task {
            if owesHome || owesRows { await showWatched(p) }
            guard active?.syncId == p.syncId else { return }
            if owesRows || owesHero { arrangeRows(byItself: true) }
            if let e = owedEpisodes { show(e, byItself: true) }
        }
    }

    /// Whether a page whose rows would change by themselves is left as it is.
    var rowsHeld: Bool { playback != nil || (keepsStill?(true) ?? .free) != .free }

    /// New Episodes as they are now.
    func show(_ next: [NewEpisode], byItself: Bool) {
        owedEpisodes = byItself && next != newEpisodes && rowsHeld ? next : nil
        if owedEpisodes == nil, next != newEpisodes { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes = next } }
    }
}
