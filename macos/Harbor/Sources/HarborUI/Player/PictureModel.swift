import Foundation
import HarborKit
import HarborPlayer
import Observation

/// How the picture is drawn: its fit, the five dials, and the shaders (use-video-fill.ts,
/// use-live-picture-eq.ts, use-anime4k.ts, use-smart-picture.ts).
@MainActor
@Observable
final class PictureModel {
    private(set) var fill: PictureFill
    private(set) var dials: PictureDials
    private(set) var shaders: ShaderChoice
    private(set) var plan: SmartPlan?
    private(set) var anime = false
    /// The files mpv draws with now.
    private(set) var running: [String] = []
    private(set) var fetching = false

    @ObservationIgnored private let player: Player
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var drawn: Drawn?
    /// mpv's own values under what a chain changed, to go back to.
    @ObservationIgnored private var under: [String: String] = [:]
    @ObservationIgnored private var applying: Task<Void, Never>?
    @ObservationIgnored private var guarding: Task<Void, Never>?

    private struct Drawn: Equatable { var width: Int, height: Int, shown: Int, pick: String, chain: [String] }

    init(player: Player, app: AppModel) {
        self.player = player
        self.app = app
        fill = PictureFill(settings: app.settings)
        dials = PictureDials(settings: app.settings)
        shaders = ShaderChoice(settings: app.settings)
    }

    func begin(anime: Bool) {
        self.anime = anime
        shaders = ShaderChoice(settings: app?.settings)
        dials = PictureDials(settings: app?.settings)
        drawn = nil
        plan = nil
        guarding?.cancel()
        for (k, v) in fill.options { player.set(k, v) }
        fetchSmartFiles()
    }

    // MARK: Fit

    func cycleFill() { fill.cycle(); fitted() }
    func pickFill(_ id: String) { fill.pick(id); fitted() }
    func zoom(_ by: Int) { fill.step(by); fitted() }

    private func fitted() {
        for (k, v) in fill.options { player.set(k, v) }
        // Zoom is for this film; a mode is for the next one too.
        app?.remember("cropMode", .string(fill.mode.id == "zoom" ? "fit" : fill.mode.id))
    }

    // MARK: Dials

    @ObservationIgnored private var keeping: Task<Void, Never>?

    func turn(_ id: String, to value: Double) {
        dials[id] = value
        player.set(id, dials.text(id))
        keepDials()
    }

    func look(_ values: [String: Double]) {
        dials = PictureDials(values: values)
        for d in PictureDials.dials { player.set(d.id, dials.text(d.id)) }
        keepDials()
    }

