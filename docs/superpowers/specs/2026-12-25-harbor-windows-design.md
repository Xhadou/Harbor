# Harbor for Windows

Date: 2026-12-25
Status: approved by the owner on 2026-12-25, who asked for it "as fast as possible without compromise".

"Owner" marks what the owner said or picked. "Call" marks a decision made while writing this,
which the owner can overturn.

## What it is and why

A Windows version of the released Mac app (1.0.54, React and Tauri), looking the same and working
as well.

- Owner: the app has moved on from upstream. The interface was redone, accounts and sync run on
  our own service, and there are many smaller changes. Upstream's Windows app has none of that.
- Owner: "need to carry the same looks".
- Owner: there is no Windows PC to test on.

The Windows code was removed from this fork on 2026-12-12 and 13. It is still in git history and is
the starting point for the native parts. It cannot simply be switched back on:

- Native code is at `380c81589^`, front-end code at `6d6b5bad5^` and `8a07c4970^`, and the build
  files (`tauri.windows.conf.json`, fetch scripts, workflow steps) at `b48d8062b^`.
- `libmpv-2.dll` was never in history, and the address it was fetched from now answers 404. A new
  mpv build has to be chosen, with import files that match it.

## Goals

1. Someone who knows the Mac app is at home at once: same pages, layout, colours, motion, wording.
2. The same Harbor account, profiles, PINs, library and sign-ins, synced both ways with the Mac and
   TV apps, for every kind of profile (primary, own login, shared login, no Stremio, kids).
3. Playback as dependable as on the Mac: hardware decoding, tracks, subtitles, skip, next episode,
   resume, torrents, debrid, casting, picture in picture, full screen.
4. The Mac app does not change. Every step leaves the Mac build behaving and looking as before.
5. It installs without administrator rights and updates itself.

## Not in this project

- Features that exist only in the unreleased SwiftUI Mac app. The measure is 1.0.54.
- What was removed on purpose: theme store and layouts, music, games, multiview, the old installer,
  experimental update channel, RTX Video filters, separate-window player, the Windows ad blocker.
- CloudStream and Aniyomi extensions and their Java runtime. The Mac app ships without them
  (`HAS_ANDROID_EXTENSIONS = false`, commit 5f58ac0e1), so Windows does too.
- Windows on ARM as its own build, Windows 7/8, Microsoft Store, winget, Linux.
- Redesigning any page while porting it.

## What would make it a failure

- It looks like a different or older Harbor.
- The Mac app breaks or shifts because of shared changes.
- It is called finished when nobody has watched a film with it on a real PC.

## Approaches

|                                                                   | Trade-off                                                                                                                                                                            |
| ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **A. Build Windows from today's React app (picked by the owner)** | Has the look and the backend already. The Mac-only chrome is rebuilt in React and the old Windows player comes back from history. Needs care to separate "our look" from "Mac only". |
| B. Restyle upstream's Windows app                                 | A complete Windows app, but every change made here would be redone on a codebase that no longer shares history with this one.                                                        |
| C. A fully native Windows app                                     | Could be the lightest, but every screen is rebuilt, and it is the hardest to do without a PC.                                                                                        |

## Constraints

- No Windows PC. GitHub's Windows machines build and run it; they have no real graphics card.
- The development Mac has 16 GB of memory and about 18 GB of free disk space. Windows on that Mac
  needs space cleared or an external drive, so no step before release may depend on it.
- The repository is public: whatever is pushed can be read by anyone. Nothing is pushed without the
  owner's word. The owner allows pushing the
  `windows-app` branch as often as needed (2026-12-25); no other branch, tag or release.
- AGENTS.md applies: platform code kept apart, no unrelated refactors, mpv is the source of truth,
  no waiting inside mpv callbacks.

## Design

### 1. "Our look" and "is a Mac" become two questions

The front end asks "is this a Mac?" in about 175 places in 120 files, and 434 lines of
`src/index.css` start from `html[data-os="macos"]`. Many of them mean "use the current look".

- `platform.ts` gains `isWindowsDesktop()` and `isHarborDesktop()` (Mac or Windows). `isMacDesktop()`
  stays, for what is true only of a Mac: Command key, Dock, Finder, traffic lights, Swift bridge.
- The root element gets `data-look="harbor"` on both systems. Shared style rules move to it;
  `data-os` stays for real differences. Selector weight must stay the same so the order of rules on
  the Mac does not change.
- Each check is read and sorted, not replaced in bulk. The result is a table in the plan's notes:
  file, meaning (look, Mac, Windows), what was done.
- `coerceMacSettings`, `macLayout`, `MAC_COLORS` and the row fitting apply to both. Names that would
  then lie are renamed; nothing else in those files is touched.
