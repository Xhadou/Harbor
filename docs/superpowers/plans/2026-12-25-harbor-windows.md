# Harbor for Windows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Windows build of the released Mac app (1.0.54) with the same look, accounts and playback.

**Architecture:** One code base. The front end asks "our look?" and "is a Mac?" as two questions.
The Mac bridges (`src/chrome/mac/*`) already speak in JSON state and named events; on Windows the
same bridges talk to a React shell in the page instead of Swift. The Windows native code comes back
from `380c81589^` into files of its own, with mpv drawing in a child window under a see-through
web view.

**Tech Stack:** Tauri 2.12, React, TypeScript, Rust (`windows` 0.62, `webview2-com` 0.39),
libmpv 2 with Direct3D 11, NSIS, GitHub Actions `windows-latest`.

**Spec:** `docs/superpowers/specs/2026-12-25-harbor-windows-design.md`

## Global Constraints

- Work in the `stremio-better-windows` worktree, branch `windows-app`. Push only that branch. No tag, no release, no other branch.
- The Mac app does not change: `pnpm run typecheck`, `pnpm test`, `cargo check --manifest-path src-tauri/Cargo.toml` stay as green as on `571cb1644` (record that baseline first).
- Never run `tsc -b` for a type check. Formatting: `pnpm dlx vite-plus@1.5.1 check <files>` on changed source files only.
- Identifier `app.harbor.windows`; x64 only; Windows 10 22H2 or later; NSIS, `currentUser`.
- HDR is tone-mapped; no HDR setting shown. No extensions runtime, music, multiview, RTX, HDR stage, separate-window player, stream blocker.
- No waiting inside mpv callbacks; mpv is the source of truth. The commands the page calls keep their names and shapes.
- Words the user sees go through the existing `t()` and exist in all 15 languages.
- Nothing private in the repo or the build logs: no client ids, no keys, no personal data.
- Only one cargo build at a time on this Mac (16 GB of memory, under 20 GB of free disk).
- Commits are small, end with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Review Focus

1. Display scaling at 125–200% and moving between monitors of different scale: video and controls stay aligned (Task 3).
2. A Windows user name or folder with spaces or non-Latin letters: sign-ins, downloads, subtitles and mpv's paths still work (Tasks 2, 8).
3. Upstream's Harbor installed beside ours: neither touches the other's data, links, shortcuts or uninstall entry (Task 10).
4. Minimise, sleep or lock during playback, then return: the picture comes back (Task 3).
5. The page asks for state before the Windows shell has mounted: the sidebar and insets still appear (Task 6).

## Who works on what

| Track    | Tasks         | Files                                          | Runs                              |
| -------- | ------------- | ---------------------------------------------- | --------------------------------- |
| Native   | 1, 2, 3, 8, 9 | `src-tauri/`, `scripts/`, `.github/workflows/` | in order                          |
| Look     | 5, 6, 7       | `src/`, `tests/`                               | in order, beside Native           |
| Together | 4, 10, 11, 12 | both                                           | 4 after 3 and 6; the rest after 9 |

---

> **State on 2026-12-25: built.** The steps below are ticked as done; where the work took another
> way, the code, [RELEASING.md](../../windows/RELEASING.md) and the tests are right, not this plan.
> Nothing has been released, and nobody has seen the app on a real PC: a second monitor, scaling
> above 100%, snap layouts, hardware decoding, 4K, HDR sources, sleep during a film and media keys
> are for [TRY-IT.md](../../windows/TRY-IT.md).

### Task 1: Windows build setup

**Files:**

- Create: `src-tauri/tauri.windows.conf.json`, `scripts/fetch-libmpv.mjs`, `scripts/windows-check.sh`, `.github/workflows/windows-build.yml`
- Modify: `src-tauri/Cargo.toml`, `src-tauri/build.rs`, `scripts/tauri-args.mjs`, `scripts/tauri.mjs`, `vite.config.ts`, `package.json`
- Test: `tests/tauri-mac-edition-args.test.mjs`, `tests/windows-config.test.mjs`

**Interfaces:**

- Produces: `sh scripts/windows-check.sh [cargo args]` runs `cargo xwin check --target x86_64-pc-windows-msvc` with the shipped features; `pnpm run setup:libmpv`; `shouldBuildDesktopEdition(platform, args, env)` replacing `shouldBuildMacEdition` (true for `darwin` and `win32`); `HARBOR_EDITION` is `mac` or `windows`.

