import AVFoundation
import Foundation
import HarborEngine
@testable import HarborKit
import Synchronization
import Testing
@testable import HarborPhone

/// What the Storage and Data usage pages reckon by themselves.
@MainActor
struct UsagePageRules {
    @Test func theRingsPartsMoveTogether() {
        var a = Many([0.25, 0.75])
        #expect(a + .zero == a && .zero + a == a && a - a == Many([0, 0]))
        a.scale(by: 2)
        #expect(a == Many([0.5, 1.5]) && a.magnitudeSquared == 2.5)
    }

    @Test func aLimitSetElsewhereStaysAmongThoseOffered() {
        #expect(StoragePage.limits(with: nil) == [nil, 5, 10, 20, 50, 100, 200])
        #expect(StoragePage.limits(with: 30) == [nil, 5, 10, 20, 30, 50, 100, 200])
        #expect(UsagePage.limits(with: 5) == [nil, 1, 2, 5, 10, 20, 50, 100])
    }

    @Test func nothingStandsUnderANameWhereThereIsNothingToSay() {
        #expect(DownloadWords.under([nil, ""]) == nil)
        #expect(DownloadWords.under(["1080p", nil]) == DownloadWords.joined(["1080p"]))
        #expect(DownloadWords.gigabytes(5) == DownloadWords.size(5_000_000_000))
    }

    /// Search leads to rows that are there under those very names.
    @Test func everyRowSearchKnowsIsFound() {
        for (page, label) in [("storage", "Delete what I've watched"), ("storage", "Delete by itself after watching"), ("storage", "Limit for all downloads"), ("storage", "Use mobile data"),
                              ("usage", "Mobile data limit"), ("usage", "Mobile data"), ("usage", "Wi-Fi")] {
            #expect(SettingsCatalog.page(page)?.tabs.flatMap(\.sections).flatMap(\.rows).contains { $0.id == SettingsCatalog.place(page, label) } == true, "\(label)")
        }
    }
}

extension Households {
    /// The month's limit for mobile data, as the app around it keeps to it.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    final class MobileLimitTests {
        private let house = Household()
        private let meter = Meter(home: true)
        private var players: [PlayerModel] = []

        private func harbor(on p: Profile) async throws -> (AppModel, Loopback) {
            let web = try await house.serve(), app = try await house.app(web, on: p)
            app.extras.usage.leave()
            app.extras.usage = UsageDesk(app: app, meter: meter, file: FileManager.default.temporaryDirectory.appending(path: "usage-\(UUID().uuidString).json"))
            return (app, web)
        }

        /// So much has come over the mobile network, of a limit of one gigabyte.
        private func used(_ bytes: Int64, _ app: AppModel, then: MobileLimit.Then = .ask) async {
            app.extras.usage.limit = MobileLimit(gigabytes: 1, then: then)
            meter.add(.film, received: bytes, mobile: true)
            await app.extras.usage.gather()
        }

