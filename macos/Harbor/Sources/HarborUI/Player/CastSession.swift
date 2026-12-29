import Foundation
import HarborEngine
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The film on a television, or its sound on a speaker, while this player is open
/// (use-cast-session.ts, video-audio-cast.ts). On a television the film here rests and every
/// control goes to the receiver; with a speaker the picture runs here, silent.
@MainActor
@Observable
final class CastSession {
    enum Phase: Equatable { case none, connecting, on, speaker(Speaker) }
    enum Speaker: Equatable { case connecting, playing, paused, stopping, failed }

    /// The card that says how to make it work.
    struct Help: Equatable {
        var title: String
        var message: String
        var steps: [String]
        var device: String
    }

    private(set) var phase = Phase.none
    private(set) var device: Casting.Device?
    private(set) var playing = true
    private(set) var position = 0.0
    private(set) var converting = false
    /// Subtitles are drawn into the picture the television gets.
    var burnsIn = true
    /// Not every ffmpeg can: Homebrew's comes without libass, and a film sent through a filter it
    /// does not have never arrives.
    private(set) var canBurnIn = true
    /// What a speaker did not do.
    private(set) var trouble: String?
    var help: Help?

    private(set) var devices: [Casting.Device]?
    private(set) var scanning = false

    @ObservationIgnored private unowned let model: PlayerModel
    /// Counts up whenever what was going on no longer counts.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var skips = 0
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var tail: Task<Void, Never>?
    /// The television the next film goes to as well.
    @ObservationIgnored private var following: Casting.Device?
    /// The film would run by now if it were not waiting for its television.
    @ObservationIgnored private var resumes = false
    /// Another source that the television plays better.
    @ObservationIgnored private var swapped: OpenedSource?
    /// The start, or the last seek, that the receiver has not confirmed yet.
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var kept: (muted: Bool, speed: Double, running: Bool)?
    @ObservationIgnored private var receiverMayPlay = false

    init(model: PlayerModel) { self.model = model }

    /// The film is on a television and not here.
    var onScreen: Bool { phase == .on }
    var active: Bool { phase != .none }
    var onSpeaker: Bool { if case .speaker = phase { true } else { false } }
    /// The next film waits here until its television has it.
    var follows: Bool { following != nil }

    private var casting: Casting? { model.appModel?.extras.engine()?.casting }

    // MARK: Devices

