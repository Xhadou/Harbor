# Harbor for Mac in SwiftUI

Date: 2026-12-22
Status: the owner asked for it ("shift from react to mac native") and for autonomous work.
Replaces the "browse screens stay React" part of `2026-11-16-harbor-mac-native-design.md`.

## What it is

A new Mac app written in Swift: SwiftUI screens, AppKit where SwiftUI falls short, libmpv for
video. No web view, no React, no Tauri. It signs in to the same Harbor account, reads and writes
the same synced documents, and works next to the TV app and the current Mac app.

The current Mac app stays the released one until the new app does everything on the parity list.
Until then the new app has its own name, bundle id (`app.harbor.mac.native`) and storage, so
running it can't change what the installed app loads. What it writes to the account must be
readable by both released apps from the first day.

## Why build from the TV app, not from the React code

The React app is about 600,000 lines and much of it serves editions this fork no longer ships.
The TV app is 21,600 lines of Kotlin, does the same job against the same account, and has about
50 test files. Its files split cleanly: roughly 20 have no Android import at all (sync, vault
crypto, skip times, watched rules, kids, ratings), and about 15 more touch Android only for
storage. Those port to Swift almost line for line, together with their tests.

For screens, the look comes from the current Mac app. The TV app is the guide for what each
screen needs to load and in which order.

## Checked before writing this

A throwaway program drew libmpv into a `CAOpenGLLayer` inside a SwiftUI window with a glass
panel on top. 4K HEVC at 60 fps, hardware decoding: 60 fps drawn, 0 dropped, 0 late, about 12%
of one core, 230 MB. One window is enough; the current app's second window behind the web view
is not needed. HDR output was not tried.

## Parts

    macos/Harbor/
      Package.swift
      Sources/HarborKit/     rules and data: no SwiftUI, no AppKit, fully tested
      Sources/HarborPlayer/  libmpv: core, layer, state as an observable object
      Sources/HarborUI/      screens and the pieces they share
      Sources/HarborApp/     app entry, menus, dock, window
      Tests/                 HarborKitTests, HarborPlayerTests
    macos/HarborNative/      sidebar, search field, dock menu: moved over when used

- **HarborKit** is an actor-based port of the TV logic. Its storage is a small protocol, so
  tests use memory. Secrets go in the Keychain. The Harbor password never leaves the device:
  same rule and same key derivation as today.
- **Stream parsing and ranking** are ported from `src/lib/streams` (TypeScript). `harbor-core`
  looks like the shared version but isn't: the Mac app doesn't use it for this and it lacks the
  later fixes. The port is checked by running both on the same recorded streams and comparing
  every field and the final order.
- **HarborPlayer** treats mpv as the source of truth. Events arrive on mpv's own thread and are
  published to the main actor; no waiting inside mpv callbacks.
- **Images**: decoded off the main thread at the size they are shown, memory cache in front of a
  disk cache, the next row fetched before it scrolls in.
- **Rust helpers** (stream proxy, torrents, casting) are kept as Rust and linked in through a
  small C layer when their stage comes. They need their Tauri entry points separated first.

## The bar

- Cold start to a painted Home from cache: under one second. Measured, not assumed.
- Scrolling Home and long rows: no dropped frames in the real window.
- Memory at rest on Home well under the current app's, compared side by side.
- Every screen change moves, and the way back mirrors the way in. A title grows out of the card
  that was pressed. Reduce Motion is honoured.
- Glass only from the system. Dark, artwork first. Focused cards lift; no shine and no border.
- Keyboard works everywhere; the owner's shortcuts keep their meaning.
- Everything works for every profile: primary, own logins, shared logins, no Stremio, kids.

## Stages

Each stage ends with a build that runs, passing tests, and screenshots that were looked at.

1. **Core.** HarborKit with ported tests; stream parsing and ranking compared with the
   TypeScript; crypto checked against the same fixtures the TV uses.
2. **First watchable app.** Sign-in, who's watching, PIN, sidebar, Home, title page, sources,
   player with tracks, skip, next episode and resume; progress saved to the account.
3. **Browse.** Search, Discover, Movies, Shows, Anime, Library, Collections, Calendar, People,
   kids profiles.
4. **Settings and accounts.** Profiles and PINs, trackers, addons, API keys, languages, player
   settings, in all 15 languages (strings generated from the existing locale files).
5. **Mac extras.** Downloads, torrents, casting, watch party, live TV, picture in picture,
   shaders and Smart picture, layout editor, console, dock menu, menu bar, updater.
6. **Switch.** Import the current app's local settings, take over its bundle id through its own
   updater, then remove the React app from the build. The owner says when.

## Not in this project

Windows and Linux; changes to the account service; redesigning features while porting them.
Sections the owner removed from the Mac app stay removed.

## Risks

- **Two apps writing one account.** Unknown fields must survive a read and a write. HarborKit
  keeps documents as raw JSON and edits only its own keys, as the TV app does, with a test for
  every document.
- **OpenGL is deprecated** but still present, and libmpv offers no Metal output. Same position
  as today; the layer is one file that can be replaced.
- **Size of stage 5.** It is the long tail. Until it is finished the current app remains the one
  people download.
