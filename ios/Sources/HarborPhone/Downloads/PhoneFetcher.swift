import Foundation
import HarborEngine
import HarborKit

/// Brings files while the app is closed too: the system does it, in a session it finds again by its name, and wakes
/// the app when it is through. What was stopped is kept beside the file's place as the system's own note of where it was.
@MainActor
final class PhoneFetcher: FetchesFiles {
    static let shared = PhoneFetcher(DownloadPlace.own.folder, mobile: DownloadHost.mayUseMobileData()) { mobile in
        let c = URLSessionConfiguration.background(withIdentifier: name)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.allowsCellularAccess = mobile
        c.httpMaximumConnectionsPerHost = perHost
        return c
    }
    static let name = "\(AppPaths.bundleId).downloads"

    typealias Steps = AsyncThrowingStream<Downloads.Progress, any Error>

    private struct Running {
        /// Nil while one session gives way to the next.
        var task: URLSessionDownloadTask?
        let file: URL
        /// Whoever watches it here. Nobody does after a start in the background.
        var line: Steps.Continuation?
        var received: Int64 = 0
        /// The furthest it ever was.
        var furthest: Int64 = 0
        /// Broken off so often without getting any further.
        var breaks = 0
        /// Begun again from nothing so often, because the server knows no other way.
        var starts = 0
        /// The server has sent something, and how long it could have but didn't.
        var heard = false
        var quiet = Duration.zero
        var stage = Stage.on
    }
    /// `stops`: what the system says of it from now on isn't news. `moves`: to the next session, and `leaves`: stopped meanwhile.
    private enum Stage { case on, stops, moves, leaves }

    private let folder: URL
    private let make: (Bool) -> URLSessionConfiguration
    private let hands: Hands
    private var session: URLSession
    private var mobile: Bool
    private var running: [String: Running] = [:]
    /// Whether a file's last bytes came over the mobile network, as the system tells once it is through.
    private var overMobile: [String: Bool] = [:]
    /// How those ended that nobody was watching yet.
    private var ended: [String: any Error] = [:]
    private var found: Task<Void, Never>?
    private var turning: Task<Void, Never>?
    private var said: (() -> Void)?
    private let born = ContinuousClock.now
    /// Those whose server took the question and says nothing, told whenever they change.
    var silent: ((Set<String>) -> Void)?
    private var told: Set<String> = []
    private var listening: Task<Void, Never>?
    private let patience: Duration
    private let way: @MainActor () -> DownloadNet.Way
    private static let perHost = 3