- [x] **Step 1: Failing tests.** `windows-config.test.mjs` asserts of the merged config: `identifier === "app.harbor.windows"`, `bundle.targets` is `["nsis"]`, `bundle.windows.nsis.installMode === "currentUser"`, main window `decorations === false`, `backgroundColor` `[0,0,0,255]`, `resources` contains `libmpv/libmpv-2.dll` and no `resources/capstan/`, and no path matches `/stream-blocker/`. The edition test asserts `win32` + `build` gives `--no-default-features --features plugins,silero-vad`.
- [x] **Step 2: Run** `node --test tests/windows-config.test.mjs tests/tauri-mac-edition-args.test.mjs`. Expected: FAIL.
- [x] **Step 3: Config and Cargo.** Restore the `[target.'cfg(windows)'.dependencies]` block and the Windows branch of `build.rs` from `380c81589^`. Drop `wasapi` and any `windows` feature nothing uses. `swift-rs` must not be needed to build for Windows.
- [x] **Step 4: `fetch-libmpv.mjs`.** Downloads `mpv-dev-x86_64-20261210-git-afd386480c.7z` from `shinchiro/mpv-winbuild-cmake` release `20261210`, checks SHA-256 `9f7cb0c52e4e1297aa5ab2e33fe59273b81646a8d93b9361042d8d4c875d3af5`, unpacks into a fresh folder, writes `src-tauri/libmpv/libmpv-2.dll` and an `mpv.lib` generated from the DLL's own exports (`llvm-dlltool` on the Mac, `lib.exe` on Windows). Address overridable with `HARBOR_LIBMPV_URL`. `src-tauri/libmpv/` is gitignored.
- [x] **Step 5: Workflow.** On push to `windows-app` and by hand; `permissions: contents: read`; concurrency cancels older runs; caches Rust, pnpm and libmpv; runs `pnpm run setup:*`, native tests, `pnpm tauri build`; uploads the installer and `harbor.exe` for 7 days. No secrets.
- [x] **Step 6: Run** the tests again. Expected: PASS. Commit.

### Task 2: The native side compiles and its tests pass on Windows

**Files:**

- Modify: files under `src-tauri/src/` that `380c81589` touched and that still exist; `lib.rs`
- Restore: `process_output.rs`; not `privacy.rs`, `hdr_overlay.rs`, `song_id.rs`, `multiview.rs`, `win_graphics.rs`, `monitors.rs`, `native_context_menu.rs`, `svp` parts
- Create: `src-tauri/src/windows_shell/mod.rs` (maximise guard, transparent web view, no-activate; taken from old `lib.rs`)

**Interfaces:**

- Consumes: `scripts/windows-check.sh`.
- Produces: `windows_shell::install(app: &AppHandle)`, called in `setup`; `crate::proc_guard::adopt(child)` ends children with Harbor; every spawned process uses `CREATE_NO_WINDOW` (0x08000000).

- [x] **Step 1:** `sh scripts/windows-check.sh` and list the errors by file.
- [x] **Step 2:** Bring back each file's Windows part with `git diff 380c81589 380c81589^ -- <file>`, dropping what the constraints exclude. Today's text wins where a later commit changed the same lines. Platform code longer than about 40 lines goes to a `*_win.rs` beside the file.
- [x] **Step 3: Tests** in the modules concerned: a path `C:\Users\Zoë Müller\Фильмы\a b.mkv` survives `external_player`, `sub_extract` and `transcode` argument building unchanged; `proc_guard` ends an adopted child when the guard drops (`#[cfg(windows)]`).
- [x] **Step 4: Run** `sh scripts/windows-check.sh --tests` with no errors or new warnings, and the Mac `cargo check` and `cargo test` as in the baseline. Commit per group of files. Push; the workflow builds.

### Task 3: The video window

**Files:**

- Create: `src-tauri/src/mpv_window_win.rs`
- Modify: `src-tauri/src/mpv.rs`

**Interfaces:**

- Produces, all `pub(crate)`: `main_hwnd(app) -> Option<isize>`, `place(app, css: MpvGeometry) -> Result<(), String>`, `set_visible(app, bool) -> Result<(), String>`, `install_size_guard(app) -> Result<(), String>`, `force_below(app) -> Result<(), String>`, and the pure `child_rect(css: &MpvGeometry, client_w: f64, client_h: f64) -> (i32, i32, i32, i32)`.
- `mpv_set_geometry`, `mpv_force_below`, `mpv_restore_media_surface` call these on Windows.

