import Testing
@testable import HarborKit

struct KidsTests {
    private func profile(_ id: String, kid: Bool) -> Profile {
        Profile(syncId: id, name: id, color: "#888888", isPrimary: !kid, kid: kid)
    }
    private func json(_ s: String) -> JSON.Object { try! JSON(parsing: s).object! }

    @Test func theParentPinHashIsTheMacs() {
        // profile-password.ts: hex SHA-256 of "harbor-profile-v1|<pin>".
        #expect(pinHash("1234") == "01518c38d87661a706edc3935059fcdef892261e32f8aec8cc7ac549b5d17284")
    }

    @Test func theVaultsParentPinIsReadAndARemovedOneIsNone() {
        #expect(parentPinOf(.object(json(#"{"parentPin":{"t":5,"v":"abc"}}"#))) == "abc")
        #expect(parentPinOf(.object(json(#"{"parentPin":{"t":9,"v":null}}"#))) == nil)
        #expect(parentPinOf(.object(json(#"{"signins":{}}"#))) == nil)
        #expect(parentPinOf(nil) == nil)
    }

    @Test func leavingAKidProfileWithAParentPinAsksForIt() {
        let kid = profile("tiya", kid: true)
        let mum = profile("mum", kid: false)
        #expect(needsParentPin(from: kid, to: mum, held: true))
        #expect(!needsParentPin(from: kid, to: kid, held: true), "staying")
        #expect(!needsParentPin(from: kid, to: mum, held: false), "no PIN set")
        #expect(!needsParentPin(from: mum, to: kid, held: true), "a grown-up leaving")
        #expect(!needsParentPin(from: nil, to: mum, held: true), "nobody yet")
    }

    @Test func theRosterCarriesTheDailyLimit() throws {
        let roster = parseRoster(.object(json(
            #"{"profiles":[{"syncId":"k","name":"Tiya","kid":{"age":7,"curfewMinutes":60}},{"syncId":"m","name":"Mum","kid":null,"lockedTabs":{"anime":true,"movies":false}},{"syncId":"f","name":"Ria","kid":{"age":9,"curfewMinutes":null}}]}"#
        )))
        #expect(roster.map(\.kid) == [true, false, true])
        #expect(roster.map(\.curfewMinutes) == [60, nil, nil])
        #expect(roster.map(\.age) == [7, nil, 9])
        #expect(roster.map(\.lockedTabs) == [[], ["anime"], []])
        // The copy kept for offline launches keeps it too.
        #expect(roster == parseRoster(try JSON(parsing: encodeRoster(roster))))
    }

    @Test func theDaysWatchingStartsOverEachDay() {
        let spent = CurfewRecord(day: "2026-12-11", seconds: 3600, unlocked: true)
        #expect(CurfewRecord.read(spent.write(), today: "2026-12-11") == spent)
        #expect(CurfewRecord.read(spent.write(), today: "2026-12-12") == CurfewRecord(day: "2026-12-12", seconds: 0, unlocked: false))
        #expect(CurfewRecord.read(nil, today: "2026-12-12") == CurfewRecord(day: "2026-12-12", seconds: 0, unlocked: false))
    }

    /// Ten by number: a clock set years ahead drops none of the days before it.
    @Test func theLastTenDaysCountedAreKept() {
        var kept: String?
        for day in 1...12 { kept = CurfewRecord(day: "2026-12-\(day)", seconds: day, unlocked: false).write(over: kept) }
        #expect(kept?.split(on: ",").map { $0.split(on: "|")[0] } == (3...12).map { "2026-12-\($0)" })
        kept = CurfewRecord(day: "2036-1-1", seconds: 60, unlocked: true).write(over: kept)
        // Back again: the later day's time is today's, its unlocking isn't.
        let back = CurfewRecord.read(kept, today: "2026-12-12")
        #expect(back == CurfewRecord(day: "2026-12-12", seconds: 72, unlocked: false))
        kept = back.write(over: kept)
        #expect(CurfewRecord.read(kept, today: "2026-12-12").seconds == 72 && CurfewRecord.read(kept, today: "2026-12-13").seconds == 0)
        // That day goes on from its own, and a grown-up is asked again.
        let later = CurfewRecord.read(kept, today: "2036-1-1")
        #expect(later.seconds == 60 && !later.unlocked)
        // A day nothing was watched on takes no place.
        #expect(CurfewRecord(day: "2026-12-13", seconds: 0, unlocked: false).write(over: kept) == kept)
    }

