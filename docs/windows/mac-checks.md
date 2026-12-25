# What each platform check means

`isMacDesktop()` used to mean two things: "Harbor's own look" and "this is a Mac". They are apart now:

- `isHarborDesktop()` / `hasHarborLook(os)`: the look, layout, motion and page contents. True on macOS and Windows.
- `isMacDesktop()`: macOS itself. `isWindowsDesktop()`: Windows itself.
- In CSS, `html[data-look="harbor"]` is the look. `html[data-os="macos"]` is left on one rule: the bar macOS drops down in full screen.

Names that start with `mac` (`--mac-sidebar-inset`, `.mac-btn`, `MacSetup`, `MAC_PAGES`) belong to the look and kept their names, so that changes can be carried between the branches.

"Shared" below means Windows does what the Mac does.

| File | Checks | What it is about | What was done |
| --- | --- | --- | --- |
| `src/App.tsx` | 5 | The page stack, the sidebar inset and the shell | Shared |
| `src/chrome/context-page-navigation.tsx` | 1 | The keys shown beside Refresh | Mac: Command+R; Windows: Ctrl+R |
| `src/chrome/mac/native-back.tsx` | 1 | The app's frame: sidebar, insets, Back | Shared |
| `src/chrome/topbar.tsx` | 3 | The app's frame: sidebar, insets, Back | Shared |
| `src/components/back-to-top.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/collection-card.tsx` | 2 | Cards, rows and layers | Shared |
| `src/components/collections-row.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/context-menu.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/continue-card.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/hero-carousel.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/hero-size.ts` | 1 | Cards, rows and layers | Shared |
| `src/components/hero.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/onboarding.tsx` | 1 | First steps, in the look's own pages | Shared |
| `src/components/onboarding/language-step.tsx` | 1 | First steps, in the look's own pages | Shared |
| `src/components/onboarding/stremio-step.tsx` | 2 | First steps, in the look's own pages | Shared |
| `src/components/pick-card.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/player/cast-modal/title-panel.tsx` | 1 | Player controls | Shared |
| `src/components/player/stream-check-pill.tsx` | 1 | Player controls | Shared |
| `src/components/player/stream-switcher/switcher-row.tsx` | 1 | Player controls | Shared |
| `src/components/player/transport/control-renderer.tsx` | 2 | Player controls | Shared |
| `src/components/player/transport/seek-bar-visual.tsx` | 1 | Player controls | Shared |
| `src/components/player/transport/volume-control.tsx` | 1 | Player controls | Shared |
| `src/components/player/volume-indicator.tsx` | 1 | Player controls | Shared |
| `src/components/row.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/search/empty-state.tsx` | 1 | Cards, rows and layers | Shared |
| `src/components/search/search-overlay.tsx` | 1 | Cards, rows and layers | Shared |
| `src/lib/app-icon.ts` | 2 | Where an app icon can be changed | Per system already |
| `src/lib/calendar.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/card-preview/store.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/fullscreen-state.ts` | 1 | Real full screen instead of a borderless window | Shared |
| `src/lib/glide-height.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/hotkeys.ts` | 2 | Default keys and how they are written | Per system |
| `src/lib/keyboard-navigation.ts` | 1 | The app's keyboard behaviour | Shared |
| `src/lib/mac-chrome.ts` | 3 | Settings, layout and full screen the look decides | Shared; what is absent from Settings is per system |
| `src/lib/page-opening.ts` | 3 | Motion between pages | Shared |
| `src/lib/page-transition.ts` | 2 | Motion between pages | Shared |
| `src/lib/player-chrome.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/player-leave.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/player/external-mpv.ts` | 1 | Your own mpv can be used | Shared |
| `src/lib/player/hdr.ts` | 3 | HDR choices | Windows always maps HDR to SDR and shows no HDR setting |
| `src/lib/player/mac-pointer.ts` | 1 | Hides the Mac's pointer over the video | Mac only; Windows hides it in the page |
| `src/lib/player/mpv.ts` | 1 | Colour hint for the Mac's own HDR output | Mac only |
| `src/lib/profile-sync/sessions.ts` | 1 | The name a device goes by | Per system already |
| `src/lib/search-context.tsx` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/settings/load.ts` | 1 | Settings the look decides | Shared |
| `src/lib/social/profile-audio-native.ts` | 1 | Profile sounds play through mpv | Shared |
| `src/lib/soft-leave.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/lib/theme.ts` | 3 | The palette and the system's fonts | Palette shared; Windows has Segoe UI Variable |
| `src/lib/trailer.ts` | 1 | WebKit plays HLS trailers by itself | Mac only; Windows uses the shared player code |
| `src/lib/updater/use-update.ts` | 2 | Updates install inside the app | Shared; the Windows feed is Task 10 |
| `src/lib/updater/versions.ts` | 1 | Which file of a release is for this computer | Mac only; the Windows list is Task 10 |
| `src/lib/use-tip-once.ts` | 1 | Behaviour that belongs to the look | Shared |
| `src/main.tsx` | 1 | The page stack, the sidebar inset and the shell | Shared |
| `src/views/anime.tsx` | 1 | Page layout and motion | Shared |
| `src/views/detail.tsx` | 3 | Page layout and motion | Shared |
| `src/views/detail/cast-card.tsx` | 1 | Page layout and motion | Shared |
| `src/views/detail/layout-editor.tsx` | 1 | Page layout and motion | Shared |
| `src/views/detail/series-episodes.tsx` | 1 | Page layout and motion | Shared |
| `src/views/detail/trailer-overlay.tsx` | 4 | Page layout and motion | Shared |
| `src/views/discover.tsx` | 2 | Page layout and motion | Shared |
| `src/views/grid.tsx` | 1 | Page layout and motion | Shared |
| `src/views/home.tsx` | 1 | Page layout and motion | Shared |
| `src/views/home/new-episodes-section.tsx` | 1 | Page layout and motion | Shared |
| `src/views/kids-detail.tsx` | 1 | Page layout and motion | Shared |
| `src/views/kids.tsx` | 1 | Page layout and motion | Shared |
| `src/views/library.tsx` | 1 | Page layout and motion | Shared |
| `src/views/live/view-mode-toggle.tsx` | 1 | Page layout and motion | Shared |
| `src/views/movies.tsx` | 1 | Page layout and motion | Shared |
| `src/views/play-picker.tsx` | 1 | Source picker | Shared |
| `src/views/play-picker/modern/modern-pick.tsx` | 2 | Source picker | Shared |
| `src/views/play-picker/picker-header.tsx` | 1 | Source picker | Shared |
| `src/views/play-picker/source-drawer.tsx` | 1 | Source picker | Shared |
| `src/views/play-picker/stremio-layout.tsx` | 1 | Source picker | Shared |
| `src/views/play-picker/stremio-row.tsx` | 1 | Source picker | Shared |
| `src/views/player/hooks/use-fullscreen.ts` | 1 | Player layers and motion | Shared |
| `src/views/player/hooks/use-local-subtitle-autoload.ts` | 1 | Folder subtitles need a desktop | Per system already |
| `src/views/player/hooks/use-mpv-embed.ts` | 1 | Player layers and motion | Shared |
| `src/views/player/hooks/use-player-bridge.ts` | 1 | HDR through macOS EDR | Mac only |
| `src/views/player/hooks/use-stream-switcher.ts` | 1 | Player layers and motion | Shared |
| `src/views/player/hooks/use-sub-style-apply.ts` | 1 | Motion smoothing is off in the Mac's embedded render API | Mac only |
| `src/views/player/player-overlay-layers.tsx` | 1 | Player layers and motion | Shared |
| `src/views/player/player-utils.ts` | 1 | Player layers and motion | Shared |
| `src/views/settings.tsx` | 1 | Page layout and motion | Shared |
| `src/views/settings/account.tsx` | 1 | Note about who opens stremio:// links | Mac wording stays; Windows keeps its own |
| `src/views/settings/account/avatar-ring.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/addon-timeout-setting.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/advanced-panel/about-tab.tsx` | 1 | Which web engine is named | Per system |
| `src/views/settings/advanced-panel/update-rows.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/hotkeys-panel.tsx` | 6 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/kit.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/language-panel/local-subtitles-section.tsx` | 1 | Folder subtitles need a desktop | Per system already |
| `src/views/settings/library-panel/cards-tab.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/library-panel/detail-tab.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/library-panel/home-tab.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/library-panel/providers-tab.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/mac-card-previews-section.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/mac-page-layout-section.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/mac-settings-chrome.tsx` | 5 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/nav.tsx` | 2 | Settings search leaves out what the app does not offer | Per system |
| `src/views/settings/new-badge.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/player-panel/engine-section.tsx` | 3 | What the player offers | Shared, apart from the EDR switch (Mac) and the HDR group (hidden on Windows) |
| `src/views/settings/player-panel/play-mode-section.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/player-panel/seek-bar-section.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/quality-panel/engine-tab.tsx` | 1 | Which web engine is named | Per system |
| `src/views/settings/quality-panel/play-tab.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/quality-panel/window-options.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/rollback-row/version-download-button.tsx` | 1 | Older versions come as a disk image | Mac only |
| `src/views/settings/shared.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/stream-priority-card.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/streaming-sources-panel/debrid-tab.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/streaming-sources-panel/picker-tab.tsx` | 3 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/streaming-sources-panel/sorting-tab.tsx` | 3 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/theme-panel/display-section.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/theme-panel/display/poster-card-section.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/theme-panel/logo-picker.tsx` | 1 | What a Settings page shows and how it is laid out | Shared |
| `src/views/settings/tray-row.tsx` | 2 | Close to tray, and the menu bar or tray icon | The Mac app always stays open; Windows keeps the switch |
| `src/views/settings/tv-panel/devices-section.tsx` | 1 | The device's picture | Per system already |
| `src/views/settings/updates-panel.tsx` | 2 | What a Settings page shows and how it is laid out | Shared |
| `src/views/shows.tsx` | 1 | Page layout and motion | Shared |
