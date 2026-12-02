# Settings rework (Mac) — plan, 2026-12-02

The user's choices (asked up front): look like the rest of the app ("a great ui"), cut hard, remove most preview cards. Earlier findings: audit items 97–130 in `AUDIT-2026-11-20.md`, the 2026-11-30 report (ghost preview, cut-off card, ten tabs, eye icons).

## Where it stands

- 31 pages on a Mac: 10 in the sidebar, 21 more behind "Show all settings". About 580 rows, about 290 of them on the 10 main pages. Playback alone has 10 tabs and 56 rows; Shortcuts 56 rows.
- About 25 preview or showcase cards are drawn on Mac pages.
- Leftovers: Full hero banner is reset to on at every launch; "Your themes" button leads nowhere; Discord music options; music licence text; Plugins text about manga and books; Windows-installer rows (Modify installation, Experimental builds); the P2P chip switch in two places.

## What a Mac user gets

Eleven pages in the sidebar (`src/views/settings/mac-pages.ts`), then a "More settings" row for the folded pages. A page has at most five tabs, except Trackers (one per service). Settings keep their stored values; a page left out is only unreachable, never reset.

| Page (sidebar) | Section ids it draws from | Tabs |
|---|---|---|
| General | basics, player (Play, Up next), advanced (window) | Playing · Up next · Window |
| Account | account, trackers | You · Profiles · Stremio · Trackers |
| Playback | player (Engine, Audio, Intros, On screen, Trailers), mpv (Quality, Picture), p2p (engine status only) | Picture · Sound · Skipping · Player |
| Languages | language | Harbor · Audio · What you see |
| Subtitles | subtitles | Languages · Look · Sources & sync |
| Sources | streaming, streamFilters | Services · Filters & order · Picker · Home servers |
| Appearance | theme, library (Home, Cards, Detail pages) | Home · Cards · Title pages · Icon |
| Shortcuts | hotkeys | Shortcuts · Behavior |
| Advanced | library (Metadata, AI search), storage, advanced (Privacy, Repair, About), updates, the folded pages | Updates & backup · Metadata · Storage · More |

**Left out on Mac** (unreachable; search hides them): tv, bigPicture, controllers, remotes, TV navigation switches, Windows/installer rows (Modify installation, Experimental builds, graphics backend), bug, support, icons. Licenses stays reachable from About as a link.

**Folded behind "More settings"** (the sidebar's last row) (the option the user picked: "fold rarely used ones into an Advanced section"): one list of plain rows, each opening the existing page as it is today — Shaders, Anime tweaks (motion/SVP), Plugins, Player layout, Stream badges, Award icons, Webhooks, Watch Together relay, X-Ray, Ad skip, mpv.conf, Custom code. Their insides are not reworked in this pass.

**Rows cut inside the kept pages** (a first list; each page's pass decides the rest): developer help text, debrid deprecation notes, "Smooth on weak PCs"/renderer/graphics backend, Sports block, Discord music options, music licence text, hover-art previews on switches, duplicate "When you press Play", Full hero banner (fixed on).

## Look

Match the app, not System Settings: the app's dark surfaces, its heading sizes (row headings ~20 pt bold, Nuvio-measured), lift instead of borders, the same motion helpers. Concretely:

- One column, page title large, tab strip as the app's segmented pill (not underlined tabs), sticky without a cut edge.
- Groups as soft raised panels (`--hset-mac-raised`) with no outline; rows 52 px, title 15 px medium, one grey line of description at most.
- Controls: the app's switch, segmented control, and one menu button style; sliders with the value inside the track's line, aligned.
- Previews kept only for **Subtitles › Look** (subtitle sample over a frame) and **Appearance › Cards** (one live card). Everything else becomes a plain row.

## Order of work (each a local commit once checks pass)

1. **Structure.** Mac page list and tab sets above: `MAC_MAIN_SECTIONS`, `MAC_SECTION_LABELS`, drop the show-all row, per-panel Mac tab lists, a Mac page that draws tabs from more than one section (General, Playback, Appearance, Advanced). `MAC_ABSENT_SETTINGS` grows so search only finds what is shown. Deep links (`openSettings("x")`, 33 call sites) land on the new page and tab.
2. **Look.** The kit (`kit.tsx`, `shared.tsx`) and the Mac CSS block (`index.css` 8287–9066) rebuilt to the look above. Seen in the dev app, at rest and scrolled, every page.
3. **Pages one by one.** Cut rows, remove previews, fix copy and the leftovers above. Then the Settings search: only shown rows.
4. **Walk.** Every page and tab in the real window, at rest and scrolled, sidebar open and closed; then build and install.

## Risks

- Source-regex tests (`settings-tracker-routing.test.ts`, `keyboard-focus.test.ts`) pin exact lines; update with the change.
- Anchor ids are slugs of headings: renaming a heading breaks a search jump; `settings-search.test.ts` covers some.
- The shared kit is used by 114 files: Mac look changes go under `html[data-os="macos"]` so other platforms are untouched.

## Done

- **Phase 1, structure.** `mac-pages.ts`: each Mac page is a list of (section, tab) pairs; the panels are unchanged. General · Account · Trackers · Playback · Languages · Subtitles · Sources · Appearance · Shortcuts · Updates & backup · Advanced; "More settings" reveals mpv, shaders, anime, p2p, streamFilters, storage, plugins, playerLayout, badges, awardIcons, webhooks, relay. Anything else opened by a link lands on General (unreachable section) or the section's first listed tab (unlisted tab), before paint. Search offers only reachable pages and settings. Seen in the WebKit preview: every page's title and tab strip, cross-section tabs (General › Window, Appearance › Icon, Advanced › About).
- **Phase 2, look (first pass, `332d16ca`).** Library-style underline tabs, borderless panels on `--mac-fill-well`, 30 px title, 20 px bold section headings.
- **Phase 3, rows (`e3431cfc`, `6957d628`).** Previews off on macOS except Subtitles › Look and Appearance › Cards (`SettingsWorkbench keepOnMac`, `NotOnMac`); no hover pictures or eye icons; no New tags; no small row icons; Full hero banner, Discord music, Updates' installer/rating/test-build rows, the Sports key, debrid developer notes, own-mpv and separate-window rows (unless already on) left out.
