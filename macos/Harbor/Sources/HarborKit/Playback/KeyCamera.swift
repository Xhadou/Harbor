import Foundation
import os

/// The seek bar's pictures straight from the film's file: its index says where the key pictures lie, each is one
/// short read, several at a time, and the device's own decoder does the rest. So the whole film is covered within
/// seconds. A file without such an index, or one the device can't decode, goes to `otherwise`.
public final class KeyCamera: FilmCamera {
    public struct Limits: Sendable {
        /// Pictures over the whole film, how close at most, and what they may cost.
        public var most = 240, apart = 10.0, budget = 120 << 20
        /// Reads at a time.
        public var together = 5
        public init() {}
        public init(most: Int, apart: Double, budget: Int, together: Int) { (self.most, self.apart, self.budget, self.together) = (most, apart, budget, together) }
    }

    public let taken: AsyncStream<FilmPicture>
    private let done: AsyncStream<FilmPicture>.Continuation
    private let limits: Limits
    private let reach: @Sendable () -> (any FilmBytes)?
    private let otherwise: @Sendable () async -> (any FilmCamera)?
    private static let log = Logger(subsystem: "app.harbor", category: "pictures")

    struct State {
        var index: FilmIndex?, decoder: KeyDecoder?, file: (any FilmBytes)?
        var began = false, over = false
        /// The other way of taking them, once this one is no use.
        var other: (any FilmCamera)?
        var known: Set<Int> = [], had: Set<Int> = [], going: Set<Int> = []
        var asked: Double?, near: [Double] = [], along: [Int] = [], pointed = false, duration: Double?, workers = 0
        /// The length `along` was laid out for.
        var laid: Double?
        var running = 0, good = 0, bad = 0, spent = 0, sizes: [Int] = [], slow = false
        var tasks: [Int: Task<Void, Never>] = [:], next = 0
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    public init(_ url: String, headers: [String: String], limits: Limits = Limits(), for use: Meter.Use? = nil, otherwise: @escaping @Sendable () async -> (any FilmCamera)?) {
        (self.limits, self.otherwise) = (limits, otherwise)
        reach = {
            if url.lowercased().hasPrefix("http") { return FilmReach(url, headers: headers, connections: limits.together + 2, for: use) }
            return FilmFile(url.hasPrefix("file:") ? URL(string: url)?.path ?? url : url)
        }
        (taken, done) = AsyncStream.makeStream()
    }

    deinit { stop() }

    public func open() async -> Bool { true }
    public func prepare() async { begin() }

    static func bucket(_ s: Double) -> Int { Int((s / 2).rounded()) }

    // MARK: Opening

    private func begin() {
        guard state.withLockUnchecked({ s in defer { s.began = true }; return !s.began && !s.over }) else { return }
        hold { [weak self, reach] in
            guard let file = reach() else { await self?.turn("no way to read it"); return }
            self?.state.withLockUnchecked { $0.file = file }
            for trial in 0..<3 {
                do {
                    let index = try await FilmIndex.read(AnyFilmBytes(file)), decoder = try KeyDecoder(index)
                    guard let self else { return }
                    self.state.withLockUnchecked { s in s.index = index; s.decoder = decoder }
                    self.pump()
                    return
                } catch {
                    if Task.isCancelled || self == nil { return }
                    // The network may be back in a moment; the file won't be another.
                    if trial < 2, error is URLError || error is FilmReach.Refused { try? await Task.sleep(for: .seconds(1 + trial * 2)); continue }
                    await self?.turn(Log.kind(error))
                    return
                }
            }
        }
    }

    /// From here on the other camera takes them.
    private func turn(_ why: String) async {
        Self.log.notice("key pictures: \(why, privacy: .public)")
        guard let camera = await otherwise() else { return }
        let was = state.withLockUnchecked { s -> State? in
            guard !s.over, s.other == nil else { return nil }
            s.other = camera
            return s
        }
        guard let was else { camera.stop(); return }
        camera.know(was.known)
        guard await camera.open() else { return }
        await camera.prepare()
        if let at = was.asked, let data = await camera.picture(at: at) { done.yield(FilmPicture(at, data)) }
        await camera.prefetch(was.near, pointed: was.pointed, duration: was.duration, helpers: max(0, was.workers - 1))
        for await p in camera.taken { done.yield(p) }
    }

    /// Runs with the camera and ends with it.
    private func hold(_ work: @escaping @Sendable () async -> Void) {
        state.withLockUnchecked { s in
            guard !s.over else { return }
            let id = s.next
            s.next += 1
            s.tasks[id] = Task.detached(priority: .userInitiated) { [weak self] in
                await work()
                self?.state.withLockUnchecked { _ = $0.tasks.removeValue(forKey: id) }
            }
        }
    }

    public func stop() {
        let was = state.withLockUnchecked { s in defer { s.over = true; s.tasks = [:]; s.file = nil; s.decoder = nil }; return s }
        guard !was.over else { return }
        was.tasks.values.forEach { $0.cancel() }
        (was.file as? FilmReach)?.stop()
        was.other?.stop()
        done.finish()
    }

    // MARK: What is wanted

    public func know(_ places: Set<Int>) {
        state.withLockUnchecked { s in s.known.formUnion(places); return s.other }?.know(places)
    }

    public func place(for seconds: Double) -> Double {
        state.withLockUnchecked { s in s.other == nil ? s.index.flatMap { i in i.nearest(to: seconds).map { i.keys[$0].seconds } } : nil } ?? seconds
    }

