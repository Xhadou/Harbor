import Testing
@testable import HarborKit

struct StreamTagsTests {
    @Test func torrentioCached1080p() {
        let t = streamTags(name: "[TB+] Torrentio\n1080p", detail: "X-Men (2000) 1080p BrRip x264 - 1.3GB - YIFY\n👤 52 💾 1.3 GB ⚙️ ThePirateBay")
        #expect(t.resolution == "1080p")
        #expect(t.instant)
        #expect(t.size == "1.3 GB")
        #expect(t.seeders == 52)
        #expect(t.badges.isEmpty)
    }

    @Test func uhdDolbyVisionAtmos() {
        let t = streamTags(name: "Torrentio 4k DV", detail: "Dune.2021.2160p.UHD.BluRay.REMUX.DV.HDR.HEVC.TrueHD.Atmos 7.1 💾 78,2 GB")
        #expect(t.resolution == "4K")
        #expect(t.badges == ["Dolby Vision", "Atmos", "HEVC", "Remux"])
        #expect(t.size == "78.2 GB")
        #expect(!t.instant)
        #expect(t.seeders == nil)
    }

    @Test func sourceDropsCacheMarkAndResolution() {
        #expect(streamSource("[TB+] Torrentio 1080p") == "Torrentio")
        #expect(streamSource("[RD+] Comet 4K") == "Comet")
        #expect(streamSource("MediaFusion") == "MediaFusion")
    }

    @Test func dvIsAWordNotALetterPair() {
        // "dvd" must not read as Dolby Vision.
        #expect(!streamTags(name: "Addon", detail: "Movie.1999.DVDRip.x264").badges.contains("Dolby Vision"))
    }

    // MARK: what the regexes of the TV's file do beyond its tests

    @Test func theLastSizeIsTheOneShown() {
        #expect(streamTags(name: "", detail: "700 MB sample 1.5GiB").size == "1.5 GiB")
        #expect(streamTags(name: "", detail: "2.4 gb and 80mib").size == "80 MiB")
        #expect(streamTags(name: "", detail: "12 GBps").size == nil)
        #expect(streamTags(name: "", detail: "a1.2.3GB").size == "2.3 GB")
        #expect(streamTags(name: "", detail: "5,5\tGB").size == "5.5 GB")
        #expect(streamTags(name: "", detail: "5  GB").size == nil)
        #expect(streamTags(name: "", detail: "no size").size == nil)
    }

    @Test func seedersAreTheFirstCountAfterAMark() {
        #expect(streamTags(name: "", detail: "Seeders: 12 👤 99").seeders == 12)
        #expect(streamTags(name: "", detail: "SEEDER 7").seeders == 7)
        #expect(streamTags(name: "", detail: "💺3").seeders == 3)
        #expect(streamTags(name: "", detail: "seeders:").seeders == nil)
        #expect(streamTags(name: "", detail: "👤 99999999999").seeders == nil)
    }

    @Test func cacheMarksAreTheDebridsWithAPlus() {
        for code in ["RD", "tb", "AD", "PM", "DL", "ED", "OC", "pk"] { #expect(streamTags(name: "[\(code)+] x", detail: "").instant, "\(code)") }
        #expect(streamTags(name: "x ⚡", detail: "").instant)
        #expect(!streamTags(name: "[RD] x", detail: "").instant)
        #expect(!streamTags(name: "[XX+] x", detail: "").instant)
        #expect(!streamTags(name: "[RD+", detail: "").instant)
    }

    @Test func resolutionAndBadgesFollowTheOrderOfTheChecks() {
        #expect(streamTags(name: "", detail: "1080p 720p").resolution == "1080p")
        #expect(streamTags(name: "", detail: "SD rip").resolution == "SD")
        #expect(streamTags(name: "", detail: "HDSD").resolution == "—")
        #expect(streamTags(name: "", detail: "x").resolution == "—")
        #expect(streamTags(name: "", detail: "HDR10+ DDP5.1 AV1 x265").badges == ["HDR10+", "DD+", "AV1"])
        #expect(streamTags(name: "", detail: "dolby vision hdr atmos truehd").badges == ["Dolby Vision", "Atmos"])
        #expect(streamTags(name: "", detail: "DTS-HD MA h.265").badges == ["DTS-HD", "HEVC"])
    }

    @Test func sourceKeepsTheNameIfNothingIsLeft() {
        #expect(streamSource("4K") == "4K")
        #expect(streamSource("[RD+] 1080p") == "[RD+] 1080p")
        #expect(streamSource("Torrentio   HDR10 \n 1080p") == "Torrentio HDR10")
        #expect(streamSource("MediaFusion 4k⚡") == "MediaFusion")
        #expect(streamSource("[TB+]4k") == "[TB+]4k")
    }
}
