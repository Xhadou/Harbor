import Foundation

/// Where the shader files come from (shaders.rs, anime4k.rs): each pack from its author's own page.
public enum ShaderFiles {
    /// Everything Settings › Shaders can name of a pack.
    public static func whole(_ pack: String) -> [(name: String, url: String)] {
        if pack == "anime4k" { return sources(pack) }
        if pack == "hdr-toys" {
            return ["utils/clip_both", "transfer-function/pq_inv", "transfer-function/bt1886", "tone-mapping/astra", "gamut-mapping/bottosson"]
                .map { ("\($0.substringAfterLast("/")).glsl", "https://raw.githubusercontent.com/natural-harmonia-gropius/hdr-toys/master/shaders/hdr-toys/\($0).glsl") }
        }
        guard let base = bases[pack], let known = ShaderPack.all.first(where: { $0.id == pack }) else { return [] }
        return known.variants.flatMap(\.files).map { ($0, "\(base)/\($0)") }
    }

    /// Only what Smart picture can name.
    public static func sources(_ pack: String) -> [(name: String, url: String)] {
        if pack == "anime4k" { return anime4k.map { ($0.substringAfterLast("/"), "https://raw.githubusercontent.com/bloc97/Anime4K/master/glsl/\($0)") } }
        guard let base = bases[pack] else { return [] }
        return (SmartPlan.packs[pack] ?? []).map { ($0, "\(base)/\($0)") }
    }

    static let bases = [
        "fsrcnnx": "https://github.com/igv/FSRCNN-TensorFlow/releases/download/1.1",
        "fsr": "https://gist.githubusercontent.com/agyild/82219c545228d70c5604f865ce0b0ce5/raw",
        "cas": "https://gist.githubusercontent.com/agyild/bbb4e58298b2f86aa24da3032a0d2ee6/raw",
        "nis": "https://gist.githubusercontent.com/agyild/7e8951915b2bf24526a9343d951db214/raw",
        "sgsr": "https://gist.githubusercontent.com/agyild/7715b6b1f38427839d58f80884902cab/raw",
        "adaptive-sharpen": "https://gist.githubusercontent.com/igv/8a77e4eb8276753b54bb94c1c50c317e/raw",
        "ravu": "https://raw.githubusercontent.com/bjin/mpv-prescalers/master",
        "krig": "https://gist.githubusercontent.com/igv/a015fc885d5c22e6891820ad89555637/raw",
        "ssimsuperres": "https://gist.githubusercontent.com/igv/2364ffa6e81540f29cb7ab4c9bc05b6b/raw",
        "ssimdownscaler": "https://gist.githubusercontent.com/igv/36508af3ffc84410fe39761d6969be10/raw",
        "nnedi3": "https://raw.githubusercontent.com/bjin/mpv-prescalers/master",
        // The commit is pinned: a sharpen retuned under the same name would change the picture unasked.
        "anime-build": "https://raw.githubusercontent.com/Chinna95P/mpv-anime-build/dfaf7df1305ae881232302ac012efb24db0aa324/shaders",
    ]

    static let anime4k = [
        "Restore/Anime4K_Clamp_Highlights.glsl", "Restore/Anime4K_Restore_CNN_VL.glsl", "Restore/Anime4K_Restore_CNN_M.glsl",
        "Restore/Anime4K_Restore_CNN_Soft_VL.glsl", "Restore/Anime4K_Restore_CNN_Soft_M.glsl",
        "Upscale/Anime4K_Upscale_CNN_x2_VL.glsl", "Upscale/Anime4K_Upscale_CNN_x2_M.glsl",
        "Upscale%2BDenoise/Anime4K_Upscale_Denoise_CNN_x2_VL.glsl", "Upscale%2BDenoise/Anime4K_Upscale_Denoise_CNN_x2_M.glsl",
        "Upscale/Anime4K_AutoDownscalePre_x2.glsl", "Upscale/Anime4K_AutoDownscalePre_x4.glsl",
        "Restore/Anime4K_Restore_CNN_S.glsl", "Restore/Anime4K_Restore_CNN_Soft_S.glsl", "Upscale/Anime4K_Upscale_CNN_x2_S.glsl",
    ]
}
