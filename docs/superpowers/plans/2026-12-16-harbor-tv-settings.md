# Harbor TV layered Settings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings on Harbor TV becomes layered (layout B) and holds everything a TV-only owner needs, with a phone for long text.

**Architecture:** Task 1 builds the frame (topics column, layer path, row kit, the phone-input contract with only its remote fallback, a settings-store contract) and moves today's rows into it. Tasks 2–5 then run in parallel, each in its own worktree and its own files, against those contracts; Task 6 merges, wires and checks on the TV.

**Tech Stack:** Kotlin, Compose for TV (androidx.tv material3 1.0.0), OkHttp, kotlinx.serialization; Cloudflare Worker (TypeScript, D1) for the service.

**Spec:** `docs/superpowers/specs/2026-12-16-harbor-tv-settings-design.md`

## Global Constraints

- Build and test from `android-tv/`: `export JAVA_HOME=/opt/homebrew/opt/openjdk@17 && ./gradlew -q :app:testReleaseUnitTest :app:assembleRelease`. A worktree needs `android-tv/local.properties` copied from the main checkout.
- minSdk 28. No new dependency except a QR encoder (Task 2).
- Field names and meanings are the Mac's (`src/lib/settings/types.ts`, `src/lib/settings/defaults.ts`).
- Every screen or layer change animates on every tier (`LocalFx`, `SoftSwap`, `FadeThrough` in the TV code); never a cut. Focus is lift + white fill, never a shine.
- Destructive actions (sign out, disconnect, remove a profile or an addon) take two presses (`rememberTwice`).
- Copy: plain, sentence case, no jargon; follow the existing rows' wording style.
- Never push, never deploy the service, never release. Commit on your own branch.
- Do not touch the TV device (192.168.0.151); only Task 6 does.
- Comments only for non-obvious decisions, in the existing comment voice.

## Review Focus

- Back from a third-layer page: goes up one layer and focus lands on the row that opened it (Task 1, `SettingsNavTest.upReturnsToOpener`).
- A profile with no synced settings document (TV-only owner): the first write creates one the Mac reads (Task 5, `ProfileSettingsTest.firstWriteCreatesDocument`).
- A phone session that expires, or Back pressed while waiting: the session is cancelled and a late answer is ignored (Task 2, `HandoverTest.lateAnswerIgnoredAfterCancel`).
- A profile other than the primary: only rows the primary's permissions allow; a kids profile has no Settings (Task 3, `PermissionsTest.secondaryHidesManagement`).
- Service unreachable: the ask page offers remote typing at once; the addon catalogue shows a note, not an empty page (Task 2 `HandoverTest.offlineFallsBackToRemote`, Task 4 `AddonCatalogTest.failureIsReported`).

---

### Task 1: The layered frame (main checkout, before the others)

**Files:**
- Create: `android-tv/app/src/main/java/app/harbor/tv/Settings.kt` (topics, `SettingsNav`, the page, moved from `Browse.kt:674-891`)
- Create: `android-tv/app/src/main/java/app/harbor/tv/SettingsKit.kt` (rows)
- Create: `android-tv/app/src/main/java/app/harbor/tv/PhoneInput.kt` (the contract and `AskPage`, remote fallback only)
- Create: one file per topic holding today's rows: `SettingsAccount.kt`, `SettingsPlayback.kt`, `SettingsLanguages.kt`, `SettingsAddons.kt`, `SettingsConnections.kt`, `SettingsThisTv.kt`
- Modify: `Browse.kt` (remove the old page), `AppModel.kt` (three fields)
- Test: `android-tv/app/src/test/java/app/harbor/tv/SettingsNavTest.kt`

**Interfaces (Produces, used by every later task):**