        private func film(_ app: AppModel, at sec: Int = 20, saved: Bool = false) throws -> PlayerModel {
            let file = try AwayAndBackTests.file(seconds: 300)
            var s = AddonStream(addonId: "test", addonName: "Test")
            s.url = file; s.title = "Film 1080p"
            var r = PlaybackRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: "tt1", source: StreamParser.parse(s), startMs: sec * 1000)
            if saved { r.source = nil; r.url = file }
            let m = PlayerModel(request: r, app: app)
            players.append(m)
            m.start()
            return m
        }

        @Test func aFilmIsAskedForBeforeAnythingOfItComes() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            meter.mobile = true
            await used(1_000_000_000, app)
            let m = try film(app)
            #expect(m.prompt == .mobile && m.opened == nil && m.state.files == 0)
            try await Task.sleep(for: .milliseconds(700))
            #expect(m.prompt == .mobile && m.opened == nil && m.failure == nil)
            m.answer(true)
            try await house.until { m.state.started && m.state.position >= 20 }
            #expect(m.prompt == nil && !m.state.paused)
            // Said once, it holds for as long as the player is open.
            m.reload()
            #expect(m.prompt == nil)
            m.close()
            // And no is no.
            let other = try film(app)
            other.answer(false)
            #expect(other.closed)
        }

        @Test func whatWasToBeAskedBesidesComesAfterwards() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            app.change("resumePrompt", true)
            meter.mobile = true
            await used(1_000_000_000, app)
            let m = try film(app, at: 60)
            #expect(m.prompt == .mobile)
            m.answer(true)
            #expect(m.prompt == .resume(60_000))
            m.close()
        }

        @Test func onWiFiSavedOrWithSmallerSourcesNobodyIsAsked() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            await used(1_000_000_000, app)
            let wifi = try film(app)
            #expect(wifi.prompt == nil && wifi.opened != nil)
            wifi.close()
            meter.mobile = true
            let saved = try film(app, saved: true)
            #expect(saved.prompt == nil && saved.opened != nil)
            saved.close()
            app.extras.usage.limit.then = .smaller
            let smaller = try film(app)
            #expect(smaller.prompt == nil && smaller.opened != nil)
            smaller.close()
            let ask = SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"), auto = AutoPick(last: true, season: true, best: true)
            #expect(app.choice(ask, auto, nil).smaller)
            meter.mobile = false
            #expect(!app.choice(ask, auto, nil).smaller)
        }

        @Test func fromWiFiToMobileInTheMiddleItIsAskedWhereItWas() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            await used(1_000_000_000, app)
            let m = try film(app)
            try await house.until { m.state.started && m.state.position >= 21 }
            meter.mobile = true
            try await house.until { m.prompt == .mobile }
            #expect(m.opened == nil)
            // Wi-Fi is back: nothing is left to ask, and it goes on by itself.
            meter.mobile = false
            try await house.until { m.prompt == nil && m.current && m.state.started && !m.state.paused }
            #expect(m.state.position >= 20)
            m.close()
        }

        @Test func aFilmThatReachesTheLimitIsSeenToItsEnd() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            meter.mobile = true
            await used(900_000_000, app)
            let m = try film(app)
            #expect(m.prompt == nil)
            try await house.until { m.state.started && m.state.position >= 20 }
            await used(200_000_000, app)
            #expect(app.extras.usage.stops == .ask)
            try await Task.sleep(for: .milliseconds(700))
            #expect(m.prompt == nil && m.opened != nil)
            // Loaded once more, it is still the same film.
            m.reload()
            #expect(m.prompt == nil)
            m.close()
        }

        @Test func itIsSaidOnceAndNotToAChild() async throws {
            let (app, web) = try await harbor(on: house.child)
            defer { _ = web }
            meter.mobile = true
            await used(850_000_000, app)
            MobileNews.tell(app, player: nil)
            #expect(app.saying == nil)
            app.enter(house.me)
            try await house.until { app.phase == .main && app.active == house.me && app.libraryIsOurs && !app.homeLoading }
            app.saying = nil
            MobileNews.tell(app, player: nil)
            #expect(app.saying?.text == "You have used \(DownloadWords.size(850_000_000)) of \(DownloadWords.size(1_000_000_000)) mobile data this month.")
            app.saying = nil
            MobileNews.tell(app, player: nil)
            #expect(app.saying == nil)
            await used(200_000_000, app, then: .smaller)
            MobileNews.tell(app, player: nil)
            #expect(app.saying?.text == "Your mobile data limit is reached\nHarbor picks smaller sources until next month.")
        }

        @Test func aChildHasNeitherPageNorAWayToOne() async throws {
            let (app, web) = try await harbor(on: house.me)
            defer { _ = web }
            func pages() -> Set<String> { Set(SettingsCatalog.hits(app).map(\.page.id)) }
            #expect(pages().isSuperset(of: ["storage", "usage"]))
            for (words, page) in [("data usage", "usage"), ("mobile data", "usage"), ("Wi-Fi", "usage"), ("storage", "storage"), ("delete watched", "storage"), ("downloads limit", "storage")] {
                let hits = SettingsCatalog.hits(app)
                #expect(SettingsCatalog.search(hits).matches(words).contains { hits[$0].page.id == page }, "\(words)")
            }
            let all: [Stop] = [.page("storage"), .page("usage"), .savedAll, .saved("tt1"), .usedMost(.month)]
            #expect(all.allSatisfy { !$0.hidden(app) })
            app.enter(house.child)
            try await house.until { app.phase == .main && app.active == house.child }
            #expect(all.allSatisfy { $0.hidden(app) } && pages().isDisjoint(with: ["storage", "usage"]))
        }

        // MARK: Downloads

        /// The app was closed at 400 of 1,000 bytes, and the system brought the rest.
        @Test func whatCameWhileTheAppWasClosedIsCountedOnce() async throws {
            let (app, web) = try await harbor(on: house.me), folder = FileManager.default.temporaryDirectory.appending(path: "closed-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { _ = web }
            let place = DownloadPlace(folder: folder)
            place.make()
            var s = AddonStream(addonId: "a", addonName: "Ember"); s.url = "https://films.test/a.mkv"
            var d = DownloadItem(id: "d", titleId: "tt5", type: "movie", name: "Saved", videoId: "tt5", source: DownloadSource(s), path: folder.appending(path: "a.mkv").path, startedAt: 1)
            d.owner = house.me.syncId; d.savedBy = house.me.syncId; d.status = .downloading; d.received = 400
            place.keep([d])
            try Data(count: 1_000).write(to: d.file)
            // By now the phone is out of the house. Without leave for mobile data it was Wi-Fi all the same.
            meter.mobile = true
            for _ in 0..<2 {
                let f = PhoneFetcher(folder, way: { .mobile }) { _ in .ephemeral }
                let center = DownloadCenter(extras: app.extras, host: DownloadHost(extras: app.extras, place: DownloadPlace(folder: folder), fetcher: f, net: DownloadNet(.mobile)))
                app.extras.downloads = center
                center.follow(app)
                try await house.until { center["d"]?.status == .done && !center.isRunning("d") }
                await app.extras.usage.gather()
                let sum = app.extras.usage.sum(.today)
                #expect(sum.kinds == [.download: 600] && sum.wifi == 600 && sum.mobile == 0)
                await center.leave()
            }
        }
    }
}

