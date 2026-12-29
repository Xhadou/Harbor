import Testing
@testable import HarborKit

struct ModelsTests {
    private func json(_ s: String) throws -> JSON { try JSON(parsing: s) }

    @Test func aLibraryItemReadsWhatStremioWrites() throws {
        let item = try #require(LibItem(json: try json("""
            {"_id":"tt1","name":"Heat","type":"movie","poster":"p","removed":false,"temp":true,"_mtime":"2026-12-01T10:00:00.250Z",
             "state":{"timeOffset":600000,"duration":"7200000","video_id":"tt1","season":2,"episode":"3","flaggedWatched":1,"timesWatched":2,
                      "watched":"tt1:1:AAAA","lastWatched":"2026-11-30T00:00:00.000Z","extra":true}}
            """)))
        #expect(item.id == "tt1" && item.name == "Heat" && item.type == "movie" && item.poster == "p")
        #expect(!item.removed && item.temp)
        #expect(item.mtimeMs == 1_796_119_200_250)
        let s = try #require(item.state)
        #expect(s.timeOffset == 600_000 && s.duration == 7_200_000)
        #expect(s.videoId == "tt1" && s.season == 2 && s.episode == 3)
        #expect(s.flaggedWatched == 1 && s.timesWatched == 2)
        #expect(s.watched == "tt1:1:AAAA" && s.lastWatched == "2026-11-30T00:00:00.000Z")
        #expect(abs(item.progress - 600_000.0 / 7_200_000.0) < 1e-6)
    }

    /// Stremio writes season 0, episode 0 on films and on shows whose place is only in the video's id.
    @Test func stremiosZerosAreNoEpisode() throws {
        func state(_ season: Int, _ episode: Int) throws -> LibState {
            try #require(LibItem(json: try json(#"{"_id":"tt1","type":"series","state":{"video_id":"tt1:2:1","season":\#(season),"episode":\#(episode)}}"#))?.state)
        }
        let none = try state(0, 0), half = try state(2, 0), special = try state(0, 3), real = try state(2, 1)
        #expect(none.season == nil && none.episode == nil)
        #expect(half.season == nil && half.episode == nil)
        #expect(special.season == nil && special.episode == nil)
        #expect(real.season == 2 && real.episode == 1)
    }

    @Test func aLibraryItemWithoutAnIdIsNone() throws {
        #expect(LibItem(json: try json(#"{"name":"x"}"#)) == nil)
        #expect(LibItem(json: try json(#"["x"]"#)) == nil)
        #expect(LibItem(json: try json(#"{"_id":{}}"#)) == nil)
        // Everything else has a default; a number id is its text.
        let bare = try #require(LibItem(json: try json(#"{"_id":7}"#)))
        #expect(bare.id == "7" && bare.name == "" && bare.state == nil && bare.mtimeMs == 0 && bare.progress == 0)
    }

    @Test func aFieldOfTheWrongKindIsItsDefault() throws {
        let item = try #require(LibItem(json: try json(#"{"_id":"a","name":[],"removed":"yes","state":{"timeOffset":"soon","season":3000000000,"episode":1.5,"flaggedWatched":2.0}}"#)))
        #expect(item.name == "" && !item.removed)
        let s = try #require(item.state)
        #expect(s.timeOffset == 0 && s.season == nil && s.episode == nil && s.flaggedWatched == 2)
        // A word that is true, quoted or not, is true.
        #expect(try #require(LibItem(json: try json(#"{"_id":"a","removed":"true","temp":true}"#))).removed)
    }

    @Test func progressStaysBetweenZeroAndOne() {
        #expect(LibItem(id: "a", state: LibState(timeOffset: 50, duration: 100)).progress == 0.5)
        #expect(LibItem(id: "a", state: LibState(timeOffset: 500, duration: 100)).progress == 1)
        #expect(LibItem(id: "a", state: LibState(timeOffset: -5, duration: 100)).progress == 0)
        #expect(LibItem(id: "a", state: LibState(timeOffset: 5, duration: 0)).progress == 0)
    }

    @Test func aTitleReadsItsEpisodesAndTrailers() throws {
        let m = try #require(Meta(json: try json("""
            {"id":"tt2","type":"series","name":"Show","poster":"p","imdb_id":"tt2","genres":["A",3,null],"cast":["X"],
             "videos":[{"id":"tt2:1:1","title":"Pilot","season":1,"episode":1},{"id":"tt2:1:2","name":"Two","season":"1","episode":2},"junk",{"season":0,"episode":4}],
             "trailerStreams":[{"ytId":"abc","title":"T"},{"title":"no id"}]}
            """)))
        #expect(m.id == "tt2" && m.imdbId == "tt2" && m.genres == ["A", "3"] && m.cast == ["X"])
        #expect(m.videos.count == 3)
        #expect(m.videos.map(\.label) == ["Pilot", "Two", "Episode 4"])
        #expect(m.videos.map(\.key) == ["1:1", "1:2", "0:4"])
        #expect(m.trailerStreams == [TrailerStream(ytId: "abc", title: "T"), TrailerStream(ytId: "", title: "no id")])
        #expect(Meta(json: try json("[]")) == nil)
        #expect(try #require(Meta(json: try json("{}"))).id == "")
    }

    @Test func aStreamIsReadAsTheAppListsIt() throws {
        let body = try json("""
            {"streams":[
              {"name":"Tor\\nrent","title":"1080p\\nBluRay","infoHash":"abc","behaviorHints":{"bingeGroup":"g"},"subtitles":[{"url":"u","lang":"eng"},{"lang":"x"}]},
              {"description":"d","url":"http://x"},
              {"title":null,"description":"ignored"},
              "junk"
            ]}
            """)
        let list = Stream.list(in: body, addon: "Addon")
        #expect(list.count == 3)
        #expect(list[0].name == "Tor rent" && list[0].detail == "1080p · BluRay" && list[0].infoHash == "abc" && list[0].bingeGroup == "g")
        #expect(list[0].subtitles == [AddonSubtitle(id: "u", url: "u", lang: "eng", addon: "Addon")])
        #expect(!list[0].playable)
        #expect(list[1].name == "Addon" && list[1].detail == "d" && list[1].url == "http://x" && list[1].playable)
        // A title that is null is the title: the description is not asked.
        #expect(list[2].detail == "")
        #expect(Stream.list(in: nil, addon: "A").isEmpty)
        #expect(Stream.list(in: try json(#"{"streams":{}}"#), addon: "A").isEmpty)
    }

    @Test func timesGoRoundThroughTheIsoText() {
        #expect(isoOf(0) == "1970-01-01T00:00:00.000Z")
        #expect(isoOf(1_796_119_200_250) == "2026-12-01T10:00:00.250Z")
        #expect(isoOf(-1) == "1969-12-31T23:59:59.999Z")
        for ms in [0, 1, 951_782_400_000, 1_709_208_000_000, 4_102_444_800_123, -86_400_000_000] {
            #expect(isoMs(isoOf(ms)) == ms)
        }
        // With or without the milliseconds; anything else is no time at all.
        #expect(isoMs("2026-12-01T10:00:00Z") == 1_796_119_200_000)
        #expect(isoMs("2026-12-01T10:00:00.5Z") == 1_796_119_200_005)
        #expect(isoMs("2026-12-01") == 0)
        #expect(isoMs("") == 0)
        #expect(isoMs("2026-12-01T10:00:00+01:00") == 0)
        // Lenient as SimpleDateFormat is: out-of-range numbers carry over, text after the Z is ignored.
        #expect(isoMs("2026-12-01T25:00:00Z") == isoMs("2026-12-02T01:00:00Z"))
        #expect(isoMs("2026-12-01T10:00:00Z and more") == 1_796_119_200_000)
        #expect(isoMs("2027-02-30T00:00:00Z") == isoMs("2027-03-02T00:00:00Z"))
    }
}
