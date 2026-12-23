import AppKit
import HarborEngine
import HarborKit
import HarborPlayer
import UniformTypeIdentifiers

/// Subtitles as the player picks, fetches and times them.
extension PlayerModel: SyncPlayer {
    /// The film mpv has open; nil while there is none, or none that can be timed.
    var syncFilm: SyncFilm? {
        // The first tracks are this file's, not the one's before.
        guard cameUp, current, !request.isLive, !cast.active, let opened else { return nil }
        var f = request.subtitleFilm
        f.url = opened.url; f.headers = opened.headers; f.numbers = subtitles.numbers
        if let t = opened.torrent { f.infoHash = t.infoHash; f.file = t.file }
        return f
    }

    /// The languages the services are asked for: as the profile wrote them, where it did.
    var askedLanguages: [String] {
        let own = app?.subtitleLangs ?? []
        var out: [String] = []
        for key in textLanguages {
            let same = own.filter { langKey($0) == key }
            for l in same.isEmpty ? [SubLang.normalize(key)] : same where !out.contains(l) { out.append(l) }
        }
        return out
    }

    // MARK: Picking

    func pickSubtitle(_ t: Track?) {
        chosenByHand = true
        picks += 1
        subtitles.dropTranslations()
        if t?.second == true { player.set("secondary-sid", "no") }
        player.select(.sub, number: t?.number)
        sync.picked(t, link: t?.externalFilename.flatMap { file in subtitles.files.first { $0.value == file }?.key })
        noteChoice { $0.text = t.map { langKey($0.lang) } ?? offKey }
    }

    func pickSecond(_ t: Track?) { secondByHand = true; second(t) }
    func second(_ t: Track?) { player.set("secondary-sid", t.map { String($0.number) } ?? "no") }

    /// One found online, by the viewer's own hand.
    func use(_ s: OnlineSubtitle) {
        chosenByHand = true
        picks += 1
        if !subtitles.translating.contains(s.url) { subtitles.dropTranslations() }
        let film = request.id, pick = picks
        Task {
            let answer = await subtitles.fetch(s, duration: state.duration)
            guard pick == picks else { return }
            switch answer {
            case .file(let file): if request.id == film { await show(file, s, byHand: true) }
            case .translating:
                guard request.id == film else { return }
                tools.tell(tr("Translating… we'll add it when it's ready"), for: 4)
                showWhenReady(s, film)
            case .limited: if request.id == film { tools.tell(tr("Limit reached"), for: 3) }
            case .failed: if request.id == film { tools.tell(tr("Couldn't load that subtitle file. Try another."), for: 3) }
            }
        }
    }

    /// The same once more from where it came, in place of what was fetched before.
    func refresh(_ s: OnlineSubtitle) {
        let film = request.id, before = subtitles.files[s.url]
        subtitles.forget(s)
        Task {
            guard case .file(let file) = await subtitles.fetch(s, duration: state.duration) else { tools.tell(tr("Couldn't load that subtitle file. Try another."), for: 3); return }
            guard request.id == film else { return }
            // mpv holds the words it read; the file has the new ones.
            if file == before, let t = state.subtitleTracks.first(where: { $0.externalFilename == file }) { player.command(["sub-reload", String(t.number)]) }
            chosenByHand = true
            picks += 1
            await show(file, s, byHand: true)
        }
    }

    private func showWhenReady(_ s: OnlineSubtitle, _ film: PlaybackRequest.ID) {
        subtitles.wait(for: s, duration: state.duration) { [weak self] file in
            Task { if self?.request.id == film { await self?.show(file, s, byHand: true) } }
        }
    }

