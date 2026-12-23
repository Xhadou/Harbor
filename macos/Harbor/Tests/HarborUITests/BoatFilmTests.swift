import Foundation
import SwiftUI
import Testing
@testable import HarborUI

/// Against lottie-web, which the released app plays the same file with, in a window of 1200 by 750.
@MainActor
@Suite struct BoatFilmTests {
    private let film: BoatFilm
    private let size = CGSize(width: 1200, height: 750)

    init() throws {
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        film = try #require(BoatFilm(try Data(contentsOf: repo.appendingPathComponent("src/assets/lottie/voyage-boat.json"))))
    }

    @Test func itIsAsLongAsTheReleasedOne() { #expect(film.rate == 30 && film.frames == 196) }

    @Test func theStageIsWhatTheBoatSailsThrough() {
        #expect(abs(film.stage.minX + 55.1) < 1 && abs(film.stage.maxX - 938.75) < 1)
        #expect(abs(film.stage.minY - 202.78) < 1 && abs(film.stage.maxY - 625.09) < 1)
    }

    @Test(arguments: [
        (0, [[407.02, 225.35, 162.93, 255.79], [600.21, 225.35, 162.93, 255.79], [793.4, 225.35, 162.93, 255.79]]),
        (45, [[373.95, 327.67, 114.05, 153.47], [563.47, 327.67, 114.05, 153.47], [742.72, 327.67, 114.05, 153.47]]),
        (70, [[275.7, 327.67, 114.05, 153.47], [415.77, 327.67, 114.05, 153.47], [555.83, 327.67, 114.05, 153.47]]),
        (105, [[361.62, 256.55, 114.05, 153.47], [658.73, 197.62, 114.05, 153.47], [928.06, 262.67, 114.05, 153.47]]),
    ] as [(Double, [[Double]])]) func thePostersAreWhereTheyAreThere(frame: Double, want: [[Double]]) {
        let got = film.posters(at: frame).map { $0.applying(film.fit(size)) }
        #expect(got.count == 3)
        for (r, w) in zip(got, want) {
            for (a, b) in zip([r.minX, r.minY, r.width, r.height], w) { #expect(abs(a - b) < 1.5, "\(frame): \(r) for \(w)") }
        }
    }

    /// Writes frames out to look at, where a folder is named for them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BOAT_FRAMES"] != nil)) func frames() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BOAT_FRAMES"]!)
        for f in [20.0, 45, 70, 100, 130, 170] {
            let r = ImageRenderer(content: Canvas { c, s in film.draw(f, in: &c, size: s, posters: []) }.frame(width: size.width, height: size.height).background(Theme.canvas))
            let image = try #require(r.nsImage?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
            try image.write(to: folder.appendingPathComponent("n\(Int(f)).png"))
        }
    }
}