- [x] **Step 1: Failing tests** for `child_rect`: full window at 100%, 125%, 150%, 200% fills the client area exactly, with no gap of a pixel; a letterboxed box keeps its place; zero, negative and NaN sizes give at least 1×1 inside the client area. Bring back `native_mpv_keeps_surface_through_minimize_and_restores`.
- [x] **Step 2: Run** on the workflow or `cargo test` for the pure function. Expected: FAIL.
- [x] **Step 3: Move** the functions listed at old `mpv.rs` lines 488, 1919, 3207–3240 and 4525–4960 into the new file, without HDR stage and separate window. Options for an embedded start: `wid`, `gpu-api=d3d11`, `hwdec=auto-safe`, `force-window=immediate`, and the HDR-to-SDR set always on. Keep the recovery for Windows audio that stalls after resume. On a DPI change (`WM_DPICHANGED`), wake or unlock, place the child again.
- [x] **Step 4: Run** the tests. Expected: PASS. Commit, push.

### Task 4: Playback proof on GitHub's machine

**Files:**

- Create: `scripts/windows-smoke.ps1`, `src-tauri/src/smoke.rs` (feature `smoke`, never in a release), `tests/fixtures/smoke.mp4` (generated test pattern, under 300 KB)
- Modify: `.github/workflows/windows-build.yml`

**Interfaces:**

- Produces: `harbor.exe --smoke <clip> --out <dir>` in a `smoke` build: plays the clip under the page, then resize, maximise, full screen, minimise and restore, stop. Writes `result.json` (`{ step, timePos, vo, frameMean, controlsVisible }[]`) and a PNG of the real window per step.

- [x] **Step 1:** The script fails unless: `timePos` grows between steps, `vo` is `gpu` or `gpu-next`, the middle of each playing PNG is neither black nor one flat colour, a known control's pixels show on top of the video, and the process ends by itself within 90 s.
- [x] **Step 2:** Run it on a build with the video hidden on purpose. Expected: FAIL, so the check is known to work.
- [x] **Step 3:** Run on the real build. Expected: PASS. Look at the PNGs. **If video under the web view can't be made to work here, stop and tell the owner.** Commit.

### Task 5: "Our look" apart from "a Mac"

**Files:**

- Modify: `src/lib/platform.ts`, `src/lib/mac-chrome.ts`, `src/lib/theme.ts`, `src/index.css`, and the files that call `isMacDesktop()`
- Create: `docs/windows/mac-checks.md` (the table: file, meaning, what was done)
- Test: `tests/platform-look.test.ts`; existing `mac-*.test.ts` stay green

**Interfaces:**

- Produces: `isWindowsDesktop(): boolean`, `isHarborDesktop(): boolean` (macOS or Windows), `hasHarborLook(os: OsClass): boolean`; `document.documentElement.dataset.look === "harbor"` on both, set in `applyOsDataset()`; `localStorage["dev.os"]` accepts `"macos"` and `"windows"`.
- `coerceMacSettings`, `macLayout`, `macFullscreenMode` become `coerceDesktopSettings`, `desktopLayout`, `desktopFullscreenMode`; `MAC_COLORS` becomes `HARBOR_COLORS`.

- [x] **Step 1: Baseline.** Screenshots of the browser preview with `dev.os=macos` at 1440×900: Home, Discover, Movies, Library, a title page, source picker, Settings (three pages), search, onboarding. Animations off, fixed data. Kept outside the repo.
- [x] **Step 2: Failing tests** for the four functions per `OsClass`, and that `coerceDesktopSettings` treats `"windows"` as `"macos"`.
- [x] **Step 3: CSS.** `html[data-os="macos"]` becomes `html[data-look="harbor"]`, same weight. Rules that only make sense on macOS (traffic lights, `--mac-fullscreen-bar`, system font names) stay on `data-os="macos"`.
- [x] **Step 4: Checks.** Read every call. Layout, motion, cards, player, Settings contents: `isHarborDesktop()`. Command key, Finder, Dock, Keychain, DMG, `.app`, HLS through AVFoundation, `mac-pointer`: `isMacDesktop()`. Fill in the table.
- [x] **Step 5: Run** typecheck and tests; compare the baseline pixel by pixel. Expected: no difference with `dev.os=macos`. Commit.

### Task 6: The Windows shell in React

**Files:**

