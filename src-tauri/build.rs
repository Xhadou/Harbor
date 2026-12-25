use std::path::PathBuf;

fn main() {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));

    // Branch on the *target* OS, not the host. In a build script `cfg!(target_os)`
    // reflects the machine running the build, which breaks cross-compilation
    // (e.g. a macOS host building for Android would take the macOS branch).
    // `CARGO_CFG_TARGET_OS` is the platform we're actually building for.
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();

    if target_os == "windows" {
        let libmpv = manifest.join("libmpv");
        // Watched even while missing, so that fetching them later runs this again.
        println!("cargo:rerun-if-changed={}", libmpv.join("mpv.lib").display());
        println!("cargo:rerun-if-changed={}", libmpv.join("libmpv-2.dll").display());
        println!("cargo:rustc-link-search=native={}", libmpv.display());
        if std::env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default() == "msvc" {
            // Only the app binary gets tauri_build's Common-Controls v6 manifest, so a
            // statically bound comctl32 leaves every cargo test binary unable to start.
            println!("cargo:rustc-link-arg=delayimp.lib");
            println!("cargo:rustc-link-arg=/DELAYLOAD:comctl32.dll");
            // The speech model runs on the processor. Its library also names DirectML, which
            // must not keep Harbor from starting where it is missing.
            println!("cargo:rustc-link-arg=/DELAYLOAD:DirectML.dll");
            // The main thread runs the window event loop, and WebView2 nests that loop
            // while a second window is created. On the default 1 MB reserve that nesting
            // overflowed the stack and took the process down with no panic to catch.
            println!("cargo:rustc-link-arg=/STACK:16777216,1048576");
        }
    }

    // The Swift package can only be built on a Mac, so the crate that builds it is only
    // a dependency there (Cargo.toml).
    #[cfg(target_os = "macos")]
    if target_os == "macos" {
        // Release builds must link the closure staged by
        // `python3 scripts/macos-bundle-libmpv.py prepare`, whose libmpv already
        // carries the @rpath install name. Linking a local Homebrew copy instead
        // records this machine's absolute Homebrew path in the executable, which
        // launched on the build machine and crashed on every Mac without mpv
        // (0.9.132, issue #1533), because the post-link rewrite that used to
        // correct it could be skipped without failing the build.
        println!("cargo:rerun-if-env-changed=HARBOR_MACOS_LIB_DIR");
        println!("cargo:rerun-if-env-changed=HARBOR_MACOS_FRAMEWORKS_DIR");
        let staged = std::env::var("HARBOR_MACOS_LIB_DIR")
            .ok()
            .filter(|value| !value.is_empty())
            .map(PathBuf::from)
            .or_else(|| {
                std::env::var("HARBOR_MACOS_FRAMEWORKS_DIR")
                    .ok()
                    .filter(|value| !value.is_empty())
                    .map(|value| PathBuf::from(value).join("link"))
            });
        if let Some(dir) = staged {
            if !dir.join("libmpv.dylib").exists() {
                panic!(
                    "no staged libmpv.dylib under {}. Run `python3 scripts/macos-bundle-libmpv.py \
                     prepare --frameworks <dir> --config <file> --target <triple>` and point \
                     HARBOR_MACOS_LIB_DIR at the link directory it reports.",
                    dir.display()
                );
            }
            println!("cargo:rustc-link-search=native={}", dir.display());
        } else if std::env::var("PROFILE").map_or(false, |profile| profile == "release") {
            panic!(
                "macOS release builds must link the staged libmpv closure. Run `python3 \
                 scripts/macos-bundle-libmpv.py prepare --frameworks <dir> --config <file> \
                 --target <triple>` first and set HARBOR_MACOS_LIB_DIR to the link directory it \
                 reports, or let HARBOR_MACOS_FRAMEWORKS_DIR point at the frameworks directory. \
                 Debug builds may still link a locally installed mpv."
            );
        } else {
            // Developer builds (`tauri dev`) may link a locally installed mpv.
            let mut prefixes: Vec<String> = Vec::new();
            if let Ok(p) = std::env::var("HOMEBREW_PREFIX") {
                if !p.is_empty() {
                    prefixes.push(p);
                }
            }
            for p in ["/opt/homebrew", "/usr/local", "/opt/local"] {
                prefixes.push(p.to_string());
            }
            for prefix in &prefixes {
                for sub in ["lib", "opt/mpv/lib", "opt/libmpv/lib"] {
                    let dir = std::path::Path::new(prefix).join(sub);
                    if dir.exists() {
                        println!("cargo:rustc-link-search=native={}", dir.display());
                    }
                }
            }
        }
        println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path/../Frameworks");
        println!("cargo:rustc-link-arg=-Wl,-rpath,@loader_path/../Frameworks");

        // Native chrome lives in a Swift package, built and linked statically.
        swift_rs::SwiftLinker::new("26.0")
            .with_package("HarborNative", "../macos/HarborNative")
            .link();
        // The package references the OS Swift runtime as @rpath/libswift*.dylib.
        println!("cargo:rustc-link-arg=-Wl,-rpath,/usr/lib/swift");
        println!("cargo:rerun-if-changed=../macos/HarborNative/Sources");
        println!("cargo:rerun-if-changed=../macos/HarborNative/Package.swift");
    }

    tauri_build::build()
}