```kotlin
enum class SettingsTopic(val label: String, val note: String) { Account, Playback, Languages, Addons, Connections, ThisTv }
data class SettingsStep(val key: String, val title: String)   // key may carry an id: "profile:<syncId>"
class SettingsNav {
    var topic: SettingsTopic            // Compose state
    val path: List<SettingsStep>        // pages opened under the topic, Compose state
    val inPage: Boolean                 // focus is on the right side
    fun open(step: SettingsStep)
    fun up(): Boolean                   // false at the topics column
    fun returnKey(): String?            // the row key that opened the page just left
}
// Each topic file: @Composable internal fun <Topic>Page(model: AppModel, at: SettingsStep?, nav: SettingsNav)
//   at == null: the topic's own page; otherwise render the page for at.key.
// SettingsKit.kt (all rows read LocalSettingsInert: true in the faint preview, not focusable):
@Composable fun SettingRow(title: String, detail: String = "", value: String? = null, key: String = title, onClick: (() -> Unit)?)
@Composable fun ToggleRow(title: String, detail: String, on: Boolean, key: String = title, onChange: (Boolean) -> Unit)
@Composable fun <T> ChoiceRow(title: String, detail: String, options: List<T>, current: T, label: (T) -> String, key: String = title, onPick: (T) -> Unit)
@Composable fun PageRow(title: String, detail: String, value: String?, nav: SettingsNav, step: SettingsStep)
@Composable fun SettingsHeading(text: String)
@Composable fun SettingsNote(text: String)
class Twice { fun label(id: String, label: String): String; fun press(id: String, act: () -> Unit) }
@Composable fun rememberTwice(): Twice
// PhoneInput.kt
data class AskField(val key: String, val label: String, val secret: Boolean = false, val initial: String = "")
sealed interface Ask { val title: String; val hint: String }
data class TextAsk(override val title: String, override val hint: String, val fields: List<AskField>, val help: String? = null) : Ask
data class SignInAsk(override val title: String, override val hint: String, val service: String) : Ask   // "mal" | "anilist"
interface Handover { suspend fun open(ask: Ask): HandoverSession? }   // null: can't reach the service
interface HandoverSession { val code: String; val url: String; suspend fun await(): Map<String, String>?; suspend fun cancel() }
object NoHandover : Handover
@Composable fun AskPage(model: AppModel, ask: Ask, onAnswer: (Map<String, String>) -> Unit)
// AppModel.kt
val settingsNav: SettingsNav
var handover: Handover            // NoHandover until Task 2
val profileSettings: ProfileSettingsStore   // stub until Task 5
interface ProfileSettingsStore {
    fun read(syncId: String): kotlinx.serialization.json.JsonObject?
    suspend fun write(syncId: String, changes: Map<String, kotlinx.serialization.json.JsonElement?>): Boolean
}
```

- [ ] **Step 1: Write `SettingsNavTest`**: `openPushesAndUpPops` (open two steps, `up()` twice → path empty, third `up()` false); `upReturnsToOpener` (open step from row key "Profiles", `up()` → `returnKey() == "Profiles"`); `topicChangeClearsPath`.
- [ ] **Step 2: Run** `./gradlew -q :app:testReleaseUnitTest --tests app.harbor.tv.SettingsNavTest` — FAIL (unresolved `SettingsNav`).
- [ ] **Step 3: Implement** `SettingsNav` (Compose `mutableStateOf` / `mutableStateListOf`; `returnKey` from a stack of opener keys kept beside `path`).
- [ ] **Step 4: Run the test** — PASS.
- [ ] **Step 5: Build the page**: topics column (34% width, icon + label, focused fills white, chosen one marked `H.surfaceHi`); right side: with `inPage == false` the focused topic's page at 38% alpha, inert; Right or OK enters; path line above a deeper page; layer changes with `SoftSwap` sliding; `BackHandler` inside the page (enabled while `inPage`) calls `up()` then puts focus back on the opener row; at the topic page Back returns focus to the topic. Move today's rows into the topic files unchanged in behaviour, and add an Updates row to This TV (checks now and installs through the existing `Updates.kt` flow). `AskPage` shows the fields with Android's keyboard and a Done button; its phone area is empty while `handover` is `NoHandover`.
- [ ] **Step 6: Build** the release APK and unit tests — no errors.
- [ ] **Step 7: Commit** `feat(tv): layered Settings frame`.

### Task 2: Phone handover (worktree, parallel)

**Files:**
- Create: `service/src/handover.ts`, `service/migrations/<next>_handover.sql`, the phone page served by the worker at `GET /tv`
- Modify: `service/src/index.ts` (route lines only), `service/schema.sql`
- Create: `android-tv/app/src/main/java/app/harbor/tv/PhoneHandover.kt` (`HarborHandover : Handover`), the QR drawing in `PhoneInput.kt`'s phone area
- Modify: `android-tv/app/build.gradle.kts` (QR encoder, e.g. `com.google.zxing:core`), `AppModel.kt` (`handover = HarborHandover(...)` one line)
- Test: `service/test/handover.mjs`, `android-tv/app/src/test/java/app/harbor/tv/HandoverTest.kt`

**Interfaces:** Consumes Task 1's `Ask`, `Handover`, `HandoverSession`, `AskPage`. Produces `class HarborHandover(http: OkHttpClient, base: String) : Handover`.

