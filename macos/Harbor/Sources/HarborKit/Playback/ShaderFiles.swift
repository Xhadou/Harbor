import Foundation

/// Where Smart picture's shader files come from (shaders.rs, anime4k.rs): each pack from its author's
/// own page, only the files Smart can name.
public enum ShaderFiles {
    public static func sources(_ pack: String) -> [(name: String, url: String)] {
        if pack == "anime4k" { return anime4k.map { ($0.substringAfterLast("/"), "https://raw.githubusercontent.com/bloc97/Anime4K/master/glsl/\($0)") } }
        guard let base = bases[pack] else { return [] }
        return (SmartPlan.packs[pack] ?? []).map { ($0, "\(base)/\($0)") }
    }

    static let bases = [
        "fsrcnnx": "https://github.com/igv/FSRCNN-TensorFlow/releases/download/1.1",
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