/// A trailer comes to the system's own player, which tells how much it was.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct TrailerCountTests {
    private static let made = Task { try await make() }
    private static func pieces() async throws -> [Data] { try await made.value }

    /// A few seconds of noise, in pieces as a trailer comes.
    private static func make() async throws -> [Data] {
        final class Out: NSObject, AVAssetWriterDelegate, Sendable {
            let all = Mutex<[Data]>([])
            func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData d: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) { all.withLock { $0.append(d) } }
        }
        let out = Out(), w = AVAssetWriter(contentType: .mpeg4Movie)
        w.outputFileTypeProfile = .mpeg4AppleHLS
        w.preferredOutputSegmentInterval = CMTime(value: 2, timescale: 1)
        w.initialSegmentStartTime = .zero
        w.delegate = out
        let track = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        w.add(track)
        #expect(w.startWriting())
        w.startSession(atSourceTime: .zero)
        for n in 0..<100 {
            while !track.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var b: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(frames.pixelBufferPool), &b)
            let buffer = try #require(b)
            CVPixelBufferLockBaseAddress(buffer, [])
            // Noise, so that the pieces have a size.
            arc4random_buf(CVPixelBufferGetBaseAddress(buffer)!, CVPixelBufferGetDataSize(buffer))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            frames.append(buffer, withPresentationTime: CMTime(value: Int64(n), timescale: 25))
        }
        track.markAsFinished()
        await w.finishWriting()
        return out.all.withLock(\.self)
    }

    private static func serve(_ pieces: [Data], _ sent: Locked<Int64>) async throws -> Loopback {
        let list = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:3\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-MAP:URI=\"0.mp4\"\n" + pieces.indices.dropFirst().map { "#EXTINF:2.0,\n\($0).mp4\n" }.joined() + "#EXT-X-ENDLIST\n"
        return try await Loopback { r in
            if r.path.hasSuffix(".m3u8") { return .text(list, type: "application/vnd.apple.mpegurl") }
            guard let n = r.path.wholeMatch(of: /\/(\d+)\.mp4/).flatMap({ Int($0.1) }), pieces.indices.contains(n) else { return .text("", status: 404) }
            let out = Loopback.Response.video(pieces[n], r)
            sent.withLock { $0 += Int64(out.body.count) }
            return out
        }
    }

    @Test func itIsCountedOnceAlsoWhereAnotherTakesItsPlace() async throws {
        let sent = Locked<Int64>(0), web = try await Self.serve(try await Self.pieces(), sent), meter = Meter(home: true)
        let url = try #require(URL(string: web.origin + "/a.m3u8"))
        var player: AVPlayer? = AVPlayer(playerItem: AVPlayerItem(url: url))
        player?.isMuted = true
        let counts = TrailerCount.follow(try #require(player), meter: meter, every: .milliseconds(100))
        /// Till all of it is there. Whether the simulator also shows it is not what is asked here.
        func comes() async throws {
            let before = sent.withLock(\.self)
            player?.play()
            var last: Int64 = -1, still = 0
            for _ in 0..<400 where still < 10 {
                try await Task.sleep(for: .milliseconds(100))
                let now = sent.withLock(\.self)
                still = now == last && now - before > 100_000 ? still + 1 : 0
                last = now
            }
            #expect(still == 10 && player?.currentItem?.status != .failed)
        }
        try await comes()
        player?.replaceCurrentItem(with: AVPlayerItem(url: url))
        try await comes()
        player?.pause(); player?.replaceCurrentItem(with: nil)
        player = nil
        await counts.value
        let got = meter.take(), sum = got.reduce(Int64(0)) { $0 + $1.use.received }, real = sent.withLock(\.self)
        #expect(got.allSatisfy { $0.use.kind == .trailer && $0.named == nil })
        #expect(real > 100_000 && Double(sum) > Double(real) * 0.9 && Double(sum) < Double(real) * 1.1, "counted \(sum) of \(real)")
    }

    @Test func whatIsAtHomeCostsNothing() async throws {
        let sent = Locked<Int64>(0), web = try await Self.serve(try await Self.pieces(), sent), meter = Meter()
        let player = AVPlayer(playerItem: AVPlayerItem(url: try #require(URL(string: web.origin + "/a.m3u8"))))
        player.isMuted = true
        var count = TrailerCount.Count(meter: meter)
        count.look(at: player.currentItem)
        player.play()
        for _ in 0..<400 where (player.currentItem?.accessLog()?.events ?? []).allSatisfy({ $0.numberOfBytesTransferred <= 0 }) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(player.currentItem?.accessLog()?.events.contains { $0.numberOfBytesTransferred > 0 } == true)
        count.look(at: nil)
        #expect(sent.withLock { $0 > 0 } && meter.take().isEmpty)
    }
}