Sealing follows `VaultCrypto.createLinkRequest` / `openLinkResponse`: the TV makes a P-256 pair; the QR URL carries session id and the TV's public key, with the code only in the URL fragment so the service never sees it; the phone derives the key from ECDH + code (HKDF), seals with AES-GCM, posts; the TV polls (every 2 s, sessions live 10 min) and opens it. For `SignInAsk` the phone runs the service's OAuth flow for MyAnimeList (PKCE) or AniList, and the answer carries `access_token`, `refresh_token`, `expires_at`, `username`. Read how the Mac and the TV sign in today (`src/views/settings/mal-panel.tsx`, `anilist-panel.tsx`, `tracker-connect.tsx`, the TV's `Trackers.kt`, the service's MAL refresh proxy) and reuse the registered apps; if a redirect address must be registered with MyAnimeList or AniList by the owner, report it instead of working around it.

- [ ] **Step 1: TV tests** `HandoverTest`: `sealsAndOpensRoundTrip` (a phone-side seal made with the same primitives opens to the fields map); `wrongCodeRejected`; `lateAnswerIgnoredAfterCancel`; `offlineFallsBackToRemote` (`open` returns null on a connection error, no throw).
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement** `HarborHandover` and the phone area in `AskPage` (QR, the short code as `XXX-XXX`, the address, "It's sent to this TV only, sealed."; a fresh session after expiry; `cancel()` when the page leaves).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Service**: routes `POST /tv/handover` (create), `GET /tv/handover/:id` (TV polls), `POST /tv/handover/:id/answer` (phone), `GET /tv` (page), OAuth start/callback routes for MAL and AniList; rate limits like the service's sign-up limits; rows expire. Protocol tests in `service/test/handover.mjs` in `protocol.mjs`'s style against `wrangler dev`.
- [ ] **Step 6: Run** `pnpm typecheck` in `service/` and the protocol test against a local `wrangler dev` — PASS.
- [ ] **Step 7: Commit** `feat(tv): send long text and sign-ins from a phone`.

### Task 3: Account & profiles (worktree, parallel)

**Files:** Modify `SettingsAccount.kt`; create `ProfileEdit.kt` (roster edits), `Permissions.kt`; modify `Vault.kt`/`Profiles.kt` only to add roster and account-creation calls; `Who.kt` sign-in page gains "Create a Harbor account". Tests: `ProfileEditTest.kt`, `PermissionsTest.kt`, `HarborSignupTest.kt`.

