import HarborKit
import Observation
import SwiftUI

@MainActor
@Observable
final class PersonModel {
    enum State: Equatable { case loading, ready, missing, failed(BrowseFailure) }

    /// Opened by a link, it has a number alone until the page is here.
    private(set) var ref: PersonRef
    private(set) var state = State.loading
    private(set) var page: PersonPage?
    private(set) var rank: Int?
    private var imdb: [String: Double] = [:]
    private(set) var knownFor = Credits()
    private(set) var best = Credits()
    private(set) var others: [PersonRef] = []
    private(set) var work: [(group: FilmographyGroup, credits: Credits)] = []
    private(set) var counts: (total: Int, shown: Int) = (0, 0)
    private(set) var seen: (seen: Int, of: Int)?
    private(set) var bio: [PersonPage.BioPart] = []
    private(set) var awards: [PersonAward] = []
    var sort = FilmographySort.popularity { didSet { arrange() } }
    var minRating = 0.0 { didSet { arrange() } }

    /// Credits as a row of cards: each title once, with everything they did on it under it.
    struct Credits: Equatable {
        var items: [TitleRef] = []
        var roles: [String: String] = [:]

        init() {}
        init(_ credits: [PersonCredit]) {
            for c in credits {
                let id = c.meta.id, role = c.role?.trimmingCharacters(in: .whitespaces) ?? ""
                if let had = roles[id] {
                    if !role.isEmpty, !had.components(separatedBy: ", ").contains(role) { roles[id] = had.isEmpty ? role : had + ", " + role }
                } else {
                    items.append(TitleRef(c.meta))
                    roles[id] = role
                }
            }
            for t in items where roles[t.id]?.isEmpty == true { roles[t.id] = t.releaseInfo }
        }
    }

    init(_ ref: PersonRef) { self.ref = ref }

    struct Fact: Identifiable { let id: String; let text: String; var hint: String?; var site: URL? }

    /// "3 March 1970 (56)", "Berlin": the day and the place lead to others born then and there
    /// (person-meta-links.tsx).
    var facts: [Fact] {
        guard let p = page else { return [] }
        func day(_ s: String?) -> String? { s.flatMap { Days.long($0) } }
        var out: [Fact] = []
        if let b = day(p.born) { out.append(Fact(id: "born", text: p.died == nil ? (p.age().map { "\(b) (\($0))" } ?? b) : b, hint: tr("See others born this day"), site: p.sameDay)) }
        if let d = day(p.died) { out.append(Fact(id: "died", text: tr("Died {date}", ["date": d]) + (p.age().map { " (\($0))" } ?? ""))) }
        if let place = p.place { out.append(Fact(id: "place", text: place, hint: tr("See others from this place"), site: p.samePlace)) }
        return out
    }

    /// Said under each of their best: its score at IMDb, else TMDB's, and the part.
    var bestWords: [String: String] {
        best.roles.reduce(into: [:]) { out, r in
            let score = imdb[r.key].map { CardScore(.imdb, $0).caption } ?? page?.topPerformances.first { $0.meta.id == r.key }?.listed.map { CardScore(.tmdb, $0).caption }
            out[r.key] = [score, r.value].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
        }
    }

    /// Four at a time (use-credit-imdb-ratings.ts).
    private func readScores(_ session: BrowseSession) async {
        let browsing = session.browsing, key = session.omdbKey
        var left = (page?.topPerformances.map(\.meta) ?? []).filter { imdb[$0.id] == nil }[...]
        await withTaskGroup(of: (String, Double?).self) { group in
            func next() { if let m = left.popFirst() { group.addTask { (m.id, await browsing.listedScore(m, omdbKey: key)) } } }
            for _ in 0..<4 { next() }
            for await (id, score) in group {
                if Task.isCancelled { return }
                if let score { withAnimation(Motion.quick) { imdb[id] = score } }
                next()
            }
        }
    }

    func load(_ session: BrowseSession) async {
        guard page == nil else { return }
        if state != .loading { withAnimation(Motion.quick) { state = .loading } }
        // From the app's own files, so it is there with the page and nothing moves down for it.
        async let won = session.isKid ? [] : session.extras.history.of(person: ref.name)
        do {
            guard let p = try await session.people.person(ref.number) else { withAnimation(Motion.quick) { state = .missing }; return }
            let parts = await Task.detached(priority: .userInitiated) { (Credits(p.knownFor), Credits(p.topPerformances), p.bioParts) }.value
            seen = p.completion { m in session.isWatched(TitleRef(m)) }
            var honours = await won
            if ref.name.isEmpty {
                ref.name = p.name; ref.photo = p.photo
                session.met = ref
                if !session.isKid { honours = await session.extras.history.of(person: p.name) }
            }
            withAnimation(Motion.quick) {
                page = p
                (knownFor, best, bio) = parts
                awards = honours
                arrange()
                state = .ready
            }
            async let scores: Void = readScores(session)
            async let place = session.people.place(p.id, p.department)
            async let found = try? session.people.collaborators(of: p)
            let (r, c) = await (place, found)
            withAnimation(Motion.quick) {
                rank = r
                others = (c ?? []).map { PersonRef(number: $0.id, name: $0.name, photo: $0.photo, note: [$0.role.map { Words.current.text($0.rawValue) }, tr("{n} titles together", ["n": $0.titles])].compactMap { $0 }.joined(separator: " · ")) }
            }
            await scores
        } catch is CancellationError {
        } catch { withAnimation(Motion.quick) { state = .failed((error as? BrowseFailure) ?? .unreachable) } }
    }

    private func arrange() {
        guard let page else { return }
        let f = page.filmography(sort, minRating: minRating)
        work = f.sections.map { ($0.group, Credits($0.credits)) }
        counts = (f.total, f.shown)
    }
}

enum Departments {
    static func shown(_ d: String) -> String { Words.current.text(d) }
    static let keys = [
        trKey("Acting"), trKey("Directing"), trKey("Production"), trKey("Writing"), trKey("Movies"), trKey("TV Shows"), trKey("Producing"), trKey("Cinematography"), trKey("Editing"),
        trKey("Production Design"), trKey("Costume Design"), trKey("Other Work"),
    ]
}

/// Days as the person's language writes them.
enum Days {
    static func date(_ iso: String) -> Date? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    private static func format(_ template: String, _ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Words.current.language)
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: d)
    }

    /// "3 March 1970"
    static func long(_ iso: String) -> String? { date(iso).map { format("dMMMMy", $0) } }
    /// "Tuesday 3 March"
    static func weekday(_ iso: String) -> String? { date(iso).map { format("EEEEdMMMM", $0) } }
    static func month(_ year: Int, _ month: Int) -> String { date("\(year)-\(month)-1").map { format("LLLLy", $0) } ?? "" }
    static func time(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: Words.current.language)))
    }
    /// "Mon" … as a week starts here.
    static func weekdays(mondayFirst: Bool) -> [String] {
        let f = DateFormatter()
        f.locale = Locale(identifier: Words.current.language)
        let all = f.shortStandaloneWeekdaySymbols ?? []
        return mondayFirst && all.count == 7 ? Array(all[1...]) + [all[0]] : all
    }
}