    @Test func theLimitLocksUnlessAGrownUpUnlocked() {
        let day = "2026-12-11"
        #expect(!curfewReached(30, CurfewRecord(day: day, seconds: 1799, unlocked: false)))
        #expect(curfewReached(30, CurfewRecord(day: day, seconds: 1800, unlocked: false)))
        #expect(!curfewReached(30, CurfewRecord(day: day, seconds: 5000, unlocked: true)))
        #expect(!curfewReached(nil, CurfewRecord(day: day, seconds: 99999, unlocked: false)))
    }

    @Test func withoutTmdbOnlyFamilyAndFunnyCartoonsShow() {
        func m(_ id: String, _ genres: String..., year: String = "2020") -> Meta { Meta(id: id, name: id, releaseInfo: year, genres: genres) }
        let kept = kidCinemeta(
            [
                m("family", "Family", "Comedy"),
                m("cartoon", "Animation", "Comedy"),
                m("anime-action", "Animation", "Action", "Family"),
                m("drama-cartoon", "Animation", "Drama"),
                m("comedy", "Comedy"),
                m("later", "Family", year: "2031"),
            ],
            yearNow: 2026
        )
        #expect(kept.map(\.id) == ["family", "cartoon"])
    }

    @Test func adultAndUnreleasedTitlesAreLeftOut() {
        let today = "2026-12-11"
        #expect(kidSafeTmdb(json(#"{"release_date":"2020-01-01","adult":false}"#), today: today))
        #expect(kidSafeTmdb(json(#"{"first_air_date":"2026-12-11"}"#), today: today))
        #expect(!kidSafeTmdb(json(#"{"release_date":"2020-01-01","adult":true}"#), today: today))
        #expect(!kidSafeTmdb(json(#"{"release_date":"2027-03-01"}"#), today: today))
    }

    @Test func theRowsAreTheMacsKidsRowsHeldToPg() {
        #expect(kidRows(7).map(\.title) == ["Trending for Kids", "Animated Movies", "G and PG Picks", "Kids TV", "Family TV Nights", "Adventures", "Sing-Along and Musicals"])
        for r in kidRows(7) {
            #expect(r.query.contains("include_adult=false") && r.query.contains("without_genres=") && r.query.contains("27"), "\(r.title)")
            if r.kind == "movie" { #expect(r.query.contains("certification_country=US") && r.query.contains("certification.lte=PG"), "\(r.title)") }
        }
    }

    @Test func theYoungestGetOnlyWhatIsRatedForEveryone() {
        #expect(kidRows(5).map(\.title) == ["Trending for Kids", "Animated Movies", "Family Movies", "Kids TV", "Adventures", "Sing-Along and Musicals"])
        for q in kidRows(5).filter({ $0.kind == "movie" }).map(\.query) + kidHeroLists(5) { #expect(q.contains("certification.lte=G&"), "\(q)") }
        for q in kidRows(9).filter({ $0.kind == "movie" }).map(\.query) + kidHeroLists(nil) { #expect(q.contains("certification.lte=PG&"), "\(q)") }
    }

    @Test func belowTenAnAnimatedFilmIsAFamilyFilmToo() {
        func animated(_ age: Int?) -> String { kidRows(age).first { $0.title == "Animated Movies" }!.query }
        #expect(animated(9).contains("with_genres=16,10751&"))
        #expect(animated(10).contains("with_genres=16&"))
        #expect(animated(nil).contains("with_genres=16&"))
        #expect(kidHeroLists(9).contains { $0.contains("with_genres=16,10751&") } && !kidHeroLists(9).contains { $0.contains("with_genres=16&") })
    }

    @Test func aTitleShowsOnceAndThinRowsAreDropped() {
        func row(_ t: String, _ ids: String...) -> Row { Row(t, ids.map { Meta(id: $0, name: $0) }) }
        let rows = kidShelves([row("a", "1", "2", "3", "4", "5"), row("b", "5", "6", "7", "8"), row("c", "1", "9", "10", "11", "12")], shown: ["1"])
        #expect(rows.map(\.title) == ["a", "c"])
        #expect(rows.map { $0.items.map(\.id) } == [["2", "3", "4", "5"], ["9", "10", "11", "12"]])
    }
}
