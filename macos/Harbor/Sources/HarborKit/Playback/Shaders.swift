import Foundation

/// Anime4K's chains (anime4k-modes.ts): which files run for each mode, and in what order.
public enum Anime4K {
    public struct Mode: Hashable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var about: String
    }

    public static let modes: [Mode] = [
        Mode(id: "A", label: trKey("Mode A"), about: trKey("Restore + upscale. The best all-rounder for most anime.")),
        Mode(id: "B", label: trKey("Mode B"), about: trKey("Softer restore. Kinder to compressed or noisy sources.")),
        Mode(id: "C", label: trKey("Mode C"), about: trKey("Denoise + upscale. Lightest, cleanest on already-sharp video.")),
        Mode(id: "AA", label: trKey("Mode A+A"), about: trKey("Double restore. Sharpest detail, for high-quality sources.")),
        Mode(id: "BB", label: trKey("Mode B+B"), about: trKey("Double soft restore. For heavy compression artifacts.")),
        Mode(id: "CA", label: trKey("Mode C+A"), about: trKey("Denoise then restore. Balanced cleanup and detail.")),
    ]

    static func files(_ mode: String, fast: Bool) -> [String] {
        // The strong kernels restore; the last upscale and the second restore are always lighter.
        let big = fast ? "M" : "VL"
        let clamp = "Clamp_Highlights", d2 = "AutoDownscalePre_x2", d4 = "AutoDownscalePre_x4"
        let restore = "Restore_CNN_\(big)", soft = "Restore_CNN_Soft_\(big)", up = "Upscale_CNN_x2_\(big)", denoise = "Upscale_Denoise_CNN_x2_\(big)"
        let last = fast ? "Upscale_CNN_x2_S" : "Upscale_CNN_x2_M"
        let list: [String] = switch mode {
        case "B": [clamp, soft, up, d2, d4, last]
        case "C": [clamp, denoise, d2, d4, last]
        case "AA": [clamp, restore, up, "Restore_CNN_S", d2, d4, last]
        case "BB": [clamp, soft, up, d2, d4, "Restore_CNN_Soft_S", last]
        case "CA": [clamp, denoise, d2, d4, "Restore_CNN_S", last]
        default: [clamp, restore, up, d2, d4, last]
        }
        return list.map { "Anime4K_\($0).glsl" }
    }

    public static func chain(folder: String, mode: String, fast: Bool) -> [String] {
        folder.isEmpty ? [] : files(mode, fast: fast).map { "\(folder.withoutEndSlash)/\($0)" }
    }

    /// The second restore only pays when the window shows more than the video has.
    static func gated(_ mode: String, video: Double, shown: Double) -> String {
        guard video > 0, shown > 0, video >= shown else { return mode }
        return ["AA": "A", "BB": "B", "CA": "C"][mode] ?? mode
    }
}

/// The shaders a viewer can switch on by hand (shader-catalog.ts), in the order they run.
public struct ShaderPack: Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: String
    var order: Int
    /// The files of each variant, the first one being the usual.
    var variants: [(id: String, files: [String])]
    var options: [(String, String)] = []

    public static let all: [ShaderPack] = [
        ShaderPack(id: "fsrcnnx", name: "FSRCNNX", kind: trKey("Neural upscaler"), order: 10,
                   variants: [("hq", ["FSRCNNX_x2_16-0-4-1.glsl"]), ("light", ["FSRCNNX_x2_8-0-4-1.glsl"])]),
        ShaderPack(id: "fsr", name: "AMD FSR", kind: trKey("Spatial upscaler"), order: 10, variants: [("", ["FSR.glsl"])]),
        ShaderPack(id: "nis", name: "NVIDIA NIS", kind: trKey("Spatial upscaler"), order: 10, variants: [("", ["NVScaler.glsl"])]),
        ShaderPack(id: "sgsr", name: "Snapdragon SGSR", kind: trKey("Spatial upscaler"), order: 10, variants: [("", ["SGSR.glsl"])]),
        ShaderPack(id: "ravu", name: "RAVU Lite", kind: trKey("Luma prescaler"), order: 10,
                   variants: [("r3", ["ravu-lite-r3.hook"]), ("r4", ["ravu-lite-r4.hook"]), ("r2", ["ravu-lite-r2.hook"])]),
        ShaderPack(id: "nnedi3", name: "NNEDI3", kind: trKey("Neural upscaler"), order: 10,
                   variants: [("nns32", ["nnedi3-nns32-win8x4.hook"]), ("nns64", ["nnedi3-nns64-win8x4.hook"]), ("nns128", ["nnedi3-nns128-win8x4.hook"])]),
        ShaderPack(id: "ssimsuperres", name: "SSimSuperRes", kind: trKey("Detail refine"), order: 20, variants: [("", ["SSimSuperRes.glsl"])]),
        ShaderPack(id: "krig", name: "KrigBilateral", kind: trKey("Chroma upscaler"), order: 30, variants: [("", ["KrigBilateral.glsl"])]),
        ShaderPack(id: "adaptive-sharpen", name: "Adaptive Sharpen", kind: trKey("Sharpener"), order: 40, variants: [("", ["adaptive-sharpen.glsl"])]),
        ShaderPack(id: "cas", name: "Contrast Adaptive Sharpening", kind: trKey("Sharpener"), order: 40, variants: [("", ["CAS.glsl"])]),
        ShaderPack(id: "hdr-toys", name: "hdr-toys tone-mapping", kind: trKey("HDR to SDR"), order: 90,
                   variants: [("", ["clip_both.glsl", "pq_inv.glsl", "astra.glsl", "bottosson.glsl", "bt1886.glsl"])],
                   options: [("tone-mapping", "clip"), ("gamut-mapping-mode", "clip"), ("target-colorspace-hint", "no"),
                             ("target-prim", "bt.2020"), ("target-trc", "pq")]),
    ]
}

