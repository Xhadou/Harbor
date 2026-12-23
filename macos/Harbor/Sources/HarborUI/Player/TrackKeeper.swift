import CryptoKit
import Foundation
import HarborKit
import HarborPlayer

extension Track {
    var facts: TrackFacts {
        TrackFacts(number: number, lang: lang, title: title, codec: codec, channels: channels, external: external, isDefault: isDefault, forced: forced)
    }
}

/// What the viewer set for this title and for this very file, brought back when it is opened again, and the
/// language the title was made in (use-track-autoload.ts).
@MainActor
final class TrackKeeper {
    private unowned let model: PlayerModel
    /// What was set for this file before.
    private var before: FilmTracks?
    /// The language the title was made in, once that is known.
    private(set) var original: String?
    /// The viewer picked the sound: nothing else does.
    private(set) var audioByHand = false
    private var asking: Task<Void, Never>?
    private var restoring: Task<Void, Never>?
    /// The subtitle that was last given its place in time.
    private var settled: String?

    init(model: PlayerModel) { self.model = model }

    private var app: AppModel? { model.appModel }
    private var film: SyncFilm { model.request.subtitleFilm }
    /// The release, which says nothing of who is signed in; a bare link is only kept as a hash.
    private var file: String { film.home ?? film.streamKey ?? Self.hash(film.url) }

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined() }

    // MARK: A film begins

    func begin() {
        asking?.cancel(); restoring?.cancel()
        original = nil; audioByHand = false; settled = nil; before = nil
        let r = model.request
        guard let app, !r.isLive else { return }
        before = app.active.flatMap { FilmTrackMemory(app.store).get(profile: $0.syncId, film: film.memoryKey, file: file) }
        guard app.trackDefaults.audioLangs.contains(originalLanguage), let browse = app.browse else { return }
        original = browse.language(r.title.id)
        guard original == nil else { return }
        asking = Task { [weak self] in
            guard let l = await browse.madeIn(r.title), !l.isEmpty, let self, !Task.isCancelled, self.model.request.id == r.id else { return }
            self.original = l
            self.model.pickSound()
        }
    }

    /// The sound this file was heard in before; nil where none was kept.
    func sound(in tracks: [Track]) -> Track? {
        guard let kept = before?.audio else { return nil }
        let found = kept.find(in: tracks.map(\.facts))
        if found == nil {
            before?.audio = nil
            model.tools.tell(tr("The saved audio track could not be restored. Choose an audio track."))
        }
        return found.flatMap { f in tracks.first { $0.number == f.number } }
    }

    func soundReady() {
        if let d = before?.audioDelay { before?.audioDelay = nil; model.player.set("audio-delay", String(format: "%.3f", d)) }
    }

    // MARK: Each subtitle

    /// Called a few times a second: another subtitle starts where the viewer last had one of its kind.
    func tick() {
        guard model.cameUp, !model.request.isLive, !model.cast.active, !model.sync.byLines.isOpen else { return }
        let t = model.state.subtitleTracks.first(where: \.selected), key = "\(model.state.files)|\(t?.number ?? 0)"
        guard key != settled else { return }
        settled = key
        model.fitNotes(to: t)
        // Moved by the app itself, from where the one before it stood.
        guard let t, !model.sync.wrote(t) else { return }
        // A timing kept by hand is in the file.
        model.sync.startFrom(SyncSession.isMade(t) ? 0 : model.showTracks?.delay(outside: t.external) ?? 0)
        guard let rate = before?.rate, before?.rateOf == Self.name(t) else { return }
        restoring?.cancel()
        restoring = Task { [weak self] in
            // The one before gives its own rate back first.
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, self.settled == key else { return }
            await self.model.rate.read()
            if await !self.model.rate.bringBack(rate), self.settled == key { self.model.tools.tell(tr("The saved subtitle timing could not be restored.")) }
        }
    }

    private static func name(_ t: Track) -> String { t.external ? hash(t.externalFilename ?? "") : "\(t.number)|\(langKey(t.lang))" }

    // MARK: What the viewer sets

    private func change(_ change: (inout FilmTracks) -> Void) {
        guard let app, let id = app.active?.syncId, !model.request.isLive else { return }
        FilmTrackMemory(app.store).change(profile: id, film: film.memoryKey, file: file, change)
    }

    func picked(sound t: Track) { audioByHand = true; change { $0.audio = KeptAudio(t.facts) } }
    func moved(sound seconds: Double) { change { $0.audioDelay = abs(seconds) < 0.001 ? nil : seconds } }

    func moved(subtitles seconds: Double) {
        guard let t = model.state.subtitleTracks.first(where: \.selected), !model.request.isLive else { return }
        // What the sound put right is not the viewer's.
        let own = seconds - model.sync.shift
        model.noteChoice { $0.delay = (own * 1000).rounded() / 1000; $0.delayOutside = t.external }
    }

    func set(rate: Double?) {
        let t = model.state.subtitleTracks.first(where: \.selected)
        change { $0.rate = rate; $0.rateOf = rate == nil ? nil : t.map(Self.name) }
    }

    func stop() { asking?.cancel(); restoring?.cancel() }
}
