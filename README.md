<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/loaf-wordmark-dark.svg">
  <img src="docs/media/loaf-wordmark-light.svg" width="300" alt="Loaf">
</picture>

### A media player for your Mac, iPhone, Android phone, PC and TV

Native apps for the Mac, the iPhone, Android phones and Android TV, and an app for Windows, that bring<br/>
your library, your add-ons and your watch progress together.

[![Latest release](https://img.shields.io/github/v/release/Xhadou/Loaf?style=flat-square&label=Mac)](https://github.com/Xhadou/Loaf/releases/latest)
![macOS](https://img.shields.io/badge/macOS-26%2B%20·%20Apple%20silicon-000000?style=flat-square&logo=apple)
![iPhone](https://img.shields.io/badge/iPhone-iOS%2026%2B-000000?style=flat-square&logo=apple)
![Android](https://img.shields.io/badge/Android%20phone-9%2B-3DDC84?style=flat-square&logo=android&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-10%2022H2%2B%20·%20x64-0078D4?style=flat-square)
![Android TV](https://img.shields.io/badge/Android%20TV-9%2B-3DDC84?style=flat-square&logo=android&logoColor=white)
[![License](https://img.shields.io/badge/code-MIT-blue?style=flat-square)](LICENSE)

[**Download**](#download) · [Features](#what-you-get) · [Set up](#first-five-minutes) · [Privacy](#privacy) · [Build](#build-it-yourself) · [FAQ](#faq)

</div>

---

> [!IMPORTANT]
> Loaf is a player and a client for the open Stremio add-on protocol. It hosts, indexes and ships
> no media, and it comes with no content add-ons. Use it with your own files and with sources you
> are allowed to access.

<p align="center">
  <img src="docs/media/screenshots/mac-movies.png" width="900" alt="The Movies page in Loaf on the Mac: a still from The Mark of Zorro behind its title, with a row of classic film posters below">
</p>

| <img src="docs/media/screenshots/mac-loading.png" alt="The loading page in Loaf on the Mac: a sliced loaf that is also a cat stretches on a thin line, in the blue of the film's picture"> | <img src="docs/media/screenshots/mac-opening.png" alt="The loading page opening along the line the cat lies on, with the film behind it"> |
| :----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------: | :---------------------------------------------------------------------------------------------------------------------------------------: |
|                                                                        While a film loads, the cat takes its colour                                                                        |                                                     Then the page opens into the film                                                     |

| <img src="docs/media/screenshots/mac-subtitles.png" alt="Subtitle style settings with a live preview in Loaf on the Mac"> | <img src="docs/media/screenshots/mac-appearance.png" alt="The app icon choices in Loaf on the Mac: thirteen cats"> |
| :-----------------------------------------------------------------------------------------------------------------------: | :----------------------------------------------------------------------------------------------------------------: |
|                                                Subtitles, set up your way                                                 |                                               Pick the cat you like                                                |

<sub>Loaf on the Mac with a demo list of public-domain films. Pictures: The Mark of Zorro (1920), The Thief of Bagdad (1924), The General (1926).</sub>

<p align="center">
  <img src="docs/media/screenshots/iphone-title.png" width="280" alt="The title page of The Mark of Zorro (1920) in Loaf on the iPhone">
</p>

<sub>Loaf on the iPhone.</sub>

| <img src="docs/media/screenshots/tv-title.png" alt="A title page for Nosferatu (1922) in Loaf TV"> | <img src="docs/media/screenshots/tv-settings.png" alt="Playback settings in Loaf TV"> |
| :------------------------------------------------------------------------------------------------: | :-----------------------------------------------------------------------------------: |
|                                   Made for the sofa and a remote                                   |                      Settings you can read from across the room                       |

<sub>Loaf TV on the Android TV emulator.</sub>

## Why Loaf

Loaf was called Harbor until the end of 2026. It began as an independent fork of the open-source Harbor
app by [Harborofficial](https://github.com/Harborofficial), rebuilt around the screens you watch on.

- **On the Mac, it is a Mac app.** Written in Swift, with the system's own sidebar, menus and
  controls. Video plays through libmpv.
- **On the iPhone, it is made for one hand.** Four tabs, full-screen artwork, and films that go on
  in picture in picture.
- **On Android phones, it looks and works like the iPhone app.** Written natively in Kotlin, with
  Android's own back gesture.
- **On Windows, it is an app of its own.** Written in React and Rust, with Windows' own
  window buttons, taskbar menu and media keys.
- **On the TV, it is written for a remote.** Loaf TV is a native Kotlin app, not the desktop
  interface squeezed onto a television.
- **Your profiles follow you.** A free Loaf account keeps profiles in step between them, with
  your sign-ins, library and history sealed on your device before they leave it.
- **It is lighter than what it came from.** Sections that did not earn their place were removed
  rather than hidden.

## What you get

This is what Loaf does on the Mac. The other apps have most of it: the iPhone leaves out live TV,
sports, watch parties, home servers, casting, Auto Sync and torrents; the Android phone app leaves
out those and statistics, plugins and friends; and the TV leaves out torrents.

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

Everything is on the [Releases page](https://github.com/Xhadou/Loaf/releases).

**Coming from Harbor?** Loaf is the same app under a new name. Update from inside it, or install Loaf
over it: you stay signed in, and your settings, profiles and downloads stay. The Android phone
file is still named `harbor-…`, because that is the name the older versions look for. On Windows,
download the newest version by hand once if you have 1.4.0 or older: those no longer find updates.

### Mac

Requires Apple silicon and **macOS 26 or later**.

1. Download [`Loaf.dmg`](https://github.com/Xhadou/Loaf/releases/latest/download/Loaf.dmg)
   from the [latest release](https://github.com/Xhadou/Loaf/releases/latest).
2. Open it and drag **Loaf** into Applications.
3. Open it. The app is not notarized by Apple, so macOS may block it the first time. Go to
   **System Settings › Privacy & Security** and choose **Open Anyway**, or run:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Loaf.app"
   ```

After that it updates itself from inside the app.

**Coming from the earlier app?** Until 1.1.4 there was a second edition for the Mac, written in React.
It has ended. Update from inside it, and it becomes the app described here: you stay signed in, and
your settings, profiles and downloads come along.

### iPhone

Requires **iOS 26 or later**.

Loaf is not in the App Store. You put `Loaf-iPhone-<version>.ipa`, from the newest **Loaf for
iPhone** release on the [Releases page](https://github.com/Xhadou/Loaf/releases?q=iphone&expanded=true),
on your phone with a sideloading app that signs it with your own Apple ID. With a free Apple ID it
stops opening after seven days unless you renew it. The [iPhone guide](docs/iphone.md) goes through it
step by step.

### Android phone

Requires **Android 9 or later**.

Loaf is not in Google Play. Download `harbor-android-v<version>.apk` from the newest **Loaf for
Android phones** release on the [Releases page](https://github.com/Xhadou/Loaf/releases?q=android-v&expanded=true)
and open it on your phone. It then offers updates from inside the app. The
[Android phone guide](docs/android-phone.md) goes through it step by step.

### Windows

Requires **Windows 11, or Windows 10 22H2**, on a 64-bit Intel or AMD PC.

1. Download `loaf-v<version>-windows-x64.exe` from the newest **Loaf for Windows** release on
   the [Releases page](https://github.com/Xhadou/Loaf/releases?q=windows&expanded=true).
2. Open it. The app has no certificate from Microsoft's list, so Windows shows "Windows protected
   your PC" the first time. Choose **More info**, then **Run anyway**. Only do this with a file
   from that page.

It installs for your account only, needs no administrator password, and updates itself from inside
the app after that. The Windows app is new. So far it has been tested on virtual Windows machines
only, so 4K, hardware decoding and several screens are untested, and HDR films are shown in normal
range (SDR). Please [report](https://github.com/Xhadou/Loaf/issues) what doesn't work.

### Android TV

Requires **Android TV 9 or later**.

1. Get `loaf-tv-v<version>.apk` from the newest **Loaf TV** release on the
   [Releases page](https://github.com/Xhadou/Loaf/releases).
2. Sideload it, for example with the Downloader app or `adb install`.

It then offers updates from inside the app. Loaf TV does not play torrents.

## First five minutes

1. **Make a Loaf account** when the app opens, or sign in to the one you have. Write down the
   recovery code: it is shown once.
2. **Add your sources.** Loaf offers some add-ons to start with, and you can search for others or
   paste an add-on's link. No Stremio account is needed. If you have one, you can bring its library
   and add-ons across in Settings.
3. **Add a free [TMDB key](https://www.themoviedb.org/settings/api)** in Settings. This is the one
   step that makes the biggest difference: trending rows, trailers, cast and streaming availability.
4. **Connect what you use:** a tracker, a home server or a debrid service. All optional.
5. **Set up your other devices.** Sign in there with the same Loaf account.

## Privacy

No ads, no analytics, no tracking. Your profiles, settings and history stay on your device unless
you turn on a feature that needs to send something, such as a tracker or a public profile. Your
Loaf account keeps your profiles in step between devices.

The [privacy policy](PRIVACY.md) lists each of those, what is sent and who receives it. Note that a
Loaf account **username is public**.

Using Loaf or making an account means agreeing to the [terms of use](TERMS.md).

## Build it yourself

You need Node.js 24, [pnpm](https://pnpm.io), [Rust](https://rustup.rs) and Xcode's tools.

### Mac

```bash
pnpm install
macos/scripts/package-app.sh
```

It fetches and builds what the app runs on, and prints where the app is.

### Windows

Built on a Windows machine by [windows-build.yml](https://github.com/Xhadou/Loaf/blob/windows-app/.github/workflows/windows-build.yml), on the
`windows-app` branch. [RELEASING.md](https://github.com/Xhadou/Loaf/blob/windows-app/docs/windows/RELEASING.md)
has the steps.

### iPhone

```bash
ios/scripts/ipa.sh
```

It needs Xcode, and leaves an unsigned `.ipa` under `ios/build/`.

### Android TV and Android phone

Needs JDK 17 and the Android SDK.

```bash
cd android-tv
./gradlew :app:assembleDebug     # the TV
./gradlew :phone:assembleDebug   # the phone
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
  subgraph Swift["Mac"]
    SwiftUI["SwiftUI + AppKit"] --> Engine["Rust helpers"]
    SwiftUI --> MPV1["libmpv"]
  end
  subgraph React["Windows"]
    UI["React + TypeScript"] --> Shell["Tauri 2 · Rust"]
    Shell --> MPV2["libmpv"]
  end
  Phone["iPhone · SwiftUI"]
  TV["Android TV · Kotlin"]
  Android["Android phone · Kotlin"]
  Service["Loaf service<br/>Cloudflare Workers"]
  Swift <-. "sync" .-> Service
  React <-. "sync" .-> Service
  Phone <-. "sync" .-> Service
  TV <-. "sync" .-> Service
  Android <-. "sync" .-> Service
```

| Folder                | What is in it                                  |
| --------------------- | ---------------------------------------------- |
| `macos/Harbor/`       | The Mac app                                    |
| `macos/HarborEngine/` | Its Rust helpers                               |
| `ios/`                | The iPhone app                                 |
| `src/`                | The Windows app's interface                    |
| `src-tauri/`          | Its Rust shell, player and native commands     |
| `macos/HarborNative/` | The earlier React app's Mac controls, in Swift |
| `harbor-core/`        | Stream parsing and ranking, in Rust            |
| `android-tv/`         | Loaf TV and the Android phone app              |
| `service/`            | Accounts and sync, if you want to run your own |

## FAQ

**Does Loaf provide anything to watch?**
No. What you can play depends on your own files and on the add-ons and services you set up.

**Do I need an account?**
Yes, a Loaf account: a username and a password, no email address. It keeps your profiles in step
between devices. Signing out hides everything on that device until the same account signs in again.

**Do I need debrid or torrents?**
No. Both are optional, and torrents are off on a fresh install.

**Is there a Windows version?**
Yes, see [Download](#download). It can be installed beside the original Harbor.

**Is there a Linux version?**
No.

**Something broke.**
Use **Report a bug** in Settings, or open an
[issue](https://github.com/Xhadou/Loaf/issues). Please leave passwords and tokens out.

## Contributing

Bug reports and pull requests are welcome. Keep each change focused, run the checks above, and add
screenshots for anything visual. [AGENTS.md](AGENTS.md) describes the conventions.

## Credits

Loaf is built on the original Harbor by [Harborofficial](https://github.com/Harborofficial) and its
contributors, whose code is under the [MIT License](LICENSE), and on [libmpv](https://mpv.io), [Tauri](https://tauri.app), [React](https://react.dev),
[Anime4K](https://github.com/bloc97/Anime4K) and many more, listed in the app under
**Licenses & attribution**. Animation by
[@stass_motion](https://pro.fiverr.com/freelancers/stass_motion).
The Anime icon is <a href="https://www.flaticon.com/free-icons/anime" title="anime icons">designed by Three musketeers from Flaticon</a>.
That artwork is Flaticon's and is not covered by the MIT License.

This product uses the TMDB API but is not endorsed or certified by TMDB.

## License and disclaimer

Loaf's own code is [MIT](LICENSE). The Mac, Windows, TV and Android phone downloads include GPL
software, so the Mac and Windows builds are distributed under the **GNU GPL, version 3 or later** and
the TV and Android phone builds under **version 3**. The iPhone app includes software under the **GNU
LGPL, version 3 or later**. The matching source is on each release. The TV and Android phone apps
decode Dolby and DTS sound with [FFmpeg](https://ffmpeg.org) (LGPL), built by the
[Jellyfin project](https://github.com/jellyfin/jellyfin-androidx-media).

Loaf comes with no warranty. It is not affiliated with or endorsed by Stremio, the original Harbor
project, or any service it connects to. You are responsible for what you add to it and for following
the law where you live and the terms of the services you use.
