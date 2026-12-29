import Foundation
import Testing
@testable import HarborKit

@Suite struct CriticWordsTests {
    private let people = [
        CriticFacts.Person(id: 1, name: "Ana de Armas"), .init(id: 2, name: "Ryan Gosling"), .init(id: 3, name: "Lee"), .init(id: 4, name: "Joel Coen"), .init(id: 5, name: "Ethan Coen"), .init(id: 6, name: "Bo Li"),
    ]
    private func told(_ s: String) -> [String] { CriticWords(s, people: people).parts.map { p in (p.bold ? "b" : "") + (p.slanted ? "i" : "") + (p.person.map(String.init) ?? "") + "|" + p.text } }

    /// As linked-review.tsx shows them.
    @Test func namesAreKnownByWholeAndByLastName() {
        #expect(told("Ryan Gosling and Armas shine; Gosling's eyes.") == ["2|Ryan Gosling", "| and ", "1|Armas", "| shine; ", "2|Gosling", "|'s eyes."])
        // Two are called Coen, "Li" is too short, and Goslings are somebody else.
        #expect(told("Coen, Li, the Goslings and Joel Coen.") == ["|Coen, Li, the Goslings and ", "4|Joel Coen", "|."])
        // A line of the film is no place for them.
        #expect(told("He says \"Lee, run\" and Lee ran.") == ["|He says \"Lee, run\" and ", "3|Lee", "| ran."])
        #expect(CriticWords("Lee met Lee.", people: people).named == [3, 3])
    }

    @Test func signsBecomeSlantedAndBold() {
        #expect(told("A *great* **film** &amp; <em>more <b>so</b></em>") == ["|A ", "i|great", "| ", "b|film", "| & ", "i|more ", "bi|so"])
        #expect(told("snake_case_name but _this_ one, 5 * 3 * 2") == ["|snake_case_name but ", "i|this", "| one, 5 * 3 * 2"])
        #expect(told("One<br/>two *Gosling*") == ["|One\ntwo ", "i2|Gosling"])
        #expect(told("Never **closed") == ["|Never **closed"])
        #expect(CriticWords("", people: people).parts.isEmpty && CriticWords("No one", people: []).parts.count == 1)
    }
}
