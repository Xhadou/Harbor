@testable import HarborKit
import Testing
@testable import HarborPhone

struct CrewTests {
    private func credit(_ label: String, _ people: (Int, String)...) -> TitleFacts.Credit {
        TitleFacts.Credit(label: label, people: people.map { TitleFacts.Named(number: $0.0, name: $0.1) })
    }

    @Test func oneWhoDidTwoThingsStandsOnce() {
        let crew = CrewMember.all([credit("Director", (1, "Ann")), credit("Writers", (2, "Bo"), (1, "Ann"))])
        #expect(crew.map(\.name) == ["Ann", "Bo"])
        #expect(crew.map(\.roles) == [["Director", "Writer"], ["Writer"]])
    }

    @Test func thoseWhoMadeItComeFirstAndProducersLast() {
        let crew = CrewMember.all([credit("Director", (1, "Ann")), credit("Producers", (2, "Bo")), credit("Cinematography", (3, "Cy")), credit("Music", (4, "Di")), credit("Editor", (5, "Ed"))])
        #expect(crew.map(\.name) == ["Ann", "Cy", "Di", "Ed", "Bo"])
        #expect(crew.map(\.roles) == [["Director"], ["Camera"], ["Music"], ["Editor"], ["Producer"]])
    }

    @Test func namesWithoutANumberAreKeptApart() {
        #expect(CrewMember.all([credit("Directors", (0, "Ann"), (0, "Bo"))]).map(\.name) == ["Ann", "Bo"])
    }
}

struct FactTileTests {
    private func links(_ label: String, _ names: String...) -> TitleFacts.Line {
        TitleFacts.Line(label: label, value: .links(names.enumerated().map { .init(name: $1, opens: .studio(id: $0, name: $1)) }))
    }
    private func text(_ label: String, _ words: String) -> TitleFacts.Line { TitleFacts.Line(label: label, value: .text(words)) }

    @Test func aFilmShowsStudioCountryLanguageAndStatus() {
        let lines = [text("Status", "Released"), links("Studio", "Syncopy", "Universal", "Atlas"), links("Country", "UK"), links("Original language", "English"), text("Budget", "$100M")]
        #expect(FactTile.all(lines, film: true).map(\.line.label) == ["Studio", "Country", "Original language", "Status"])
        #expect(FactTile.all(lines, film: true)[0].rest == 2)
    }

    @Test func aShowShowsItsNetworkAndSeasons() {
        let lines = [text("Status", "Ended"), TitleFacts.Line(label: "Seasons", value: .seasons(4, episodes: 40)), links("Networks", "HBO"), links("Studio", "A"), links("Country", "US"), links("Original language", "English")]
        #expect(FactTile.all(lines, film: false).map(\.line.label) == ["Networks", "Seasons", "Original language", "Status"])
    }

    @Test func whatIsMissingMakesRoomForTheNext() {
        let lines = [text("Status", "Ended"), links("Studio", "A"), links("Country", "US")]
        #expect(FactTile.all(lines, film: false).map(\.line.label) == ["Status", "Studio", "Country"])
    }
}
