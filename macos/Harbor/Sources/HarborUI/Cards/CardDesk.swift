import HarborKit
import Observation
import SwiftUI

/// What the cards say of their titles besides the name: a prize, a dub, scores, a place in the Top
/// 10. Asked for as a card comes into view and kept; each card holds its own answer, so one
/// arriving draws only that card again.
@MainActor
@Observable
final class CardDesk {
    struct Found: Equatable, Codable { var award: CardAward?; var dub = false; var scores: [CardScore] = [] }
    private struct Kept: Codable { var at: Int; var scores: [CardScore] }

    @ObservationIgnored private(set) var rules: CardRules
    @ObservationIgnored private(set) var wideRules: CardRules
    /// Goes up when the cards have to ask again.
    private(set) var turn = 0
    /// Films of the page's own rows of what is in cinemas.
    private(set) var inCinema: Set<String> = []
    private(set) var top10: Set<String> = []
    @ObservationIgnored private var topNames: Set<String> = []
    /// Weak, and kept for the length of a load: a page may outlast its session (see PeopleModel).
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private let local: LocalFiles
    @ObservationIgnored private var known: [String: Found] = [:]
    @ObservationIgnored private var asking: [String: Task<Found, Never>] = [:]
    @ObservationIgnored private let awards = CardAwards(BundledLists())
    @ObservationIgnored private let store = FileStore("card-scores")
    @ObservationIgnored private var kept: [String: Kept]
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var dubs: Task<DubList?, Never>?
    @ObservationIgnored private var queue: [Bool: Set<String>] = [:]
    @ObservationIgnored private var flush: Task<Void, Never>?
    @ObservationIgnored private var restUntil = Date.distantPast
    @ObservationIgnored private var disk: (revision: Int, ids: Set<String>)?
    @ObservationIgnored private let gate = Turns(4)

    private static let day = 86_400_000

    init(_ session: BrowseSession, settings: JSON.Object?, local: LocalFiles) {
        self.session = session
        self.local = local
        rules = CardRules(settings)
        wideRules = CardRules(settings, wide: true)
        let now = nowMs()
        kept = (store.string("scores").flatMap { try? JSONDecoder().decode([String: Kept].self, from: Data($0.utf8)) } ?? [:]).filter { now - $0.value.at < Self.day }
    }

    func use(_ rules: CardRules, wide: CardRules) {
        guard rules != self.rules || wide != wideRules else { return }
        self.rules = rules
        wideRules = wide
        known = [:]
        asking = [:]
        kept = [:]
        answers = [:]
        turn += 1
    }

    /// A kid's cards carry no badges.
    var silent: Bool { session?.isKid != false }

    func take(_ rows: [FeedModel.Row]) {
        for r in rows {
            if r.key == "in-theaters" { let ids = Set(r.items.map(\.id)); if !ids.isSubset(of: inCinema) { inCinema.formUnion(ids) } }
            if r.ranked, r.key == "top10" { top(r.items) }
        }
    }

    func top(_ items: [TitleRef]) {
        let ids = Set(items.map(\.id))
        guard !ids.isSubset(of: top10) else { return }
        topNames.formUnion(items.map { Self.plain($0.name) })
        top10.formUnion(ids)
    }

