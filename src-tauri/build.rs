use std::path::PathBuf;

fn main() {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));

    // Branch on the *target* OS, not the host. In a build script `cfg!(target_os)`
    // reflects the machine running the build, which breaks cross-compilation
    // (e.g. a macOS host building for Linux would take the macOS branch).
    // `CARGO_CFG_TARGET_OS` is the platform we're actually building for.
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();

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

    if target_os == "linux" {
        let mut found = false;
        if let Ok(out) = std::process::Command::new("pkg-config")
            .args(["--variable=libdir", "mpv"])
            .output()
        {
            if out.status.success() {
                let dir = String::from_utf8_lossy(&out.stdout).trim().to_string();
                if !dir.is_empty() && std::path::Path::new(&dir).exists() {
                    println!("cargo:rustc-link-search=native={}", dir);
                    found = true;
                }
            }
        }
        if !found {
            for dir in [
                "/usr/lib/x86_64-linux-gnu",
                "/usr/lib/aarch64-linux-gnu",
                "/usr/lib",
                "/usr/lib64",
                "/usr/local/lib",
            ] {
                let p = std::path::Path::new(dir);
                if p.join("libmpv.so").exists()
                    || p.join("libmpv.so.2").exists()
                    || p.join("libmpv.so.1").exists()
                {
                    println!("cargo:rustc-link-search=native={}", dir);
                    found = true;
                    break;
                }
            }
        }
        if !found {
            panic!("libmpv not found. Install it: apt install libmpv-dev (Debian/Ubuntu), dnf install mpv-libs-devel (Fedora), or pacman -S mpv (Arch).");
        }
        println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN");
        println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN/lib");
        println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN/../lib");
    }

    let _ = manifest;
    tauri_build::build()
}
