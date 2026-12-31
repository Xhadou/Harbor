import CoreGraphics
import Foundation
import Testing
@testable import HarborKit

/// The cat against the study it was approved in (docs/identity/v2), which wrote the fixture.
@Suite struct LoafTests {
    private struct Shown: Decodable { let scene: String; let time: Double; let pose: [String: Double] }

    @Test func itMovesAsInTheStudy() throws {
        let url = try #require(Bundle.module.url(forResource: "loaf-poses", withExtension: "json", subdirectory: "Fixtures"))
        let shown = try JSONDecoder().decode([Shown].self, from: Data(contentsOf: url))
        #expect(shown.count > 8)
        for s in shown {
            let scene = s.scene == "ride" ? LoafScene.ride : .loafing
            // The study keeps 120 poses a second and this one 60; none of the times falls between two.
            let pose = scene.poses[Int((s.time * Double(LoafScene.rate)).rounded())]
            for c in LoafChannel.allCases {
                let want = try #require(s.pose[c.rawValue], "\(c)")
                #expect(abs(pose[c] - want) < 0.002 * max(1, abs(want)), "\(s.scene) \(s.time) \(c): \(pose[c]) for \(want)")
            }
        }
    }

    /// Where a paw is doesn't matter while it is in.
    @Test func theLoopHasNoSeam() {
        let l = LoafScene.loafing
        #expect(l.poses.count == Int((l.length * Double(LoafScene.rate)).rounded()))
        for c in LoafChannel.allCases where ![.tw, .plx, .prx].contains(c) { #expect(abs(l.poses[0][c] - l.poses[l.poses.count - 1][c]) < 0.05, "\(c)") }
        let turns = (l.poses[l.poses.count - 1][.tw] - l.poses[0][.tw]) / (2 * .pi)
        #expect(abs(turns - turns.rounded()) < 0.02)
    }

    @Test(arguments: [0.6, 2.9, 4.4, 5.9, 7.5]) func theRideBeginsWhereverTheCatIs(time: Double) {
        let from = LoafScene.loafing.pose(at: time), ride = LoafScene.ride.taken(from: from)
        for c in LoafChannel.allCases { #expect(abs(ride.poses[0][c] - from[c]) < 1e-9, "\(c)") }
        let last = ride.poses.count - 1
        for c in LoafChannel.allCases where c != .tw { #expect(abs(ride.poses[last][c] - LoafScene.ride.poses[last][c]) < 1e-9, "\(c)") }
    }

    /// Whoever shows it keeps one layer for each piece.
    @Test func everyPoseHasTheSamePieces() {
        func form(_ n: LoafNode) -> String { "\(n.paint.map { "\($0)" } ?? "-")(\(n.children.map(form).joined(separator: ",")))" }
        let first = form(LoafDrawing.nodes(.rest))
        for scene in [LoafScene.loafing, .ride] {
            for i in stride(from: 0, to: scene.poses.count, by: 7) { #expect(form(LoafDrawing.nodes(scene.poses[i])) == first) }
        }
    }

    // MARK: Colours

    private func picture(_ colours: [(UInt8, UInt8, UInt8, Int)]) -> [UInt8] { colours.flatMap { c in (0..<c.3).flatMap { _ in [c.0, c.1, c.2, 255] } } }
    private func apart(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }

    @Test func theVividColourWinsOverTheLargest() {
        // Mostly dull olive, with some red.
        let light = LoafLight(rgba: picture([(150, 148, 120, 380), (200, 40, 40, 100)]))
        #expect(apart(light.hue, 27) < 12 && light.strength == 1)
    }

    @Test func skinDoesntWinOverASea() {
        let light = LoafLight(rgba: picture([(200, 150, 120, 200), (60, 110, 170, 200)]))
        #expect(apart(light.hue, 252) < 15)
    }

    @Test func aFilmInBlackAndWhiteIsSilver() {
        #expect(LoafLight(rgba: picture([(30, 30, 30, 200), (180, 180, 180, 200)])).strength == 0)
        #expect(LoafLight(rgba: []).strength == 0)
        #expect(LoafCoat(LoafLight(hue: 90, strength: 0))[.body] == LoafCoat.silver[.body])
    }

    /// Whatever the film, the cat is seen on the dark page and its eyes on the cat.
    @Test func everyCoatCanBeSeen() {
        func luminance(_ c: LoafColour) -> Double {
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let (r, g, b) = c.rgb
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        func contrast(_ a: LoafColour, _ b: LoafColour) -> Double { let (x, y) = (luminance(a), luminance(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        let page = LoafColour(red: 11, green: 11, blue: 13)
        for coat in [.silver] + stride(from: 0.0, to: 360, by: 5).map({ LoafCoat(LoafLight(hue: $0, strength: 1)) }) {
            #expect(contrast(coat[.body], page) > 3)
            #expect(contrast(coat[.ink], coat[.body]) > 3)
        }
    }
}