    private static func plain(_ s: String) -> String { s.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    func isTop(_ t: TitleRef) -> Bool { top10.contains(t.id) || (!top10.isEmpty && topNames.contains(Self.plain(t.name))) }
    func isSaved(_ t: TitleRef) -> Bool { session?.isSaved(t) == true }

    func onDisk(_ t: TitleRef) -> Bool {
        let r = local.revision
        if disk?.revision != r { disk = (r, Set(local.groups.map(\.ref.id))) }
        guard let ids = disk?.ids, !ids.isEmpty else { return false }
        return ids.contains(t.id) || session?.ids.imdb(t.id).map(ids.contains) == true
    }

    func status(_ t: TitleRef) -> CardStatus? {
        CardStatus.of(type: t.type, releaseInfo: t.releaseInfo, released: t.released, inCinema: inCinema.contains(t.id), now: Date())
    }

    static func isAnime(_ id: String) -> Bool { ["kitsu:", "mal:", "anilist:", "anidb:"].contains { id.hasPrefix($0) } }

    /// What the card's own title already says of its score.
    static func own(_ t: TitleRef) -> [CardScore] {
        guard let v = t.imdbRating.flatMap(Double.init), v > 0 else { return [] }
        return [CardScore(isAnime(t.id) ? .mal : t.id.hasPrefix("tt") ? .imdb : .tmdb, v)]
    }

    func score(_ t: TitleRef, _ found: Found?, rules: CardRules) -> CardScore? {
        CardScore.first((found?.scores ?? []) + Self.own(t), rules: rules, anime: Self.isAnime(t.id))
    }

    /// The same for a card that says its scores on the picture.
    func scores(_ t: TitleRef, _ found: Found?, rules: CardRules) -> [CardScore] {
        CardScore.several((found?.scores ?? []) + Self.own(t), rules: rules, anime: Self.isAnime(t.id))
    }

    func found(_ t: TitleRef) -> Found? { known[t.id] }

    func learn(_ t: TitleRef) async -> Found {
        if let f = known[t.id] { return f }
        if let a = asking[t.id] { return await a.value }
        let task = Task { await ask(t) }
        asking[t.id] = task
        let f = await task.value
        known[t.id] = f
        asking[t.id] = nil
        return f
    }

    private func ask(_ t: TitleRef) async -> Found {
        var f = Found()
        guard let session else { return f }
        let anime = Self.isAnime(t.id)
        let year = t.releaseInfo.flatMap { Int($0.prefix(4)) }
        if rules.award != .none || wideRules.award != .none { f.award = await awards.of(t.name, year: year, isAnime: anime) }
        if anime {
            if rules.dub || wideRules.dub {
                if dubs == nil { dubs = Task { [browsing = session.browsing] in await browsing.dubs() } }
                if let list = await dubs?.value { f.dub = await gate.run { [browsing = session.browsing] in await browsing.dubbed(t.id, in: list) } }
            }
            return f
        }
        let wanted = Set(rules.scores + wideRules.scores)
        guard !wanted.isEmpty, t.type == "movie" || t.type == "series" else { return f }
        let first = CardScore.first(Self.own(t), rules: rules, anime: false)
        // The first score wanted is on the title already, as nearly every catalogue's is.
        if !rules.bare, let first, first.source == rules.scores.first, rules.scores == wideRules.scores { return f }
        let known = t.id.hasPrefix("tt") ? String(t.id.prefix { $0 != ":" }) : session.ids.imdb(t.id)
        let imdb = if let known { known } else { await gate.run { [session] in await session.resolved(t) }.id }
        guard imdb.hasPrefix("tt") else { return f }
        let movie = t.isMovie
        if let k = kept[imdb] { f.scores = k.scores; return f }
        let hasImdb = Self.own(t).contains { $0.source == .imdb }
        if wanted.contains(.rt) && session.omdbKey?.isEmpty == false || (wanted.contains(.imdb) && !hasImdb) {
            f.scores = await gate.run { [browsing = session.browsing, key = session.omdbKey] in await browsing.imdbScore(imdb, movie: movie, omdbKey: key) }
        }
        if rules.wantsMdbList || wideRules.wantsMdbList { f.scores += await batch(imdb, movie: movie) }
        if !Task.isCancelled { keep(imdb, f.scores) }
        return f
    }

    // MARK: MDBList, many at once

    @ObservationIgnored private var answers: [String: [CardScore]] = [:]

    private func batch(_ imdb: String, movie: Bool) async -> [CardScore] {
        guard let session, let key = session.mdblistKey, !key.isEmpty, Date() > restUntil else { return [] }
        queue[movie, default: []].insert(imdb)
        if flush == nil {
            flush = Task { [http = session.http] in
                try? await Task.sleep(for: .milliseconds(300))
                await send(key, over: http)
                flush = nil
            }
        }
        await flush?.value
        return answers[imdb] ?? []
    }

    private func send(_ key: String, over http: HTTPClient) async {
        for movie in [true, false] {
            while let all = queue[movie], !all.isEmpty {
                let ids = Array(all.prefix(MdbListScores.batch))
                queue[movie]?.subtract(ids)
                guard let got = await MdbListScores.ask(http, ids: ids, movie: movie, key: key) else {
                    // Refused or unreachable: not asked again for ten minutes.
                    restUntil = Date() + 600
                    queue = [:]
                    return
                }
                answers.merge(got) { _, b in b }
            }
        }
    }

    private func keep(_ id: String, _ scores: [CardScore]) {
        kept[id] = Kept(at: nowMs(), scores: scores)
        saving?.cancel()
        saving = Task { [store] in
            guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            let newest = Dictionary(uniqueKeysWithValues: kept.sorted { $0.value.at > $1.value.at }.prefix(1500).map { ($0.key, $0.value) })
            Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(newest) { store.set(String(decoding: d, as: UTF8.self), for: "scores") } }
        }
    }
}

/// So many at a time, the rest in turn.
actor Turns {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }

    func run<T: Sendable>(_ work: @Sendable () async -> T) async -> T {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
        let out = await work()
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
        return out
    }
}

extension EnvironmentValues {
    @Entry var cardDesk: CardDesk?
}