- `dev.os` also accepts `"windows"`, so the Windows layout can be seen in a browser on the Mac.

Proof for the Mac: screenshots of the same pages before and after, compared by eye and by pixel.

### 2. Window and sidebar, in React

The Swift package never decides anything: the page sends it JSON (sidebar, toolbar, search) and it
reports clicks. The builders of that JSON (`sidebar-items.ts`, `settings-sidebar.ts`,
`toolbar-payload.ts`, `native-dock-state.ts`) are reused, so both systems show the same items in the
same order. New components in `src/chrome/windows/` draw them:

```
+----------------------------------------------------------------------+
|  +--------------+  (<) Back                                 -  []  x |
|  | [=]          |                                                    |
|  | ( Search   ) |            hero artwork, edge to edge              |
|  |  Home        |                                                    |
|  |  Discover    |                                                    |
|  |  Movies      |   Continue Watching                                |
|  |  Shows       |   [ poster ] [ poster ] [ poster ] [ poster ]      |
|  |  ...         |                                                    |
|  | (P) Name  *  |                                                    |
|  +--------------+                                                    |
+----------------------------------------------------------------------+
   * = Settings
```

- **Sidebar:** a floating pane, 240 px wide, 8 px from the window's edges, 18 px corners, with the
  slide (0.34 s, same curve), row fades, badges, PIN gating, Settings pages and account foot of
  `SidebarView.swift` and `SidebarHost.swift`. `src/chrome/sidebar.tsx` is the old look; it is a
  source of parts, not the base.
- **Glass:** a blurred, slightly tinted panel in CSS. Over video or a moving trailer it may fall back
  to a plain dark panel if blurring costs frames.
- **Icons and font:** SF Symbols and SF Pro stay on Apple systems. Call: an open icon set with the
  closest shapes and one line weight, our own Anime icon, and Segoe UI from the system.
- **Window buttons:** minimise, maximise and close at the top right, drawn in React over the
  artwork, always reachable, including on the sign-in and PIN pages. They fade with the player's
  controls. Double-clicking the top edge maximises; edges resize; hovering maximise should offer
  Windows 11's snap layouts.
- **Back, search, keyboard:** same places and behaviour as on the Mac, including Settings growing
  out of its gear. "/" and Ctrl+F focus search as the current shortcuts define. Command shortcuts
  become Ctrl; a shortcut the user changed is kept.
- **No menu bar.** Everything the Mac menu offers must be reachable by a page or a shortcut.

### 3. Player

- mpv draws with Direct3D 11 into its own child window underneath a see-through web view; the React
  controls sit on top. This is how the removed version worked.
- It returns as its own file, `mpv_window_win.rs`, next to `mpv_render_mac.rs`, taken from
  `380c81589^:src-tauri/src/mpv.rs`: finding the window, placing and sizing the child, surviving
  minimise, the guard against wrong sizes, recovery when Windows audio stalls after resume. `mpv.rs`
  only calls it. Later fixes in today's `mpv.rs` win over the old text.
- The commands the page calls keep their names and shapes, so the player page needs no fork.
- Hardware decoding `auto-safe`, falling back to software without stopping.
- **HDR (call):** the first release converts HDR to a normal picture. Real HDR output needs a
  second window arrangement and an HDR screen to judge it, so it is a later project. Settings does
  not offer it until then.
- **Picture in picture:** the video moves to a small window that stays on top, and back.
- **Full screen:** covers the taskbar on the monitor the window is on, including at 125–200% scaling
  and on a second monitor.
- Media keys and Windows' own media panel show the title and picture and control playback. The
  screen stays awake while playing.

### 4. The rest of the system

| On the Mac                                             | On Windows                                                                                                                        |
| ------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------- |
| Keychain                                               | A file encrypted for the Windows user (DPAPI). The removed version kept secrets in a plain file; that is not carried over         |
| Closing the window keeps Harbor running                | Call: closing quits, as is usual on Windows. "Close to tray" in Settings, off by default                                          |
| Dock menu                                              | Taskbar menu: up to the same number of recent titles, Search, Settings. When the last profile has a PIN: only Search and Settings |
| "Show in Finder" and similar                           | "Show in File Explorer", in all 15 languages                                                                                      |
| `harbor-mac://`                                        | Kept under that name: MyAnimeList's sign-in returns to it                                                                         |
| `harbor://` (invites, shared titles and lists)         | Call: claimed only when no other app has it, so upstream's Harbor keeps its links. Settings has a switch to hand them to this app |
| `stremio://`                                           | Only when switched on, as on the Mac                                                                                              |
| Opening video files                                    | Offered under "Open with"; never made the default                                                                                 |
| Notifications, gamepad, external player, tray, Discord | Restored from history where Windows needs its own code                                                                            |

