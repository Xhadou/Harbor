import Foundation
import Testing
@testable import HarborKit

/// The tops of studios, networks and countries, and what a person's page leads to
/// (brand-hero.tsx, brand-browse.tsx, person-meta-links.tsx, person-known-strip.tsx, people-tier-band.tsx).
struct PeoplePagesTests {
    @Test func aBrandsTopIsItsLogoAndItsBestKnownTitles() {
        let images: JSON = ["logos": [["file_path": ""], ["file_path": "/logo.png"]]]
        let top = results([film(1, nil, ["backdrop_path": .null, "release_date": "2004-01-01"]), film(2, nil, ["adult": true]), film(3, nil, ["release_date": "1997-01-01"]), film(4, nil, ["release_date": ""])], ["total_results": 812])
        let h = BrandHead(images: images.object, top: top.object)
        #expect(h.logo?.hasSuffix("/w500/logo.png") == true)
        #expect(h.backdrop?.hasSuffix("/w1280/b3.jpg") == true)
        #expect(h.count == 812)
        #expect(h.years == 1997...2020)
        #expect(BrandHead(images: nil, top: nil).isEmpty)
        #expect(BrandHead(images: nil, top: results([]).object).years == nil)
    }

    @Test func aBrandsTopIsAskedForByItsKind() async throws {
        let http = web { a in
            switch a.path {
            case "company/174/images", "network/49/images": ["logos": [["file_path": "/l.png"]]]
            case "discover/movie", "discover/tv": results([film(1)], ["total_results": 5])
            default: nil
            }
        }
        let b = browsing(http)
        #expect(await b.head(of: .studio(id: 174, name: "Warner"), kind: "movie")?.logo != nil)
        #expect(await b.head(of: .network(id: 49, name: "HBO"), kind: "tv")?.count == 5)
        let asked = http.sent.map { WebAsk($0.url) }
        #expect(asked.contains { $0.path == "discover/movie" && $0.query["with_companies"] == "174" && $0.query["vote_count.gte"] == "50" })
        #expect(asked.contains { $0.path == "discover/tv" && $0.query["with_networks"] == "49" })
        #expect(await browsing(http, profile: child(8)).head(of: .studio(id: 174, name: "Warner"), kind: "movie") == nil)
        #expect(await browsing(http, key: nil).head(of: .studio(id: 174, name: "Warner"), kind: "movie") == nil)
    }

    /// TMDB answers a network's question about films with everyone's films.
    @Test func aNetworksFilmsAreThoseOfTheCompanyOfItsName() async {
        let http = web { a in
            switch a.path {
            case "search/company": results([["id": 1, "name": "HBO Films", "logo_path": "/x.png"], ["id": 2, "name": "hbo"], ["id": 3, "name": "HBO", "logo_path": "/y.png"]])
            case "discover/movie": a.query["with_companies"] == "3" ? results([film(1)], ["total_results": 40]) : results([])
            default: nil
            }
        }
        #expect(await browsing(http).films(of: "HBO") == .studio(id: 3, name: "HBO"))
        #expect(await browsing(http).films(of: "Nobody") == nil)
        #expect(await browsing(web { a in a.path == "search/company" ? results([["id": 3, "name": "HBO"]]) : results([]) }).films(of: "HBO") == nil)
    }

    @Test func aSearchReadsOnUntilThereIsAPageOfThem() {
        #expect(BrandSearch.narrowed(["Dune", "The Dunes", "Heat"], " dune ") { $0 } == ["Dune", "The Dunes"])
        #expect(BrandSearch.narrowed(["Dune"], "  ") { $0 } == ["Dune"])
        #expect(BrandSearch.goesOn("dune", found: 3, read: 400))
        #expect(!BrandSearch.goesOn("dune", found: 24, read: 400))
        #expect(!BrandSearch.goesOn("dune", found: 0, read: 2_000))
        #expect(!BrandSearch.goesOn(" ", found: 0, read: 0))
    }

    private func people(_ ranks: [Int]) -> [RankedPerson] {
        ranks.compactMap { RankedPerson(["id": JSON($0 * 10), "name": "P", "rank": JSON($0)], place: $0, .acting) }
    }

    @Test func theWayToABandLeadsToItsFirst() {
        #expect(PeopleBand.present(people([2, 9, 12, 60, 70])).map(\.first) == [20, 120, 600])
        #expect(PeopleBand.present(people([1, 2])).isEmpty)
        #expect(PeopleBand.present([]).isEmpty)
    }

    @Test func aPrizeIsFoundByTheNameAndTheWork() async {
        let awards = Awards(BundledLists(bundled))
        let won = await awards.won(by: ["Denis Villeneuve", "Cillian Murphy", "Nobody At All"])
        #expect(won["Nobody At All"] == nil)
        #expect(won["Cillian Murphy"]?[Awards.key("Oppenheimer")] != nil)
        #expect(won["Cillian Murphy"]?[Awards.key("Inception")] == nil)
    }

    @Test func theirDayAndPlaceLeadToOthers() {
        func p(_ born: String?, _ place: String?) -> PersonPage { PersonPage(id: 1, name: "A", photo: nil, department: nil, born: born, died: nil, place: place, bio: nil, imdbId: nil, cast: [], crew: []) }
        #expect(p("1970-03-03", nil).sameDay?.absoluteString == "https://www.imdb.com/search/name/?birth_monthday=3-3")
        #expect(p("1970", nil).sameDay == nil)
        #expect(p("1970-13-03", nil).sameDay == nil)
        #expect(p(nil, "Cork, Ireland").samePlace?.absoluteString.hasPrefix("https://www.imdb.com/search/name/?birth_place=Cork") == true)
        #expect(p(nil, " ").samePlace == nil)
    }
}
