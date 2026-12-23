import HarborKit
import WebKit

/// Where plugins run: code from others, so nothing of it runs in this process. One page without a
/// window, in WebKit's own closed-off process, starts a worker for each plugin; the worker is the
/// released app's (sandbox.js), which takes the network and the storage away before the plugin is
/// read. On top of that the page's policy allows no connections and no code from elsewhere, and
/// nothing is kept. The page itself runs no plugin's code; only it can speak to this app. All a
/// plugin can do is ask: for an address, which `FencedHTTP` answers or refuses, and for a page to be
/// taken apart.
@MainActor
final class PluginSandbox: NSObject {
    let files: PluginFiles
    var http: FencedHTTP
    private var view: WKWebView?
    private var opened: Task<Void, Never>?
    private var openings: [CheckedContinuation<Void, Never>] = []
    private var workers: [Int: PluginWorker] = [:]
    private var count = 0
    /// The page's own world: the policy covers only workers started from here, not from another one.
    private let world = WKContentWorld.page
    let lanes = PluginLanes(16)

    init(files: PluginFiles) {
        self.files = files
        http = FencedHTTP(fence: files.fence)
    }

    func worker(_ source: String, rules: PluginWorker.Rules, heard: @escaping (PluginWorker.Heard) -> Void = { _ in }) -> PluginWorker {
        count += 1
        let w = PluginWorker(id: count, source: source, rules: rules, box: self, heard: heard)
        workers[count] = w
        return w
    }

    /// No worker left: the page goes too, and its process with it.
    func forget(_ id: Int) {
        guard workers.removeValue(forKey: id) != nil else { return }
        if workers.isEmpty { shut() } else { run("harbor.stop(id)", ["id": id]) }
    }

    var isOpen: Bool { view != nil }

    private func shut() {
        guard let v = view else { return }
        view = nil; opened = nil
        v.navigationDelegate = nil
        v.configuration.userContentController.removeAllScriptMessageHandlers()
        v.configuration.userContentController.removeAllUserScripts()
        v.stopLoading()
        v.loadHTMLString("", baseURL: nil)
        landed()
    }

    private func landed() {
        let all = openings
        openings = []
        all.forEach { $0.resume() }
    }

    func open() async {
        if let opened { return await opened.value }
        let t = Task { await load() }
        opened = t
        await t.value
    }

    private static let page = """
        <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src blob: 'unsafe-eval'; worker-src blob:; connect-src 'none'">
        """

