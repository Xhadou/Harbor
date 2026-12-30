# TV setup from the phone: implementation plan

> For agentic workers: superpowers:subagent-driven-development. The spec is
> `docs/superpowers/specs/2026-12-30-harbor-tv-setup-design.md`; read it first.

**Goal:** scan the TV's code with the phone, and the TV is signed in.
**Architecture:** a new kind of ask ("setup") on the existing handover; one new service route that gives the TV a
session of its own; a phone half of the handover in HarborKit (Swift) and `:shared` (Kotlin).

## Global constraints
- Never call the live service or a real account: only `service/test/run.mjs` servers and fakes.
- No installs on real devices. No push, deploy or release.
- Every shipped text on the phones goes through `tr` and has its 15 translations; the TV app is English.
- Nothing appears without a transition; TV motion on every tier; TV focus never gets lost to nothing.
- Keep edits to existing files small: another branch changes AppModel, AccountPages and SettingsAccount too.
- An unknown ask kind, answer kind or missing field is refused quietly, never a crash.

## The contract
Ask (TV to service, signed as today): `{"kind":"setup","title":"Set up your TV","hint":"…","device":"<TV name>"}`
Address in the QR code, as today: `<service>/tv#<id>.<code>` (id 10, code 8, alphabet `A-HJ-NP-Z2-9`)
Address the page's button opens: `harbor://tv/<id>.<code>`

Answer, sealed as today; every value a string:
- from an app: `{"kind":"session","token","refresh","id","username","vault"}`; `vault` is the 32-byte vault key in
  standard base64, or `""` when this phone hasn't got it
- from the page: `{"kind":"password","username","password"}`

`POST /identity/api/session`, `Authorization: Bearer <access token>`, body `{"refresh":"<this device's>"}` →
201 `{token, refresh, user}`, a new session on the same account; the caller's own session is unchanged.
401 `auth_required` or `refresh_invalid`; 429 past 10 an hour per account. The refresh secret that was just
replaced is accepted as long as its successor is unused, as in a renewal.

Fixture for all three languages: `service/test/tv-setup-vector.json` (fixed keys and iv; the ask's mac, the sealed answer).

## Review focus
- The TV already holds another account's things: they are put away first (`AppModel.arrived`), as at a typed sign-in.
- The TV's service is older than its app: opening the code is refused, and the form is there at once.
- The phone has no vault key: the TV still signs in and asks for the key the way it does today.
- The code runs out between scan and confirm: the phone says so and offers to scan again; nothing is half done.
- The answer is sent but the reply is lost: sending again must not leave a second session behind unused.

### Task 1: service (branch `tv-setup`)
- [ ] Tests first in `service/test/protocol.mjs` (new route) and `service/test/handover.mjs` (setup ask, page), then
  `src/auth.ts` `sessionForDevice(request, env)`, `src/index.ts`, `src/handover.ts` `validAsk`, `src/handover-page.ts`
- [ ] The fixture, checked by `handover.mjs` against `PHONE_CRYPTO`
- [ ] The phones' texts and translations

### Task 2: Android TV (branch `tv-setup-tv`)
`:shared` `Ask.kt` `SetupAsk(title, hint, device)`; `PhoneHandover.kt` `askJson`; `Profiles.kt`
`HarborAccount.adopt(answer)`; `Vault.kt` a way to take a key only if it is the account's; `AppModel.setUpFromPhone(answer)`
beside `signInHarbor`; `:app` `Who.kt` sign-in page.
- [ ] Tests for both answer kinds, a wrong vault key, another account's things, a refused password
- [ ] The page: code first, form behind a button, focus, and the form at once without the service

### Task 3: Android phone (branch `tv-setup-phone`)
`:shared` new `TvSetup.kt` (phone half: parse link, fetch, check, seal, send) and `HarborAccount.sessionForDevice()`;
`:phone` scanner (CameraX with ZXing core: no Play services), `harbor://tv` link, the button in two places, the sheet.
- [ ] Fixture test, round trip with `HandoverCrypto.open`, every state of the sheet

### Task 4: iPhone (branch `tv-setup-ios`)
HarborKit `Account/TvSetup.swift` and `HarborAccount.sessionForDevice()`; `ios/` scanner (AVFoundation), `harbor` URL
type, `NSCameraUsageDescription`, the button in two places, the sheet.
- [ ] Fixture test, round trip, every state of the sheet

### Task 5: together
- [ ] Merge; service, Kotlin and Swift tests; TV emulator with each phone against one local service, end to end
- [ ] A fresh reviewer; fixes; pictures to the user; ask about deploying the service first, then releases
