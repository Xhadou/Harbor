import Foundation
import HarborEngine
import HarborKit
import HarborPlayer
import Observation

/// Timing the subtitle on screen to the film (use-auto-sync.ts): by itself where Settings asks for it, or
/// at the viewer's word. The player calls `tick` a few times a second and `close` when it goes; the rest is
/// read from mpv, so either player can hold one.
@MainActor
@Observable
final class SyncSession {
    enum Status { case idle, analyzing, listening, aligned, synced, matchedEmbedded, bestEffort, offer, declined, error }
    /// A speech model that would help: fetched only if the viewer says so.
    struct ModelAsk: Equatable { var lang: String; var byTrack: Bool; var fetching = false; var problem: String? }

    private(set) var status = Status.idle { didSet { if status != oldValue { fold() } } }
    private(set) var offer: SyncOutcome?
    /// What it is doing, or why it did or didn't; in English, as the released app keeps it.
    private(set) var reason: String?
    private(set) var ask: ModelAsk?

    /// The word about it over the film: put away, opened up, and what the viewer thought of it.
    var isDismissed = false
    var isUnfolded = false
    /// The player shows a bar of its own in the same place.
    var isAside = false
    private(set) var liked: Bool?

    private func fold() { isDismissed = false; liked = nil; isUnfolded = hasMore }
    /// There is something to read or press under the word.
    var hasMore: Bool { ![.idle, .analyzing, .listening, .aligned].contains(status) }
    /// How far lines were moved, or would be.
    var correction: SyncTransform? { offer?.candidate ?? applied?.transform }

    var isBusy: Bool { status == .analyzing || status == .listening }
    var isApplied: Bool { [.synced, .matchedEmbedded, .bestEffort].contains(status) }
    var hasSubtitle: Bool { selected != nil }
    var anyExternal: Bool { state?.subtitleTracks.contains(where: \.external) == true }
    var hasExternal: Bool { selected?.external == true }
    var canListen: Bool { selected != nil && long }

    /// A subtitle, a sound and a film: with any other, what was found says nothing.
    private struct Scope: Equatable { var media: String; var audio: Int?; var track: Int }
    private struct Applied {
        var scope: Scope; var transform: SyncTransform?; var file: String?; var saved: String?
        /// Moved a little since, as the film went on.
        var nudged = 0.0
        /// Our part of mpv's delay.
        var delay: Double { (transform?.delay ?? 0) + nudged }
    }
    /// Watching whether what was timed stays so.
    @ObservationIgnored private var drift: SyncDrift?
    @ObservationIgnored private var driftWork: Task<Void, Never>?
    @MainActor private final class Work {
        let id = UUID().uuidString, scope: Scope
        var task: Task<Void, Never>?, limit: Task<Void, Never>?
        /// What the helper is doing for it, to be ended by name.
        var native: Set<String>
        init(_ s: Scope) { scope = s; native = [id] }
    }

    @ObservationIgnored private weak var owner: (any SyncPlayer)?
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var work: Work?
    /// What the status is about.
    @ObservationIgnored private var scope: Scope?
    @ObservationIgnored private var applied: Applied?
    @ObservationIgnored private var tried: (media: String, tracks: Set<String>) = ("", [])
    /// The viewer times this film by hand: nothing moves by itself.
    @ObservationIgnored private var byHand: String?
    @ObservationIgnored private var focus: Double?
    @ObservationIgnored private var heardLines: [SubCue]?
    @ObservationIgnored private var report: (film: SyncRequest, t: SyncTransform, sure: Double)?
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var restored: String?
    @ObservationIgnored private var files: [URL] = []
    @ObservationIgnored private(set) lazy var folder = FileManager.default.temporaryDirectory.appending(path: "harbor-subs-\(UUID().uuidString.prefix(8))")

    /// Timing by the lines themselves.
    @ObservationIgnored private(set) lazy var byLines = LinesSync(self, owner: owner, store: app?.store, saved: app?.savedSubtitles)

    init(_ owner: any SyncPlayer, app: AppModel?) { self.owner = owner; self.app = app }

    private var player: Player? { owner?.player }
    private var state: PlayerState? { owner?.player.state }
    private var selected: Track? { state?.subtitleTracks.first(where: \.selected) }
    private var long: Bool { (state?.duration ?? 0) >= 60 }
    private var saved: SyncSaved? { app.map { SyncSaved($0.store) } }

    static func isMade(_ t: Track?) -> Bool { t?.title?.contains(/^Synced \((?:SRT|VTT)\)/) == true }

    private var now: Scope? {
        guard let film = owner?.syncFilm, let t = selected else { return nil }
        return Scope(media: film.key, audio: state?.audioTracks.first(where: \.selected)?.number, track: t.number)
    }

    private func isCurrent(_ s: Scope) -> Bool {
        guard let now, now.media == s.media, now.audio == s.audio else { return false }
        return now.track == s.track || (applied?.file != nil && applied?.file == selected?.externalFilename)
    }

    private func goesOn(_ w: Work) -> Bool { work === w && !Task.isCancelled && isCurrent(w.scope) }

    // MARK: By itself

    func tick() {
        byLines.tick()
        // Its preview is another track, but not another choice.
        guard !byLines.isOpen else { return }
        if let scope, !isCurrent(scope) { leave(scope) }
        watchDrift()
        guard long, let state, !state.loading, !state.tracks.isEmpty, let film = owner?.syncFilm else { return }
        if restored != film.key { restored = film.key; kept = bringBack(film); return }
        guard let t = selected, t.external, !Self.isMade(t), scope == nil, let now, let audio = audioKey else { return }
        let on = app?.flag("subtitleAutoSync") == true, media = savedMedia(film), known = saved?.has(media: media, audio: audio) == true
        guard on || known, byHand != film.key else { return }
        if tried.media != film.key { tried = (film.key, []) }
        guard tried.tracks.insert("\(now.track)|\(now.audio ?? -1)").inserted else { return }
        if known { restore(now, t, film, media: media, audio: audio, orAnalyze: on) } else { begin(byViewer: false) }
    }

