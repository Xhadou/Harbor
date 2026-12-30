# Two Mac editions, one Harbor (1.1.0), and the iPhone app in public

> **Ended on 2026-12-30.** The owner discontinued the React edition for the Mac: 1.1.4 was its last
> version. From 1.1.5 a Mac release holds one app, and `latest.json` brings the React apps to it
> (`scripts/mac-update-artifacts.sh`). `src/` and `src-tauri/` go on as the Windows app.

Decided by the owner on 2026-12-26: a switch inside the app, existing users keep React, new downloads
get Swift, the iPhone file is public on GitHub, and everything is called just "Harbor", a name set in
as few places as possible.

## What people see

- One app, **Harbor**, id `app.harbor.mac`. It comes in two editions: **Swift** (the native app,
  `macos/`) and **React** (`src/` + `src-tauri/`). Both carry the same version number.
- Settings has **Edition** with both choices and a line on each. Choosing the other one says what
  will happen, then downloads it, checks it, replaces the app and opens it again. The way back is the
  same. Nothing is chosen by itself.
- Someone who has the React edition stays on it with every update. Once, after 1.1.0 is in, a card
  tells them the new one is there, with "Not now".
- GitHub: the main download is `Harbor.dmg` (Swift). React's image lies beside it.

## Files of a Mac release (tag `vX.Y.Z`)

|         | Swift                       | React                                                |
| ------- | --------------------------- | ---------------------------------------------------- |
| Image   | `Harbor.dmg`                | `harbor-react-vX.Y.Z-macos-arm64.dmg`                |
| Archive | `Harbor.app.tar.gz`, `.sig` | `harbor-react-vX.Y.Z-macos-arm64.app.tar.gz`, `.sig` |
| Feed    | `latest-swift.json`         | `latest.json`                                        |
| Source  | `Harbor-source.tar`         | `harbor-react-vX.Y.Z-macos-source.tar`               |

Why these names: the apps already out (1.0.55 and earlier) read `latest.json`, and in GitHub's list
look only at files that begin with `harbor-` or `harbor_`. So they see React's files and never
Swift's. Both feeds have the same shape and are signed with the same updater key.
`Info.plist` holds `HarborEdition` = `swift` or `react`.

## Switching

- Takes the other feed's version when it is **the same or newer** than the one that runs; an older one
  is refused.
- React to Swift: `app_update_check` takes an edition; the updater plugin fetches, checks the signature
  and installs. Swift to React: the existing `UpdateDownload`, `Minisign` and `UpdateInstaller`, which
  also checks id, version, `HarborEdition`, signature and the macOS version it needs.
- It must not leave an "updated" note or a "did not install" error in either app.
- Failures are said in words and leave the running app as it was.
- **File name:** an app called `Harbor Mac.app` becomes `Harbor.app` in the restart that follows an
  update or a switch, when there is no `Harbor.app` beside it. The rename happens after the old process
  has ended and before the new one opens. If it can't, the app opens under its old name.

## Staying signed in

Both editions use one session of the account. Renewing it replaces its secret, so the edition that was
not running would hold a dead one. Therefore, only in the build with the id `app.harbor.mac`:

- Swift writes its session through to the React edition's Keychain item (account `secrets`, field
  `harbor.theme-session.shared`, a JSON text with `token`, `refresh`, `user`, `refreshedAt`) whenever it
  is stored, renewed or removed; the vault key and password key (`harbor.vault-key.v2.<id>`,
  `harbor.vault-password.v1.<id>`) as well. Every other field of that item stays as it is. An item that
  can't be read is never written.
- At start, before anything uses the session, Swift takes React's when it is of the same account and
  its `refreshedAt` is newer than its own.
- React's own storage can't be written from Swift. So when React's things belong to another account
  than the one signed in, Swift removes React's session instead of replacing it, and React asks for a
  sign-in, which its own change-of-account road handles. When React was signed in to another account
  meanwhile, that sign-in goes down Swift's own change-of-account road.
- The first start of Swift still takes over what React kept (`CarryOver`). Going back, React has what it
  had; settings, profiles, PINs, lists and progress come through the account. What only ever lived on
  one device (the list of downloads made in the other edition) is not moved back.

## iPhone

- Public, unsigned `.ipa` on a release of its own, tag `ios-vX.Y.Z`, never "latest". Each person signs it
  with their own Apple ID through a sideloading app, and it stops after seven days unless renewed.
- It carries its licences and says where its source is.

## Pages

README, PRIVACY and TERMS say Harbor, cover the Mac (both editions), Windows, the iPhone and the TV,
and keep saying that it is an independent fork.

## Tried out before release

Isolated copies with made-up accounts against a service on this Mac: React to Swift and back, twice;
signed in throughout; another account signed in on one side; signed out on one side; a cut download; a
wrong signature; an app that can't be written; `Harbor Mac.app` renamed; React 1.0.55 updating to 1.1.0
from a release that holds both.