    init(_ folder: URL, mobile: Bool = false, patience: Duration = .seconds(60), way: @escaping @MainActor () -> DownloadNet.Way = { DownloadNet.shared.way }, free: @escaping @Sendable () -> Int64 = { DownloadRoom.free() }, _ make: @escaping (Bool) -> URLSessionConfiguration) {
        self.folder = folder; self.mobile = mobile; self.make = make; self.patience = patience; self.way = way
        hands = Hands(folder: folder, free: free)
        // The system may have news at once, and nobody could hear it yet.
        hands.queue.isSuspended = true
        session = URLSession(configuration: make(mobile), delegate: hands, delegateQueue: hands.queue)
        hands.says = { [weak self] id, task, news in DispatchQueue.main.async { MainActor.assumeIsolated { self?.hear(id, task, news) } } }
        hands.isThrough = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.said?(); self?.said = nil } } }
        hands.queue.isSuspended = false
        found = Task { await find() }
    }

    /// iOS started the app for what became of its downloads, and waits to hear that all of it was heard.
    func wakes(_ done: @escaping () -> Void) { said = done }

    /// Those that went on while the app was closed.
    private func find() async {
        for t in await session.allTasks {
            guard let t = t as? URLSessionDownloadTask, let id = Hands.id(t), let name = Hands.file(t), running[id] == nil, t.state == .running || t.state == .suspended else { continue }
            let (breaks, starts) = Hands.tally(t), got = t.countOfBytesReceived
            running[id] = Running(task: t, file: folder.appending(path: name), received: got, furthest: got, breaks: breaks, starts: starts, heard: got > 0)
        }
        listen()
    }

    // MARK: Asked for

    func start(_ r: Downloads.Request) -> Steps {
        guard !FetchTrouble.isInPieces(r.url) else { return Steps { $0.finish(throwing: FetchTrouble.pieces) } }
        guard let url = URL(string: r.url), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return Steps { $0.finish(throwing: FetchTrouble.noFilm) } }
        var q = URLRequest(url: url)
        q.setValue(Self.browser, forHTTPHeaderField: "User-Agent")
        for (k, v) in r.headers { q.setValue(v, forHTTPHeaderField: k) }
        return go(r.id, r.destination) { [q] in $0.downloadTask(with: q) }
    }
    /// Some servers answer nobody else; the Mac's engine says the same.
    private static let browser = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    func resume(_ id: String, _ file: URL, if wanted: @escaping @MainActor () -> Bool = { true }) async -> Steps? {
        await found?.value
        await turning?.value
        // Ended while the app was closed: the system says so in its first moments, if there is no trace of it yet.
        while wanted(), running[id] == nil, ended[id] == nil, !there(file), !there(Self.note(file)), .now - born < .milliseconds(1500) { try? await Task.sleep(for: .milliseconds(50)) }
        if let r = running[id] {
            let steps = Steps { line in
                running[id]?.line = line
                let size = r.task?.countOfBytesExpectedToReceive ?? 0
                // One that waits for its turn doesn't know how far it was.
                if r.received > 0 { line.yield(.started(resumed: r.received, total: size > 0 ? size : nil)) }
            }
            if !wanted() { stop(id) }
            return steps
        }
        if there(file) { return Steps { $0.yield(.finished(Self.size(file))); $0.finish() } }
        guard wanted() else { return Steps { $0.finish() } }
        let why = ended.removeValue(forKey: id)
        guard let note = try? Data(contentsOf: Self.note(file)) else { return why.map { why in Steps { $0.finish(throwing: why) } } }
        try? FileManager.default.removeItem(at: Self.note(file))
        return go(id, file) { $0.downloadTask(withResumeData: note) }
    }

    private func go(_ id: String, _ file: URL, _ make: @escaping (URLSession) -> URLSessionDownloadTask) -> Steps {
        ended[id] = nil
        return Steps { line in
            running[id] = Running(file: file, line: line)
            guard let turning else { return put(id, make(session)) }
            // Nothing can be begun in a session that is being given up.
            Task { await turning.value; if let r = running[id], r.task == nil { put(id, make(session)) } }
        }
    }

    private func put(_ id: String, _ task: URLSessionDownloadTask) {
        guard let r = running[id] else { return task.cancel() }
        Hands.mark(task, id, r.file, breaks: r.breaks, starts: r.starts)
        running[id]?.task = task
        running[id]?.heard = false
        running[id]?.quiet = .zero
        overMobile[id] = nil
        task.resume()
        listen()
    }

    func stop(_ id: String) {
        guard let r = running[id] else { return }
        switch r.stage {
        case .stops, .leaves: return
        case .moves: running[id]?.stage = .leaves
        case .on:
            guard let task = r.task else { return over(id) }
            running[id]?.stage = .stops
            Task { await rest(task, r.file); over(id) }
        }
    }

    /// All of them, also those the system went on with and nobody here has asked for since the app started.
    func stopAll() async {
        await found?.value
        await turning?.value
        for (id, r) in running where r.stage == .on {
            running[id]?.stage = .stops
            if let task = r.task { await rest(task, r.file) }
            over(id)
        }
    }

    private func over(_ id: String) {
        guard let r = running.removeValue(forKey: id) else { return }
        r.line?.yield(.cancelled(there(Self.note(r.file)) ? r.received : 0))
        r.line?.finish()
    }

    /// Ends it, with a note of where it was where the server lets one go on from there.
    private func rest(_ task: URLSessionDownloadTask, _ file: URL) async {
        await withCheckedContinuation { done in
            task.cancel { note in
                if let note { try? note.write(to: Self.note(file), options: .completeFileProtectionUntilFirstUserAuthentication) }
                done.resume()
            }
        }
    }

    /// Without leave for mobile data it was Wi-Fi, whatever the phone is on by now.
    func cameOverMobile(_ id: String) -> Bool? { mobile ? overMobile[id] : false }

    func info(_ file: URL) async throws -> Downloads.FileInfo {
        var folder: ObjCBool = false
        let path = file.path(percentEncoded: false), there = FileManager.default.fileExists(atPath: path, isDirectory: &folder)
        return .init(exists: there, isFile: there && !folder.boolValue, canonicalPath: path)
    }

    func delete(_ file: URL, playing: URL?, inUse: [URL], expected: Downloads.FileInfo?) async throws {
        await turning?.value
        // The system holds what was brought so far, and lets go of it only when the rest is asked for and called off.
        if file.pathExtension == Self.ext, let note = try? Data(contentsOf: file) { session.downloadTask(withResumeData: note).cancel() }
        try FileManager.default.removeItem(at: file)
    }

    // MARK: Mobile data

    /// The rule is the session's, not a file's: all are stopped, and go on where they were in a new one.
    func allow(mobile on: Bool) {
        let before = turning
        let now = Task {
            await before?.value
            await found?.value
            guard on != mobile else { return }
            mobile = on
            for (id, r) in running where r.stage == .on {
                guard let task = r.task else { continue }
                running[id]?.stage = .moves
                await rest(task, r.file)
            }
            let old = session
            await withCheckedContinuation { done in
                hands.whenOver = { done.resume() }
                old.invalidateAndCancel()
            }
            session = URLSession(configuration: make(on), delegate: hands, delegateQueue: hands.queue)
            for (id, r) in running {
                switch r.stage {
                case .moves: again(id)
                case .leaves: over(id)
                case .on, .stops: break
                }
            }
        }
        turning = now
        Task { await now.value; if turning == now { turning = nil } }
    }

    /// From where it was, or from the beginning where the server knows no other way.
    private func again(_ id: String, after wait: TimeInterval = 0) {
        guard let r = running[id], let before = r.task else { return }
        let note = try? Data(contentsOf: Self.note(r.file))
        try? FileManager.default.removeItem(at: Self.note(r.file))
        guard let task = note.map({ session.downloadTask(withResumeData: $0) }) ?? before.originalRequest.map({ session.downloadTask(with: $0) }) else { return end(id, FetchTrouble.network) }
        // The system keeps to it with the app closed.
        if wait > 0 { task.earliestBeginDate = .now + wait }
        running[id]?.stage = .on
        if note == nil {
            running[id]?.received = 0
            r.line?.yield(.started(resumed: 0, total: nil))
        }
        put(id, task)
    }

    // MARK: Heard

    private func hear(_ id: String, _ task: Int, _ news: Hands.News) {
        // Of one before it under the same name it says nothing any more.
        if case .came(let mobile) = news { if running[id].map({ $0.task?.taskIdentifier == task }) ?? true { overMobile[id] = mobile }; return }
        guard let r = running[id] else {
            if case .failed(let why) = news { ended[id] = why }
            return
        }
        // Of one before it under the same name, or on its way out.
        guard r.task?.taskIdentifier == task, r.stage == .on || news.isDone else { return }
        switch news {
        case .goesOn(let from, let total):
            running[id]?.received = from
            running[id]?.heard = true
            r.line?.yield(.started(resumed: from, total: total))
        case .got(let bytes, let total):
            if bytes > r.furthest {
                running[id]?.furthest = bytes
                running[id]?.breaks = 0
                if r.breaks > 0, let task = r.task { Hands.mark(task, id, r.file, breaks: 0, starts: r.starts) }
            }
            // The server didn't go on where it was.
            if bytes < r.received { r.line?.yield(.started(resumed: 0, total: total)) }
            running[id]?.received = bytes
            running[id]?.heard = true
            r.line?.yield(.received(bytes, total: total))
        case .came: break
        case .done(let bytes):
            running[id] = nil
            r.line?.yield(.finished(bytes))
            r.line?.finish()
        case .failed(FetchTrouble.network) where r.breaks < 4:
            let anew = r.heard && !there(Self.note(r.file))
            guard !anew || r.starts < 3 else { return end(id, FetchTrouble.breaksOff) }
            running[id]?.breaks += 1
            if anew { running[id]?.starts += 1 }
            again(id, after: Double(r.breaks) * 5 + 1)
        case .failed(let why): end(id, why)
        }
    }

    private func end(_ id: String, _ why: any Error) {
        let r = running.removeValue(forKey: id)
        if r?.line == nil { ended[id] = why }
        r?.line?.finish(throwing: why)
    }

    // MARK: Silence

    /// Looks every few seconds whether somebody was asked and says nothing. Time the app isn't awake for doesn't count.
    private func listen() {
        guard listening == nil, !running.isEmpty else { return }
        let beat = min(.seconds(5), patience / 4)
        listening = Task { [weak self] in
            repeat { try? await Task.sleep(for: beat) } while self?.count(beat) == true
            self?.listening = nil
        }
    }

    private func count(_ beat: Duration) -> Bool {
        var asked: [String: Int] = [:]
        let waits = DownloadNet.wait(way(), mobile: mobile) != nil
        for (id, r) in running.sorted(by: { $0.value.task?.taskIdentifier ?? 0 < $1.value.task?.taskIdentifier ?? 0 }) {
            guard let task = r.task, r.stage == .on, task.earliestBeginDate.map({ $0 <= .now }) ?? true else { continue }
            let host = task.originalRequest?.url?.host() ?? ""
            asked[host, default: 0] += 1
            // The system asks a server for so many at a time; the others wait for their turn.
            running[id]?.quiet = r.heard || waits || asked[host]! > Self.perHost ? .zero : r.quiet + beat
        }
        let now = Set(running.filter { $0.value.quiet >= patience }.keys)
        if now != told { told = now; silent?(now) }
        return !running.isEmpty
    }

    // MARK: Files

    nonisolated static let ext = "part"
    nonisolated static func note(_ file: URL) -> URL { file.appendingPathExtension("part") }
    private func there(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }
    nonisolated static func size(_ file: URL) -> Int64 { (try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.size] as? NSNumber)?.int64Value ?? 0 }
}