    private func load() async {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.preferences.inactiveSchedulingPolicy = .none
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        c.mediaTypesRequiringUserActionForPlayback = .all
        c.userContentController.add(Ear(self), contentWorld: world, name: "harbor")
        c.userContentController.addUserScript(WKUserScript(source: host, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = self
        view = v
        await withCheckedContinuation { k in
            openings.append(k)
            v.loadHTMLString(Self.page, baseURL: nil)
        }
    }

    /// The page's own part: it starts and ends workers and passes on what they say, as text. A page's
    /// markup is taken apart here (DOMParser: nothing in it runs or loads).
    private var host: String {
        """
        (() => {
        \(files.parse)
        const box = new Blob([\(PluginFiles.literal(.string(files.sandbox)))], { type: "text/javascript" });
        const app = window.webkit.messageHandlers.harbor, all = new Map();
        const tell = (id, m) => { let text; try { text = JSON.stringify(m); } catch { text = undefined; } if (text === undefined || text.length > 24e6) { if (m.id === undefined) return; text = JSON.stringify({ type: "error", id: m.id, error: "unserializable result" }); } app.postMessage([id, text]); };
        const answer = (w, id, ok, value) => { try { w.postMessage(ok ? { type: "bridgeResult", id, ok, value } : { type: "bridgeResult", id, ok, error: value }); } catch {} };
        globalThis.harbor = {
          start(id, m) {
            const url = URL.createObjectURL(box), w = new Worker(url), it = { w, url, logs: 0, asks: 0 };
            all.set(id, it);
            w.onmessage = (e) => {
              const m = e.data;
              if (!m || typeof m !== "object" || all.get(id) !== it) return;
              if (m.type === "log") { if (++it.logs > 2000) return; return tell(id, { type: "log", level: String(m.level).slice(0, 20), text: (Array.isArray(m.args) ? m.args.slice(0, 40).join(" ") : "").slice(0, 600) }); }
              if (m.type === "http" || m.type === "grpc" || m.type === "parse") { if (it.asks >= 400) return answer(w, m.id, false, "too many requests at once"); }
              if (m.type === "parse") {
                const html = m.payload && m.payload.html;
                if (typeof html !== "string" || html.length > 6291456) return answer(w, m.id, false, "html payload rejected");
                try { answer(w, m.id, true, serializeHtml(html)); } catch (x) { answer(w, m.id, false, String(x)); }
                return;
              }
              if (m.type === "http" || m.type === "grpc") it.asks++;
              tell(id, m);
            };
            w.onerror = () => tell(id, { type: "crash", error: "worker runtime error" });
            w.onmessageerror = () => tell(id, { type: "crash", error: "worker message clone error" });
            w.postMessage(JSON.parse(m));
          },
          send(id, m) { const it = all.get(id); if (!it) return; const v = JSON.parse(m); if (v.type === "bridgeResult") it.asks--; if (v.type === "call") it.logs = 0; it.w.postMessage(v); },
          stop(id) { const it = all.get(id); if (!it) return; all.delete(id); it.w.terminate(); URL.revokeObjectURL(it.url); },
        };
        })();
        """
    }

    private func run(_ js: String, _ arguments: [String: Any]) {
        view?.callAsyncJavaScript(js, arguments: arguments, in: nil, in: world, completionHandler: nil)
    }

    func start(_ id: Int, _ message: JSON) { run("harbor.start(id, m)", ["id": id, "m": message.serialized]) }
    func send(_ id: Int, _ message: JSON) { run("harbor.send(id, m)", ["id": id, "m": message.serialized]) }

    /// A plugin that keeps the whole page busy would keep the others waiting, and can't be stopped by
    /// asking the page: when it doesn't answer, everything goes.
    func checkPage() {
        guard let v = view else { return }
        var answered = false
        v.callAsyncJavaScript("return 1", arguments: [:], in: nil, in: world) { _ in answered = true }
        Task {
            try? await Task.sleep(for: .seconds(3))
            if !answered, view === v { allGone("page did not answer") }
        }
    }

    fileprivate func allGone(_ why: String) {
        let all = workers.values
        workers = [:]
        shut()
        all.forEach { $0.crash(why) }
    }

    fileprivate func said(_ body: Any) {
        guard let pair = body as? [Any], pair.count == 2, let id = (pair[0] as? NSNumber)?.intValue, let text = pair[1] as? String, let w = workers[id],
              let m = try? JSON(parsing: text) else { return }
        w.said(m)
    }

    /// The message handler is held by the page; it doesn't hold the sandbox.
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var box: PluginSandbox?
        init(_ box: PluginSandbox) { self.box = box }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) { box?.said(message.body) }
    }
}

extension PluginSandbox: WKNavigationDelegate {
    func webView(_ v: WKWebView, didFinish navigation: WKNavigation!) { landed() }
    func webView(_ v: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { landed() }
    func webView(_ v: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { landed() }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { if v === view { allGone("process ended") } }
    /// The page never goes anywhere.
    func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { action.request.url?.absoluteString == "about:blank" ? .allow : .cancel }
}

/// So many at a time, the rest in order.
@MainActor
final class PluginLanes {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }
    func enter() async { if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } } }
    func leave() { if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() } }
}

/// One plugin at work (worker-host.ts).
@MainActor
final class PluginWorker {
    struct Rules {
        /// May it ask the network at all: not while its settings are read or it is only looked at.
        var network = true
        /// May it say who asks and where from: only when it looks for sources.
        var openHeaders = false
    }
    enum Heard { case log(String, String), asked(String) }
    struct Fault: Error, CustomStringConvertible { let description: String }

    private(set) var used = ContinuousClock.now
    private(set) var requests = 0
    var idle: Bool { calls.isEmpty }
    var isOver: Bool { ended != nil }

    private let id: Int, source: String, rules: Rules, heard: (Heard) -> Void
    private weak var box: PluginSandbox?
    private let lanes = PluginLanes(6)
    private var ready: Task<[String], Error>?
    private var readied: CheckedContinuation<[String], Error>?
    private var calls: [String: CheckedContinuation<JSON, Error>] = [:]
    private var count = 0
    private var ended: Fault?
    private var asking: [Int: Task<Void, Never>] = [:], asks = 0

