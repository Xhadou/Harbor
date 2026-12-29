import Foundation
import Testing
@testable import HarborKit

/// The sounds held against a browser playing the released app's (native-sound-goldens.mjs): how loud
/// each 5 ms is, how often it turns, and the first samples one by one.
@Suite struct InterfaceSoundTests {
    private static let names: [(String, InterfaceSound)] = [
        ("hover", .hover), ("click", .click), ("open", .open), ("close", .close), ("step", .step), ("card.up", .card(up: true)), ("card.down", .card(up: false)),
        ("volume.up", .volume(up: true)), ("volume.down", .volume(up: false)),
    ]

    @Test func eachSoundsAsItDoesThere() throws {
        let golden = try JSON(parsing: Data(contentsOf: Bundle.module.url(forResource: "sounds", withExtension: "json", subdirectory: "Fixtures")!))
        for style in SoundStyle.allCases {
            for (name, sound) in Self.names {
                let g = try #require(golden["\(style.rawValue).\(name)"]), mine = SoundMaker.samples(sound, style, rate: 48000).map(Double.init)
                let loud = try #require(g["loud"]?.array).compactMap(\.double), turns = try #require(g["turns"]?.array).compactMap(\.int)
                let top = loud.max()!
                for (i, there) in loud.enumerated() {
                    let part = mine.dropFirst(i * 240).prefix(240)
                    let here = (part.reduce(0) { $0 + $1 * $1 } / 240).squareRoot()
                    #expect(abs(here - there) < top * 0.02, "\(style) \(name) at \(i * 5) ms: \(here), there \(there)")
                    guard there > top * 0.05 else { continue }
                    let crossed = zip(part, part.dropFirst()).count { ($0 > 0) != ($1 > 0) }
                    #expect(abs(crossed - turns[i]) <= 2, "\(style) \(name) at \(i * 5) ms turns \(crossed), there \(turns[i])")
                }
                for (a, b) in zip(mine, try #require(g["first"]?.array).compactMap(\.double)) { #expect(abs(a - b) < top * 0.01, "\(style) \(name)") }
            }
        }
    }

    @Test func noneClicksAtItsEndOrShouts() {
        for style in SoundStyle.allCases {
            for sound in InterfaceSound.all {
                let s = SoundMaker.samples(sound, style, rate: 44100)
                #expect(abs(s.first!) < 0.001 && abs(s.last!) < 0.0015 && s.allSatisfy { abs($0) < 0.12 }, "\(style) \(sound)")
            }
        }
    }
}
