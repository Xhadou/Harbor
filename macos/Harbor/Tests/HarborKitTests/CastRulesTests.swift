import Testing
@testable import HarborKit

struct CastRulesTests {
    @Test func knowsReceiversByName() {
        #expect(CastCaps.of(kind: "chromecast", name: "Living room", model: "Chromecast Ultra").maxHeight == 2160)
        #expect(CastCaps.of(kind: "chromecast", name: "Google TV HD", model: nil).label == "Chromecast with Google TV (HD)")
        #expect(CastCaps.of(kind: "chromecast", name: "Something", model: nil).hevc == false)
        #expect(CastCaps.of(kind: "dlna", name: "TV", model: "QN65Q80").label == "Samsung Smart TV")
        #expect(CastCaps.of(kind: "dlna", name: "[TV] OLED55C1", model: nil).label == "LG Smart TV")
        #expect(CastCaps.of(kind: "airplay", name: "Bedroom", model: "AppleTV14,1").hevc)
        #expect(CastPictures.name(kind: "dlna", device: "Kitchen", model: "Sonos Beam") == "sonos_beam")
        #expect(CastPictures.name(kind: "roku", device: "Kitchen", model: nil) == "roku_ultra")
    }

    @Test func saysWhyAFilmDoesNotFit() {
        let old = CastCaps.of(kind: "chromecast", name: "Chromecast", model: nil)
        let reasons = CastFit.reasons("Film.2160p.WEB-DL.DV.HEVC.TrueHD.mkv", on: old)
        #expect(reasons.first == .tooLarge(2160, 1080))
        #expect(reasons.contains(.format("HEVC unsupported")) && reasons.contains(.format("Dolby Vision unsupported")) && reasons.contains(.format("MKV container unsupported")))
        // The picture as it plays is believed over the name.
        #expect(CastFit.reasons("Film.2160p.x264.AAC.mp4", height: 1080, on: old).isEmpty)
        #expect(CastFit.reasons("Film.1080p.x265.DTS.mkv", on: CastCaps.of(kind: "roku", name: "Roku", model: nil)).isEmpty)
    }

    @Test func repacksWhatHasItsIndexAtTheEnd() {
        #expect(CastFit.needsRepacking("http://a/film.mkv?x=1", kind: "dlna"))
        #expect(!CastFit.needsRepacking("http://a/film.mkv", kind: "airplay"))
        #expect(!CastFit.needsRepacking("http://a/main.m3u8", kind: "chromecast"))
        #expect(CastFit.contentType("http://a/x?f=1", name: "Film.mkv") == "video/x-matroska")
        #expect(CastFit.contentType("http://a/x") == "video/mp4")
    }

    @Test func explainsWhatToDo() {
        #expect(CastHelp.about("ROKU_MEDIA_ASSISTANT_MISSING", kind: "roku")?.steps.count == 4)
        #expect(CastHelp.about("ROKU_ECP_BLOCKED: no", kind: "dlna") == nil)
        #expect(CastHelp.about("ffmpeg not found", kind: "dlna")?.title == "Install ffmpeg")
    }
}
