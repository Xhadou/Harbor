import Foundation
import HarborEngine
import HarborKit
import os

/// The seek bar's pictures from the engine, which has a second mpv for them.
final class EngineCamera: FilmCamera {
    let taken: AsyncStream<FilmPicture>
    private let engine: Engine, source: OpenedSource
    private let done: AsyncStream<FilmPicture>.Continuation
    private let session = OSAllocatedUnfairLock<Thumbnails.Session?>(initialState: nil)
    private let hearing = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    init(_ source: OpenedSource, engine: Engine) {
        (self.source, self.engine) = (source, engine)
        (taken, done) = AsyncStream.makeStream()
    }

    func open() async -> Bool {
        guard let opened = try? await engine.thumbnails.open(source.url, headers: source.headers) else { return false }
        session.withLock { $0 = opened }
        let events = engine.events, done = done
        hearing.withLock {
            $0 = Task {
                for await event in events {
                    if Task.isCancelled { return }
                    if case .thumbnail(let p) = event, p.session == opened.id { done.yield(FilmPicture(p.time, p.jpeg)) }
                }
            }
        }
        return true
    }

    func prepare() async { try? await session.withLock(\.self)?.prepare() }
    func picture(at seconds: Double) async -> Data? { try? await session.withLock(\.self)?.picture(at: seconds) }

    func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async {
        try? await session.withLock(\.self)?.prefetch(places, duration: duration, helpers: min(helpers, 2))
    }

    func stop() {
        hearing.withLock { $0?.cancel(); $0 = nil }
        done.finish()
        session.withLock { $0 = nil }
        if Engine.shared.isRunning { Task { try? await Engine.shared.thumbnails.stop() } }
    }
}