    init(id: Int, source: String, rules: Rules, box: PluginSandbox, heard: @escaping (Heard) -> Void) {
        self.id = id; self.source = source; self.rules = rules; self.box = box; self.heard = heard
    }

    /// Starts it, once. What it can do: "streams", "settings".
    func methods(within limit: Duration = .seconds(10)) async throws -> [String] {
        if let ended { throw ended }
        if let ready { return try await ready.value }
        let t = Task { try await begin(limit) }
        ready = t
        return try await t.value
    }

    private func begin(_ limit: Duration) async throws -> [String] {
        guard let box else { throw Fault(description: "plugin worker unavailable") }
        await box.open()
        if let ended { throw ended }
        let late = Task { try await Task.sleep(for: limit); crash("did not start in time") }
        defer { late.cancel() }
        return try await withCheckedThrowingContinuation { k in
            readied = k
            box.start(id, ["type": "init", "source": .string(source), "config": [:]])
        }
    }

    func call(_ method: String, _ arguments: [JSON], within limit: Duration) async throws -> JSON {
        _ = try await methods()
        try Task.checkCancellation()
        if let ended { throw ended }
        count += 1
        let call = "c\(count)"
        used = .now
        let late = Task { try await Task.sleep(for: limit); crash("\(method) timed out after \(limit.components.seconds) s") }
        defer { late.cancel(); used = .now }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { k in
                calls[call] = k
                box?.send(id, ["type": "call", "id": .string(call), "method": .string(method), "args": .array(arguments)])
            }
        } onCancel: { Task { @MainActor in cancel(call) } }
    }

    /// It has a quarter of a second to say it has stopped.
    private func cancel(_ call: String) {
        guard calls[call] != nil else { return }
        box?.send(id, ["type": "cancel", "id": .string(call)])
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard let k = calls.removeValue(forKey: call) else { return }
            k.resume(throwing: CancellationError())
            crash("cancelled")
        }
    }

    func said(_ m: JSON) {
        let call = m["id"]?.string ?? "", error = m["error"]?.string ?? ""
        switch m["type"]?.string {
        case "ready": answerReady(.success(m["meta"]?["methods"]?.array?.compactMap(\.string) ?? []))
        case "initError": end(Fault(description: error))
        case "result": calls.removeValue(forKey: call)?.resume(returning: m["value"] ?? .null)
        case "error": calls.removeValue(forKey: call)?.resume(throwing: Fault(description: error))
        case "cancelled": calls.removeValue(forKey: call)?.resume(throwing: CancellationError())
        case "crash": crash(error)
        case "log": heard(.log(m["level"]?.string ?? "log", m["text"]?.string ?? ""))
        case "http": ask(call, m["payload"]?["url"]?.string ?? "", m["payload"]?["opts"] ?? [:])
        case "grpc": refuse(call, "gRPC is not available here")
        default: break
        }
    }

    private func answerReady(_ r: Result<[String], Error>) {
        readied?.resume(with: r)
        readied = nil
    }

    private func refuse(_ ask: String, _ why: String) { box?.send(id, ["type": "bridgeResult", "id": .string(ask), "ok": false, "error": .string(why)]) }

    private func ask(_ call: String, _ url: String, _ opts: JSON) {
        guard rules.network, let box else { return refuse(call, "network not available here") }
        heard(.asked(url))
        requests += 1
        asks += 1
        let n = asks
        asking[n] = Task {
            await lanes.enter()
            await box.lanes.enter()
            defer { box.lanes.leave(); lanes.leave(); asking[n] = nil }
            if Task.isCancelled { return }
            do {
                let value = try await box.http.plugin(url, opts, open: rules.openHeaders)
                box.send(id, ["type": "bridgeResult", "id": .string(call), "ok": true, "value": value])
            } catch { refuse(call, String(describing: error)) }
        }
    }

    func crash(_ why: String) {
        end(Fault(description: why))
        box?.checkPage()
    }

    func dispose() { end(Fault(description: "plugin disposed")) }

    private func end(_ fault: Fault) {
        if ended != nil { return }
        ended = fault
        answerReady(.failure(fault))
        let open = calls
        calls = [:]
        open.values.forEach { $0.resume(throwing: fault) }
        asking.values.forEach { $0.cancel() }
        box?.forget(id)
    }
}
