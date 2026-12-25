<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/harbor-wordmark-dark.svg">
  <img src="docs/media/harbor-wordmark-light.svg" width="300" alt="Harbor">
</picture>

### A media player for your Mac, your PC and your TV

A native-feeling Mac app, the same app for Windows and a native Android TV app that bring<br/>
your library, your add-ons and your watch progress together.

[![Latest release](https://img.shields.io/github/v/release/Xhadou/Harbor?style=flat-square&label=Mac)](https://github.com/Xhadou/Harbor/releases/latest)
![macOS](https://img.shields.io/badge/macOS-27%2B%20·%20Apple%20silicon-000000?style=flat-square&logo=apple)
![Windows](https://img.shields.io/badge/Windows-10%2022H2%2B%20·%20x64-0078D4?style=flat-square)
![Android TV](https://img.shields.io/badge/Android%20TV-9%2B-3DDC84?style=flat-square&logo=android&logoColor=white)
[![License](https://img.shields.io/badge/code-MIT-blue?style=flat-square)](LICENSE)

[**Download**](#download) · [Features](#what-you-get) · [Set up](#first-five-minutes) · [Privacy](#privacy) · [Build](#build-it-yourself) · [FAQ](#faq)

</div>

---

> [!IMPORTANT]
> Harbor is a player and a client for the open Stremio add-on protocol. It hosts, indexes and ships
> no media, and it comes with no content add-ons. Use it with your own files and with sources you
> are allowed to access.

<p align="center">
  <img src="docs/media/screenshots/mac-library.png" width="900" alt="My Library in Harbor Mac, showing four classic film posters beside the native sidebar">
</p>

| <img src="docs/media/screenshots/mac-subtitles.png" alt="Subtitle style settings with a live preview in Harbor Mac"> | <img src="docs/media/screenshots/mac-appearance.png" alt="The app icon choices in Harbor Mac"> |
| :------------------------------------------------------------------------------------------------------------------: | :--------------------------------------------------------------------------------------------: |
|                                              Subtitles, set up your way                                              |                                     Pick the icon you like                                     |

<sub>Harbor Mac with a demo library of public-domain films.</sub>

| <img src="docs/media/screenshots/tv-title.png" alt="A title page for Nosferatu (1922) in Harbor TV"> | <img src="docs/media/screenshots/tv-settings.png" alt="Playback settings in Harbor TV"> |
| :--------------------------------------------------------------------------------------------------: | :-------------------------------------------------------------------------------------: |
|                                    Made for the sofa and a remote                                    |                       Settings you can read from across the room                        |

<sub>Harbor TV on the Android TV emulator.</sub>

## Why this Harbor

This is an independent fork of [Harbor](https://github.com/Harborofficial/Harbor), rebuilt around
two screens.

- **On the Mac, it behaves like a Mac app.** The sidebar, search field, toolbar buttons, menus and
  Dock menu are real AppKit and SwiftUI controls. Video plays through libmpv.
- **On Windows, it is the same app.** The same pages, sidebar and player as on the Mac, with
  Windows' own window buttons, taskbar menu and media keys.
- **On the TV, it is written for a remote.** Harbor TV is a native Kotlin app, not the desktop
  interface squeezed onto a television.
- **Your profiles follow you.** A free Harbor account keeps profiles in step between them, with
  your sign-ins, library and history sealed on your device before they leave it.
- **It is lighter than what it came from.** Sections that did not earn their place were removed
  rather than hidden.

## What you get

### Watching

|                     |                                                                                                                                                   |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Player**          | libmpv with picture in picture, custom subtitles, Anime4K upscaling shaders, skip intro and outro, remappable hotkeys and game controller support |
| **Subtitle timing** | Auto Sync lines subtitles up with the speech in the video, using on-device speech detection                                                       |
| **Source picking**  | Results from all your add-ons, parsed and ranked by quality, language and reliability by a Rust core                                              |
| **Casting**         | Chromecast, DLNA, AirPlay and Roku. Support differs from device to device                                                                         |
| **Together**        | Watch parties with synced playback, chat, cursors and drawing                                                                                     |

### Finding something

- **Home, Discover, Movies, Shows and Anime**, with Continue Watching and a release calendar.
- **Live TV** from your own M3U or Xtream playlists, with a programme guide.
- **Sports** schedules and scores.
- **Collections, catalogs and custom lists**, and collections you can send to a friend.

### Your stuff

- **Library and downloads**, local files included.
- **Home servers:** Plex, Jellyfin and Emby, shown beside your other sources.
- **Trackers:** Trakt, Simkl, MyAnimeList, AniList and Letterboxd.
- **Profiles** with their own library and settings, **Kids profiles** with age limits, a daily time
  limit and a parent PIN.
- **16 interface languages.**

## Download

Everything is on the [Releases page](https://github.com/Xhadou/Harbor/releases).

### Mac

Requires Apple silicon and **macOS 27 or later**.

1. Download `harbor-v<version>-macos-arm64.dmg` from the
   [latest release](https://github.com/Xhadou/Harbor/releases/latest).
2. Open it and drag **Harbor Mac** into Applications.
3. Open it. The app is not notarized by Apple, so macOS may block it the first time. Go to
   **System Settings › Privacy & Security** and choose **Open Anyway**, or run:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Harbor Mac.app"
   ```

After that it updates itself from inside the app.

### Windows

Requires **Windows 11, or Windows 10 22H2**, on a 64-bit Intel or AMD PC.

1. Download `harbor-v<version>-windows-x64.exe` from the newest **Harbor for Windows** release on
   the [Releases page](https://github.com/Xhadou/Harbor/releases?q=windows&expanded=true).
2. Open it. The app has no certificate from Microsoft's list, so Windows shows "Windows protected
   your PC" the first time. Choose **More info**, then **Run anyway**. Only do this with a file
   from that page.

It installs for your account only, needs no administrator password, and updates itself from inside
the app after that. The Windows app is new. So far it has been tested on virtual Windows machines
only, so 4K, hardware decoding and several screens are untested, and HDR films are shown in normal
range (SDR). Please [report](https://github.com/Xhadou/Harbor/issues) what doesn't work.

### Android TV

Requires **Android TV 9 or later**.

1. Get `harbor-tv-v<version>.apk` from the newest **Harbor TV** release on the
   [Releases page](https://github.com/Xhadou/Harbor/releases).
2. Sideload it, for example with the Downloader app or `adb install`.

It then offers updates from inside the app. Harbor TV does not play torrents.

## First five minutes

1. **Make a Harbor account** when the app opens, or sign in to the one you have. Write down the
   recovery code: it is shown once.
2. **Add your sources.** Sign in to your Stremio account to bring your library and add-ons across,
   or install add-ons one by one.
3. **Add a free [TMDB key](https://www.themoviedb.org/settings/api)** in Settings. This is the one
   step that makes the biggest difference: trending rows, trailers, cast and streaming availability.
4. **Connect what you use:** a tracker, a home server or a debrid service. All optional.
5. **Set up your other devices.** Sign in there with the same Harbor account.

## Privacy

No ads, no analytics, no tracking. Your profiles, settings and history stay on your device unless
you turn on a feature that needs to send something, such as a tracker or a public profile. Your
Harbor account keeps your profiles in step between devices.

The [privacy policy](PRIVACY.md) lists each of those, what is sent and who receives it. Note that a
Harbor account **username is public**.

Using Harbor or making an account means agreeing to the [terms of use](TERMS.md).

## Build it yourself

You need Node.js 24, [pnpm](https://pnpm.io), [Rust](https://rustup.rs) and Xcode's tools.

### Mac

```bash
brew install mpv pkgconf
pnpm install
pnpm run setup
sh scripts/mac-build.sh
```

The app appears under `src-tauri/target/<target>/release/bundle/macos/`. It links the mpv that
Homebrew installed, so it is only promised to run on your macOS version or newer. For development,
use `pnpm tauri dev`.

### Windows

Built on a Windows machine by [windows-build.yml](https://github.com/Xhadou/Harbor/blob/windows-app/.github/workflows/windows-build.yml), on the
`windows-app` branch. [RELEASING.md](https://github.com/Xhadou/Harbor/blob/windows-app/docs/windows/RELEASING.md)
has the steps.

### Android TV

Needs JDK 17 and the Android SDK.

```bash
cd android-tv
./gradlew assembleDebug
```

### Checks

```bash
pnpm run typecheck
pnpm run test
cargo check --manifest-path src-tauri/Cargo.toml
```

## How it fits together

```mermaid
flowchart LR
  subgraph Mac["Harbor Mac"]
    UI["React + TypeScript"] --> Shell["Tauri 2 · Rust"]
    Native["AppKit + SwiftUI"] <--> UI
    Shell --> MPV["libmpv"]
  end
  TV["Harbor TV · Kotlin"]
  Mac <-. "optional sync" .-> Service["Harbor service<br/>Cloudflare Workers"]
  TV <-. "optional sync" .-> Service
  Mac --> Addons["Your add-ons and services"]
  TV --> Addons
```

| Folder                | What is in it                                   |
| --------------------- | ----------------------------------------------- |
| `src/`                | The Mac and Windows apps' interface             |
| `src-tauri/`          | Rust shell, player, casting and native commands |
| `macos/HarborNative/` | The native Mac controls, in Swift               |
| `harbor-core/`        | Stream parsing and ranking, in Rust             |
| `android-tv/`         | Harbor TV                                       |
| `service/`            | Accounts and sync, if you want to run your own  |

## FAQ

**Does Harbor provide anything to watch?**
No. What you can play depends on your own files and on the add-ons and services you set up.

**Do I need an account?**
Yes, a Harbor account: a username and a password, no email address. It keeps your profiles in step
between devices. Signing out hides everything on that device until the same account signs in again.

**Do I need debrid or torrents?**
No. Both are optional, and torrents are off on a fresh install.

**Is there a Windows version?**
Yes, see [Download](#download). It can be installed beside the original Harbor.

**Is there a Linux version?**
Not from this fork. See the [original project](https://github.com/Harborofficial/Harbor).

**Something broke.**
Use **Report a bug** in Settings, or open an
[issue](https://github.com/Xhadou/Harbor/issues). Please leave passwords and tokens out.

## Contributing

Bug reports and pull requests are welcome. Keep each change focused, run the checks above, and add
screenshots for anything visual. [AGENTS.md](AGENTS.md) describes the conventions.

## Credits

Harbor is built on [Harbor](https://github.com/Harborofficial/Harbor) by its original contributors,
and on [libmpv](https://mpv.io), [Tauri](https://tauri.app), [React](https://react.dev),
[Anime4K](https://github.com/bloc97/Anime4K) and many more, listed in the app under
**Licenses & attribution**. Animation by
[@stass_motion](https://pro.fiverr.com/freelancers/stass_motion).
The Anime icon is <a href="https://www.flaticon.com/free-icons/anime" title="anime icons">designed by Three musketeers from Flaticon</a>.
That artwork is Flaticon's and is not covered by the MIT License.

This product uses the TMDB API but is not endorsed or certified by TMDB.

## License and disclaimer

Harbor's own code is [MIT](LICENSE). The downloads include GPL software, so the Mac and
Windows builds are distributed under the **GNU GPL, version 3 or later** and the TV builds under **version 3**,
with the matching source on each release. The TV app decodes Dolby and DTS sound with
[FFmpeg](https://ffmpeg.org) (LGPL), built by the [Jellyfin project](https://github.com/jellyfin/jellyfin-androidx-media).

Harbor comes with no warranty. It is not affiliated with or endorsed by Stremio, the original Harbor
project, or any service it connects to. You are responsible for what you add to it and for following
the law where you live and the terms of the services you use.
