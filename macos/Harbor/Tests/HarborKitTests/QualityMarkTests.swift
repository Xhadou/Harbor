import Testing
@testable import HarborKit

struct QualityMarkTests {
    private func parsed(_ name: String, size: String = "") -> ParsedStream {
        var s = AddonStream(addonId: "a", addonName: "Addon")
        s.url = "http://x/film"
        s.title = name + size
        return StreamParser.parse(s)
    }

    @Test func aSourceIsMarkedForWhatItSays() {
        #expect(QualityMark.of(parsed("Film.2020.2160p.UHD.BluRay.REMUX.DV.HEVC.TrueHD.7.1.Atmos")) == [.picture("4K"), .release(.disc, "Remux"), .range(.dolbyVision), .sound(.atmos), .channels("7.1")])
        #expect(QualityMark.of(parsed("Film.2020.1080p.WEB-DL.DDP5.1.H.264")) == [.picture("1080p"), .release(.web, "WEB-DL"), .sound(.digitalPlus), .channels("5.1")])
        #expect(QualityMark.of(parsed("Film.2020.IMAX.2160p.BluRay.HDR10.DTS-HD.MA.5.1")).contains(.imax))
        #expect(QualityMark.of(parsed("Film.2020.HDCAM")).contains { if case .release(.camera, _) = $0 { true } else { false } })
        #expect(QualityMark.of(parsed("Film")).isEmpty)
    }

    @Test func whatHasNoMarkIsLeftForWords() {
        #expect(SourceDescription.unmarked(parsed("Film.2020.2160p.WEB-DL.DV.HEVC.DDP5.1.Atmos")) == ["HEVC"])
        #expect(SourceDescription.unmarked(parsed("Film.2020.1080p.WEBRip.x264.AAC")) == ["H.264", "AAC"])
    }

    @Test func aFilmIsMarkedForWhatPlays() {
        let said = parsed("Film.2020.2160p.WEB-DL.DV.HEVC.DDP5.1.Atmos")
        #expect(QualityMark.playing(width: 3840, height: 1600, gamma: "pq", codec: "eac3", channels: 6, source: said) == [.picture("4K"), .release(.web, "WEB-DL"), .range(.dolbyVision), .sound(.atmos), .channels("5.1")])
        // It said more than there is.
        #expect(QualityMark.playing(width: 1920, height: 1080, gamma: "bt.1886", codec: "aac", channels: 2, source: said) == [.picture("1080p"), .release(.web, "WEB-DL")])
        #expect(QualityMark.playing(width: 3840, height: 2160, gamma: "hlg", codec: "dts", channels: 8, source: nil) == [.picture("4K"), .range(.hlg), .sound(.dts), .channels("7.1")])
        #expect(QualityMark.playing(width: 0, height: 0, gamma: nil, codec: nil, channels: nil, source: nil).isEmpty)
    }

    @Test func threeAtMostWhileItPlays() {
        let all: [QualityMark] = [.picture("4K"), .release(.disc, "Remux"), .range(.dolbyVision), .imax, .sound(.atmos), .channels("7.1")]
        #expect(QualityMark.brief(all) == [.picture("4K"), .range(.dolbyVision), .sound(.atmos)])
        #expect(QualityMark.brief([.release(.web, "WEB-DL"), .channels("5.1")]).isEmpty)
    }
}
