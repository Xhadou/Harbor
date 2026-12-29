import HarborKit
import Observation
import SwiftUI

/// A person as a card knows them.
public struct PersonRef: Hashable, Sendable, Identifiable {
    public var number: Int
    public var name: String
    public var photo: String?
    /// What they are known for, or the part they play.
    var note: String?
    public var id: String { "p\(number)" }

    init(number: Int, name: String, photo: String?, note: String? = nil) { self.number = number; self.name = name; self.photo = photo; self.note = note }

    init(_ p: RankedPerson) { self.init(number: p.id, name: p.name, photo: p.photo, note: Words.current.text(p.department.one)) }
}

/// The lists of people, as the People page and Discover's row show them.
@MainActor
@Observable
final class PeopleModel {
    enum State: Equatable { case loading, ready, failed(BrowseFailure) }

    private(set) var state = State.loading
    private(set) var list: [RankedPerson] = []
    private(set) var sources: [PeopleSource] = []
    private(set) var countries: [PeopleManifest.Country] = []
    var source = PeopleSource.trending
    var department = PeopleDepartment.acting
    var filter = PeopleFilter()
    /// The first of the week's list, for Discover.
    private(set) var front: [PersonRef] = []
    /// The session has this model, not the other way round. A page may outlast its session (another one is made when a key or
    /// a setting changes), so whatever waits for an answer keeps the session until it is done, and asks nothing once it is gone.
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private var asked = ""
    /// The reading that counts: a list may be asked for again before the last one has answered, or was called off.
    @ObservationIgnored private var turn = 0

    init(_ session: BrowseSession) { self.session = session }

    var shown: [RankedPerson] { filter(list) }

    /// Pictures from the first one's work, by whose they are.
    private(set) var stills: [Int: [String]] = [:]
    /// What each of the list won a prize for, by the work's plain name.
    private var prizes: [String: [String: Award]] = [:]

    /// The prize each of their best known titles won them.
    func won(by p: RankedPerson) -> [String: Award] {
        guard let mine = prizes[p.name] else { return [:] }
        return Dictionary(p.knownFor.compactMap { m in mine[Awards.key(m.name)].map { (m.id, $0) } }) { a, _ in a }
    }

    /// From their own page, which is there at once when it is opened.
    func readStills(_ p: RankedPerson) async {
        guard let session, stills[p.id] == nil, let page = try? await session.people.person(p.id) else { return }
        withAnimation(.easeInOut(duration: 0.8)) { stills[p.id] = page.stills }
    }

    private func readPrizes() async {
        let names = list.map(\.name).filter { prizes[$0] == nil }
        guard let session, !names.isEmpty else { return }
        let won = await session.extras.history.won(by: names)
        withAnimation(Motion.quick) { for n in names { prizes[n] = won[n] ?? [:] } }
    }

    func loadFront() async {
        guard let session, front.isEmpty, let l = try? await session.people.list(.trending, .acting) else { return }
        withAnimation(Motion.quick) { front = l.people.prefix(20).map(PersonRef.init) }
    }

    func load(again: Bool = false) async {
        guard let session else { return }
        if sources.isEmpty {
            async let s = session.people.sources()
            async let c = session.people.countries()
            (sources, countries) = await (s, c)
            if !sources.contains(source), let first = sources.first { source = first }
        }
        let key = "\(source)|\(department)"
        guard again || key != asked || state == .loading else { return }
        asked = key; turn += 1
        let mine = turn
        withAnimation(Motion.quick) { state = .loading }
        do {
            let l = try await session.people.list(source, department)
            guard mine == turn else { return }
            withAnimation(Motion.quick) { list = l.people; state = .ready }
            await readPrizes()
        } catch is CancellationError { if mine == turn { asked = "" } } catch {
            guard mine == turn else { return }
            withAnimation(Motion.quick) { list = []; state = .failed((error as? BrowseFailure) ?? .unreachable) }
        }
    }
}

enum PeopleNames {
    static func band(_ b: PeopleBand) -> String { b == .ten ? tr("Top 10") : b.rawValue }
    static let keys = [
        trKey("Trending"), trKey("Top on TMDB"), trKey("Consensus"), trKey("Actor"), trKey("Actors"), trKey("Director"), trKey("Directors"), trKey("Producer"), trKey("Producers"),
        trKey("Writer"), trKey("Writers"), trKey("People from the week's hottest titles, weighted by what is being talked about."), trKey("Steady popularity across TMDB right now."),
        trKey("A blend of the sources above by percentile. Degrades gracefully when one is missing."),
    ]
}
