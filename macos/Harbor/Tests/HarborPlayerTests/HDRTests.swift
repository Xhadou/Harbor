import QuartzCore
import Testing
@testable import HarborPlayer

@MainActor struct HDRTests {
    @Test func onlyAnHDRFilmGetsAFloatSurface() async {
        let player = Player()
        #expect(player.hdr == nil)
        let plain = player.videoLayer
        player.showHDR(nil)
        #expect(player.videoLayer === plain)

        player.showHDR(.bt2020, peak: 200)
        #expect(player.hdr == .bt2020)
        #expect(player.videoLayer?.colorspace?.name == CGColorSpace.itur_2100_PQ)
        #expect(player.videoLayer?.wantsExtendedDynamicRangeContent == true)
        #expect(await player.property("target-trc") == "pq")
        #expect(await player.property("target-prim") == "bt.2020")
        #expect(await player.property("target-peak") == "200")

        player.showHDR(nil)
        #expect(player.hdr == nil)
        #expect(player.videoLayer?.colorspace?.name != CGColorSpace.itur_2100_PQ)
        #expect(await player.property("target-trc") == "auto")
        #expect(await player.property("target-peak") == "auto")
        await player.shutdown()
    }

    @Test func targetsFollowTheFilmAndTheDisplay() {
        #expect(Player.target(.displayP3, peak: 0).map(\.1) == ["display-p3", "pq", "auto"])
        #expect(Player.target(.bt2020, peak: 1600).map(\.1) == ["bt.2020", "pq", "1600"])
        #expect(Player.target(nil, peak: 200).allSatisfy { $0.1 == "auto" })
    }

    @Test func colorsAreToldOnceTheyChange() {
        let state = PlayerState()
        var told = 0
        state.colorsChanged = { told += 1 }
        state.apply([.property("video-params/primaries", .string("bt.2020")), .property("video-params/gamma", .string("pq"))])
        #expect(told == 1 && state.isHDR && state.primaries == "bt.2020")
        state.apply([.property("time-pos", .double(3))])
        #expect(told == 1)
    }
}