    /// What the viewer chose for this film before, where it still stands.
    enum Choice: Equatable { case off, track, file, link(String), lost }
    @ObservationIgnored private var kept: Choice?
    var choice: Choice? { restored != nil && restored == owner?.syncFilm?.key ? kept : nil }
    /// It has looked for one; a player waits for that before it picks by itself.
    var hasLooked: Bool { restored != nil && restored == owner?.syncFilm?.key }

    /// A timing the viewer saved by hand is a subtitle of its own, chosen for this film.
    private func bringBack(_ film: SyncFilm) -> Choice? {
        guard let app, let player, let choice = SubtitleMemory(app.store).get(film.memoryKey), SubtitleMemory.applies(choice, to: film.streamKey) else { return nil }
        if choice["off"]?.bool == true { player.select(.sub, number: nil); return .off }
        let tracks = state?.subtitleTracks ?? []
        if choice["source"]?.string == nil {
            guard let n = TrackChoice.again(tracks.map(\.facts), number: choice["trackId"]?.string.flatMap(Int.init), lang: choice["lang"]?.string, title: choice["title"]?.string)?.number else { return nil }
            if tracks.first(where: { $0.number == n })?.selected != true { player.select(.sub, number: n) }
            return .track
        }
        if let file = SubtitleMemory.file(choice) {
            guard FileManager.default.fileExists(atPath: file) else { return .lost }
            if let t = state?.subtitleTracks.first(where: { $0.externalFilename == file }) { player.select(.sub, number: t.number) }
            else { player.addSubtitle(file, title: choice["title"]?.string, lang: choice["lang"]?.string) }
            return .file
        }
        // Fetched again once a search has found it.
        return choice["source"]?.string.flatMap { $0.hasPrefix("http") ? .link($0) : nil }
    }

    /// The viewer picked a subtitle, or none, by hand; `link` is where a fetched one came from.
    func picked(_ t: Track?, link: String? = nil) {
        guard let app, let film = owner?.syncFilm else { return }
        let m = SubtitleMemory(app.store)
        guard let t else { m.set(film.memoryKey, [("off", true)]); return }
        let file = t.externalFilename.flatMap { $0.hasPrefix("/") ? $0 : nil }
        // A home server's own comes with the copy, and its address holds the way in.
        if t.external, link == nil, file == nil { m.forget(film.memoryKey); return }
        m.set(film.memoryKey, [("lang", JSON(t.lang)), ("title", JSON(t.title)), ("source", JSON(t.external ? link ?? file : nil)), ("imported", t.external && link == nil ? true : .null),
                               ("trackId", JSON(t.external ? nil : String(t.number))), ("streamKey", JSON(t.external ? film.streamKey : nil))])
    }

    private var audioKey: String? {
        guard let a = state?.audioTracks, let i = a.firstIndex(where: \.selected) else { return nil }
        return SyncSaved.audio(i, lang: a[i].lang, codec: a[i].codec, title: a[i].title)
    }

    private func savedMedia(_ f: SyncFilm) -> String {
        SyncSaved.media(f.title.id, season: f.season, episode: f.episode, infoHash: f.infoHash, file: f.file, release: f.release.map { (f.addon, $0, f.size) }, url: f.home ?? f.url)
    }

    private func restore(_ s: Scope, _ t: Track, _ film: SyncFilm, media: String, audio: String, orAnalyze on: Bool) {
        start(s) { [self] w in
            let read = await read(t)
            guard goesOn(w) else { return }
            guard let read, let kept = saved?.find(media: media, audio: audio, cues: read.cues) else { end(w); if on { begin(byViewer: false) }; return }
            // Right for one scene, which isn't the one being watched.
            guard kept.holds(at: state?.position ?? 0) else { end(w); return }
            guard await apply(kept.transform, read.cues, read.format, w), applied?.transform != nil else {
                guard goesOn(w) else { return }
                end(w)
                if on { begin(byViewer: false) }
                return
            }
            applied?.saved = kept.id
            finish(w, kept.embedded ? .matchedEmbedded : kept.verified ? .synced : .bestEffort,
                   kept.embedded && kept.focus == nil ? trKey("Timing matches the embedded subtitle. Spoken audio has not been verified.")
                       : kept.focus != nil ? trKey("Timed to this scene. Other scenes may still need different timing.")
                       : kept.verified ? trKey("Restored the timing saved for this subtitle and source.")
                       : trKey("Restored the timing saved for this subtitle and source."))
        }
    }

    // MARK: What the viewer asks for

    func run() {
        guard let film = owner?.syncFilm else { return }
        if selected?.external != true || SyncRequest.Kind(url: film.url, infoHash: film.infoHash) == nil { listen(); return }
        afterOriginal { $0.begin(byViewer: true) }
    }

    /// Listens to a scene the player has loaded; offers what it finds.
    func listen() { afterOriginal { $0.hear(loaded: true) } }

    /// What was rewritten is timed from the subtitle it came from.
    private func afterOriginal(_ go: @escaping @MainActor (SyncSession) -> Void) {
        byLines.discard()
        guard let a = applied, a.file != nil else { return go(self) }
        revert()
        Task {
            for _ in 0..<20 where now?.track != a.scope.track { try? await Task.sleep(for: .milliseconds(100)) }
            go(self)
        }
    }

    func stop() {
        byLines.discard()
        revert()
    }

    /// Puts the subtitle back as it was.
    func revert() {
        endWork()
        if let a = applied {
            saved?.forget(a.saved)
            if a.file != nil, isCurrent(a.scope) {
                let made = selected?.number
                player?.select(.sub, number: a.scope.track)
                if let made { player?.command(["sub-remove", String(made)]) }
            }
        }
        putBack()
        scope = nil
        show(.idle)
    }

