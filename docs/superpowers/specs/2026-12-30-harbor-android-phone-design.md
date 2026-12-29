# Harbor for Android phones

Date: 2026-12-30
For: whoever builds it. The owner approves this before anything is built.

## Why

Harbor is public for the Mac, Windows, Android TV and the iPhone. Android phones are the gap. The
owner wants a complete set of apps for the whole market, and this one "just as good as others".

**It has succeeded when** someone who puts it beside the iPhone app sees the same app: same pages,
same look, same motion, same answers from the same account.

**It has failed if** it looks like a TV or web app on a phone, if it picks worse sources than the
iPhone does, or if the TV app gets worse or slower because of it.

## Decided by the owner

- A native Android app that shares the TV app's code.
- It looks like the iPhone app.
- It is for the public.
- Their own phone, a Samsung S23, is for the final test only. Nothing waits for it before then.

## Ways considered

1. **New Android app sharing the TV app's code (chosen by the owner).** Kotlin and Compose; the TV
   app's accounts, vault, sync, profiles, addons, trackers and skip rules move into a part both apps
   use. Fast, small, tools we already release with. Costs: what the iPhone does and the TV doesn't
   is written again in Kotlin. Counted after the choice, that is more than first said: about 20,000
   lines of Swift stand behind it, mostly choosing sources, debrid, subtitles and Discover.
2. **Android pages on the iPhone app's Swift code.** Less to rewrite, but never tried here, a larger
   app, and two languages to debug across.
3. **The older web-based Android version.** Quickest to show something; it was dropped on the TV for
   being sluggish and would look like the desktop app.

## Goals

- Everything the iPhone app 1.0.1 does, except what is listed under Limits.
- The same rules give the same results: source order, what Play picks, Continue Watching, watched
  marks, skipping, kids' limits, subtitles.
- Every rule works for all profile kinds: primary, own Stremio login, sharing one, none, child.

## Non-goals

- Live TV, Sports, watching together, casting, home servers, plugins, statistics, a friends page,
  widgets, tablet layouts. (The iPhone app leaves the same out.) A tablet runs the phone's pages.
- The Google Play Store. Like the others it is a file on GitHub that updates itself.
- New features the iPhone doesn't have, and any redesign of the TV app.

## Look

The iPhone app is the reference for every page: `ios/Sources/HarborPhone`, its design
(`2026-12-24-harbor-iphone-design.md`) for what each page holds, and its measures (`Look/Theme.swift`,
`Shelf.swift`, `Cards.swift`, `Hero.swift`, `Buttons.swift`) taken over number for number, points as dp.
Where that design and the released app differ, the released app is right.

- Black page, white ink, no accent colour, no borders, no shine, "Watched" in words.
- Floating glass bar with Home, Discover, Library and a separate Search; it shrinks on scrolling
  down and returns on scrolling up. Each tab keeps its own history.
- Glass only on controls above content. Android 13 and later: real glass (Haze). Android 12: blur.
  Older: a dark see-through fill. Every version must look finished.
- Cards open into their page and close back into the card, and follow the finger on Android's back
  gesture. The iPhone's spring timings, matched by eye side by side. "Remove animations" in
  Android's settings gives a short fade.
- Long press opens the same menus; sheets stop at half height first. Menus and sheets are drawn in
  Harbor's look, not Google's colours.
- Two things can't be the same: Apple's typeface and symbols belong to Apple's systems. Harbor uses
  Inter, as on the TV, and rounded Material symbols, matched in weight.
- Text follows Android's font size; at the largest sizes pages reflow. No target under 48 dp.
- 15 languages, Arabic mirrored (not the player), TalkBack names on every control.

## What is Android's own

- **Back gesture** everywhere: closes the sheet, the page, then returns to Home, then leaves.
- **Player:** the TV's Media3 with new touch controls laid out as on the iPhone, with the same
  gestures. Styled anime subtitles are drawn by libass. Dolby and DTS sound by the decoder the TV
  uses. HDR goes to the screen where the phone can show it.