    public func picture(at seconds: Double) async -> Data? {
        begin()
        if let other = state.withLockUnchecked({ s in s.asked = seconds; return s.other }) { return await other.picture(at: seconds) }
        pump()
        return nil
    }

    public func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async {
        if !places.isEmpty { begin() }
        let other = state.withLockUnchecked { s in
            (s.near, s.pointed, s.duration) = (places, pointed, duration)
            s.workers = places.isEmpty ? 0 : min(limits.together, helpers + 1)
            return s.other
        }
        if let other { return await other.prefetch(places, pointed: pointed, duration: duration, helpers: helpers) }
        pump()
    }

    /// The next key picture to read, and whether somebody waits for it.
    static func next(_ s: inout State, _ limits: Limits) -> Int? {
        guard let index = s.index, s.decoder != nil, !s.over, s.other == nil else { return nil }
        func free(_ i: Int) -> Bool { !s.had.contains(i) && !s.going.contains(i) && !s.known.contains(bucket(index.keys[i].seconds)) }
        // Two more than there else are, so that it never waits for those nobody asked for.
        if let at = s.asked, s.running < limits.together + 2 {
            s.asked = nil
            if let i = index.nearest(to: at), free(i) { return i }
        }
        guard s.running < (s.slow ? min(1, s.workers) : s.workers) else { return nil }
        if let duration = s.duration, s.laid != duration {
            s.laid = duration
            var seen = Set<Int>()
            s.along = PicturePlaces.spread(over: duration, most: limits.most, apart: limits.apart).compactMap { index.nearest(to: $0) }.filter { seen.insert($0).inserted }
        }
        func near() -> Int? { s.near.lazy.compactMap { index.nearest(to: $0) }.first(where: free) }
        func along() -> Int? {
            while let i = s.along.first {
                s.along.removeFirst()
                if free(i) { return s.spent < limits.budget ? i : nil }
            }
            return nil
        }
        // Near the pointer first; with nobody there, a few along the whole film go before the ones ahead of it.
        return s.pointed || s.good >= 48 ? near() ?? along() : along() ?? near()
    }

    private func pump() {
        while true {
            let job = state.withLockUnchecked { s -> (Int, FilmIndex, KeyDecoder, any FilmBytes)? in
                guard let file = s.file, let i = Self.next(&s, limits), let index = s.index, let decoder = s.decoder else { return nil }
                s.going.insert(i)
                s.running += 1
                return (i, index, decoder, file)
            }
            guard let (i, index, decoder, file) = job else { return }
            hold { [weak self] in await self?.take(i, index, decoder, AnyFilmBytes(file)) }
        }
    }

    // MARK: Taking one

    /// How much to read at once: most of the last ones would have been in it.
    static func guess(_ sizes: [Int], width: Int) -> Int {
        guard sizes.count >= 3 else { return width > 2000 ? 640 << 10 : 256 << 10 }
        let sorted = sizes.sorted()
        return min(max(sorted[sorted.count * 4 / 5] * 5 / 4, 64 << 10), 8 << 20)
    }

    private func take(_ i: Int, _ index: FilmIndex, _ decoder: KeyDecoder, _ file: AnyFilmBytes) async {
        var picture: Data?, fault: (any Error)?
        do { picture = try await lit(i, index, decoder, file) } catch { fault = error }
        if Task.isCancelled { return }
        let passing = fault is URLError || fault is FilmReach.Refused || fault is CancellationError
        let useless = state.withLockUnchecked { s in
            s.going.remove(i)
            s.running -= 1
            if picture != nil { s.good += 1; s.had.insert(i); s.slow = false } else if !passing { s.bad += 1; s.had.insert(i) }
            // The host has had enough of so many at a time.
            if let r = fault as? FilmReach.Refused, [403, 429, 503, 509].contains(r.status) { s.slow = true }
            return s.good == 0 && s.bad >= 3 && s.other == nil
        }
        if useless {
            let why = "not to be decoded: \(fault.map { "\($0)" } ?? "")"
            hold { [weak self] in await self?.turn(why) }
            return
        }
        if picture != nil || !passing { done.yield(FilmPicture(index.keys[i].seconds, picture)) }
        if passing { try? await Task.sleep(for: .seconds(2)) }
        pump()
    }

    /// The picture there, or one just beside it where the film is black for a moment.
    private func lit(_ i: Int, _ index: FilmIndex, _ decoder: KeyDecoder, _ file: AnyFilmBytes) async throws -> Data {
        var first: Data?
        for at in [i, i + 1, i - 1, i + 2] where index.keys.indices.contains(at) && abs(index.keys[at].seconds - index.keys[i].seconds) < 15 {
            do {
                let guess = state.withLockUnchecked { Self.guess($0.sizes, width: index.width) }
                let data = try await index.picture(at, of: file, guess: guess)
                state.withLockUnchecked { s in
                    s.spent += data.count
                    s.sizes = s.sizes.suffix(23) + [data.count]
                }
                let p = try await decoder.picture(data)
                if !p.dark { return p.jpeg }
                first = first ?? p.jpeg
            } catch { if first == nil { throw error } }
        }
        return first!
    }
}

private struct AnyFilmBytes: FilmBytes {
    let file: any FilmBytes
    init(_ file: any FilmBytes) { self.file = file }
    func read(_ from: Int, _ count: Int) async throws -> [UInt8] { try await file.read(from, count) }
}