    /// The viewer looks at the lines: nothing more is measured, and what was moved stays for now.
    func makeRoom() {
        isDismissed = true
        guard isBusy else { return }
        endWork()
        if applied == nil {
            if let scope { tried.tracks.remove("\(scope.track)|\(scope.audio ?? -1)") }
            scope = nil
        }
        show(.idle)
    }

    /// The viewer timed it: what was moved is theirs, and nothing more moves by itself.
    func handOver() {
        endWork()
        byHand = owner?.syncFilm?.key
        if let a = applied { saved?.forget(a.saved) }
        applied = nil
        scope = nil
        show(.idle)
    }

    func feedback(_ good: Bool) {
        liked = good
        guard let r = report, let crowd = app?.syncCrowd else { return }
        Task {
            await crowd.feedback(r.film.cues, good: good)
            if good { await crowd.report(r.film, r.t, sure: r.sure) }
        }
    }

    func close() {
        endWork()
        scope = nil; applied = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Work

    private func show(_ s: Status, _ why: String? = nil) {
        if s != .offer { offer = nil }
        status = s; reason = why
        if s == .idle { ask = nil }
    }

    /// The end of a piece of work; one of a torrent goes on listening after a first answer.
    private func finish(_ w: Work, _ s: Status, _ why: String? = nil) {
        guard goesOn(w) else { return }
        w.limit?.cancel()
        show(s, why)
    }

    private func start(_ s: Scope, _ go: @escaping @MainActor (Work) async -> Void) {
        endWork()
        let w = Work(s)
        work = w; scope = s
        w.task = Task { await go(w) }
    }

    private func end(_ w: Work) {
        guard work === w else { return }
        endWork()
        scope = nil
        show(.idle)
    }

    private func endWork() {
        driftWork?.cancel(); driftWork = nil; drift = nil
        guard let w = work else { return }
        work = nil
        w.task?.cancel(); w.limit?.cancel()
        guard Engine.shared.isRunning else { return }
        Task { for s in w.native { await Engine.shared.subtitleSync.cancel(session: s) } }
    }

    /// The viewer isn't left waiting: past this it says so and stops.
    private func within(_ seconds: Double, _ w: Work, _ late: @escaping @MainActor () -> Void) {
        w.limit?.cancel()
        w.limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.work === w else { return }
            self.endWork()
            late()
        }
    }

    /// Another subtitle, sound or film: what was moved goes back.
    private func leave(_ s: Scope) {
        endWork()
        let same = owner?.syncFilm?.key == s.media
        if same { putBack() } else if applied?.transform != nil { player?.setSubtitleDelay(0) }
        applied = nil; scope = nil; report = nil
        tried.tracks.remove("\(s.track)|\(s.audio ?? -1)")
        show(.idle)
    }

    /// Takes our part out of the delay and leaves the viewer's.
    private func putBack() {
        guard let a = applied else { return }
        applied = nil
        guard let player, a.transform?.delay != nil || a.nudged != 0 else { return }
        let ours = a.delay
        // Asked and set on mpv's own queue, so a later change of ours comes after this one.
        settling = Task { player.setSubtitleDelay(await player.subtitleDelay() - ours) }
    }
    @ObservationIgnored private var settling: Task<Void, Never>?

    /// How far the subtitle was moved by its sound: the rest of the delay is the viewer's.
    var shift: Double { applied?.delay ?? 0 }
    /// Its lines were written again here.
    func wrote(_ t: Track) -> Bool { applied?.file != nil && applied?.file == t.externalFilename }
    /// Another subtitle begins with the viewer's own delay, before anything is measured.
    func startFrom(_ delay: Double) {
        let before = settling
        settling = Task { [weak self] in
            await before?.value
            guard let self else { return }
            self.player?.setSubtitleDelay(delay + self.shift)
        }
    }

    /// Hears a little of what was just played now and then, and moves the subtitle by what it has slipped.
    private func watchDrift() {
        guard driftWork == nil, drift != nil, let scope, isCurrent(scope), applied != nil, let state, let film = owner?.syncFilm, let sync = app?.subtitleEngine()?.subtitleSync else { return }
        let now = SyncDrift.Now(at: state.position, delay: state.subtitleDelay, speed: state.speed, playing: !state.paused && !state.waiting)
        guard let span = drift?.look(now, time: ProcessInfo.processInfo.systemUptime) else { return }
        let source = SubtitleSync.Source(url: film.url, headers: film.headers, audio: state.audioTracks.firstIndex(where: \.selected).map { "0:a:\($0)" }, duration: state.duration ?? 0)
        driftWork = Task { [weak self] in
            let said = try? await sync.speech(source, from: span.start, length: span.length)
            guard !Task.isCancelled, let self else { return }
            self.driftWork = nil
            // Moved by hand meanwhile: what was heard says nothing of it.
            guard let said, abs(state.subtitleDelay - now.delay) < 0.01, let to = self.drift?.hear(said, in: span, now) else { return }
            log.info("subtitle slipped, moved by \(String(format: "%.2f", to - now.delay), privacy: .public)")
            self.applied?.nudged += to - now.delay
            self.player?.setSubtitleDelay(to)
        }
    }

    // MARK: Reading and moving

    private func read(_ t: Track) async -> (cues: [SubCue], format: SubtitleFile.Format?)? {
        guard let name = t.externalFilename else { return nil }
        if name.hasPrefix("http") {
            guard let app, let r = try? await app.subtitleDownload.fetch(name, SubtitleHints(lang: t.lang), trusted: true) else { return nil }
            return (r.cues, r.format == .sub ? nil : r.format)
        }
        let codec = t.codec, lang = t.lang, url = name.hasPrefix("file:") ? URL(string: name) : URL(filePath: name)
        guard let url else { return nil }
        return await Task.detached {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= SubtitleDownload.networkLimit, let data = try? Data(contentsOf: url) else { return nil }
            return SubtitleFile.opened(data, name: name, codec: codec, lang: lang)
        }.value
    }