- Child processes (yt-dlp, ffmpeg) open no console window and end with Harbor.
- Torrents, casting and the local network server make Windows ask about the firewall. That may only
  happen when such a feature is first used, not at launch.

### 5. Identity, installer, updates

- Name "Harbor", identifier `app.harbor.windows`, own data folder. Upstream's app uses `app.harbor`
  and the name "Harbor" too. Both must be able to stay installed: ours must not touch its folder,
  uninstall entry, shortcuts or data. If the installer can't keep them apart under one name, the
  install folder and uninstall entry become "Harbor for Windows".
- 64-bit Intel/AMD, Windows 10 22H2 or later (call).
- Tauri's NSIS installer, for the current user only, so no administrator prompt. It fetches
  Microsoft's WebView2 if missing.
- **Updates (call):** a feed of its own, not the Mac's `latest.json`. The Mac and TV release on their
  own days, and the Mac may move to SwiftUI. Windows releases are tagged `win-v*` and published
  without becoming "latest", as `tv-v*` are; their `latest.json` lives at a fixed address. The
  Windows app lists only Windows releases, and the Mac app must keep ignoring them.
- The update key is new and separate from the Mac's. It stays on the owner's Mac, with a backup, and
  never goes to GitHub: builds are signed for updating after they are downloaded and checked.
- **Code signing (call):** none at first, so Windows shows "unrecognised app" on first install. The
  download page says so plainly. A certificate costs money and is the owner's decision.
- mpv, ffmpeg and yt-dlp are pinned by checksum and kept on our own releases, not upstream's.
- Notices and a source archive cover the Windows files, as the Mac's do. The Mac's script reads
  Homebrew packages, so Windows needs its own; choose an mpv build whose exact sources can be
  collected.
- The MyAnimeList client id is not in the repository and may not be made public there. Test builds
  go without it; release builds get it as a repository secret the owner adds.

### 6. How it is checked without a PC

1. **On the Mac, all the time:** type checks, tests, the Windows layout in a browser.
2. **GitHub's Windows machine, on every push of the branch:** builds the installer, runs the native
   tests, installs and starts the app, takes screenshots of a set list of pages, plays a short test
   clip in software, and checks that time advances and the frame isn't black. No account and no
   secrets are used in these test builds: a build switch loads sample data.
3. **Windows on the owner's Mac, once there is disk space:** looks, clicks, keyboard, motion.
4. **A real PC, before the first release:** installing, updating, a 4K film with hardware decoding,
   sleep and wake, two monitors, full screen and picture in picture. The owner finds someone with
   one. A one-page list tells them what to try and how to send the log.

Reports say which of the four a thing was checked on. Nothing seen only on 1 to 3 is called smooth
or finished.

## Stages

Each ends in something that runs. Work goes from one to the next without waiting; parts that don't
touch the same files are built side by side.

1. **Playback proof.** The app builds on GitHub, starts, and plays a clip behind our controls;
   resize, full screen, minimise and stop work. The page may look wrong. GitHub's machine can only
   show that it plays in software. No real PC can be borrowed
   (owner, 2026-12-25), so whether video is dependable on real graphics cards stays open until
   stage 5. _Stop here if video under the web view fails even on GitHub's machine._
2. **The look.** Section 1 and 2, with the before/after check on the Mac. Screenshots go to the owner.
3. **The system.** Section 4, picture in picture, media keys, all player extras, every kind of
   profile, two-way sync with the Mac and TV.
4. **Installer and updates.** Section 5, including a real update from one build to the next.
5. **Trial on a real PC, fixes, first release** when the owner says so. It does not say Beta unless
   the owner wants it to.

Work happens on a branch `windows-app` from `mac-native`. Shared changes from stage 2 go back to
`mac-native` once the Mac check passes, so the two do not drift.

## Left to the builder

Component structure inside `src/chrome/windows/`; which open icon set; how sample data is loaded for
screenshots; how the fixed update address is made; the test clip; which removed tests come back with
the code they covered.

## Risks

- **Video under the web view** is the part most likely to fail in ways only real machines show
  (black frames, flicker on resize, lost video after sleep). Hence stage 1 and check 4.
- **The Mac changes by accident** while checks are sorted. Hence the screenshot comparison.
- **Blur is expensive** on weak laptop graphics. Hence the plain fallback.
- **Antivirus and SmartScreen** can object to an unsigned app that carries a torrent engine and
  yt-dlp.
- **Two versions of the same app**: once the Mac moves to SwiftUI, fixes are made twice. The React
  code then exists only for Windows.