/// Everything Settings › Shaders and the player's menu decide, and the chain that comes of it for
/// one film (shader-chain.ts, use-anime4k.ts).
public struct ShaderChoice: Sendable {
    /// "auto", "off", or a mode's id; back to "auto" with every film.
    public var anime4kPick = "auto"
    public var anime4k = false
    var animeOnly = true
    var mode = "A"
    var fast = false
    var folder = ""
    var hdrToSdr = true
    /// The packs on this Mac, and which are on.
    public private(set) var installed: [String: (folder: String, on: Bool, variant: String)] = [:]
    public var smart = false
    var smartLook = "faithful"
    var smartStrength = "balanced"
    var smartSharpen = true
    var smartThinner = true
    public var smartFolders: [String: String] = [:]
    /// Steps the guard took, by what is being shown ("anime:FHD").
    public var smartSteps: [String: Int] = [:]

    public init(settings s: JSON.Object?) {
        guard let s else { return }
        anime4k = s.bool("playerAnime4k") ?? false
        animeOnly = s.bool("playerAnime4kAnimeOnly") ?? true
        mode = s.string("playerAnime4kMode") ?? "A"
        let light = s.string("mpvQuality") == "performance"
        fast = light || s.string("playerAnime4kTier") == "fast"
        folder = s.string("playerAnime4kFolder") ?? ""
        hdrToSdr = s.bool("playerHdrToSdr") ?? true
        for (id, v) in s.object("playerShaders") ?? JSON.Object() {
            guard let o = v.object, let dir = o.string("dir"), !dir.isEmpty else { continue }
            installed[id] = (dir, o.bool("enabled") ?? false, o.string("variant") ?? "")
        }
        // The Performance profile asks for the lightest picture there is; Smart rests then.
        smart = !light && s.bool("playerSmartPicture") ?? false
        smartLook = s.string("playerSmartLook") ?? smartLook
        smartStrength = s.string("playerSmartStrength") ?? smartStrength
        smartSharpen = s.bool("playerSmartSharpen") ?? true
        smartThinner = s.bool("playerSmartLineThinner") ?? true
        for (id, v) in s.object("playerSmartDirs") ?? JSON.Object() { if let dir = v.string, !dir.isEmpty { smartFolders[id] = dir } }
        for (id, v) in s.object("playerSmartStepDown") ?? JSON.Object() { if let n = v.int, n > 0 { smartSteps[id] = n } }
    }

    public mutating func turn(_ pack: String, on: Bool) { installed[pack]?.on = on }

    /// Anime4K has its files and may run for this film.
    public func anime4kReady(anime: Bool) -> Bool { smart ? true : !folder.isEmpty && anime4k && (anime || !animeOnly) }

    /// The mode the menu marks: what "auto" comes to.
    public var autoMode: String { mode }

    public func plan(anime: Bool, width: Int, height: Int) -> SmartPlan? {
        guard smart else { return nil }
        let tier = SmartPlan.tier(width, height)
        let steps = tier.map { smartSteps[SmartPlan.stepKey(anime: anime, tier: $0)] ?? 0 } ?? 0
        return SmartPlan(anime: anime, width: width, height: height, stylized: smartLook == "stylized",
                         level: anime4kPick == "off" ? 4 : SmartPlan.level(strength: smartStrength, steps: steps),
                         sharpen: smartSharpen, thinner: smartThinner, folders: smartFolders)
    }

    /// `glsl-shaders` for a film of this size, and the options that go with the chain.
    public func chain(anime: Bool, width: Int, height: Int, shownWidth: Double, plan: SmartPlan?) -> (files: [String], options: [(String, String)]) {
        let gated = { (m: String) in Anime4K.gated(m, video: Double(width), shown: shownWidth) }
        if let plan {
            let main = plan.anime4k.map { Anime4K.chain(folder: smartFolders["anime4k"] ?? "", mode: gated(mode), fast: $0 == .fast || fast) } ?? plan.chain
            let tone = stages.filter { $0.order == 90 }
            return (main + tone.flatMap(\.files), plan.options + tone.flatMap(\.options))
        }
        var middle: [String] = []
        if anime4kPick != "off", anime4kReady(anime: anime) {
            middle = Anime4K.chain(folder: folder, mode: gated(anime4kPick == "auto" ? mode : anime4kPick), fast: fast)
        }
        // Anime4K restores and upscales by itself: what feeds an upscale goes before it.
        let before = stages.filter { $0.order <= 30 }, after = stages.filter { $0.order > 30 }
        return (before.flatMap(\.files) + middle + after.flatMap(\.files), stages.flatMap(\.options))
    }

    private var stages: [(order: Int, files: [String], options: [(String, String)])] {
        ShaderPack.all.compactMap { pack in
            guard let have = installed[pack.id], have.on, !(pack.id == "hdr-toys" && hdrToSdr) else { return nil }
            let files = (pack.variants.first { $0.id == have.variant } ?? pack.variants[0]).files
            return (pack.order, files.map { "\(have.folder.withoutEndSlash)/\($0)" }, pack.options)
        }
        .enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
    }
}

extension String {
    var withoutEndSlash: String {
        var s = self
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