    /// What the viewer chose for this film before, else the best in the languages asked for that fits its sound.
    /// `late`: found after one was picked, which only makes way where the viewer asked for that.
    func pickOnline(late: Bool = false) {
        guard !chosenByHand, !pickingOnline else { return }
        switch sync.choice {
        case .off, .track, .file: return
        case .lost: return sayLost()
        case .link(let url): return bringBack(url)
        case nil: break
        }
        let now = state.subtitleTracks.first(where: \.selected)
        guard !textOff, !onlyForced, now == nil || !late || extras.betterLater else { return }
        guard now?.external != true || now?.externalFilename == pickedOnline else { return }
        let film = request.id, langs = textLanguages, ownFirst = extras.embeddedFirst
        // Another takes the place of one picked before only where it surely fits better.
        let had = subtitles.files.first { $0.value == pickedOnline }.flatMap { f in subtitles.found.first { $0.id == f.key }?.subtitle }.map(subtitles.sureness) ?? 0
        let list = Array(subtitles.automatic.filter { s in
            let sure = subtitles.sureness(s)
            if let now, now.external { return TrackChoice.replaces(s.lang, sure: sure, aligned: false, now: now.facts, langs: langs, ownFirst: ownFirst) || (sure > max(had, 3) && SubLang.score(s.lang, langs) == SubLang.score(now.lang ?? "", langs)) }
            return TrackChoice.replaces(s.lang, sure: sure, aligned: false, now: now?.facts, langs: langs, ownFirst: ownFirst)
        }.prefix(SubtitlePreflight.most))
        guard !list.isEmpty else { return }
        pickingOnline = true
        Task {
            defer { pickingOnline = false }
            let ready = await fetched(list)
            guard request.id == film, !chosenByHand, !ready.isEmpty else { return }
            let timings = await timings(ready.map { subtitles.cues[$0.s.url] ?? [] })
            guard request.id == film, !chosenByHand, let i = SubtitlePreflight.pick(timings) else { return }
            // One that would first have to be moved is no better than what already fits.
            if let now, SubLang.score(now.lang ?? "", langs) >= SubLang.score(ready[i].s.lang, langs), timings[i] == .shifted || timings[i] == .drifting { return }
            log.info("subtitle picked from \(ready.count), \(timings.map(\.rawValue).joined(separator: ","), privacy: .public)")
            pickedOnline = ready[i].file
            await show(ready[i].file, ready[i].s, byHand: false)
        }
    }

    /// The few best, side by side; those that can't be had are left out.
    private func fetched(_ list: [OnlineSubtitle]) async -> [(s: OnlineSubtitle, file: String)] {
        let duration = state.duration
        let asks = list.map { s in Task { await subtitles.fetch(s, duration: duration) } }
        var out: [(OnlineSubtitle, String)] = []
        for (s, ask) in zip(list, asks) { if case .file(let f) = await ask.value { out.append((s, f)) } }
        return out
    }

    /// How each fits the film's sound, heard in a few places. A torrent isn't listened to: what isn't there yet
    /// would have to be fetched out of turn.
    private func timings(_ all: [[SubCue]]) async -> [SubtitlePreflight.Timing] {
        let duration = state.duration ?? 0
        func judged(_ m: [SubtitlePreflight.Measure?]) -> [SubtitlePreflight.Timing] { zip(all, m).map { SubtitlePreflight.timing($1, cues: $0, duration: duration) } }
        let none = judged(all.map { _ in nil })
        guard duration >= 60, let film = syncFilm, let engine = app?.subtitleEngine(), let kind = SyncRequest.Kind(url: film.url, infoHash: film.infoHash), kind != .torrent else { return none }
        let session = UUID().uuidString, sync = engine.subtitleSync
        if film.home != nil { await sync.trust(film.url) }
        let source = SubtitleSync.Source(url: film.url, headers: film.headers, audio: state.audioTracks.firstIndex(where: \.selected).map { "0:a:\($0)" }, duration: duration, session: session)
        let cues = all.map { $0.map { [$0.start, $0.end] } }
        guard let heard = await OnlineSubtitles.within(SubtitlePreflight.patience, { try? await sync.trial(source, cues) }) else {
            await sync.cancel(session: session)
            return none
        }
        return judged(all.indices.map { i in heard.first { $0.id == String(i) }.flatMap(\.measure) })
    }

