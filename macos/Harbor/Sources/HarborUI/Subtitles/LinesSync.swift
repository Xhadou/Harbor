import Foundation
import HarborEngine
import HarborKit
import HarborPlayer
import Observation

/// "Live sync" (use-text-sync.ts): the viewer points at the line just heard, and the subtitle moves there.
/// A second line far from the first also gives the rate, and a stretch of lines can be moved by itself.
@MainActor
@Observable
final class LinesSync {
    enum Stage { case closed, reading, unread, ready }

    private(set) var stage = Stage.closed
    private(set) var cues: [SubCue] = []
    /// The lines where they are now.
    private(set) var moved: [SubCue] = []
    private(set) var points: [SyncByLines.Point] = []
    private(set) var nudge = 0.0
    private(set) var parts: [SyncByLines.Part] = []
    private(set) var from: Int?
    private(set) var to: Int?
    /// One stretch is being fixed, not the whole.
    private(set) var bySection = false
    private(set) var saving = false
    private(set) var failed = false
    /// The line being said, and how far lines move there; both kept by `tick`.
    private(set) var now: Int?
    private(set) var delta = 0.0
    /// The line the viewer is on, by a click or the arrow keys.
    var lit: Int?
    var query = "" { didSet { if query != oldValue, !words.isEmpty { following = false; lit = match } } }
    /// The list goes along with the film until it is scrolled away.
    var following = true

    var isOpen: Bool { stage != .closed }
    var isDirty: Bool { !points.isEmpty || nudge != base || !parts.isEmpty }
    var range: ClosedRange<Int>? { from.flatMap { a in to.map { min(a, $0)...max(a, $0) } } }
    var words: String { query.trimmingCharacters(in: .whitespaces).lowercased() }
    private var match: Int? { let w = words; return cues.firstIndex { $0.text.lowercased().contains(w) } }
    private func delta(at t: Double) -> Double { SyncByLines.shift(points, nudge: nudge)(t) }

    @ObservationIgnored private weak var owner: (any SyncPlayer)?
    /// Where a timing that was saved goes.
    @ObservationIgnored private let store: (any Store)?
    @ObservationIgnored private let saved: URL?
    @ObservationIgnored private unowned let sync: SyncSession
    @ObservationIgnored private var base = 0.0
    @ObservationIgnored private var format = SubtitleFile.Format.srt
    @ObservationIgnored private var source: Track?
    @ObservationIgnored private var film: SyncFilm?
    @ObservationIgnored private var preview: String?
    @ObservationIgnored private var mine: Set<String> = []
    @ObservationIgnored private var work: Task<Void, Never>?

    init(_ sync: SyncSession, owner: (any SyncPlayer)?, store: (any Store)?, saved: URL?) { self.sync = sync; self.owner = owner; self.store = store; self.saved = saved }

    var isPlaying: Bool { owner?.player.state.paused == false }
    var position: Double { owner?.player.state.position ?? 0 }
    func playPause() { owner?.player.togglePause() }
    private var selected: Track? { owner?.player.state.subtitleTracks.first(where: \.selected) }

    // MARK: In and out

    func open() {
        guard stage == .closed, let owner, let film = owner.syncFilm, let track = selected else { return }
        sync.makeRoom()
        self.film = film; source = track; mine = []; preview = nil
        points = []; parts = []; from = nil; to = nil; bySection = false; failed = false; saving = false; cues = []; moved = []
        now = nil; lit = nil; query = ""; following = true
        stage = .reading
        work = Task {
            base = await owner.player.subtitleDelay()
            nudge = base
            let read = await sync.lines(of: track, film)
            guard !Task.isCancelled, stage == .reading else { return }
            guard let read, !read.cues.isEmpty else { stage = .unread; return }
            format = read.format == .vtt ? .vtt : .srt
            cues = read.cues
            moved = SyncByLines.apply(cues, [], nudge: nudge)
            follow()
            stage = .ready
        }
    }

    /// Another film, or a subtitle picked elsewhere: nothing here fits any more.
    func tick() {
        guard isOpen, let source else { return }
        guard owner?.syncFilm?.key == film?.key, let t = selected, t.number == source.number || t.externalFilename.map(mine.contains) == true else {
            owner?.player.setSubtitleDelay(owner?.syncFilm?.key == film?.key ? base : 0)
            dropPreview()
            return leave()
        }
        if stage == .ready { follow() }
    }

    private func follow() {
        guard let at = owner?.player.state.position else { return }
        let i = Self.line(moved, at: at), d = delta(at: at)
        if i != now { now = i }
        if d != delta { delta = d }
    }

