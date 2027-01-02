# Letterboxd through a pasted Stremboxd address

Why: [issue #1](https://github.com/Xhadou/Loaf/issues/1). Stremboxd's developer does not allow other apps
to sign users in, ask for their Letterboxd password, build addon addresses, or call the rest of their
server. Their rule allows installing an address obtained from stremboxd.com in any app that takes Stremio
addons. Approved by the user on 2027-01-02. No release in this change.

## Approaches

1. Remove the calls only: smallest, but connected users just see rows vanish.
2. **Chosen:** remove them, give a paste box, and read the watchlist from the pasted address.
3. Read letterboxd.com directly: keeps more, but fragile and probably against Letterboxd's terms.

## Behaviour, the same in every app

**Never call** Stremboxd except as the Stremio addon protocol on an address the user pasted
(`manifest.json`, `catalog/...`, and whatever the app already asks of any installed addon). So all of
`/auth/*`, `/action/*`, and every address the app builds itself are gone. No source file names
`api.stremboxd.com`.

**Connected** means: the profile has an installed addon whose manifest id is `community.stremboxd`.
This replaces every "signed in" / "public name" / "enabled" test.

**Letterboxd settings page** (Mac, iPhone, Android phone, Windows):

- Not connected: a line saying the address comes from stremboxd.com, a button that opens
  `https://stremboxd.com`, and a box to paste the address into. Installing goes through the app's ordinary
  addon install. An address whose manifest id is not `community.stremboxd` is refused with a message.
- Not connected, but `letterboxd.enabled` is set from before: also say that Letterboxd has to be set up
  again with an address from stremboxd.com.
- Connected: say so, offer the button to stremboxd.com to change what it shows, and offer to remove it
  (the ordinary addon removal).
- Gone: password and code sign-in, username check, catalogue switches, adding lists, "my rating on
  posters".

The TV app has no paste box; an addon installed elsewhere reaches it by sync as any addon does.

**Home, Movies, Discover:** the app's own Letterboxd rows are gone. The addon's catalogues already appear
as any addon's do.

**Library, Letterboxd tab:** shown when connected. Its films come from the addon's catalogue whose id
contains `watchlist`, fetched as any addon catalogue is. No such catalogue: the tab says the address has no
watchlist.

**Film page:** reviews stay (they are read from letterboxd.com) and show when connected. The app's own
watched / liked / watchlist / rating controls are gone. The friends filter stays when a Letterboxd
username is known from before, and is absent otherwise.

**Old sign-in:** the stored `harbor.letterboxd.session.v1` of a profile that owns it is deleted at launch or
first Letterboxd use. Its username is first copied to `letterboxd.username` if that is empty. Nothing else
in the `letterboxd` settings is removed.

**Untouched:** the Letterboxd score shown on titles (it comes from MDBList), review reading from
letterboxd.com, credits.

## Not verified

No real stremboxd.com address has been seen. The manifest id is the one the app checks today; the
`watchlist` catalogue id is assumed to match the ids the same server used before.