- Create: `src/chrome/windows/shell-bus.ts`, `windows-shell.tsx`, `shell-sidebar.tsx`, `shell-search.tsx`, `shell-foot.tsx`, `shell-back.tsx`, `window-buttons.tsx`, `resize-edges.tsx`, `nav-icons.tsx`, `shell.css`
- Modify: `src/chrome/mac/native-events.ts`, `src/App.tsx`, `src/components/account-gate/account-gate.tsx`, `src/components/profile-picker/picker-modal.tsx`
- Test: `tests/windows-shell-bus.test.ts`, `tests/windows-shell-sidebar.test.tsx`

**Interfaces:**

- Consumes: the payloads of `buildNativeSidebar`, `toolbarPayload`, search and layout as in `native-events.ts` and `Payloads.swift`.
- Produces: `hasNativeShell(): boolean` (Tauri on macOS). When false, `pushNativeJson` writes to `shellBus.push(command, json)` and `onNativeEvent` listens on the page; `shellBus.read(command)`, `shellBus.subscribe(listener)`, `shellBus.report(kind, payload)`. The bus keeps the last state per command.

- [x] **Step 1: Failing tests:** state pushed before anyone subscribes is there on the first read; `report("sidebar-select", { id: "home" })` reaches an `onNativeEvent` listener; the layout report for a shown sidebar is `{ titlebarInset: 52, sidebarWidth: 248, sidebarVisible: true, controlsInset, sidebarMotionMs: 340 }` and 0 width when hidden (take the exact numbers from `SidebarHost.swift` and `ChromeButtons.swift`); the sidebar renders groups in section order, a lock for `gated`, a badge, `aria-current` for `active`.
- [x] **Step 2: Run.** Expected: FAIL.
- [x] **Step 3: Sidebar.** 240 px wide, 8 px margins, 18 px corners, 44 px header zone, slide 0.34 s on `cubic-bezier(0.3, 0, 0.1, 1)`, rows fading on the same curve, an 18 px fade above the foot, icon colour `rgb(86 107 118)`, account picture 26 px with a 1.5 px ring. The gear reports `from` so Settings grows out of it. Reduced motion is honoured. Blur by `backdrop-filter`; a plain dark panel while a video plays behind it.
- [x] **Step 4: Window buttons.** Start from `9e33bc619^:src/chrome/window-controls.tsx` and `window-resize-edges.tsx`. 46×32 px, top right, above every layer including sign-in, profile picker, PIN and player, where they fade with the controls. Close turns red. The top strip drags and double-click maximises. Rust answers `HTMAXBUTTON` over the maximise button in `windows_shell` so snap layouts appear.
- [x] **Step 5: Icons.** One open set with a licence that allows shipping (notice added), one entry for every `NavItemId`; a test fails if one is missing. Anime keeps its own icon.
- [x] **Step 6: Run** tests, then the browser preview with `dev.os=windows` next to the Mac app: Home, Settings, search, collapsed sidebar, right-to-left language. Fix what differs. Commit.

### Task 7: Words, keys and Settings on Windows

**Files:**

- Modify: locale files, `src/lib/hotkeys.ts`, `src/lib/mac-chrome.ts`, Settings panels from the Task 5 table
- Test: `tests/windows-wording.test.ts`, `tests/windows-hotkeys.test.ts`

- [x] **Step 1: Failing tests:** with `os = "windows"` no text on a Settings page, onboarding or menu matches `/\bMac\b|macOS|Finder|\bDock\b|Keychain|menu bar|⌘|Command/`; Ctrl+, opens Settings, Ctrl+R refreshes, a rebound shortcut is kept; "Close to tray" is listed and off.
- [x] **Step 2:** Add the Windows wording in all 15 languages (File Explorer, taskbar, system tray), then make the tests pass. `pnpm run check:settings` and `check:search` pass. Commit.

### Task 8: Sign-ins encrypted, closing, tray, taskbar menu

**Files:**

- Create: `src-tauri/src/secret_vault_win.rs`, `src-tauri/src/windows_shell/jump_list.rs`
- Modify: `secret_vault.rs`, `tray.rs`, `lib.rs`, `src/chrome/mac/native-dock-state.ts`, `src/chrome/windows/shell-bus.ts`

**Interfaces:**

