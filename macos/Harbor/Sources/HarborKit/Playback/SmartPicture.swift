import Foundation

/// Smart picture (smart-picture.ts): one shader chain a film, by whether it is anime and how large
/// its picture is. The table is mpv-anime-build v5.6's by Chinna95P (MIT).
public struct SmartPlan: Hashable, Sendable {
    public enum Tier: String, Sendable { case sd = "SD", hd = "HD", fhd = "FHD", qhd = "2K", uhd = "4K", eightK = "8K" }
    public enum Running: Sendable { case full, lighter, noUpscaler, sharpen, anime4k, anime4kFast, none }
    public enum Strength: Sendable { case configured, fast }

    public private(set) var tier: Tier?
    public private(set) var anime: Bool
    public private(set) var level: Int
    /// Full paths, in order. Empty when Anime4K or nothing runs.
    public private(set) var chain: [String] = []
    public private(set) var anime4k: Strength?
    public private(set) var optionPairs: [String: String] = [:]
    /// Packs the chain needs that aren't on this Mac. With any, nothing runs.
    public private(set) var missing: [String] = []
    public private(set) var running = Running.none
    /// Levels down to the next one that runs something else; 0 when nothing is lighter.
    public private(set) var stepDown = 0

    public var options: [(String, String)] { optionPairs.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }

    /// Every file Smart can name, by the pack it comes in.
    public static let packs: [String: [String]] = [
        "fsrcnnx": ["FSRCNNX_x2_16-0-4-1.glsl", "FSRCNNX_x2_8-0-4-1.glsl"],
        "krig": ["KrigBilateral.glsl"],
        "ssimsuperres": ["SSimSuperRes.glsl"],
        "ssimdownscaler": ["SSimDownscaler.glsl"],
        "nnedi3": ["nnedi3-nns256-win8x4.hook", "nnedi3-nns64-win8x4.hook", "nnedi3-nns32-win8x4.hook"],
        "anime-build": ["FSRCNNX_x2_8-0-4-1_LineArt.glsl"]
            + ["anime-SD", "anime-720p", "anime-1080p", "anime-4K", "modern-SD", "modern-HD", "modern-1080p", "modern-4K"].map { "adaptive-sharpen-\($0).glsl" }
            + ["SD", "HD", "FHD", "4K"].map { "Anime-Line-Thinner-\($0).glsl" },
        "anime4k": ["Anime4K_Restore_CNN_Soft_S.glsl"],
    ]

    /// A picture is SD only when it is small both ways, and DCI 4K stays 4K; the long and the short
    /// side are compared, so a picture on its side lands where the upright one does.
    public static func tier(_ width: Int, _ height: Int) -> Tier? {
        guard width > 0, height > 0 else { return nil }
        let long = max(width, height), short = min(width, height)
        if short < 577, long < 1100 { return .sd }
        if short <= 720 || long <= 1280 { return .hd }
        if short <= 1080 || long <= 1920 { return .fhd }
        if short < 1450 { return .qhd }
        return long > 4096 || short > 2160 ? .eightK : .uhd
    }

    /// 0 is the whole chain, 4 is nothing; each step the guard took comes on top of the strength.
    public static func level(strength: String, steps: Int) -> Int {
        min(4, (["max": 0, "balanced": 1, "light": 2][strength] ?? 1) + max(0, steps))
    }

    public static func stepKey(anime: Bool, tier: Tier) -> String { "\(anime ? "anime" : "live"):\(tier.rawValue)" }

    private struct Ref: Hashable { var pack: String, file: String }
    private struct Pick: Equatable { var refs: [Ref] = []; var anime4k: Strength?; var running = Running.none }