**Interfaces:** Consumes `SettingsNav`, kit rows, `TextAsk`/`AskPage`, `model.profileSettings` (write the primary's permission fields). Produces nothing others use.

Rows per the spec's tree. Roster edits follow how the TV already rewrites a profile in the roster for Stremio sharing (`RosterShareTest`), and the Mac's profile fields (`src/views/profile/profile-settings.tsx`, `src/lib/profile-sync/roster*.ts`): add (name, colour or bundled avatar), rename, recolour, PIN (the existing `Screen.Pin` flow), kids on/off and daily limit, remove (two presses; never the primary, never the active one). Permissions are the Mac's `secondary-privileges-card.tsx` fields; only the primary sees that page, and the TV hides what a secondary profile isn't allowed. Creating a Harbor account: username and password through `TextAsk`, then the service's register route and a new vault key wrapped by the password, mirroring the Mac's code (`src/lib/profile-sync/vault-crypto.ts`, `vault-keys.ts`) so the Mac can later sign in to it; the TV's existing unwrap must open what it wraps.

- [ ] **Step 1: Tests**: `ProfileEditTest.addRenameRemove` (roster JSON in → out keeps unknown fields), `.neverRemovesPrimaryOrActive`; `PermissionsTest.secondaryHidesManagement`, `.primarySeesAll`, `.defaultsMatchMac`; `HarborSignupTest.wrapOpensWithExistingUnwrap`.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** — PASS.
- [ ] **Step 5: Build** release + unit tests. **Step 6: Commit** `feat(tv): manage profiles and create a Harbor account on the TV`.

### Task 4: Addons & sources (worktree, parallel)

**Files:** Modify `SettingsAddons.kt`; create `AddonManager.kt`, `AddonCatalog.kt`, `SourcePrefs.kt`; modify `Data.kt` (Stremio `addonCollectionSet`), `AppModel.kt` (reload addons after a change; ranking reads `SourcePrefs`), `StreamTags.kt` or the ranking it feeds. Tests: `AddonManagerTest.kt`, `AddonCatalogTest.kt`, `SourcePrefsTest.kt`.

**Interfaces:** Consumes kit rows, `TextAsk`/`AskPage` (add by address; the phone page accepts `https://…/manifest.json` and `stremio://…` and normalises), `model.profileSettings` (source preferences, as the Mac's fields where they exist in `src/lib/settings/types.ts`; otherwise TV-local in `TvSettings`).

Installed: the profile's Stremio addon collection in order; move up/down, remove (two presses; Cinemeta and protected addons as Stremio marks them can't be removed), "Set up its options" for configurable addons through the phone (the addon's `/configure` address opened there; the answer is the new manifest address, which replaces the old in place). Add: Stremio's official catalogue (look up its current endpoint), installed ones marked; by address. Sources: preferred quality (Best / 4K / 1080p / 720p), hide what this TV can't play (uses the existing device profile), applied in ranking.

- [ ] **Step 1: Tests**: `AddonManagerTest.moveKeepsOthers`, `.removeRefusesProtected`, `.replaceInPlace`, `.normalisesStremioScheme`; `AddonCatalogTest.parsesCatalogue`, `.failureIsReported`; `SourcePrefsTest.qualityOrdersFirst`, `.hidesUnplayable`.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** — PASS.
- [ ] **Step 5: Build.** **Step 6: Commit** `feat(tv): manage addons and source preferences on the TV`.

### Task 5: Synced settings, Playback, Languages, Connections (worktree, parallel)

**Files:** Create `ProfileSettings.kt` (`VaultProfileSettings : ProfileSettingsStore`, sealed keys); modify `SettingsPlayback.kt`, `SettingsLanguages.kt`, `SettingsConnections.kt`, `Vault.kt` (write the plain `settings` section and sealed key fields), `AppModel.kt` (replace the stub; the `mac*` readers read the profile's document, with the Mac's defaults when there is none). Tests: `ProfileSettingsTest.kt`.

**Interfaces:** Consumes kit rows, `SignInAsk`/`TextAsk`/`AskPage`. Produces `class VaultProfileSettings(vault: Vault) : ProfileSettingsStore` (Tasks 3 and 4 call `model.profileSettings.write`).

The plain document is replaced whole on pull on the Mac (`src/lib/layout-sync/sections.ts`): write the whole document, changed fields applied, every other field kept; create it from the Mac's defaults for a profile that has none. Keys are sealed in the profile's `vault` section as the Mac seals them (`sealedSetting` reads them); the own-or-primary choice for keys stays as today. Playback rows: next episode (`autoPlayNextEpisode`), Skipping page (`autoSkipIntro`, `autoSkipRecap`, `autoSkipOutro`, `showSkipButton`, `skipButtonHideSec`), Picture (`cropMode`), Sound page (`audioProfile`, `audioNormalize`), Speed (`defaultPlaybackSpeed`), Trailers (TV-local, as today). A Settings change writes the profile and clears this TV's own override for it in `TvSettings`. Languages: ordered lists (`preferredAudioLangs` with "Original", `preferredSubLangs`), `subtitlesOffByDefault`, Subtitle look page (size as today, background). Connections: Trakt and Simkl as today; MyAnimeList and AniList through `SignInAsk`, stored as the TV stores sessions arriving from the Mac, with `<service>AutoSync` and `<service>CountRewatches`; Keys page (TMDB, OMDb, MDBList, TheIntroDB via `TextAsk`); Ratings page (`showDetailRatings` and the per-source fields `ratingShown` reads).

- [ ] **Step 1: Tests**: `ProfileSettingsTest.firstWriteCreatesDocument`, `.writeKeepsUnknownFields`, `.nullRemovesField`, `.sealedKeyRoundTrip`, `.settingsRowClearsTvOverride`.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** — PASS.
- [ ] **Step 5: Build.** **Step 6: Commit** `feat(tv): set playback, languages, keys and connections on the TV`.

### Task 6: Merge and check on the TV (main checkout)

- [ ] **Step 1:** Merge the four branches into `mac-native` in the order 5, 2, 3, 4; resolve `AppModel.kt`, `Vault.kt`, `Data.kt` conflicts (additive).
- [ ] **Step 2:** Build release + unit tests — PASS.
- [ ] **Step 3:** Install on the TV; walk every topic and layer with `safe.sh` (focus checked before each press); screenshot each layer; check Back lands on the opener row, motion on every change, nothing cut by an edge. Restore anything changed on the real account.
- [ ] **Step 4:** Run the handover against a local `wrangler dev` reachable from the TV; report the deploy as the owner's decision.
- [ ] **Step 5:** Commit fixes; report.