/// What the system tells of its downloads, on a queue of its own. A file that is there has to be taken before the
/// answer returns, whether the rest of the app is awake or not.
private final class Hands: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum News: Sendable {
        case goesOn(Int64, Int64?), got(Int64, Int64?), done(Int64), failed(any Error)
        /// Over the mobile network, or not.
        case came(Bool)
        var isDone: Bool { if case .done = self { true } else { false } }
    }

    let folder: URL
    let free: @Sendable () -> Int64
    let queue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; return q }()
    // Set before the first task, or while there is none.
    var says: (@Sendable (String, Int, News) -> Void)?
    var isThrough: (@Sendable () -> Void)?
    var whenOver: (@Sendable () -> Void)?
    // The queue's own.
    private var results: [Int: Result<Int64, any Error>] = [:]
    private var told: [Int: Date] = [:]

    init(folder: URL, free: @escaping @Sendable () -> Int64) { self.folder = folder; self.free = free }

    /// A task's name goes with it through every start of the app: whose it is, the file's name, and how often it broke off.
    static func mark(_ t: URLSessionTask, _ id: String, _ file: URL, breaks: Int, starts: Int) { t.taskDescription = "\(id)\n\(file.lastPathComponent)\n\(breaks)\n\(starts)" }
    private static func part(_ t: URLSessionTask, _ i: Int) -> String? {
        let all = t.taskDescription?.split(separator: "\n") ?? []
        return all.indices.contains(i) ? String(all[i]) : nil
    }
    static func id(_ t: URLSessionTask) -> String? { part(t, 0) }
    static func file(_ t: URLSessionTask) -> String? { part(t, 1) }
    static func tally(_ t: URLSessionTask) -> (breaks: Int, starts: Int) { (part(t, 2).flatMap { Int($0) } ?? 0, part(t, 3).flatMap { Int($0) } ?? 0) }

    private func say(_ t: URLSessionTask, _ news: News) { if let id = Self.id(t) { says?(id, t.taskIdentifier, news) } }

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData new: Int64, totalBytesWritten got: Int64, totalBytesExpectedToWrite all: Int64) {
        let now = Date(), first = told[t.taskIdentifier] == nil
        guard first || now.timeIntervalSince(told[t.taskIdentifier]!) > 0.2 else { return }
        told[t.taskIdentifier] = now
        // Its size is known only now.
        if first, all > 0, !DownloadRoom.holds(all - got, free: free()) {
            results[t.taskIdentifier] = .failure(FetchTrouble.noRoom)
            return t.cancel()
        }
        say(t, .got(got, all > 0 ? all : nil))
    }

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didResumeAtOffset from: Int64, expectedTotalBytes all: Int64) {
        say(t, .goesOn(from, all > 0 ? all : nil))
    }

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo here: URL) {
        let answer = t.response as? HTTPURLResponse, bytes = PhoneFetcher.size(here)
        let head = (try? FileHandle(forReadingFrom: here)).flatMap { f in defer { try? f.close() }; return try? f.read(upToCount: 16) } ?? Data()
        if let why = FetchTrouble.of(status: answer?.statusCode, kind: answer?.mimeType, bytes: bytes, head: head) { results[t.taskIdentifier] = .failure(why); return }
        guard let name = Self.file(t) else { return }
        let to = folder.appending(path: name)
        do {
            for old in [to, PhoneFetcher.note(to)] { try? FileManager.default.removeItem(at: old) }
            try FileManager.default.moveItem(at: here, to: to)
            results[t.taskIdentifier] = .success(bytes)
        } catch { results[t.taskIdentifier] = .failure(FetchTrouble.disk) }
    }

    func urlSession(_ s: URLSession, task t: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) {
        if let last = m.transactionMetrics.last { say(t, .came(last.isCellular)) }
    }

    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError error: (any Error)?) {
        told[t.taskIdentifier] = nil
        switch results.removeValue(forKey: t.taskIdentifier) {
        case .success(let n): return say(t, .done(n))
        case .failure(let why): return say(t, .failed(why))
        case nil: break
        }
        let e = error as? URLError
        // Called off here. iOS calls them off as well, with a reason, when somebody ends the app by hand: those go on another time.
        if e?.code == .cancelled, e?.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] == nil { return }
        if let note = e?.downloadTaskResumeData, let name = Self.file(t) {
            try? note.write(to: PhoneFetcher.note(folder.appending(path: name)), options: .completeFileProtectionUntilFirstUserAuthentication)
        }
        say(t, .failed(Self.why(e, free())))
    }

    private static func why(_ e: URLError?, _ free: Int64) -> FetchTrouble {
        switch e?.code {
        case .cannotCreateFile, .cannotOpenFile, .cannotWriteToFile, .cannotCloseFile, .cannotMoveFile: free < DownloadRoom.reserve / 2 ? .noRoom : .disk
        default: .network
        }
    }

    func urlSession(_ s: URLSession, didBecomeInvalidWithError error: (any Error)?) {
        // What it leads to may wait for the next one already.
        let over = whenOver
        whenOver = nil
        over?()
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) { isThrough?() }
}

/// For the app's delegate: iOS started the app because its downloads have news.
@MainActor public enum DownloadsAway {
    public static func heard(_ done: @escaping () -> Void) { PhoneFetcher.shared.wakes(done) }
}
