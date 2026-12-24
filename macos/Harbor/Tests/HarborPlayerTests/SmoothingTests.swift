import Foundation
import Testing
@testable import HarborPlayer

@MainActor
@Suite struct SmoothingTests {
    /// Where no screen shows the picture no clock would run, and mpv would wait for one.
    @Test func restsWithoutAScreen() async {
        let player = Player(PlayerConfiguration(video: .render, audio: false))
        player.smooth(true)
        #expect(!player.smooths)
        #expect(await player.property("video-sync") == "audio")
        #expect(await player.property("interpolation") == "no")
        player.smooth(true)
        player.smooth(false)
        #expect(player.smoothing == nil)
        await player.shutdown()
    }

    @Test func mpvTakesWhatItIsTold() async {
        let player = Player(PlayerConfiguration(video: .render, audio: false))
        for options in [Smoothing.on, Smoothing.off] {
            for (k, v) in options { player.set(k, v) }
            for (k, v) in options { #expect(await player.property(k) == v, "\(k)") }
        }
        player.set("display-fps-override", "59.940")
        #expect(await player.property("display-fps-override").flatMap(Double.init) == 59.94)
        await player.shutdown()
    }
}
