import Foundation
@testable import HarborKit
import Testing

/// The same promises tests/profile-entry.test.ts makes of the released app's.
struct ProfileEntryTests {
    private let both = [ProfileEntry.launch, .change]
    private let depth = ProfileEntry.depth(size: 102, cover: 1900)

    @Test func theProfileChangesInTheBlackWithTimeToDraw() {
        #expect(ProfileEntry.launch.endAt <= 3000)
        #expect(ProfileEntry.change.endAt < ProfileEntry.launch.endAt * 0.65)
        for t in both {
            #expect(t.commitAt >= t.coverIn && t.fillAt - t.commitAt >= 400)
            #expect(t.light(depth, t.commitAt).cover == 1 && t.light(depth, t.fillAt).cover == 1)
            #expect(t.uncoverAt > t.fillAt && t.uncoverAt < t.endAt)
        }
    }

    @Test func itStartsAndEndsOnTheAppAlone() {
        for t in both {
            let first = t.light(depth, 0), last = t.light(depth, t.endAt)
            #expect([first.cover, first.ignite, first.glow, first.flash, first.zoom] == [0, 0, 0, 0, 0])
            #expect(last.cover == 0 && last.light == 0)
            #expect(t.light(depth, t.fillAt).flash == 1)
            let lifted = t.light(depth, t.fillAt + t.flight * 0.5)
            #expect(lifted.cover == 0 && lifted.light == 1)
        }
    }

    @Test func theCameraNeverStopsJumpsOrGoesBack() {
        for t in both {
            var before = 0.0, pace = 0.0
            for ms in stride(from: 8.0, through: t.endAt, by: 8) {
                let now = t.camera(depth, ms), step = now - before
                #expect(step >= 0)
                if ms > t.start + 16 { #expect(abs(step - pace) < 0.02) }
                if ms > t.fillAt { #expect(step > 0.02) }
                (before, pace) = (now, step)
            }
            #expect(abs(t.camera(depth, t.fillAt) - depth) < 1e-9)
        }
    }

    @Test func thePictureTurnsIntoTheStrandsInOrder() {
        for t in both {
            func at(_ f: Double) -> ProfileEntry.Light { t.light(depth, t.start + t.rush * f) }
            #expect(t.light(depth, t.start - 1).shown == 0 && at(0).shown == 1)
            let copy = t.disc(x: 0, y: 0, size: 102, cover: 1900, merged: true)
            let gone = copy.first { $0.opacity == 0 }!
            #expect(t.light(depth, gone.offset * t.discLasts).comb == 0)
            #expect(at(0.1).flare > 0.5 && at(0.1).stretch < 0.1)
            #expect(at(0.38).comb > 0.5 && at(0.38).comb < 1 && at(0.45).flare == 0)
            #expect(at(0.5).shown == 1 && at(0.68).shown == 0 && at(0.5).tint < 0.4)
        }
    }

    @Test func theCopyStartsOnThePictureAndOnlyGrows() {
        for t in both {
            let all = t.disc(x: -240, y: 60, size: 102, cover: 1900)
            #expect(all[0].offset == 0 && abs(all.last!.offset - 1) < 1e-9)
            for (a, b) in zip(all, all.dropFirst()) { #expect(b.offset > a.offset && b.size >= a.size - 1e-9 && b.size / a.size < 2) }
            #expect(all.first { $0.offset >= t.fillAt / t.discLasts }!.opacity == 0)
        }
        #expect(ProfileEntry.launch.disc(x: -240, y: 60, size: 102, cover: 1900)[0] == .init(offset: 0, x: -240, y: 60, size: 102, opacity: 1))
    }

    @Test func theLightIsThePicturesColoursOrTheProfilesNeighbours() {
        let red = ProfileEntry.rgb("#d01818")!, blue = ProfileEntry.rgb("1838d0")!
        let picture = ProfileEntry.palette("#34d399", picture: [red, blue])
        #expect(picture.count == ProfileEntry.colours)
        #expect(picture[0].x > picture[0].z && picture[1].z > picture[1].x && picture[2].y == picture[2].max())
        for c in picture + ProfileEntry.palette("#a78bfa") { #expect(c.max() > 0.6 && c.min() >= 0 && c.max() <= 1) }
        #expect(ProfileEntry.palette("#34d399", picture: [.init(0.5, 0.5, 0.5)]) == ProfileEntry.palette("#34d399"))
        #expect(ProfileEntry.palette("nonsense") == ProfileEntry.palette("#60a5fa"))
        #expect(ProfileEntry.rgb("#abc") == ProfileEntry.rgb("aabbcc"))
    }

    @Test func aPicturesColoursComeStrongestFirst() {
        let px: [UInt8] = [220, 20, 20, 255, 220, 20, 20, 255, 20, 20, 220, 255, 120, 120, 120, 255, 0, 255, 0, 10]
        let found = ProfileEntry.colours(in: px)
        #expect(found.count == 2 && found[0].x > 0.8 && found[1].z > 0.8)
        #expect(ProfileEntry.colours(in: [90, 90, 90, 255]).isEmpty)
    }
}
