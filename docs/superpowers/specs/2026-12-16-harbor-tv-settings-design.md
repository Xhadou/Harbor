# Harbor TV: layered Settings for a TV without a Mac

Date: 2026-12-16. Agreed with the owner in conversation; this records it.

## Why

Harbor TV is to be released to people who own only the TV. Until now the TV's Settings
held a handful of toggles and everything else came from the profile's Mac through the
vault (`docs/android-tv/TV-VS-DESKTOP.md`, "Settings: a handful of TV-relevant toggles").
That rule is reversed: everything a TV-only owner needs is set on the TV. With that much
more in it, one scrolling list no longer works, so Settings becomes layered: topics, the
topic's page, and pages under its rows.

## Goals

- A TV-only owner can set up Harbor completely with the remote, a phone for long text.
- Layout "B" (Google TV's Settings): the topics stay in a column on the left; the right
  side shows the focused topic's rows faintly; Right (or OK) moves into them. A deeper
  page replaces the right side, with its path above it ("Account & profiles › Profiles ›
  Rosa"). Back goes up one layer, then to the topics, then to the rail as today.
- A setting changed on the TV is saved to the profile and reaches the Mac (both ways), as
  for every other feature. What belongs to this TV only (the look) stays on the TV.

## Non-goals (separate jobs, in this order after this one)

1. Accurate skipping of intros, recaps and credits, on the Mac and the TV. The skip
   settings rows are part of this job; their accuracy isn't.
2. Up Next at the credits (Mac and TV): the Up Next card and countdown come up when the
   credits start, where there is no credits timing the last-4% rule stays, and without a
   next episode "Skip credits" stays.

## Anti-goals

- Typing a 32-character key or an addon address with the arrow keys as the only way.
- A Settings page that looks unfinished on any tier, or changes screen without motion.
- Mac-only settings on the TV: shortcuts, window, app icon, shaders, plugins, webhooks,
  the relay, home servers and Plex, IPTV, the Mac's card and Home layout options.
- Debrid keys: the Mac resolves debrid with its own 2,200 lines (`src/lib/debrid`); on a
  TV, addons such as Torrentio and Comet carry the debrid key in their address, which
  "Add by address" through the phone covers.

## Approaches considered

Long text entry (the deciding question):

- **A. Phone, with the remote as backup (chosen).** The TV shows a QR code and a short
  code; the phone opens a small page on Harbor's service where the text is pasted or a
  sign-in done; it arrives on the TV sealed, by the same kind of exchange the TV already
  uses to link to the Mac (`VaultCrypto.createLinkRequest`: P-256 ECDH, a code in the
  key, HMAC). The only way MyAnimeList and AniList (browser OAuth) and configurable
  addons can be set up without a Mac. Costs a page and routes on the service, deployed
  before the app.
- B. Remote only, Android's own keyboard. No server work, but leaves MyAnimeList, AniList
  and configurable addons impossible and long keys error-prone. Rejected.

Layout: A (page by page, Apple TV), B (topics stay beside, Google TV), C (topic cards).
The owner chose **B**.

## The tree

Topics, in order. Rows marked › open a page.

- **Account & profiles**
  - Your profile › name, colour or picture, PIN, kids profile (time limit), remove.
  - Profiles › every profile, and Add a profile; each opens the same page as above.
  - Harbor account: signed in as …, sign out; or Create an account / Sign in (through
    the phone, keyboard as backup).
  - Stremio: own or the primary's login (as today).
  - What other profiles may do › the Mac's secondary-profile permissions
    (`src/views/settings/account/secondary-privileges-card.tsx`); only the primary
    changes them, and the TV obeys them.
- **Playback**: Next episode; Skipping › (auto intro, recap, credits; the button; how
  long it stays); Picture (fit); Sound › (profile, even loudness); Speed; Trailers while
  browsing.
- **Languages & subtitles**: Audio languages › and Subtitle languages › (ordered lists,
  "Original" for audio); Subtitles off by default; Subtitle look › (size, background).
- **Addons & sources**: Installed › (order, remove, set up options through the phone);
  Add an addon › (Stremio's catalogue, or by address); Sources › (preferred quality,
  hide what this TV can't play).
- **Connections & keys**: Trakt, Simkl (as today); MyAnimeList, AniList through the phone,
  with auto-sync and rewatch counting; Keys › TMDB, OMDb, MDBList, TheIntroDB (own or
  the primary's, as today's choice); Ratings on title pages ›.
- **This TV**: Look; Updates; Licences; version.

## Rules

- Field names and meanings are the Mac's (`src/lib/settings/types.ts`,
  `defaults.ts`), so the Mac reads what the TV writes. The plain settings document is
  replaced whole on pull (`src/lib/layout-sync/sections.ts`), so the TV writes the whole
  document: the fields it knows changed, every other field kept as it came.
- Keys are sealed settings in the profile's `vault` section, as the Mac seals them.
- A kids profile still has no Settings. A profile other than the primary sees only what
  the primary's permissions allow.
- Signing out, disconnecting, removing a profile or an addon: two presses, as today.
- Every layer change animates on every tier (cheaper motion on Lite, never a cut). Focus is
  lift and fill, never a shine. Back lands on the row left, as today.

## Left to the builder

The sealed handover's wire format and the service routes; the phone page's look (Harbor's
colours, one field and one button per request); the QR encoder; Stremio's addon
catalogue endpoint and `addonCollectionSet`; how the TV creates a Harbor account and its
vault key (mirroring the Mac's code); which source ranking options the TV's own ranking
can honour.