    public init(anime: Bool, width: Int, height: Int, stylized: Bool, level: Int, sharpen: Bool, thinner: Bool, folders: [String: String]) {
        self.anime = anime
        self.level = level
        tier = Self.tier(width, height)
        guard let tier, tier != .eightK else { return }
        let pick = { Self.pick(anime: anime, tier: tier, level: $0, stylized: stylized, sharpen: sharpen, thinner: thinner) }
        let now = pick(level)
        // Nothing to run is nothing to set either: mpv keeps its own values.
        guard now.running != .none else { return }
        var step = 1
        while true {
            let next = pick(min(4, level + step))
            if next.refs != now.refs || next.anime4k != now.anime4k { break }
            step += 1
        }
        var needed: [String] = now.anime4k != nil ? ["anime4k"] : []
        for r in now.refs where !needed.contains(r.pack) { needed.append(r.pack) }
        // mpv drops a shader it can't open without a word, and half a chain is a picture nobody chose.
        missing = needed.filter { (folders[$0] ?? "").isEmpty }
        guard missing.isEmpty else { return }
        chain = now.refs.map { "\(folders[$0.pack]!.withoutEndSlash)/\($0.file)" }
        anime4k = now.anime4k
        running = now.running
        stepDown = step
        optionPairs = ["scale": "spline64", "cscale": "spline64", "dscale": "spline64", "correct-downscaling": "yes", "dither-depth": "auto",
                       "dither": "fruit", "deband": anime ? "yes" : "no"]
        if anime {
            optionPairs.merge(["deband-iterations": "2", "deband-threshold": "40", "deband-range": "20", "deband-grain": "6"]) { $1 }
        }
    }

    /// The upscaler of the whole chain and the one a notch lighter; 4K has none.
    private static func upscalers(anime: Bool, tier: Tier) -> (Ref, Ref)? {
        let f16 = Ref(pack: "fsrcnnx", file: "FSRCNNX_x2_16-0-4-1.glsl"), f8 = Ref(pack: "fsrcnnx", file: "FSRCNNX_x2_8-0-4-1.glsl")
        let lines = Ref(pack: "anime-build", file: "FSRCNNX_x2_8-0-4-1_LineArt.glsl")
        let nn = { (n: Int) in Ref(pack: "nnedi3", file: "nnedi3-nns\(n)-win8x4.hook") }
        if tier == .uhd { return nil }
        if anime { return (f16, tier == .sd ? f8 : lines) }
        if tier == .sd { return (nn(256), nn(64)) }
        if tier == .hd { return (nn(64), nn(32)) }
        return (f16, f8)
    }

    private static func pick(anime: Bool, tier: Tier, level: Int, stylized: Bool, sharpen: Bool, thinner: Bool) -> Pick {
        if level >= 4 { return Pick() }
        if anime, stylized { return level >= 2 ? Pick(anime4k: .fast, running: .anime4kFast) : Pick(anime4k: .configured, running: .anime4k) }
        let size: (anime: String, live: String, thin: String) = switch tier {
        case .sd: ("SD", "SD", "SD")
        case .hd: ("720p", "HD", "HD")
        case .uhd: ("4K", "4K", "4K")
        default: ("1080p", "1080p", "FHD")
        }
        let sharp = sharpen ? [Ref(pack: "anime-build", file: "adaptive-sharpen-\(anime ? "anime-\(size.anime)" : "modern-\(size.live)").glsl")] : []
        if level == 3 { return sharp.isEmpty ? Pick() : Pick(refs: sharp, running: .sharpen) }
        let pair = upscalers(anime: anime, tier: tier)
        let up = level <= 1 ? pair.map { level == 0 ? $0.0 : $0.1 } : nil
        var refs = [up].compactMap { $0 }
        // 4K has nothing to upscale: only the downscaler and the finishing passes are left.
        if tier != .uhd {
            refs.append(Ref(pack: "krig", file: "KrigBilateral.glsl"))
            if up != nil { refs.append(Ref(pack: "ssimsuperres", file: "SSimSuperRes.glsl")) }
        }
        if level <= 1 { refs.append(Ref(pack: "ssimdownscaler", file: "SSimDownscaler.glsl")) }
        refs += sharp
        if anime {
            refs.append(Ref(pack: "anime4k", file: "Anime4K_Restore_CNN_Soft_S.glsl"))
            if thinner { refs.append(Ref(pack: "anime-build", file: "Anime-Line-Thinner-\(size.thin).glsl")) }
        }
        if refs.isEmpty { return Pick() }
        let running: Running = if let up { up == pair?.0 ? .full : .lighter } else if level <= 1 { .full } else {
            refs.allSatisfy { $0.file.hasPrefix("adaptive-sharpen-") } ? .sharpen : .noUpscaler
        }
        return Pick(refs: refs, running: running)
    }