- Produces: `seal(bytes: &[u8]) -> Result<Vec<u8>, String>`, `open(bytes: &[u8]) -> Result<Vec<u8>, String>` over `CryptProtectData`/`CryptUnprotectData` for the current user, file `secrets.bin`; `windows_jump_list_set(payload: String)` taking the Dock payload; launch arguments `--harbor-action=resume:<id>|search|settings`, passed to a running app through single-instance and reported as the `dock` event.

- [x] **Step 1: Failing tests** (`#[cfg(windows)]`): `open(seal(x)) == x` for empty, 1 MB and non-Latin content; the file does not contain the plain text; a damaged file gives an error and is kept, not overwritten. Parsing of launch arguments refuses anything else.
- [x] **Step 2:** Implement; run on the workflow. The rule for a last profile with a PIN (only Search and Settings) is already in `native-dock-state.ts` and gets a test through the Windows path. Closing quits after `harbor_flush_done`; with "Close to tray" on it hides. Commit.

### Task 9: Picture in picture, media panel, awake, firewall

**Files:**

- Modify: `pip_window.rs`, `media_controls.rs`, `power.rs`, `fullscreen.rs`, `cast_server.rs`, `torrent_engine/*`, `src/lib/media-session.ts`
- Test: module tests; `tests/media-session-windows.test.ts`

- [x] **Step 1: Failing tests:** old media-session focus tests from `8a07c4970^`, without music; the cast server and torrent engine bind only to 127.0.0.1 at launch and open a network address only when first used.
- [x] **Step 2:** Bring back the parts from `380c81589^`: moving mpv's window into the small one and back, media panel with title and picture, staying awake while playing only. Full screen covers the monitor the window is on. Extend the smoke run with picture in picture there and back. Commit.

### Task 10: Installer, identity, links, updates

**Files:**

- Modify: `tauri.windows.conf.json`, `lib.rs`, `src/lib/updater/*`
- Create: `scripts/windows-update-artifacts.sh`, `src-tauri/installer/hooks.nsh`
- Test: `tests/windows-updater.test.ts`

**Interfaces:**

- Produces: feed address `https://github.com/Xhadou/Harbor/releases/download/win-feed/latest.json`; release tags `win-v<version>`; asset `harbor-v<version>-windows-x64.exe`.

- [x] **Step 1: Failing tests:** on Windows the version list has only `win-v*`; on the Mac `win-v*` never appears and is never offered; the manifest has `windows-x86_64-nsis` and `windows-x86_64`.
- [x] **Step 2: Beside upstream.** On the workflow: put a stand-in for upstream's install in place (its folder, `app.harbor` data, uninstall entry, `harbor://` handler), install, start and uninstall ours, and compare. Expected: nothing of theirs changed. Use "Harbor for Windows" for the folder and uninstall entry if the names meet.
- [x] **Step 3:** `harbor://` is claimed only when free, with the switch in Settings; `harbor-mac://` always; "Open with" for the six video types without becoming the default.
- [x] **Step 4: Update test on the workflow:** a throwaway key, version A installed, B offered from a local server, B running afterwards with its data kept. The real key is made on the owner's Mac when a release is wanted. Commit.

### Task 11: Notices, source archive, sample pages

**Files:**

- Create: `scripts/windows-third-party.py`, `src/lib/demo/` (loaded only when `VITE_HARBOR_DEMO=1`), `scripts/windows-pages.ps1`
- Test: `tests/demo-left-out.test.mjs`

- [x] **Step 1:** The archive holds the source of mpv, FFmpeg and each library in the DLL at the exact commits of build `20261210`, plus yt-dlp and ffmpeg. If a source can't be pinned, choose another mpv build in Task 1's script.
- [x] **Step 2: Failing test:** a normal build contains no demo text or code.
- [x] **Step 3:** The demo build signs in to nothing and calls no service; the script saves PNGs of the Task 5 page list on Windows. Look at each beside its Mac picture and fix differences. Commit.

### Task 12: The whole of it

- [x] **Step 1:** A fresh reviewer reads the branch against the spec, with the Review Focus list; fix what is right.
- [x] **Step 2:** Two-way sync, every kind of profile, against the local copy of the service, never the owner's account.
- [x] **Step 3:** Mac check again: tests, pixel comparison, a Mac build that starts. Then the shared changes can go back to `mac-native` on the owner's word.
- [x] **Step 4:** `docs/windows/TRY-IT.md`: one page for the person with a real PC (install, 4K film, sleep and wake, second monitor, full screen, picture in picture, how to send the log).
- [x] **Step 5:** Report to the owner what was checked where, and what no one has seen on a real PC.