    /// Whether the ffmpeg the engine takes (locate_ffmpeg) has the filter for it; asked once.
    private static func drawsSubtitles() async -> Bool {
        if let known = drawsKnown { return known }
        let own = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "ffmpeg").path
        let tool = [own, "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg"].compactMap(\.self).first(where: FileManager.default.isExecutableFile)
        guard let tool else { return true }
        let has = await Task.detached {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = ["-hide_banner", "-filters"]
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return true }
            return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains(" subtitles ")
        }.value
        drawsKnown = has
        return has
    }

    private static var drawsKnown: Bool?

    func look(again: Bool = false) {
        Task { canBurnIn = await Self.drawsSubtitles() }
        guard again || devices == nil, !scanning else { return }
        scanning = true
        if again { devices = nil }
        scan = Task {
            let found = await find()
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { devices = found; scanning = false }
        }
    }

    /// Test runs never look around the network; they are given their devices.
    private func find() async -> [Casting.Device] {
        let environment = model.appModel?.environment ?? [:]
        if environment["HARBOR_DEV_ISOLATED"] != nil {
            try? await Task.sleep(for: .seconds(1))
            return environment["HARBOR_DEV_CAST"].flatMap { try? JSONDecoder().decode([Casting.Device].self, from: Data($0.utf8)) } ?? []
        }
        return (try? await casting?.discover()) ?? []
    }

    func pick(_ d: Casting.Device) {
        model.tools.closePanel()
        guard d.audioOnly else { queue { await self.send(to: d) }; return }
        let embedded = model.state.audioTracks.filter { !$0.external }, now = model.state.audioTracks.first(where: \.selected)
        if now?.external == true || (now == nil && embedded.count > 1) { return say("video.cast.trackUnavailable") }
        if model.request.isLive { return say("video.cast.liveUnsupported") }
        if d.kind != .dlna { return say(d.kind == .airplay ? "video.cast.airplay" : "video.cast.protocol") }
        let track = now.flatMap { t in embedded.firstIndex { $0.number == t.number } }
        queue { await self.startSpeaker(d, track: track) }
    }

    private func say(_ key: String) { model.tools.tell(tr(key), for: 8) }

    /// One order after another, as they were given.
    private func queue(_ work: @escaping @MainActor () async -> Void) {
        let before = tail
        tail = Task { await before?.value; await work() }
    }

    // MARK: Television

    private struct Stop: Error { var help: Help }

    private func send(to d: Casting.Device) async {
        guard let casting else { return }
        await letGo()
        turn += 1
        let mine = turn, start = model.request.isLive ? 0 : model.state.position, ran = !model.state.paused || resumes
        resumes = false
        withAnimation(Motion.screen) { device = d; phase = .connecting; playing = true; help = nil }
        model.player.pause()
        do {
            let media = try await media(for: d, start: start)
            guard mine == turn else { return }
            try await casting.load(media, on: d)
            guard mine == turn else { return }
            position = start
            target = start > 1 ? start : nil
            believe()
            withAnimation(Motion.screen) { phase = .on }
            log.info("casting to a \(d.kind.rawValue, privacy: .public)")
            watch(mine)
        } catch {
            guard mine == turn else { return }
            try? await casting.stop()
            forget()
            if let stop = error as? Stop { withAnimation(Motion.quick) { help = stop.help }; return }
            let e = error as? EngineError
            log.warning("cast refused: \(e?.code ?? "unknown", privacy: .public)")
            if let known = CastHelp.about("\(e?.code ?? "") \(error.localizedDescription)", kind: d.kind.rawValue) {
                withAnimation(Motion.quick) { help = Help(title: tr(known.title), message: tr(known.message), steps: known.steps.map { tr($0) }, device: d.name) }
            } else {
                model.tools.tell(tr("Could not cast to {deviceName}.", ["deviceName": d.name]), for: 8)
                if ran { model.player.play() }
            }
        }
    }

    /// The film as the receiver can take it: as it is, from another source, or by way of ffmpeg.
    private func media(for d: Casting.Device, start: Double) async throws -> Casting.Media {
        let r = model.request, live = r.isLive
        guard let casting, var source = model.opened else { throw EngineError.notBuilt }
        let caps = CastCaps.of(kind: d.kind.rawValue, name: d.name, model: d.model)
        let name = r.source.map(CastFit.name) ?? r.fileName
        let reasons = CastFit.reasons(name, height: model.state.sourceHeight, on: caps)
        canBurnIn = await Self.drawsSubtitles()
        let subtitle = burnsIn && canBurnIn ? subtitle : nil
        var convert = live || subtitle != nil
        if !reasons.isEmpty {
            let others = await model.sourceList.all(for: model.sourcesRequest)
            if let other = CastFit.best(others, on: caps), let opened = await open(other) {
                source = opened
                swapped = opened
            } else if (try? await casting.canConvert()) == true {
                convert = true
            } else {
                let why = reasons.map { tr($0.words.key, $0.words.values) }.joined(separator: ", ")
                let known = CastHelp.converter(message: "")
                throw Stop(help: Help(title: tr(known.title),
                    message: !others.isEmpty ? tr("{deviceLabel} can't play this stream ({reasons}) and none of the {count} available alternatives match its capabilities.", ["deviceLabel": caps.label, "reasons": why, "count": others.count])
                        : tr("{deviceLabel} can't decode this stream natively ({reasons}). Harbor uses ffmpeg to convert it into a format your TV understands.", ["deviceLabel": caps.label, "reasons": why]),
                    steps: known.steps.map { tr($0) }, device: d.name))
            }
        } else if CastFit.needsRepacking(source.url, kind: d.kind.rawValue), (try? await casting.canConvert()) == true {
            convert = true
        }
        var media = Casting.Media(source.url, title: title)
        media.headers = live && source.headers.isEmpty ? ["user-agent": "VLC/3.0.20 LibVLC/3.0.20"] : source.headers
        media.poster = r.title.poster
        media.start = start
        media.transcode = convert
        media.contentType = convert ? "application/x-mpegURL" : CastFit.contentType(source.url, name: r.fileName)
        if convert {
            var profile = TranscodeProfile()
            profile.maxVideoKbps = 5000
            media.profile = profile
            media.subtitle = subtitle
            media.subtitleStyle = subtitleStyle
        }
        converting = convert
        return media
    }

    private func open(_ s: ScoredStream) async -> OpenedSource? {
        let r = model.request
        return try? await model.appModel?.extras.opener.open(PlaybackRequest(title: r.title, meta: r.meta, videoId: r.videoId, source: s.parsed, startMs: nil), attempt: .first)
    }

    private var title: String {
        let r = model.request
        return r.episode.map { "\(r.title.name) · \(tr("S{s} E{e}", ["s": $0.season, "e": $0.episode])) · \($0.label)" } ?? r.title.name
    }

    var hasSubtitle: Bool { model.state.subtitleTracks.contains(where: \.selected) }

    private var subtitle: Casting.Subtitle? {
        let all = model.state.subtitleTracks
        guard let on = all.first(where: \.selected) else { return nil }
        if on.external {
            guard let file = on.externalFilename else { return nil }
            let text = "\(on.codec ?? "") \(file)".lowercased()
            return .file(file, format: text.contains("ass") || text.contains("ssa") ? "ass" : text.contains("vtt") ? "vtt" : "srt")
        }
        return all.filter { !$0.external }.firstIndex { $0.number == on.number }.map { .embedded($0) }
    }

    private var subtitleStyle: Casting.SubtitleStyle {
        var style = Casting.SubtitleStyle()
        let look = model.subtitleLook
        style.fontSize = Int(look.size)
        style.color = look.color
        style.borderColor = look.borderColor
        style.borderSize = Int(look.borderSize.rounded())
        style.bottomMargin = Int(look.marginY.rounded())
        style.alignment = .init(rawValue: look.alignX) ?? .center
        return style
    }

    /// The receiver says once a second where it is.
    private func watch(_ mine: Int) {
        polling?.cancel()
        polling = Task { [weak self] in
            var silent = 0, ran = false
            while !Task.isCancelled {
                guard let self, mine == turn, let casting else { return }
                let status = try? await casting.status()
                guard mine == turn, !Task.isCancelled else { return }
                silent = status == nil ? silent + 1 : 0
                if silent >= 8 { return lost() }
                if let status {
                    switch status.state {
                    case .playing, .buffering: ran = true; if !playing { playing = true }
                    case .paused: ran = true; if playing { playing = false }
                    case .idle where ran && target == nil: return finished()
                    default: break
                    }
                    // Still loading, it may already name the place, or the one it is leaving.
                    if let t = target, status.state == .playing || status.state == .paused, abs(status.position - t) <= 8 { target = nil }
                    if target == nil, status.position > 0 { position = status.position }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The television stopped by itself: at the film's end what follows goes there too, else the
    /// film is back here where it was left.
    private func finished() {
        if let d = model.state.duration, position > d - max(20, d * 0.03) {
            position = d
            model.save()
            if model.hasNext, model.appModel?.autoPlayNext ?? true { return model.playNext() }
        }
        comeBack()
    }

    private func lost() {
        log.notice("the receiver went away")
        model.tools.tell(tr("{deviceName} stopped answering.", ["deviceName": device?.name ?? ""]), for: 6)
        comeBack()
    }

    /// Off the television and on here, resting where it was.
    func comeBack() {
        queue {
            let at = self.phase == .on ? self.position : nil
            await self.letGo()
            if let at, at > 1 { self.model.player.seek(to: at) }
        }
    }

    // MARK: Orders

    func toggle() { playing ? rest() : run() }

    func run() {
        if onSpeaker { return queue { await self.speakerRuns() } }
        guard onScreen else { return }
        playing = true
        order { try await $0.play() }
    }

    func rest() {
        if onSpeaker { return queue { await self.speakerRests() } }
        guard onScreen else { return }
        playing = false
        order { try await $0.pause() }
    }

    func go(to seconds: Double) {
        let to = max(0, seconds)
        if onSpeaker { return queue { await self.speakerGoes(to: to) } }
        guard onScreen else { return }
        position = to
        target = to
        // Of several quick steps only the last is sent: each may start a new conversion.
        skips += 1
        let mine = turn, skip = skips
        order {
            if self.converting { try? await Task.sleep(for: .milliseconds(400)) }
            guard mine == self.turn, skip == self.skips else { return }
            try await $0.seek(to: to)
        }
        queue { if mine == self.turn, skip == self.skips { self.believe() } }
    }

    /// A receiver that never says it is there is believed after a moment, a longer one while a conversion begins.
    private func believe() {
        let mine = turn, skip = skips
        Task { try? await Task.sleep(for: .seconds(converting ? 25 : 6)); if mine == turn, skip == skips { target = nil } }
    }

    private func order(_ work: @escaping @MainActor (Casting) async throws -> Void) {
        let mine = turn
        queue {
            guard mine == self.turn, let casting = self.casting else { return }
            do { try await work(casting) } catch {
                guard mine == self.turn else { return }
                self.model.tools.tell(tr("{deviceName} stopped answering.", ["deviceName": self.device?.name ?? ""]), for: 5)
            }
        }
    }

    // MARK: Speaker

    private func startSpeaker(_ d: Casting.Device, track: Int?) async {
        guard let casting, let source = model.opened else { return say("video.cast.noPlayer") }
        await letGo()
        turn += 1
        let mine = turn, s = model.state
        kept = (s.muted, s.speed, !s.paused)
        withAnimation(Motion.quick) { device = d; phase = .speaker(.connecting); trouble = nil }
        model.player.pause()
        var media = Casting.Media(source.url, title: title)
        media.headers = source.headers
        media.contentType = CastFit.contentType(source.url, name: model.request.fileName)
        media.start = s.position
        media.soundOnly = true
        media.audioTrack = track
        media.paused = true
        do {
            receiverMayPlay = true
            try await casting.load(media, on: d)
            guard mine == turn else { return }
            let status = try await confirmed()
            if status.state == .playing { try await casting.pause() }
            try await silence()
            guard mine == turn else { return }
            model.player.setSpeed(1)
            model.player.seek(to: status.position)
            if kept?.running == true { try await casting.play(); model.player.play() }
            withAnimation(Motion.quick) { phase = .speaker(kept?.running == true ? .playing : .paused) }
            watchSpeaker(mine)
        } catch {
            guard mine == turn else { return }
            // It may have reached the speaker all the same: nothing sounds here until that is off.
            do {
                try await casting.stop()
                release(resume: true)
                say((error as? Trouble)?.key ?? "video.cast.loadFailed")
            } catch { fail("video.cast.controlFailed") }
        }
    }

    private struct Trouble: Error { var key: String }

    private func confirmed() async throws -> Casting.Status {
        guard let s = try await casting?.status(), s.connected else { throw Trouble(key: "video.cast.disconnected") }
        guard s.position.isFinite, s.position >= 0, s.state == .playing || s.state == .paused else { throw Trouble(key: "video.cast.notReady") }
        return s
    }

    /// Both would be heard otherwise.
    private func silence() async throws {
        model.player.setMuted(true)
        for _ in 0..<100 {
            if model.state.muted { return }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw Trouble(key: "video.cast.muteFailed")
    }

    private func fail(_ key: String) {
        model.player.pause()
        withAnimation(Motion.quick) { trouble = key; if onSpeaker { phase = .speaker(.failed) } }
    }

    private func speaker(_ work: () async throws -> Void) async {
        guard onSpeaker, phase != .speaker(.failed) else { return }
        do { try await work() } catch { fail((error as? Trouble)?.key ?? "video.cast.controlFailed") }
    }

    private func speakerRuns() async {
        await speaker {
            try await silence()
            let s = try await casting?.status()
            guard let s, s.connected else { throw Trouble(key: "video.cast.disconnected") }
            model.player.seek(to: s.position)
            try await casting?.play()
            model.player.play()
            phase = .speaker(.playing)
            trouble = nil
        }
    }

    private func speakerRests() async {
        await speaker {
            model.player.pause()
            try await casting?.pause()
            phase = .speaker(.paused)
            trouble = nil
        }
    }

    private func speakerGoes(to: Double) async {
        let ran = phase == .speaker(.playing)
        await speaker {
            model.player.pause()
            try await casting?.pause()
            try await casting?.seek(to: to)
            let s = try await confirmed()
            model.player.seek(to: s.position)
            if ran { try await casting?.play(); model.player.play() }
            phase = .speaker(ran ? .playing : .paused)
            trouble = nil
        }
    }

    private func watchSpeaker(_ mine: Int) {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, mine == turn, !Task.isCancelled else { return }
                queue { if mine == self.turn { await self.compare() } }
                await tail?.value
            }
        }
    }

    /// The speaker leads: the picture follows its pauses, and its place once they are far apart.
    private func compare() async {
        guard phase == .speaker(.playing) || phase == .speaker(.paused) else { return }
        await speaker {
            if model.state.ended { try await casting?.pause(); phase = .speaker(.paused); return }
            guard let s = try await casting?.status(), s.connected else { throw Trouble(key: "video.cast.disconnected") }
            switch s.state {
            case .paused, .idle:
                model.player.pause()
                phase = .speaker(.paused)
            case .playing where model.state.buffering:
                try await casting?.pause()
                model.player.pause()
                phase = .speaker(.paused)
                trouble = "video.cast.buffering"
            case .playing:
                if abs(s.position - model.state.position) > 2 { model.player.seek(to: s.position) }
                if model.state.paused { model.player.play() }
                phase = .speaker(.playing)
            default: model.player.pause()
            }
        }
    }

    /// The film's sound is on the speaker, which has its own volume; says so and keeps the player as it is.
    func holdsSound(_ what: String) -> Bool {
        guard onSpeaker else { return false }
        model.tools.tell(tr(what), for: 4)
        return true
    }

    // MARK: The end of it

    /// Stops the receiver, whichever it is. The film here stays as it is, or goes on when the
    /// sound comes back to it.
    private func letGo(resume: Bool = false) async {
        guard active, let casting else { return }
        turn += 1
        polling?.cancel()
        if onSpeaker {
            model.player.pause()
            withAnimation(Motion.quick) { phase = .speaker(.stopping) }
            do {
                if receiverMayPlay { try await casting.stop() }
                release(resume: resume)
            } catch { fail("video.cast.controlFailed") }
            return
        }
        try? await casting.stop()
        forget()
    }

    private func release(resume: Bool) {
        if let kept {
            model.player.setSpeed(kept.speed)
            model.player.setMuted(kept.muted)
            if resume, kept.running { model.player.play() }
        }
        forget()
    }

    private func forget() {
        polling?.cancel()
        kept = nil
        receiverMayPlay = false
        target = nil
        if let s = swapped { model.appModel?.extras.opener.release(s); swapped = nil }
        withAnimation(Motion.screen) { phase = .none; device = nil; converting = false; trouble = nil }
    }

    /// The sound comes back to this Mac, and the film goes on if it was running.
    func returnSound() {
        model.tools.closePanel()
        kept?.running = phase == .speaker(.playing)
        queue { await self.letGo(resume: true) }
    }

    func stopSpeaker() {
        model.tools.closePanel()
        queue { await self.letGo() }
    }

    /// Another film starts: a television gets that one too, a speaker is let go.
    func anotherFilm() {
        guard active || follows, let d = device ?? following else { return }
        if d.audioOnly { stopSpeaker(); return }
        following = d
        queue { await self.letGo() }
    }

    /// From the player's tick: the film that was waited for is here.
    func tick() {
        guard let d = following, model.current, model.state.started else { return }
        following = nil
        resumes = true
        queue { await self.send(to: d) }
    }

    /// The player closes.
    func end() async {
        following = nil
        scan?.cancel()
        turn += 1
        let was = active
        polling?.cancel()
        if was { try? await casting?.stop() }
        if let s = swapped { model.appModel?.extras.opener.release(s); swapped = nil }
        phase = .none
    }
}

extension PlayerModel {
    /// Not for children: what plays on a television nobody here can see.
    var canCast: Bool { Engine.isBuilt && !kid }
    var casting: Bool { cast.active }

    func closeCastHelp() {
        tools.set { cast.help = nil }
        if !cast.active { player.play() }
    }
}