    /// The lines of any subtitle that is text, the film's own too.
    func lines(of t: Track, _ film: SyncFilm) async -> (cues: [SubCue], format: SubtitleFile.Format?)? {
        if t.external { return await read(t) }
        guard let i = state?.subtitleTracks.filter({ !$0.external }).firstIndex(where: { $0.number == t.number }), let engine = app?.subtitleEngine(),
              let srt = try? await engine.subtitleSync.extract(.init(url: film.url, headers: film.headers, duration: 0), track: i) else { return nil }
        return (await Task.detached { SubtitleFile.cues(srt, format: .srt) }.value, .srt)
    }

    /// False where the subtitle can't be written again without losing something.
    private func apply(_ t: SyncTransform, _ cues: [SubCue], _ format: SubtitleFile.Format?, _ w: Work) async -> Bool {
        guard let player else { return false }
        await settling?.value
        if let d = t.delay {
            if abs(d) < 0.25, applied?.transform == nil { applied = Applied(scope: w.scope); return true }
            let base = await player.subtitleDelay() - (applied?.delay ?? 0)
            guard goesOn(w) else { return false }
            player.setSubtitleDelay(base + d)
            applied = Applied(scope: w.scope, transform: t, file: applied?.file)
            return true
        }
        guard let format, format == .srt || format == .vtt else { return false }
        let moved = t.apply(cues)
        guard !moved.isEmpty, let file = write(moved, format) else { return false }
        let base = await player.subtitleDelay() - (applied?.delay ?? 0)
        guard goesOn(w) else { return false }
        load(file, moved: t, format, base: base, lang: selected?.lang, w)
        return true
    }

    private func load(_ file: String, moved t: SyncTransform, _ format: SubtitleFile.Format, base: Double, lang: String?, _ w: Work) {
        applied = Applied(scope: w.scope, transform: t, file: file)
        player?.addSubtitle(file, title: "Synced (\(format.rawValue.uppercased()))", lang: lang)
        player?.setSubtitleDelay(base)
    }