    /// The upscaler by the name people know it.
    public var upscaler: String? {
        if anime4k != nil { return "Anime4K" }
        for path in chain {
            let file = path.substringAfterLast("/")
            if let m = file.firstMatch(of: /^FSRCNNX_x2_(\d+)-[\d-]+(_LineArt)?\./) { return "FSRCNNX \(m.1)\(m.2 == nil ? "" : " LineArt")" }
            if let m = file.firstMatch(of: /^nnedi3-nns(\d+)-/) { return "NNEDI3 \(m.1)" }
        }
        return nil
    }

    public var shaderNames: [String] {
        chain.map { $0.substringAfterLast("/").replacing(/\.(glsl|hook)$/, with: "") }
    }

    /// "Anime · 1080p · Lighter upscaler", as the menu and the statistics say it.
    public var summary: String {
        let kind = anime ? tr("Anime") : tr("Film or series")
        guard let tier else { return tr("Waiting for the video's size") }
        if tier == .eightK { return tr("8K video: nothing to add") }
        if !missing.isEmpty { return tr("Shader files are missing. Open Settings, Shaders.") }
        let what = switch running {
        case .full: tr("Full chain")
        case .lighter: tr("Lighter upscaler")
        case .noUpscaler: tr("No upscaler")
        case .sharpen: tr("Sharpen only")
        case .anime4k: tr("Anime4K")
        case .anime4kFast: tr("Anime4K, fast")
        case .none: tr("Off")
        }
        return [kind, tier.rawValue, what].joined(separator: " · ")
    }
}

/// Watches whether the graphics keep up with a chain: two windows of eight seconds in a row with one
/// frame in twenty lost, and it is time for a lighter one. Anything that breaks a window (a seek, a
/// pause, frames the decoder lost) starts it over: those are not the shaders' doing.
public struct SmartGuard: Sendable {
    public struct Sample: Sendable {
        var at: Double, position: Double, drops: Int, decoderDrops: Int
        public init(at: Double, position: Double, drops: Int, decoderDrops: Int) {
            self.at = at; self.position = position; self.drops = drops; self.decoderDrops = decoderDrops
        }
    }

    public enum Answer: Sendable { case goOn, rest, stepDown }

    /// Seconds: before the first look, between looks, and after a clean window.
    public static let settle = 4.0, every = 2.0, rest = 15.0
    private var samples: [Sample] = []
    private var slow = 0

    public init() {}

    public mutating func take(_ s: Sample?, fps: Double?) -> Answer {
        guard let s, let fps, fps > 0 else { samples = []; return .goOn }
        if let last = samples.last {
            let wall = s.at - last.at, played = s.position - last.position
            if s.drops < last.drops || abs(played - wall) > 1 || s.decoderDrops != last.decoderDrops { samples = [s]; return .goOn }
        }
        samples.append(s)
        let first = samples[0], span = s.at - first.at
        if span < 8 { return .goOn }
        if Double(s.drops - first.drops) / (fps * span) <= 0.05 { self = SmartGuard(); return .rest }
        slow += 1
        if slow >= 2 { self = SmartGuard(); return .stepDown }
        samples = [s]
        return .goOn
    }
}