    private static func line(_ cues: [SubCue], at t: Double) -> Int? {
        var lo = 0, hi = cues.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if t < cues[mid].start { hi = mid - 1 } else if t >= cues[mid].end { lo = mid + 1 } else { return mid }
        }
        return nil
    }

    func discard() {
        if let player = owner?.player, let source, isOpen {
            if selected?.number != source.number { player.select(.sub, number: source.number) }
            dropPreview()
            player.setSubtitleDelay(base)
        }
        leave()
    }

    private func leave() {
        work?.cancel()
        work = nil; source = nil; film = nil; preview = nil
        stage = .closed
    }

    // MARK: Moving

    /// The line is being said right now.
    func align(_ i: Int) {
        guard stage == .ready, cues.indices.contains(i), let at = owner?.player.state.position else { return }
        let line = cues[i].start
        if let range {
            let part = SyncByLines.Part(lines: range, offset: at - line - delta(at: line))
            parts = parts.filter { $0.lines != range } + [part]
            from = nil; to = nil
        } else {
            let p = SyncByLines.Point(line: line, heard: at)
            points = points.count < 2 ? points + [p] : [points[0], p]
            nudge = 0
        }
        show()
    }

    func nudge(by d: Double) { nudge = ((nudge + d) * 1000).rounded() / 1000; show() }

    func reset() {
        points = []; nudge = 0; parts = []; from = nil; to = nil
        show()
    }

    func seek(to i: Int) { if cues.indices.contains(i) { owner?.player.seek(to: cues[i].start) } }

    func toggleSection() { bySection.toggle(); from = nil; to = nil; lit = nil }

    /// A line was pressed: an end of the stretch while those are asked for, else the line to act on.
    func press(_ i: Int) {
        if bySection, from == nil { from = i } else if bySection, to == nil { to = i } else { lit = lit == i ? nil : i }
    }

    /// Up and down go through the lines from the one being said; Return aligns the line it is on.
    func move(_ by: Int) {
        guard !cues.isEmpty else { return }
        following = false
        let here = now ?? moved.lastIndex { $0.start <= position } ?? 0
        lit = min(max(lit.map { $0 + by } ?? here, 0), cues.count - 1)
    }

    func enter() {
        guard let i = lit else { return }
        if bySection, range == nil { press(i) } else { align(i); lit = nil }
    }

    /// One shift for the whole film is mpv's own delay; anything else is a file of its own.
    private var isConstant: Bool { points.count <= 1 && parts.isEmpty }

    private func show() {
        guard let player = owner?.player, let source else { return }
        moved = SyncByLines.apply(cues, points, nudge: nudge, parts: parts)
        follow()
        work?.cancel()
        if isConstant {
            if preview != nil { player.select(.sub, number: source.number); dropPreview() }
            player.setSubtitleDelay(delta(at: 0))
            return
        }
        let moved = moved, format = format
        work = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let file = write(moved, format, "preview-\(UUID().uuidString)", in: sync.folder) else { return }
            let old = preview
            mine.insert(file); preview = file
            player.addSubtitle(file, title: tr("Preview"), lang: source.lang)
            player.setSubtitleDelay(0)
            if let old { remove(old) }
        }
    }

    private func dropPreview() {
        if let preview { remove(preview) }
        preview = nil
    }

    private func remove(_ file: String) {
        if let t = owner?.player.state.subtitleTracks.first(where: { $0.externalFilename == file }) { owner?.player.command(["sub-remove", String(t.number)]) }
        try? FileManager.default.removeItem(atPath: file)
    }

    private func write(_ cues: [SubCue], _ format: SubtitleFile.Format, _ name: String, in folder: URL) -> String? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appending(path: "\(name).\(format.rawValue)")
        guard (try? SubtitleFile.written(cues, as: format).write(to: file, atomically: true, encoding: .utf8)) != nil else { return nil }
        return file.path(percentEncoded: false)
    }

    // MARK: Keeping it

    /// Written as a subtitle of its own, which this film opens with from now on.
    func save() {
        guard stage == .ready, isDirty, !saving, let store, let saved, let player = owner?.player, let source, let film else { return }
        saving = true; failed = false
        work?.cancel()
        let before = isConstant ? delta(at: 0) : 0
        let name = "synced-\(Self.name(film, source))-\(UUID().uuidString.lowercased())"
        work = Task {
            guard let file = write(moved, format, name, in: saved) else { saving = false; failed = true; return }
            let title = "Synced (\(format.rawValue.uppercased()))" + (source.title.map { $0.isEmpty ? "" : " · \($0)" } ?? "")
            mine.insert(file)
            // The timing is in the file now.
            player.setSubtitleDelay(0)
            player.addSubtitle(file, title: title, lang: source.lang)
            for _ in 0..<50 where selected?.externalFilename != file { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            saving = false
            guard selected?.externalFilename == file else { player.setSubtitleDelay(before); failed = true; return }
            dropPreview()
            sync.handOver()
            SubtitleMemory(store).set(film.memoryKey, [
                ("source", JSON(file)), ("imported", true), ("lang", JSON(source.lang)), ("title", JSON(title)), ("subId", JSON("synced:\(name).\(format.rawValue)")),
                ("provider", "Harbor Live Sync"), ("providerDerived", false), ("format", JSON(format.rawValue)), ("matchScore", 10_000), ("matchConfidence", "exact"),
                ("streamKey", JSON(film.streamKey)),
            ])
            leave()
        }
    }

    /// The released app's name for a subtitle of a film: FNV-1a over UTF-16.
    private static func name(_ film: SyncFilm, _ t: Track) -> String {
        let h = "\(film.title.id)||\(t.externalFilename ?? "")".utf16.reduce(UInt32(0x811c_9dc5)) { ($0 ^ UInt32($1)) &* 0x0100_0193 }
        return String(format: "%08x", h)
    }
}