- **A file this phone can't decode** (the iPhone's player can fall back to software, Android's mostly can't):
  the list keeps the iPhone's order and says "Can't play on this phone" on it; Play takes the next one
  that can. No second video player. (Builder's call.)
- **Small window:** Android's picture-in-picture on leaving a playing film, returning without loading.
  Lock screen, headphones and notification control it. Calls and pulled headphones pause it.
- **Downloads** go on with the app closed, shown in a notification, with the iPhone's rules: 500 MB
  kept free, mobile data off at first, owned by the profile, none for children.
- **Fingerprint or face** may stand in for a PIN once it was typed, as Face ID does.
- **Reminders** are Android notifications, planned on the phone and again after a restart. Permission is asked
  the first time one is set, not at start.
- **Updates:** Harbor offers a new version and installs it after one tap, as on the TV.
- Sign-ins are kept encrypted with the phone's Keystore, and Harbor's data stays out of Google's
  backup, so a copied phone doesn't carry a session along.

## How it is made

- `android-tv/` stays the Gradle root and `:app` stays the TV app, so its paths and scripts hold.
  Added: `:shared` (rules, accounts, data; no pages) and `:phone` (Android's own pieces, look, pages).
- **The TV's `AppModel` is shared**, not copied: it holds the rules that would damage an account if two
  copies drifted. What only a TV or only a phone has goes through a small host each app supplies.
  The phone keeps one history per tab and hands the model the one in use.
- What the TV lacks is written into `:shared` as separate parts with tests: sources (reading, scoring, trust,
  languages, picking), debrid, online subtitles, Home and Discover rows, library lists, calendar,
  tracker lists, settings, translations.
- **The same answers are proven, not assumed.** Where the Mac's tests carry their expected answers as JSON
  (`macos/Harbor/Tests/HarborKitTests/Fixtures`: sources, picking, subtitles, words and more), the Kotlin parts are tested
  against those files. Where they stand in the Swift tests (debrid, Continue Watching, calendar, kids), the
  tests are carried over by hand.
- Words: the Mac's and iPhone's tables with the same keys, copied in at build time. The same goes for the lists and
  award data.
- **Where the TV's rule and the iPhone's differ today, the shared part takes the iPhone's, and the TV gets it
  with its next release** (proposed; the owner decides). Known differences:
  - skip times: the iPhone weighs the services against each other, the TV asks them in a fixed order;
  - Continue Watching: the TV ignores several of the profile's settings (sources, caught-up shows, anime);
  - a child's daily limit: changing the TV's date starts a fresh day; the iPhone remembers the days before;
  - "Shared" settings: a change made on the TV doesn't reach the other profiles that share them;
  - updates: the TV reads only the last 30 of our releases, so a fifth app could push its own out of sight. The two
    Mac editions and Windows have checks of their own to look at for the same reason.
- Everything else on the TV stays: pages, source ranking (tuned to weak TVs), library versions.
  Kotlin itself may have to be newer for the whole build. The TV app is measured before and after.
- Settings the phone doesn't know are kept as they are when it saves.
- Package `app.harbor.phone`, name "Harbor", its own signing key kept outside the repository with a backup, tags `android-v…`,
  never marked latest. It only ever offers its own files.
- Android 9 and later, built for the current Android.

## Limits

- Subtitle timing is shifted by hand, as on the iPhone. Auto Sync stays with the Mac and Windows.
- No torrent engine. A torrent plays through a debrid service, as on the iPhone.
- Nothing says Beta.
- Testing uses local stand-ins for the services, never the owner's account.
- Google is changing how apps from outside its store install, from 2027, country by country. Whether Harbor is
  registered with Google is the owner's decision before the release; the app is the same either way.

## Order

1. Shared part taken out of the TV app with no change in behaviour, proven. Then the differing rules, one by one.
2. Phone base: bar, histories, look, cards, hero, opening and closing, words, sign-in, who's watching.
   Beside it: sources and debrid; Home and Discover data.
3. Side by side: Home and Discover; title, person and Sources; player; Search and Library.
4. Side by side: downloads, trailers, online subtitles, trackers and lists, settings, kids, reminders, updates.
5. Finish: motion, languages, large text, TalkBack, speed, review of every page beside the iPhone's.
6. The owner's test on the S23, repairs, release.

## Done means

- All TV tests pass; a TV release build installs over 0.11.0 and, apart from the rules listed above, works
  as before. On the owner's Hisense TV it is no slower than 0.11.0 (asked before anything is installed there).
- The Mac's expected answers match in Kotlin for every rule taken over.
- Each page looked at beside the iPhone simulator: small and large phone, English and Arabic, normal
  and largest text, animations off, empty, offline, and as a child.
- Run on emulators with Android 9, 12, 13 and the current version.
- On the S23: Home scrolls without dropped frames, the first picture within 1 s of a warm start, a film goes on within
  0.3 s after returning, 4K HDR plays, a download finishes with the app closed.
- A fresh reviewer checks every part against this page.

An emulator can't show smoothness, HDR, battery use or real glass speed. Until the S23 test these are
called untested.

## Left to the builder

File layout inside the modules, library versions (Media3 1.8.0 is the newest that both libass and the sound decoder
match; Haze needs a newer Kotlin than the TV builds with today), how histories are handed to the model, caching, and
which parts run side by side.
