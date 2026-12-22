import Foundation
import HarborKit
import HarborPlayer
import Testing
@testable import HarborUI

/// Timing by lines with a real mpv, no picture and no sound.
@MainActor
@Suite(.serialized) struct LinesSyncTests {
    private final class Desk: SyncPlayer {
        let player = Player(.headless)
        var syncFilm: SyncFilm?
    }

    private struct TimedOut: Error { let what: String }

    private func until(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<800 { if condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        throw TimedOut(what: what)
    }

    private static let cues = (0..<60).map { SubCue(start: 4 + Double($0) * 4, end: 6 + Double($0) * 4, text: "Line \($0) of the harbour") }

    private func open(_ go: (Desk, SyncSession, LinesSync, MemoryStore, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lines-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let film = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "HarborPlayerTests/Fixtures/Test.Show.S01E02.mkv").path
        let file = folder.appending(path: "film.srt"), desk = Desk(), store = MemoryStore()
        try SubtitleFile.written(Self.cues, as: .srt).write(to: file, atomically: true, encoding: .utf8)
        desk.syncFilm = SyncFilm(url: film, title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1", addon: "a", release: "Film.1080p")
        desk.player.load(film, start: 20, paused: true)
        try await until("the film") { desk.player.state.duration != nil && !desk.player.state.tracks.isEmpty && desk.player.state.position > 19 }
        desk.player.addSubtitle(file.path)
        try await until("the subtitle") { selected(desk)?.externalFilename == file.path }
        let sync = SyncSession(desk, app: nil), lines = LinesSync(sync, owner: desk, store: store, saved: folder.appending(path: "saved"))
        lines.open()
        try await until("its lines") { lines.stage == .ready }
        #expect(lines.cues == Self.cues)
        do { try await go(desk, sync, lines, store, folder) } catch { await desk.player.shutdown(); throw error }
        sync.close()
        await desk.player.shutdown()
    }

    private func selected(_ d: Desk) -> Track? { d.player.state.subtitleTracks.first(where: \.selected) }

    @Test func oneLineMovesTheWholeSubtitle() async throws {
        try await open { desk, _, lines, _, _ in
            #expect(lines.now == 4 && !lines.isDirty)
            // Line 7 is had at 32 s and heard now.
            lines.align(7)
            #expect(lines.now == 7 && lines.isDirty)
            #expect(abs(lines.delta + 12) < 0.1)
            #expect(abs(await desk.player.subtitleDelay() + 12) < 0.1)
            lines.nudge(by: 0.1)
            #expect(abs(await desk.player.subtitleDelay() + 11.9) < 0.1)
            lines.discard()
            #expect(!lines.isOpen)
            #expect(await desk.player.subtitleDelay() == 0)
        }
    }

    @Test func aSecondLineAlsoGivesTheRateAndIsShownAsAFile() async throws {
        try await open { desk, _, lines, _, _ in
            let own = selected(desk)!.number
            lines.align(4)
            desk.player.seek(to: 200)
            try await until("the place") { desk.player.state.position > 199 }
            // Two seconds late 180 s on.
            lines.align(48)
            try await until("the preview") { selected(desk)?.number != own }
            let made = try #require(selected(desk)?.externalFilename)
            let moved = SubtitleFile.cues(try String(contentsOfFile: made, encoding: .utf8), format: .srt)
            #expect(abs(moved[48].start - 200) < 0.1 && abs(moved[4].start - 20) < 0.1)
            #expect(abs(moved[26].start - Self.cues[26].start - 2) < 0.1)
            #expect(await desk.player.subtitleDelay() == 0)
            lines.discard()
            try await until("the film's subtitle") { selected(desk)?.number == own && desk.player.state.subtitleTracks.count == 2 }
            #expect(!FileManager.default.fileExists(atPath: made))
        }
    }

    @Test func oneSectionMovesByItselfAndIsKeptForTheFilm() async throws {
        try await open { desk, _, lines, store, folder in
            lines.toggleSection()
            lines.press(8); lines.press(6)
            #expect(lines.range == 6...8)
            lines.align(7)
            #expect(lines.parts.count == 1 && lines.range == nil)
            #expect(abs(lines.moved[7].start - 20) < 0.1 && lines.moved[9] == Self.cues[9])
            lines.save()
            try await until("the saving") { !lines.isOpen }
            #expect(!lines.failed)
            let choice = try #require(SubtitleMemory(store).get("tt1||")), file = try #require(SubtitleMemory.file(choice))
            #expect(file.hasPrefix(folder.path) && SubtitleMemory.applies(choice, to: desk.syncFilm?.streamKey))
            #expect(selected(desk)?.externalFilename == file && SyncSession.isMade(selected(desk)))
            let kept = SubtitleFile.cues(try String(contentsOfFile: file, encoding: .utf8), format: .srt)
            #expect(abs(try #require(kept.first { $0.text.hasPrefix("Line 7 ") }).start - 20) < 0.1)
        }
    }

    @Test func anotherSubtitlePickedMeanwhileStartsWithoutTheMove() async throws {
        try await open { desk, _, lines, _, _ in
            lines.align(7)
            desk.player.select(.sub, number: 1)
            try await until("the other subtitle") { selected(desk)?.number == 1 }
            lines.tick()
            #expect(!lines.isOpen)
            #expect(await desk.player.subtitleDelay() == 0)
        }
    }

    @Test func theArrowsStartWhereTheFilmIs() async throws {
        try await open { desk, _, lines, _, _ in
            desk.player.seek(to: 26.5)
            try await until("the place") { desk.player.state.position > 26 }
            lines.tick()
            #expect(lines.now == nil)
            lines.move(1)
            #expect(lines.lit == 5)
            lines.move(-1)
            #expect(lines.lit == 4)
            lines.query = "line 33"
            #expect(lines.lit == 33 && !lines.following)
        }
    }
}
