import Foundation
import Testing
import UIKit
@testable import HarborPhone

/// The name coming about when the app starts.
@MainActor
struct LoafWordTests {
    private struct Drawn: Decodable { let time: Double; let letters: [[Double]]; let ears: [[Double]]; let cuts: [[Double]] }

    private func window(_ v: UIView) -> UIWindow {
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        w.isHidden = false
        v.frame = w.bounds
        w.addSubview(v)
        v.layoutIfNeeded()
        return w
    }

    private func wait(_ said: @escaping () -> Bool) async {
        for _ in 0..<400 where !said() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Against the approved film's own poses, written by phone-launch/export.mjs.
    @Test func itMovesAsItWasDrawn() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs/identity/v2/phone-launch/poses.json")
        for drawn in try JSONDecoder().decode([Drawn].self, from: Data(contentsOf: file)) {
            let pose = LoafWord.pose(at: drawn.time)
            for (mine, theirs) in zip(pose.letters + pose.ears, drawn.letters + drawn.ears) {
                let some = stride(from: 0, to: mine.count, by: 16).flatMap { [mine[$0].x, mine[$0].y] }
                #expect(some.count == theirs.count)
                #expect(zip(some, theirs).allSatisfy { abs($0 - $1) < 0.05 }, "at \(drawn.time) s")
            }
            for (c, theirs) in zip(pose.cuts, drawn.cuts) {
                #expect(zip([c.from.x, c.from.y, c.to.x, c.to.y, c.open], theirs).allSatisfy { abs($0 - $1) < 0.05 }, "at \(drawn.time) s")
            }
        }
    }

    @Test func itWaitsForThePageUnderIt() async {
        var gone = false
        let cover = OpeningCover.Cover(still: false) { gone = true }, w = window(cover)
        cover.hurry()
        #expect(cover.alpha == 1)
        cover.ready = true
        #expect(cover.alpha == 0 && !cover.isUserInteractionEnabled)
        await wait { gone }
        #expect(gone)
        _ = w
    }

    @Test func itGoesByItselfOnceTheWordStands() async {
        var gone = false
        let cover = OpeningCover.Cover(still: false) { gone = true }, w = window(cover)
        cover.ready = true
        await wait { cover.body.animation(forKey: "word") != nil }
        #expect(cover.alpha == 1 && !gone)
        await wait { gone }
        #expect(gone)
        _ = w
    }

    /// With "Reduce Motion" the finished word fades in and nothing moves.
    @Test func itStandsStillWhereNothingMayMove() async {
        let cover = OpeningCover.Cover(still: true) {}, w = window(cover)
        // A transition has a key of its own, whatever it is added under.
        await wait { cover.word.animation(forKey: kCATransition) != nil }
        #expect(cover.word.animation(forKey: kCATransition) is CATransition)
        #expect(cover.body.animation(forKey: "word") == nil)
        #expect(cover.body.path?.boundingBox.width ?? 0 > 200)
        _ = w
    }
}
