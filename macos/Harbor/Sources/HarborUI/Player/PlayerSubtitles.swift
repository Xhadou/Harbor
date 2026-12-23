import AppKit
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
        f.url = opened.url; f.headers = opened.headers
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

    func pickSecond(_ t: Track?) { player.set("secondary-sid", t.map { String($0.number) } ?? "no") }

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

    private func showWhenReady(_ s: OnlineSubtitle, _ film: PlaybackRequest.ID) {
        subtitles.wait(for: s, duration: state.duration) { [weak self] file in
            Task { if self?.request.id == film { await self?.show(file, s, byHand: true) } }
        }
    }

    /// What the viewer chose for this film before, else the best in the languages asked for; the next
    /// ones where that can't be had.
    func pickOnline() {
        guard !chosenByHand, !pickingOnline else { return }
        let list: [OnlineSubtitle]
        switch sync.choice {
        case .off, .track, .file: return
        case .link(let url):
            if let s = subtitles.found.first(where: { $0.id == url })?.subtitle { list = [s] } else if subtitles.searched { fallthrough } else { return }
        case nil:
            guard !textOff, !onlyForced, !state.subtitleTracks.contains(where: \.selected) else { return }
            list = Array(subtitles.automatic.prefix(3))
        }
        guard !list.isEmpty else { return }
        let film = request.id
        pickingOnline = true
        Task {
            defer { pickingOnline = false }
            for s in list {
                guard case .file(let file) = await subtitles.fetch(s, duration: state.duration) else { continue }
                if request.id == film, !chosenByHand { await show(file, s, byHand: false) }
                return
            }
        }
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
        player.set("sub-delay", String(format: "%.3f", min(max(to, -600), 600)))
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
