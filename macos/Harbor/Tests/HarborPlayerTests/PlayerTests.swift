import Foundation
import HarborKit
import Testing
@testable import HarborPlayer

// Real libmpv, no picture and no sound. The video is a five-minute HEVC episode with chapters
// "Cold open" (0–30 s), "Opening titles" (30–70 s) and "The harbour at night", and a .srt beside
// it. The committed fixture is tiny; HARBOR_TEST_VIDEO points the tests at a full-size copy.

private let video: String = {
    if let path = ProcessInfo.processInfo.environment["HARBOR_TEST_VIDEO"] { return path }
    return Bundle.module.url(forResource: "Test.Show.S01E02", withExtension: "mkv", subdirectory: "Fixtures")!.path
}()

private struct TimedOut: Error, CustomStringConvertible {
    let what: String
    var description: String { "timed out waiting for \(what)" }
}

/// Waits for mpv to report something; state changes only through its events.
@MainActor
private func until(_ what: String, seconds: Double = 5, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while !condition() {
        guard ContinuousClock.now < deadline else { throw TimedOut(what: what) }
        try await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
private func loaded(paused: Bool = true, start: Double? = nil) async throws -> Player {
    let player = Player(.headless)
    player.load(video, start: start, paused: paused)
    try await until("the file to load") { player.state.duration != nil && !player.state.loading && !player.state.tracks.isEmpty }
    return player
}

@MainActor
@Suite struct PlayerTests {
    @Test func everyStartOptionIsTaken() async throws {
        for configuration in [PlayerConfiguration.headless, PlayerConfiguration(video: .render, audio: true)] {
            let core = MPVCore(configuration) { _ in }
            _ = await core.string("idle-active")
            #expect(core.rejectedOptions == [])
            await core.shutdown()
        }
    }

    @Test func loadsTheFileWithItsLengthTracksAndChapters() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        let state = player.state

        #expect(abs(state.duration! - 300) < 1)
        #expect(state.path == video)
        #expect(state.error == nil && !state.ended)

        #expect(state.videoTracks.count == 1)
        #expect(state.audioTracks.map(\.lang) == ["eng"])
        let sub = try #require(state.subtitleTracks.first)
        #expect(state.subtitleTracks.count == 1)
        #expect(sub.external)
        #expect(sub.externalFilename?.hasSuffix("Test.Show.S01E02.srt") == true)
        // Harbor picks subtitles itself; none is on until it does.
        #expect(!sub.selected)

        #expect(state.chapters == [Chapter(0, "Cold open"), Chapter(30_000, "Opening titles"), Chapter(70_000, "The harbour at night")])
        // What the skip rules make of them: the opening titles are the intro.
        let skips = Chapters.toSegments(state.chapters, durationMs: state.durationMs!)
        #expect(skips.contains(SkipSegment(.intro, 30_000, 70_000)))
    }

    /// Asked before anything of it is heard: at the moment the file is loaded its tracks are the ones chosen.
    @Test func aFileStartsInTheTracksChosenForIt() async throws {
        var headless = PlayerConfiguration.headless
        headless.asksForTracks = true
        let player = Player(headless)
        defer { Task { await player.shutdown() } }
        let film = Bundle.module.url(forResource: "TwoLanguages", withExtension: "mkv", subdirectory: "Fixtures")!.path
        var asked: [[String?]] = []
        func on(_ kind: Track.Kind) -> [String?] { player.state.tracks.filter { $0.kind == kind && $0.selected }.map(\.lang) }
        player.state.startsWith = { tracks in
            asked.append(tracks.filter { $0.kind != .video && !$0.external }.map(\.lang))
            return StartTracks(audio: 2, text: 2)
        }
        player.load(film, start: nil, paused: true)
        try await until("the file to load") { player.state.started }
        #expect(asked == [["eng", "jpn", "eng", "spa"]])
        #expect(on(.audio) == ["jpn"] && on(.sub) == ["spa"])

        // The next file is asked about anew, and one nobody chooses for starts as it is, without subtitles.
        player.state.startsWith = { _ in nil }
        let files = player.state.files
        player.load(film, start: nil, paused: true)
        try await until("the file to load again") { player.state.files > files && player.state.started && on(.audio) == ["eng"] }
        #expect(on(.sub) == [])
    }

    @Test func aSoundDeviceThatIsGoneIsNotUsed() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        player.setAudioDevice("coreaudio/gone")
        #expect(await player.core.string("audio-device") == "auto")
        player.set("audio-device", "coreaudio/gone")
        player.setAudioDevice("auto")
        #expect(await player.core.string("audio-device") == "auto")
    }

    @Test func startsWhereAsked() async throws {
        let player = try await loaded(start: 42)
        defer { Task { await player.shutdown() } }
        #expect(abs(player.state.position - 42) < 0.1)
    }

    @Test func seekLandsOnTheTime() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        player.seek(to: 100)
        try await until("the seek") { abs(player.state.position - 100) < 0.05 && !player.state.seeking }
        player.seek(by: -25)
        try await until("the relative seek") { abs(player.state.position - 75) < 0.05 && !player.state.seeking }
        #expect(player.state.paused)
    }

    @Test func pausesAndResumes() async throws {
        let player = try await loaded(paused: false)
        defer { Task { await player.shutdown() } }
        let state = player.state
        try await until("playback to move") { state.position > 0.2 }
        #expect(!state.paused)

        player.pause()
        try await until("the pause") { state.paused }
        let held = state.position
        try await Task.sleep(for: .milliseconds(300))
        #expect(state.position == held)

        player.play()
        try await until("the resume") { !state.paused && state.position > held + 0.1 }
    }

    @Test func speedVolumeAndMuteComeBackFromMpv() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        player.setSpeed(1.5)
        player.setVolume(55)
        player.setMuted(true)
        try await until("the changes") { player.state.speed == 1.5 && player.state.volume == 55 && player.state.muted }
    }

    @Test func selectsTheSidecarSubtitleAndAddsAnother() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        let state = player.state
        let sidecar = try #require(state.subtitleTracks.first)

        player.select(.sub, number: sidecar.number)
        try await until("the subtitle to be picked") { state.subtitleTracks.first?.selected == true }

        player.addSubtitle(sidecar.externalFilename!, select: true, title: "Again", lang: "en")
        try await until("the added subtitle") { state.subtitleTracks.count == 2 }
        let added = try #require(state.subtitleTracks.last)
        #expect(added.title == "Again" && added.lang == "en" && added.selected)

        player.select(.sub, number: nil)
        try await until("subtitles off") { !state.subtitleTracks.contains(where: \.selected) }
    }

    /// Lines written for a film at half the rate come in half the time.
    @Test func aSubtitleReadAtAnotherRateMoves() async throws {
        let player = try await loaded()
        defer { Task { await player.shutdown() } }
        let film = try #require(await player.property("container-fps").flatMap(Double.init))
        func text(at s: Double) async throws -> String {
            player.seek(to: s)
            try await until("the seek") { abs(player.state.position - s) < 0.3 }
            try await Task.sleep(for: .milliseconds(200))
            return await player.property("sub-text") ?? ""
        }
        player.select(.sub, number: player.state.subtitleTracks[0].number)
        // The only line runs from 1 s to 290 s; read at half the film's rate it is over by 145 s.
        #expect(try await text(at: 200) != "")
        #expect(await player.write("sub-fps", String(film / 2)) == nil)
        #expect(try await text(at: 200) == "")
        #expect(try await text(at: 100) != "")
        #expect(await player.write("sub-fps", "0") == nil)
        #expect(try await text(at: 200) != "")
    }

    @Test func reportsTheEnd() async throws {
        let player = try await loaded(paused: false, start: 299.2)
        defer { Task { await player.shutdown() } }
        try await until("the end of the file") { player.state.ended }
        #expect(player.state.error == nil)
        // The last position stays readable for the watched point.
        #expect(player.state.position > 299)
    }

    @Test func reportsAFileThatCannotPlay() async throws {
        let player = Player(.headless)
        defer { Task { await player.shutdown() } }
        player.load("/nonexistent/Missing.mkv")
        try await until("the failure") { player.state.error != nil }
        #expect(!player.state.ended && !player.state.loading)
    }

    @Test func startsAtAShareOfTheWhole() async throws {
        let player = Player(.headless)
        defer { Task { await player.shutdown() } }
        player.load(video, start: 22, share: 0.5, paused: true)
        try await until("the file to load") { !player.state.loading && player.state.duration != nil && player.state.position > 1 }
        #expect(abs(player.state.position - 150) < 1)
    }

    @Test func aNewFileStartsFromAClearState() async throws {
        let player = try await loaded(paused: false, start: 299.2)
        defer { Task { await player.shutdown() } }
        try await until("the end") { player.state.ended }
        player.load(video, start: 10, paused: true)
        // Until mpv starts the new file the state still describes the old one.
        try await until("the second file to start") { !player.state.ended }
        try await until("the second load") { !player.state.loading && player.state.duration != nil && !player.state.chapters.isEmpty }
        #expect(!player.state.ended)
        #expect(abs(player.state.position - 10) < 0.1)
    }

    @Test func shutsDownMidPlay() async throws {
        let player = try await loaded(paused: false)
        try await until("playback to move") { player.state.position > 0.1 }

        let clock = ContinuousClock()
        let took = await clock.measure { await player.shutdown() }
        #expect(took < .seconds(2))
        #expect(player.state.closed)
        // Commands after the end do nothing and do not crash.
        player.seek(to: 5)
        player.play()
        #expect(await player.property("time-pos") == nil)
    }

    @Test func droppingThePlayerFreesMpv() async throws {
        weak var core: MPVCore?
        do {
            let player = try await loaded(paused: false)
            core = player.core
        }
        try await until("mpv to be freed") { core == nil }
    }

    @Test(.enabled(if: hasGraphics, "no graphics hardware")) func thePictureSideIsFreedWithMpv() async throws {
        // A GL context and render context with no window: freed before mpv, and nothing kept.
        weak var renderer: VideoRenderer?
        weak var core: MPVCore?
        do {
            let player = Player(PlayerConfiguration(video: .render, audio: false))
            renderer = player.renderer
            core = player.core
            #expect(player.videoLayer != nil)
            player.load(video, paused: true)
            try await until("the file to load") { player.state.duration != nil }
            #expect(player.renderer?.isAttached == true)
            await player.shutdown()
            #expect(player.renderer?.isAttached == false)
        }
        try await until("the renderer and mpv to be freed") { renderer == nil && core == nil }
    }
}