    /// Kept once the slider rests: one write, not a hundred.
    private func keepDials() {
        keeping?.cancel()
        keeping = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, let app = self.app else { return }
            app.remember("mpvTweaks", .object(self.dials.tweaks(over: app.settings?["mpvTweaks"]?.object)))
        }
    }

    // MARK: Shaders

    func pick(anime4k: String) { shaders.anime4kPick = anime4k; draw(force: true) }

    func turn(pack: String, on: Bool) {
        shaders.turn(pack, on: on)
        if var all = app?.settings?["playerShaders"]?.object, var one = all[pack]?.object {
            one["enabled"] = .bool(on)
            all[pack] = .object(one)
            app?.remember("playerShaders", .object(all))
        }
        draw(force: true)
    }

    /// Works the chain out again when the film's size, the window or a choice changed; from the tick.
    func draw(force: Bool = false) {
        let s = player.state
        guard let w = s.sourceWidth, let h = s.sourceHeight, w > 0, h > 0 else { return }
        let shown = Double((player.videoLayer?.bounds.width ?? 0) * (player.videoLayer?.contentsScale ?? 1))
        guard shown > 0 else { return }
        let plan = shaders.plan(anime: anime, width: w, height: h)
        let chain = shaders.chain(anime: anime, width: w, height: h, shownWidth: shown, plan: plan)
        // A film reports its size piece by piece and a window is resized in steps: only a different
        // chain means work for the graphics.
        let next = Drawn(width: w, height: h, shown: 0, pick: shaders.anime4kPick, chain: chain.files + chain.options.map { "\($0.0)=\($0.1)" })
        if plan != self.plan { self.plan = plan }
        guard next != drawn else { return }
        let first = drawn == nil
        drawn = next
        if first, chain.files.isEmpty, chain.options.isEmpty, running.isEmpty { return }
        let files = chain.files.filter { FileManager.default.fileExists(atPath: $0) }
        if files.count < chain.files.count { log.notice("\(chain.files.count - files.count) shader files are missing") }
        running = files.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
        let before = applying
        applying = Task { [player] in
            await before?.value
            for (k, v) in under where !chain.options.contains(where: { $0.0 == k }) { player.set(k, v); under[k] = nil }
            for (k, v) in chain.options {
                if under[k] == nil { under[k] = await player.property(k) }
                player.set(k, v)
            }
            if let refused = await player.run(["change-list", "glsl-shaders", files.isEmpty ? "clr" : "set", files.joined(separator: ":")]) {
                log.warning("shaders not taken: \(refused, privacy: .public)")
            }
        }
        watchSpeed()
    }

    /// Smart picture steps down when the graphics can't keep up, and remembers it for films like this.
    private func watchSpeed() {
        guarding?.cancel()
        guard shaders.smart, !running.isEmpty, let plan, plan.stepDown > 0, let tier = plan.tier else { return }
        guarding = Task { [weak self] in
            var guardian = SmartGuard()
            try? await Task.sleep(for: .seconds(SmartGuard.settle))
            while !Task.isCancelled {
                guard let self else { return }
                let s = self.player.state
                var sample: SmartGuard.Sample?
                let fps = await self.player.property("container-fps").flatMap(Double.init)
                if !s.paused, !s.waiting {
                    let drops = await self.player.property("frame-drop-count").flatMap(Int.init) ?? 0
                    let lost = await self.player.property("decoder-frame-drop-count").flatMap(Int.init) ?? 0
                    sample = .init(at: ProcessInfo.processInfo.systemUptime, position: s.position, drops: drops, decoderDrops: lost)
                }
                switch guardian.take(sample, fps: fps.map { $0 * s.speed }) {
                case .goOn: try? await Task.sleep(for: .seconds(SmartGuard.every))
                case .rest: try? await Task.sleep(for: .seconds(SmartGuard.rest))
                case .stepDown:
                    guard !Task.isCancelled else { return }
                    let key = SmartPlan.stepKey(anime: self.anime, tier: tier)
                    self.shaders.smartSteps[key, default: 0] += plan.stepDown
                    var steps = JSON.Object()
                    for (k, v) in self.shaders.smartSteps { steps[k] = JSON(v) }
                    self.app?.remember("playerSmartStepDown", .object(steps))
                    log.notice("smart picture: lighter for \(key, privacy: .public)")
                    self.draw(force: true)
                    return
                }
            }
        }
    }

    // MARK: Smart picture's files

    /// Fetched once, the first time Smart picture is on; a film meanwhile plays without them.
    private func fetchSmartFiles() {
        guard shaders.smart, !fetching, app?.environment["HARBOR_DEV_ISOLATED"] == nil || app?.environment["HARBOR_DEV_SHADERS"] != nil else { return }
        let root = AppPaths.support.appending(path: "shaders")
        fetching = true
        Task { [weak self] in
            let folders = await Self.fetch(to: root)
            guard let self else { return }
            self.fetching = false
            guard folders != self.shaders.smartFolders, !folders.isEmpty else { return }
            self.shaders.smartFolders = folders
            var o = JSON.Object()
            for (k, v) in folders { o[k] = .string(v) }
            self.app?.remember("playerSmartDirs", .object(o))
            self.draw(force: true)
        }
    }

    /// Every pack whose files are all there, after fetching those that weren't.
    private nonisolated static func fetch(to root: URL) async -> [String: String] {
        await withTaskGroup(of: (String, String)?.self) { group in
            for pack in SmartPlan.packs.keys {
                group.addTask {
                    let folder = root.appending(path: pack)
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    for file in ShaderFiles.sources(pack) {
                        let to = folder.appending(path: file.name)
                        if let size = try? to.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 { continue }
                        guard let url = URL(string: file.url), let (data, r) = try? await URLSession.shared.data(from: url),
                              (r as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty, (try? data.write(to: to, options: .atomic)) != nil else { return nil }
                    }
                    return (pack, folder.path)
                }
            }
            var out: [String: String] = [:]
            for await one in group { if let (pack, folder) = one { out[pack] = folder } }
            return out
        }
    }

    func stop() { guarding?.cancel(); applying?.cancel() }
}