    private func write(_ cues: [SubCue], _ format: SubtitleFile.Format) -> String? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appending(path: "autosync-\(nowMs()).\(format.rawValue)")
        guard (try? SubtitleFile.written(cues, as: format).write(to: file, atomically: true, encoding: .utf8)) != nil else { return nil }
        return file.path(percentEncoded: false)
    }

    /// Kept for the next time this film is opened from this source.
    private func keep(_ cues: [SubCue], _ t: SyncTransform, _ rule: String) {
        guard applied?.transform != nil, let film = owner?.syncFilm, let audio = audioKey else { return }
        let scene = ["live-tap", "embedded-text-reference-local"].contains(rule)
        applied?.saved = saved?.keep(media: savedMedia(film), audio: audio, cues: cues, t, focus: scene ? focus ?? state?.position : nil,
                                     verified: !Self.unverified.contains(rule), embedded: rule.hasPrefix("embedded-text-reference"))
    }

    private static let unverified: Set = ["live-tap", "embedded-text-reference-local", "embedded-text-reference", "consensus-audio-unverified", "cross-language-speech-timing"]

    // MARK: The whole film

    private func begin(byViewer: Bool) {
        guard let film = owner?.syncFilm, let t = selected, t.external, !Self.isMade(t), long, let s = now, let state else { return }
        guard let kind = SyncRequest.Kind(url: film.url, infoHash: film.infoHash) else { return }
        if byHand == film.key { guard byViewer else { return }; byHand = nil }
        guard let app, let engine = app.subtitleEngine() else {
            if byViewer { scope = s; show(.error, trKey("The player is not ready.")) }
            return
        }
        putBack()
        let sync = engine.subtitleSync, remote = [.http, .hls, .debrid].contains(kind), budget: Double = remote ? 55 : 90
        focus = nil; report = nil
        start(s) { [self] w in
            show(.analyzing)
            // The viewer connected that server themselves; any other address of their network stays closed.
            if film.home != nil { await sync.trust(film.url) }
            within(budget, w) { self.show(.error, trKey("The selected subtitle could not be read.")) }
            let read = await read(t)
            guard goesOn(w) else { return }
            guard let read, read.cues.count >= 4 else {
                byViewer ? finish(w, .error, read == nil ? trKey("The selected subtitle could not be read.") : trKey("This subtitle has too few lines to sync.")) : end(w)
                return
            }
            let duration = state.duration ?? 0, audio = state.audioTracks, heard = audio.firstIndex(where: \.selected)
            var ask = SyncRequest(url: film.url, kind: kind, duration: duration, cues: read.cues)
            ask.headers = film.headers; ask.infoHash = film.infoHash; ask.torrentFile = film.file ?? 0; ask.hash = film.hash; ask.size = film.size
            ask.audioMap = heard.map { "0:a:\($0)" }; ask.session = w.id; ask.format = read.format; ask.position = state.position
            ask.audioLang = Self.lang(of: audio)
            ask.subtitleLang = SubLang.normalize(t.lang).nonEmpty
            ask.preferredLangs = app.subtitleLangs
            ask.languages = ([ask.subtitleLang].compactMap { $0 } + ask.preferredLangs).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            let query = app.subtitleQuery(film, langs: [])
            ask.imdb = query.imdb; ask.tmdb = query.tmdb.flatMap { Int($0) }; ask.season = film.season; ask.episode = film.episode; ask.runtime = film.minutes.map { $0 * 60 }

            var unread: Unread?
            if kind != .torrent {
                // The film's own subtitles know its times better than any listening.
                within(55, w) { self.hear(loaded: true) }
                switch await byOwnSubtitles(ask, t, sync) {
                case .fits(let o) where o.candidate?.delay != nil || read.format == .srt || read.format == .vtt:
                    guard goesOn(w) else { return }
                    if o.decision.rule == "embedded-text-reference-local" { focus = state.position }
                    await settle(o, read.cues, read.format, w)
                    return
                case .unread(let why): unread = why
                default: break
                }
            }
            guard goesOn(w) else { return }
            within(budget, w) { self.show(.error, trKey("Harbor couldn't finish verifying the timing. No correction was applied.")) }
            await byListening(ask, film, sync, read.format, unread, byViewer: byViewer, w)
        }
    }

    private static func lang(of audio: [Track]) -> String? {
        if let t = audio.first(where: \.selected) { return SubLang.normalize(t.lang).nonEmpty }
        return [audio.first(where: \.isDefault), audio.count == 1 ? audio[0] : nil].lazy.compactMap { SubLang.normalize($0?.lang).nonEmpty }.first
    }

    /// Why the film's own subtitles were no help.
    private enum Unread {
        case empty, sparse, failed, unsure
        var whole: String {
            switch self {
            case .empty: "FFmpeg did not return any usable embedded subtitle excerpts, so dialogue could not be compared."
            case .sparse: "The embedded subtitle extraction contained too little usable dialogue to compare."
            case .failed: "The embedded subtitle could not be read, so no dialogue comparison was possible."
            case .unsure: "The embedded subtitle had too few unique lines to verify timing independently."
            }
        }
    }
    private enum Own { case none, fits(SyncOutcome), unread(Unread) }

    private func byOwnSubtitles(_ ask: SyncRequest, _ t: Track, _ sync: SubtitleSync) async -> Own {
        let own = (state?.subtitleTracks ?? []).filter { !$0.external }, at = state?.position ?? 0
        let windows = SyncReference.windows(ask.duration, focus: at)
        guard windows.count >= 2, let i = SyncReference.choose(own.map { .init(lang: $0.lang, codec: $0.codec, label: $0.title, forced: $0.forced) }, for: t.lang,
                                                               anyLanguage: app?.flag("subtitleAutoSyncPivot") == true) else { return .none }
        let source = SubtitleSync.Source(url: ask.url, headers: ask.headers, duration: ask.duration, session: ask.session)
        guard let parts = try? await sync.embedded(source, track: i, windows.map { .init(startSec: $0.start, lenSec: $0.length) }) else { return .unread(.failed) }
        let lang = t.lang, byTiming = SubLang.normalize(own[i].lang) != SubLang.normalize(lang), cues = ask.cues, duration = ask.duration
        return await Task.detached {
            let regions = parts.map { SyncReference.Region(SyncSpan(start: $0.startSec, length: $0.lenSec), srt: $0.srt, absolute: $0.timestampsAbsolute) }
            guard SyncReference.isUsable(regions, lang: lang) else { return .unread(regions.allSatisfy(\.cues.isEmpty) ? .empty : .sparse) }
            let fit = byTiming ? SyncReference.timingFit(cues, regions, duration: duration) : SyncReference.fit(cues, regions, lang: lang, duration: duration, focus: at)
            return fit.map { .fits($0.outcome(byTiming: byTiming)) } ?? .unread(.unsure)
        }.value
    }

    private func byListening(_ ask: SyncRequest, _ film: SyncFilm, _ sync: SubtitleSync, _ format: SubtitleFile.Format?, _ unread: Unread?, byViewer: Bool, _ w: Work) async {
        guard let app else { return }
        let outside = app.syncOutside(film), speech = app.flag("subtitleAutoSyncAsr") ? app.setting("subtitleMoonshineLanguage")?.string ?? "auto" : nil
        let pivot = app.flag("subtitleAutoSyncPivot"), mayApply = app.flag("autoSyncApplyStructural")
        let missing: @Sendable (String) -> Void = { [weak self] lang in Task { @MainActor in self?.missing(lang, w) } }
        func whole(_ f: SyncRequest, _ helper: SyncHelper) async -> SyncOutcome {
            await SyncRun.whole(f, engine: helper, outside: outside, speechLang: speech, pivot: pivot, tryHarder: byViewer, mayApply: mayApply, missingModel: missing)
        }
        guard ask.isTorrent else {
            let o = await whole(ask, SyncHelper(sync))
            guard goesOn(w) else { return }
            note(o)
            if byViewer, SyncRun.shouldListen(o, ask.kind) { hear(loaded: !["never-worse", "promotion"].contains(o.decision.rule)); return }
            await settle(o, ask.cues, format, w, ask, unread)
            return
        }
        // More of a torrent tells more: looked at again as it comes.
        var last: SyncAvailability?, best = -1, runs = 0
        while goesOn(w), runs < 8 {
            let a = try? await sync.availability(infoHash: ask.infoHash!, file: ask.torrentFile, duration: ask.duration)
            let here = a.map { SyncAvailability(windows: $0.windows.count, fraction: $0.downloadedFrac, late: $0.lateRegionReady, whole: $0.headReady && $0.tailReady) }
            if (here ?? SyncAvailability(windows: 0, fraction: 0, late: false, whole: false)).grew(since: last) {
                last = here ?? SyncAvailability(windows: 0, fraction: 0, late: false, whole: false)
                runs += 1
                var f = ask
                f.position = state?.position
                let helper = SyncHelper(sync, here: here), o = await whole(f, helper)
                guard goesOn(w) else { return }
                note(o)
                if SyncRun.rank(o) > best { best = SyncRun.rank(o); await settle(o, ask.cues, format, w, ask, unread) }
                if o.decision.outcome == .apply, helper.rateSure != true { return }
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// Codes and numbers only: no address, no line of the film.
    private func note(_ o: SyncOutcome) {
        let c = o.candidate.map { t in String(format: "%.2f x%.4f", t.lead.offset, t.lead.ratio) } ?? "none"
        log.info("subtitle sync: \(String(describing: o.decision.outcome), privacy: .public) by \(o.decision.rule, privacy: .public), \(c, privacy: .public)")
    }

    private func settle(_ o: SyncOutcome, _ cues: [SubCue], _ format: SubtitleFile.Format?, _ w: Work, _ ask: SyncRequest? = nil, _ unread: Unread? = nil) async {
        let rule = o.decision.rule
        if let ask, let t = o.candidate, t.isAffine, o.decision.outcome != .refuse, rule != "consensus-audio-unverified" { report = (ask, t, o.decision.chance) }
        switch o.decision.outcome {
        case .refuse:
            if applied?.transform != nil { return }
            // Told to move it by next to nothing and hearing it no better: it is right as it is.
            if rule == "already-good" || rule == "never-worse" && o.candidate?.delay.map({ abs($0) < 0.25 }) == true { finish(w, .aligned); return }
            var why = SyncRun.refusal(o.decision)
            if let unread {
                why = String(why.replacing(/(?i)https?:\/\/\S+/, with: "[source]").prefix(180))
                why = "\(unread.whole) Separate audio verification also failed: \(why) No correction was applied."
            }
            finish(w, .declined, why)
        case .offer:
            guard goesOn(w) else { return }
            w.limit?.cancel()
            if applied?.transform == nil { status = .offer; reason = rule == "cross-language-speech-timing" ? o.decision.reason : nil }
            offer = o
        case .apply: await take(o, cues, format, w, asked: false)
        }
    }

    /// Moves the subtitle, or takes the better one that was found.
    private func take(_ o: SyncOutcome, _ cues: [SubCue]?, _ format: SubtitleFile.Format?, _ w: Work, asked: Bool) async {
        let rule = o.decision.rule
        if let swap = o.swap {
            guard let app, let film = owner?.syncFilm else { return }
            let r = try? await app.syncOutside(film).open(swap)
            guard goesOn(w) else { return }
            let format: SubtitleFile.Format = swap.format == .vtt ? .vtt : .srt
            guard let r, r.cues.count >= 4, let file = write(r.cues, format) else { finish(w, .error, "The matched subtitle could not be loaded."); return }
            load(file, moved: .identity, format, base: 0, lang: swap.lang ?? selected?.lang, w)
            finish(w, .synced)
            return
        }
        guard let t = o.candidate, let cues else { return }
        let done = await apply(t, cues, format, w)
        guard goesOn(w) else { return }
        guard done else { finish(w, .error, trKey("This subtitle cannot be rewritten safely.")); return }
        if heardLines == nil { keep(cues, t, rule) }
        // The film's own subtitles proved it; listening could only make it worse.
        if !rule.hasPrefix("embedded-text-reference"), app?.flag("autoSyncDrift") == true, applied?.transform != nil {
            drift = SyncDrift(cues: applied?.file == nil ? cues : t.apply(cues))
        }
        switch rule {
        case "embedded-text-reference-local":
            finish(w, .matchedEmbedded, trKey("Timed to this scene. Other scenes may still need different timing."))
        case "embedded-text-reference":
            finish(w, .matchedEmbedded, asked ? trKey("Timing matches the embedded subtitle. Spoken audio has not been verified.")
                : trKey("Timing matches the embedded subtitle. Spoken audio has not been verified."))
        default: finish(w, o.bestEffort || Self.unverified.contains(rule) ? .bestEffort : .synced)
        }
    }

    /// The viewer says yes to what was found.
    func acceptOffer() {
        guard let o = offer, let s = scope, isCurrent(s), let t = selected else { return }
        let heard = heardLines
        start(s) { [self] w in
            let read = heard == nil ? await read(t) : nil
            guard goesOn(w) else { return }
            guard o.swap != nil || heard != nil || read != nil else { finish(w, .error, trKey("The selected subtitle could not be read.")); return }
            let cues = heard ?? read?.cues ?? []
            if o.decision.rule == "embedded-text-reference-local", abs((state?.position ?? 0) - (focus ?? -1000)) > 90 {
                finish(w, .declined, "Playback moved away from the calibrated scene. Run Auto sync again at the scene you want to fix.")
                return
            }
            if o.decision.rule.hasPrefix("embedded-text-reference"), case .affine(let d, let r)? = o.candidate, cues.allSatisfy({ abs(d + (r - 1) * $0.start) < 0.25 }) {
                finish(w, .declined, "The embedded subtitle proposes less than 0.25 seconds of change. It cannot fix an audio mismatch shared by both subtitle tracks.")
                return
            }
            await take(o, cues, read?.format, w, asked: true)
        }
    }

    // MARK: One scene

    private func offerScene(_ offset: Double, _ sure: Double, _ why: String?, _ w: Work) {
        guard goesOn(w) else { return }
        let t = SyncTransform.affine(offset: offset, ratio: 1)
        w.limit?.cancel()
        reason = why; status = .offer
        offer = SyncPlayback.outcome(t, sure: sure)
    }

    /// Tells the helper to stop when the answer isn't waited for any longer.
    private func bounded<T: Sendable>(_ seconds: Double, _ w: Work, _ sync: SubtitleSync, _ ask: @escaping @Sendable (String) async throws -> T) async throws -> T {
        let id = UUID().uuidString
        w.native.insert(id)
        defer { w.native.remove(id); Task { await sync.cancel(session: id) } }
        return try await withThrowingTaskGroup(of: T.self) { g in
            g.addTask { try await ask(id) }
            g.addTask { try await Task.sleep(for: .seconds(seconds)); throw SyncPlayback.Problem("subsync-scene-timeout") }
            defer { g.cancelAll() }
            return try await g.next()!
        }
    }

    /// `loaded`: only what mpv has read; else the source is asked for the scene first.
    private func hear(loaded: Bool) {
        guard let film = owner?.syncFilm, let t = selected, !Self.isMade(t), let s = now, long else { return }
        guard let engine = app?.subtitleEngine() else { scope = s; show(.error, trKey("The player is not ready.")); return }
        putBack()
        heardLines = nil; ask = nil; report = nil
        start(s) { [self] w in
            show(.listening)
            do { try await hearScene(film, t, engine.subtitleSync, loaded: loaded, w) } catch {
                let p = error as? SyncPlayback.Problem
                if let lang = p?.model { missing(lang, w) }
                finish(w, .error, error.localizedDescription)
            }
        }
        focus = state?.position
    }

    private func hearScene(_ film: SyncFilm, _ t: Track, _ sync: SubtitleSync, loaded: Bool, _ w: Work) async throws {
        guard let player, let state, let duration = state.duration else { return }
        let length = SyncScene.length, at = state.position, own = !t.external
        guard duration >= length else { throw SyncPlayback.Problem(trKey("The video is too short to sync from playback.")) }
        if state.audioTracks.first(where: \.selected)?.external == true { throw SyncPlayback.Problem("Playback sync needs an audio track from the video to capture the dialogue.") }
        if own, state.subtitleTracks.contains(where: \.second) { throw SyncPlayback.Problem("Turn off the secondary subtitle before syncing an embedded track from playback.") }
        var cues = own ? [] : await read(t)?.cues ?? []
        guard goesOn(w) else { return }
        guard own || cues.count >= 4 else { throw SyncPlayback.Problem(trKey("The selected subtitle could not be read.")) }
        let map = state.audioTracks.firstIndex(where: \.selected).map { "0:a:\($0)" } ?? "0:a:0"
        late(trKey("Harbor couldn't get usable audio from playback. Try a scene with more dialogue."), w)

        if !loaded, SyncPlayback.canReadAgain(film.url) {
            let near = SyncScene.near(at, cues, duration: duration)
            if let first = near.first {
                let until = Date.now + 25
                for scene in [first] + near.filter({ abs($0.start - first.start) >= 20 && $0.distance <= 30 }).prefix(1) {
                    let left = until.timeIntervalSinceNow
                    guard left >= 4 else { break }
                    reason = trKey("Checking nearby audio from the source")
                    let lines = scene.spans.map { [$0.lowerBound, $0.upperBound] }
                    do {
                        let r = try await bounded(left, w, sync) {
                            try await sync.sceneShift(.init(url: film.url, headers: film.headers, audio: map, duration: length, session: $0), cues: lines, start: scene.start)
                        }
                        guard goesOn(w) else { return }
                        if let r, r.offsetSec.isFinite, abs(r.offsetSec) <= 60 { offerScene(r.offsetSec, r.confidence, nil, w); return }
                    } catch {}
                    guard goesOn(w) else { return }
                }
            }
        }

        // What mpv holds: near the viewer, behind or ahead. Playing on brings more of it.
        reason = trKey("Checking buffered dialogue audio")
        var until = Date.now + 60, played = at, last = at, fresh = false, again: Double?, code: String?, heard = false
        while goesOn(w) {
            let p = state.position
            if p < last || p - last > 3 { played = p }
            last = p
            let held = await player.heldRanges(), ranges = held.isEmpty ? (p > played ? [played...p] : []) : held
            guard goesOn(w) else { return }
            let scenes = SyncScene.near(at, cues, duration: duration, buffered: ranges, minimum: own ? 0 : 4)
            let scene = if let again { SyncScene.retry(scenes, position: at, after: again) } else { scenes.first { !fresh || ($0.start >= played && $0.end <= p) } }
            guard let scene else {
                if again != nil { throw SyncPlayback.Problem("The next dialogue excerpt is no longer buffered. Try Sync from playback again.") }
                reason = state.paused ? trKey("Resume playback to buffer audio") : trKey("Waiting for buffered dialogue audio")
                if Date.now >= until {
                    if code != nil { break }
                    throw SyncPlayback.Problem(state.paused ? trKey("Playback is paused. Resume playback and try Sync from playback again.")
                        : trKey("Harbor could not capture a complete dialogue scene near your playback position."))
                }
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            late("Verifying the buffered audio's movie timestamps took too long. No correction was applied.", w)
            reason = trKey("Reading buffered audio and checking its timestamps")
            let clip: SubtitleSync.Clip
            do { clip = try await take(scene, sync, own: own, w) } catch {
                guard goesOn(w) else { return }
                code = error.localizedDescription
                if let p = SyncPlayback.timeline(code!) { throw p }
                if fresh { break }
                fresh = true
                played = state.position
                until = .now + 60
                late(trKey("Harbor couldn't get usable audio from playback. Try a scene with more dialogue."), w)
                continue
            }
            defer { try? FileManager.default.removeItem(atPath: clip.path) }
            guard goesOn(w) else { return }
            if own {
                cues = (clip.subtitleIntervals ?? []).enumerated().compactMap { $1.count == 2 ? SubCue(start: $1[0], end: $1[1], text: "Embedded cue \($0 + 1)") : nil }
                guard cues.count >= 4 else { throw SyncPlayback.timeline("cache-subtitle-insufficient")! }
                heardLines = cues
            }
            guard clip.startSec.isFinite, clip.startSec >= 0 else { throw SyncPlayback.timeline("cache-audio-timeline-invalid")! }
            heard = true
            let lines = SyncPlayback.lines(cues, from: clip.startSec), direct = app?.setting("subtitleAutoSyncEngine")?.string == "moonshine"
            if !direct {
                late("Buffered audio was decoded, but comparing it with subtitle timing took too long. No correction was applied.", w)
                reason = trKey("Comparing buffered speech with subtitle timing")
                do {
                    let pairs = lines.map { [$0.lowerBound, $0.upperBound] }
                    if let r = try await bounded(30, w, sync, { try await sync.sceneShift(.init(url: clip.path, audio: "0:a:0", duration: length, session: $0), cues: pairs) }) {
                        guard r.offsetSec.isFinite else { throw SyncPlayback.Problem(trKey("Couldn't find a reliable offset. Try another scene with clear dialogue.")) }
                        guard abs(r.offsetSec) <= 60 else { throw SyncPlayback.Problem(trKey("The estimated offset is too large to apply safely.")) }
                        focus = p
                        offerScene(r.offsetSec, r.confidence, nil, w)
                        return
                    }
                } catch let p as SyncPlayback.Problem where !p.localizedDescription.contains("subsync-") { throw p } catch { code = error.localizedDescription }
                guard goesOn(w) else { return }
                if again == nil, SyncScene.retry(scenes, position: at, after: clip.startSec) != nil {
                    again = clip.startSec
                    reason = trKey("Checking another buffered dialogue excerpt")
                    continue
                }
            }
            let offset = try await byWords(clip, lines, t, state, sync, w)
            guard goesOn(w) else { return }
            guard abs(offset) <= 60 else { throw SyncPlayback.Problem(trKey("The estimated offset is too large to apply safely.")) }
            focus = p
            if offset == 0 {
                finish(w, .synced, trKey("Timed to this scene. Other scenes may still need different timing."))
            } else {
                offerScene(offset, 0.6, trKey("Moonshine suggests this shift for the current scene. Confirm it before keeping it."), w)
            }
            return
        }
        guard goesOn(w) else { return }
        throw SyncPlayback.failure(heard: heard, code: code)
    }

    /// Two minutes for each part of listening, as the released app's watchdog has it.
    private func late(_ why: String, _ w: Work) { within(120, w) { self.show(.error, why) } }

    /// The scene's sound out of mpv's cache, with its place in the film proven by a second, shorter cut.
    private func take(_ scene: SyncScene, _ sync: SubtitleSync, own: Bool, _ w: Work) async throws -> SubtitleSync.Clip {
        // The one place the helper takes a recording from.
        let folder = FileManager.default.temporaryDirectory.appending(path: "harbor-subs/live")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let id = nowMs(), clip = folder.appending(path: "tap-\(id).mkv").path(percentEncoded: false), anchor = folder.appending(path: "tap-\(id)-anchor.mkv").path(percentEncoded: false)
        defer { for f in [clip, anchor] { try? FileManager.default.removeItem(atPath: f) } }
        func time(_ s: Double) -> String { String(format: "%.3f", s) }
        let end = scene.end - 2
        player?.command(["dump-cache", time(scene.start), time(scene.end), clip])
        player?.command(["dump-cache", time(end - 3), time(end), anchor])
        // Commands run one after the other: the answer comes when both are written.
        _ = await player?.property("pause")
        guard FileManager.default.fileExists(atPath: clip) else { throw SyncPlayback.Problem("cache-audio-dump-command-failed") }
        return try await sync.prepare(clip: clip, anchor: anchor, end: Double(time(scene.end))!, anchorEnd: Double(time(end))!, subtitles: own, session: w.id)
    }

    private func byWords(_ clip: SubtitleSync.Clip, _ lines: [ClosedRange<Double>], _ t: Track, _ state: PlayerState, _ sync: SubtitleSync, _ w: Work) async throws -> Double {
        let helper = SyncHelper(sync), length = min(clip.durationSec, SyncScene.length)
        let lang = try await SyncPlayback.model(chosen: app?.setting("subtitleMoonshineLanguage")?.string, audio: state.audioTracks.first(where: \.selected)?.lang, subtitle: t.lang,
                                                on: app?.flag("subtitleAutoSyncAsr") == true, anyLanguage: app?.flag("subtitleAutoSyncPivot") == true, status: helper.speechModel)
        guard goesOn(w) else { throw CancellationError() }
        late("Moonshine recognition of the buffered audio took too long. No correction was applied.", w)
        reason = trKey("Recognizing buffered dialogue with Moonshine")
        let heard: [SubtitleSync.Heard]
        do {
            heard = try await bounded(90, w, sync) { try await sync.transcribe(.init(url: clip.path, audio: "0:a:0", duration: length, session: $0), lang: lang, count: 1, length: min(35, length - 10)) }
        } catch where error.localizedDescription == "subsync-scene-timeout" {
            throw SyncPlayback.Problem("Moonshine recognition of the buffered audio timed out. Try another dialogue scene.")
        }
        return try SyncPlayback.offset(heard.map(\.heard), cues: lines, peak: heard.compactMap { $0.stats?.audioPeak }.max() ?? 0,
                                       lines: heard.reduce(0) { $0 + ($1.stats.map { $0.recognizedLines + $0.retryRecognizedLines } ?? 0) })
    }

    // MARK: The speech model

    private func missing(_ lang: String, _ w: Work) {
        guard work === w, asked.insert(lang).inserted else { return }
        let chosen = app?.setting("subtitleMoonshineLanguage")?.string ?? "auto"
        ask = ModelAsk(lang: lang, byTrack: chosen.isEmpty || chosen == "auto")
    }

    func dismissModel() { ask = nil }

    func fetchModel() {
        guard let a = ask, !a.fetching, let engine = app?.subtitleEngine() else { return }
        let sync = engine.subtitleSync, audio = now?.audio
        ask?.fetching = true; ask?.problem = nil
        Task {
            do {
                var m = try await sync.model(a.lang)
                guard m.supported, m.runtimeInstalled else {
                    throw SyncPlayback.Problem("The experimental Moonshine runtime isn't available. Install it in Settings before downloading a model.")
                }
                if !m.installed { try await sync.downloadModel(a.lang); m = try await sync.model(a.lang) }
                guard m.installed else { throw SyncPlayback.Problem("Moonshine did not finish installing the selected model.") }
                ask = nil
                if now?.audio == audio { listen() }
            } catch { ask?.fetching = false; ask?.problem = error.localizedDescription }
        }
    }
}

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