    /// The one chosen for this film before, straight from where it was.
    private func bringBack(_ url: String) {
        guard let s = subtitles.found.first(where: { $0.id == url })?.subtitle ?? appModel.flatMap({ SubtitleMemory($0.store).get(request.subtitleFilm.memoryKey) }).flatMap(SubtitleMemory.online) else { return }
        let film = request.id
        pickingOnline = true
        Task {
            defer { pickingOnline = false }
            let answer = await subtitles.fetch(s, duration: state.duration)
            guard request.id == film, !chosenByHand else { return }
            if case .file(let file) = answer { chosenByHand = true; await show(file, s, byHand: false) } else { sayLost() }
        }
    }

    private func sayLost() {
        chosenByHand = true
        tools.tell(tr("The saved subtitle could not be restored. Choose a subtitle."))
    }

    /// Once the film runs and the first search is over: those made for this very file.
    func lookByFile() {
        guard subtitles.searched, !subtitles.searching, cameUp, !state.loading, let film = syncFilm else { return }
        subtitles.lookByFile(film) { [weak self] in self?.pickOnline(late: true) }
    }

    private func show(_ file: String, _ s: OnlineSubtitle, byHand: Bool) async {
        let film = request.id, lang = SubLang.offered(s.lang) ?? s.lang
        if let t = state.subtitleTracks.first(where: { $0.externalFilename == file }) { player.select(.sub, number: t.number) }
        else { player.addSubtitle(file, title: s.releaseName ?? s.from, lang: lang) }
        guard byHand else { return }
        noteChoice { $0.text = langKey(lang) }
        for _ in 0..<30 {
            guard request.id == film else { return }
            if let t = state.subtitleTracks.first(where: \.selected), t.externalFilename == file { sync.picked(t, link: s.url); return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: Files

    func chooseSubtitleFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sub"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard let window = Self.window else { return }
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.load(subtitle: url) }
        }
    }

    func load(subtitle url: URL, dropped: Bool = false) {
        chosenByHand = true
        picks += 1
        subtitles.dropTranslations()
        Task {
            let path = url.path(percentEncoded: false)
            guard await player.run(["sub-add", path, "select", url.deletingPathExtension().lastPathComponent]) == nil else {
                tools.tell(dropped ? tr("Couldn't load {name}", ["name": url.lastPathComponent]) : tr("Couldn't load that subtitle file. Try another."), for: 3)
                return
            }
            tools.tell(dropped ? tr("Loaded {name}", ["name": url.lastPathComponent]) : tr("Imported and now playing"), for: 3)
            for _ in 0..<20 {
                if let t = state.subtitleTracks.first(where: \.selected), t.externalFilename == path { sync.picked(t); return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func moveSubtitles(by: Double) { moveSubtitles(to: state.subtitleDelay + by) }

    func moveSubtitles(to: Double) {
        let to = min(max(to, -600), 600)
        player.set("sub-delay", String(format: "%.3f", to))
        tracks.moved(subtitles: to)
        if tools.bar != .sync { tools.sayDelay() }
    }
}

extension PlaybackRequest {
    /// The film as subtitles are looked for: by its ids and numbers, and by its file.
    var subtitleFilm: SyncFilm {
        let hints = source?.stream.behaviorHints, name = [hints?.filename, hints?.fileName, home?.copy.version.filename, isRemote ? source?.stream.title : fileName]
        var f = SyncFilm(url: url, title: title, videoId: videoId, season: numbers?.season, episode: numbers?.episode, minutes: file?.runtime, addon: addon,
                         release: name.lazy.compactMap { $0 }.first { !$0.isEmpty })
        f.size = hints?.videoSize.map { Int($0) } ?? file?.size
        f.hash = hints?.videoHash
        f.home = home == nil ? nil : kept
        return f
    }
}

extension SubtitleSync.Trial {
    var measure: SubtitlePreflight.Measure? {
        guard counts, let i = identity else { return nil }
        func q(_ q: Quality) -> SubtitlePreflight.Quality { .init(ncc: q.ncc, coverage: q.coverage, z: q.z) }
        return .init(asIs: q(i), best: best.map(q), offset: offsetSec, ratio: ratio)
    }
}
