# Speedups still to be made

Audit of 2026-12-31 over all five apps and the service, at Mac/Windows 1.3.0, phones 1.2.0 and TV 0.14.0.
**Built** says what was done. All of it was released on 2026-12-31 (Mac/Windows 1.3.1, phones 1.2.1, TV 0.14.1), except
what says **Unreleased**: that was built later the same day. Tested means tested, not timed, unless a time is given.
Declined: 3.2, which made the TV slower, and 6.2.

**How sure each item is**

- **Measured**: timed on 2026-12-31 on a 10-core Mac, release build. Other devices will differ.
- **Checked**: the cause was read in the code by two readers. The gain is worked out or estimated, not timed.
- **Reported**: found by one reader. Look again before building.

**Effort**: S is a contained change, M touches several files or needs careful tests, L is a rework.

Short paths: `UI` = `macos/Harbor/Sources/HarborUI`, `Kit` = `macos/Harbor/Sources/HarborKit`,
`TV` = `android-tv/app/src/main/java/app/harbor/tv`, `Shared` = `android-tv/shared/src/main/java/app/harbor/tv`.
Windows paths are on the Windows branch.

## 1. Do these first

- [ ] **1.1 TV: Play waits for the slowest addon.** Checked. Effort M.
      Play, Resume and Next Episode show or start nothing until every addon has answered or failed. The only limits
      are 10 s to connect and 25 s per read (`Shared/Data.kt`, `streams`; `Shared/AppModel.kt`, `start`, `loadStreams`,
      `playEpisode`).
      _Change:_ show sources as addons answer, and start as soon as the remembered addon has a match. The phone
      already does this (`core/picker/SourceSearch.kt`).
      _Gain:_ with one dead addon, 10–25 s becomes the time of the first useful answer, often about 1 s. **The only
      place found where a user could wait 10 times less.**
      _Watch:_ the focused row must not jump while the list grows.
      **Built.** Sources show with each answer; the best starts 1.5 s after the first useful one, and the source of
      last time as soon as its addon has it (`Shared/SourceHunt.kt`). An automatic start waits 10 s at most for that
      addon. Tried on the emulator with stand-in addons, one of them dead; not timed on a TV.
- [ ] **1.2 TV: Home starts empty.** Checked. Effort M.
      Entering a profile clears the rows, then waits for the account, then library and addons, then up to 3 s for show
      pages (`Shared/AppModel.kt`, `enter`, `loadHome`). The popular lists may have arrived long before.
      _Change:_ keep the last Home per profile and draw it at once, as the Mac and the phone do.
      _Gain:_ several requests in a row become one file read.
      _Watch:_ child profiles, PINs, sign-out and removed profiles.
      **Built.** `Shared/KeptHome.kt`: one file per profile in the TV's temporary files, only for the same login and
      the same child limits; gone with a sign-out or a removed profile. Not timed on a TV.
- [ ] **1.3 Title pages ask TMDB for a number they already have.** Checked; the round trip is measured. Effort S.
      The service sends `moviedb_id` with each title (`service/src/title-shape.ts`), but the apps still ask TMDB's
      `/find` (`Kit/Data/Tmdb.swift`, `Shared/Data.kt`).
      _Gain:_ cast, trailers and similar titles about 225 ms sooner on each newly opened title.
      **Built** for Mac, iPhone, Android and TV. Where TMDB no longer knows the number, `/find` is asked after all.
- [ ] **1.4 The account is fetched twice at launch, and Home waits for the second.** Checked. Effort S.
      `UI/AppModel.swift` (start and `enter`), `Shared/AppModel.kt` (start and `enter`).
      _Change:_ join a fetch already under way, or skip one that finished seconds ago.
      _Gain:_ about 160 ms before Home begins loading.
      **Built** for Mac, iPhone, Android and TV. On the Mac and iPhone only the fetch right after opening is skipped;
      a change of profile always asks. Nobody waits twice where the account doesn't answer.
- [ ] **1.5 Mac and iPhone: the source list is re-read on the thread that draws.** Measured. Effort M.
      `Kit/Picker/SourceTable.swift` (`read`), called from `UI/Picker/PickerState.swift`. It happens as the list grows
      and at every filter choice. 1,000 sources: 26 ms; 2,000: 53 ms. A 60 Hz frame lasts 17 ms.
      _Change:_ build the rows beside the ranking, off that thread, and only filter and sort on it (about 1 ms).
      _Gain:_ no dropped frames while sources come in.
      **Built.** The texts are read beside the ranking (`SourceReading`), and the rows are put together from them.
      Measured, time on the drawing thread: 1,000 sources from 27 to 3.3 ms, 2,000 from 55 to 6.6 ms, the same rows.
- [ ] **1.6 Mac and iPhone: source names are read on one core, again with every answer.** Measured. Effort S.
      `Kit/Streams/StreamPipeline.swift`. Android has read on every core, and only once, since 2026-12-30.
      _Gain:_ 1,000 sources from 47 to 20 ms; ten addons answering in turn from 257 to 110 ms. Reading alone is 5
      times faster. The ranking came out identical. It runs in the background, so it is hard to notice on a Mac.
      **Built.** Measured: 1,000 sources from 47 to 21 ms, ten addons answering in turn from 257 to 86 ms, read the same.
- [ ] **1.7 Windows: a search reads the same sources up to about ten times.** Measured. Effort S–M.
      `src/lib/streams/pipeline.ts`: each answer can cause two full passes, only one of them throttled, on the page's
      own thread.
      _Gain:_ 600 sources and 8 addons: 110–200 ms becomes 33 ms, 3 to 6 times less. A slow PC gains more.
      _Watch:_ hand out copies, because the cache marks are changed later.
      **Built.** Measured with 600 sources and 8 addons: 426 ms of processor time became 91 ms, 12 lists became 8, the
      same order. (The numbers above were for reading alone.)
- [ ] **1.8 iPhone: Play from Home starts cold.** Checked. Effort S.
      Only the title page asks addons ahead (`TitlePage.swift`). The Mac also does so for Continue Watching.
      _Gain:_ often 1–4 s (estimate).
      _Watch:_ skip it on mobile data and in Low Power Mode.
      **Built** for the first title of Continue Watching, once Home has been in sight for 1.2 s; also not on a hotspot
      or in Low Data Mode. Not timed.

## 2. Less waiting

- [ ] **2.1 Real-Debrid always waits a fixed 600 ms**, even when it has the file. Checked. Effort S. Mac, iPhone.
      `Kit/Debrid/RealDebrid.swift`, `waitFor`. Look again after 100–150 ms, then back off. _Gain:_ about 450 ms a start.
      **Built.** Looks again after 120, 240, 480 and then every 600 ms, for as long as before in all.
- [ ] **2.2 The first call after an hour takes three trips.** Checked. Effort S. All native apps.
      An expired token is sent, refused, renewed and sent again (`Kit/Account/HarborAccount.swift`, `Shared/Profiles.kt`).
      Its expiry can be read beforehand. _Gain:_ about 160 ms at most launches.
      **Built.** A token that has run out is renewed before it is sent. A wrong clock causes one renewal too many at most.
- [ ] **2.3 Mac: resting on a card fetches the wrong backdrop.** Checked. Effort S.
      `UI/Browse/BrowseSession.swift`, `rested`: the page then asks for the full-size address instead. Details are also
      asked for anew when a title is opened again. _Gain:_ the sharp picture and reopened titles appear sooner.
      **Built.** The page's own address is fetched, which is the full-size picture where that is set. Details are kept for 5 minutes,
      30 titles at most; a changed setting, other addons or Command-R ask anew.
- [ ] **2.4 Mac and iPhone: every client opens its own connections.** Checked. Effort S.
      `Kit/Base/HTTP.swift`. Share one default session. _Gain:_ up to 0.7 s, once per run.
      **Built.** All usual clients share one session, and with it the limit of connections to one server.
- [ ] **2.5 Mac: Home's fresh rows are one long queue.** Checked. Effort M.
      `UI/AppModel.swift`, `loadHome`: Trakt, Simkl and PublicMetaDB in turn, then the rows. One silent addon holds all
      of it. _Change:_ ask side by side, still show once. _Gain:_ about 0.5–2 s to fresh rows (estimate).
      **Built.** The three services and the rows are asked side by side, and shown together as before.
- [ ] **2.6 Ratings and other public lookups still go to the far address.** Reported. Effort M. All apps, service.
      Let the Pages project pass a fixed list of public routes. _Gain:_ about 160 ms becomes 25 ms for kept answers.
      _Watch:_ never account, sync or social routes.
      **Built** in the service only: `service/pages/forward.ts` passes a fixed list. Online since 2026-12-31. Simkl's ratings stay
      where they are.
      **Built** in all apps. **Unreleased.** `Kit/Base/NearDoor.swift`, `Shared/NearDoor.kt`, `src/lib/near-service.ts`: a
      fixed list, and the service itself where the near address can't answer. Measured from here, each on a new
      connection: about 70 ms for a kept answer against 460 to 620 ms.
- [ ] **2.7 Mac: marks and lists on a title page wait for the awards.** Checked. Effort S. `UI/TitleModel.swift`, `load`.
      **Built.** They run beside each other.
- [ ] **2.8 TV: cast is asked for only after the details.** Reported. Effort S. Goes with 1.3.
      **Built** for both, where the card has TMDB's number: from Home, not from search or a person's page.
- [ ] **2.9 Windows: Home's addon rows wait for every TMDB row.** Checked. Effort S. `src/views/home.tsx`.
      **Built.** Asked beside the built-in rows and still shown after them, so that nothing is pushed down.
- [ ] **2.10 Windows: the list of addons is fetched at every Play.** Reported. Effort S.
      `src/views/play-picker/use-addons.ts`. Use the last known list and refresh behind it.
      **Built.** The last known list of the login starts the search; a changed one starts it once more.
- [ ] **2.11 Windows: trailers start the self-unpacking yt-dlp.** Checked. Effort M.
      The same fault on the Mac cost 4 s a lookup until November (`ytdlp_unpacked.rs` is built for macOS only).
      _Gain:_ 1–4 s a lookup (estimate).
      **Built.** The folder of the same release is unpacked once, with the same checks as on the Mac. Never run on a real PC.
- [ ] **2.12 Windows: a film can wait on Stremio's server before it starts.** Checked. Effort S–M.
      `src/lib/player/resume-start.ts` has no limit where the PC knows no place itself.
      **Built.** 4 s at most. If the place comes later, nothing is saved over it until the film gets there or has run for 5 minutes.
- [ ] **2.13 Mac and iPhone: answers fetched ahead still start the waiting clock at Play.** Checked. Effort S.
      `UI/Picker/SourceDesk.swift`. _Gain:_ up to 1.5 s, or 4 s for some episodes, only when one addon is silent.
      **Built.** Only where every addon was asked at least 5 s before Play, so that one which is just slow isn't passed over.
- [ ] **2.14 Service: database calls run one by one.** Reported. Effort S–M. `service/src/auth.ts`, `sync.ts`.
      **Built.** Reads go together, and the writes of a sign-in, a recovery and a push are one transaction each. Online since 2026-12-31.
- [ ] **2.15 Android: web answers are not kept on disk.** Checked. Effort S. `Shared/Data.kt`, `Net.client`.
      _Watch:_ public answers only.
      **Built** for Cinemeta and Harbor's titles only, 20 MB. TMDB is left out, as its key is in the address.

## 3. Smoother screens

- [ ] **3.1 TV: rounded corners are cut on the processor**, with a second full picture per card. Checked. Effort M.
      `TV/Cards.kt`, `TV/Preview.kt`. Aimed at the memory clean-ups that disturb scrolling. Must look identical; try one
      row on the real TV first.
      **Built. Unreleased.** Not smoother on the test TV: 25 to 43 % late frames against 23 to 37 % before, and as many
      clean-ups, which come from small objects and not from pictures. Kept for the memory: about 63 MB of native memory
      instead of 105. The same row, photographed before and after, differs in single edge pixels only.
- [ ] **3.2 TV: an older Compose than the phone's** (2024.12 against 2026.12). Checked. Effort M, mostly testing.
      The newer one can spread a row's work over several frames, which may ease the known 125 ms page cost.
      **Tried and declined.** 43 to 51 % late frames in two runs, against 23 to 37 % with 2024.12.
- [ ] **3.3 TV: every focus move loads a wide picture that is rarely shown.** Checked. Effort S. `TV/Preview.kt`.
      Ask after 300–400 ms of rest.
      **Built.** Asked for after 400 ms of rest.
- [ ] **3.4 TV: the player redraws every second for a sleep timer nobody set.** Checked. Effort S. `TV/Player.kt`.
      **Built.** It ticks only while a time is set.
- [ ] **3.5 TV: the press dip rebuilds the card in every frame.** Checked. Effort S. `TV/Cards.kt`, `pressSquish`.
      **Built.** The dip is read while drawing.
- [ ] **3.6 TV: any change on Home rebuilds every visible row.** Reported. Effort S–M. `TV/Browse.kt`.
      **Built.** The page's focus keeper and lists stay the same objects until their cards change. Search still has the old way.
- [ ] **3.7 TV and Android: sealed documents are decrypted at every read**, some on the drawing thread. Checked.
      Effort S. `Shared/Vault.kt`, `open`. See 6.3.
      **Built. Unreleased.** Each is opened once and let go of on a profile switch and at a sign-out.
- [ ] **3.8 TV: a trailer's player is built before a trailer is found.** Reported. Effort S. `TV/Trailer.kt`.
      **Built.** The player is made once there is something to play.
- [ ] **3.9 Mac: Home's big pictures don't fit their own cache.** Checked. Effort S–M. `UI/ImageCache.swift`,
      `UI/Home/HeroView.swift`. One 4K picture takes 33 of 48 MB. Decode to the window's real size.
      **Built.** Decoded for the window's own dots, and again when the window grows. On a 5K-wide window one still fills the cache.
- [ ] **3.10 Mac: Live TV matches 121 networks on the drawing thread.** Measured: 22 ms for 10,000 channels. Effort S.
      `UI/LiveTV/LiveBrowse.swift`. The result already exists from the background.
      **Built.** The background's result is used.
- [ ] **3.11 iPhone: all title art is saved again for each new title**, on the drawing thread. Checked. Effort S.
      `Look/Portraits.swift`.
      **Built.** Gathered for a second and written on a thread of its own, at once when the app is put away.
- [ ] **3.12 Windows: rows out of sight are still laid out.** Checked. Effort S, then a careful look.
      A fix meant for the Mac's web view reaches Windows too (`src/index.css`, `.harbor-row-shell`).
      **Built** for rows; on the Mac's web view they stay as they were. **Look at lifted cards at both ends of a row before a release.**
- [ ] **3.13 Windows: the default source list draws every row.** Checked. Effort S–M. `stremio-layout.tsx`.
      **Built.** 30 rows, and 30 more as the end or the focus comes near.
- [ ] **3.14 Windows: saving settings blocks the window.** Checked. Effort S. `src-tauri/src/settings_store.rs`.
      **Built.** Written on another thread, the newest wins, and the rest is written on the way out.

## 4. Memory, data and battery

- [ ] **4.1 Mac and iPhone: timeline pictures are never let go during a film.** Checked. Effort S–M.
      `UI/Player/SeekPictures.swift` keeps each one unpacked. 919 pictures come to about 457 MB. Matters most on iPhone.
      _Change:_ keep the small files, and unpack only those around the film and the finger.
      **Built.** The small files are kept and at most 48 are unpacked.
- [ ] **4.2 Every small change downloads the whole account first.** Checked. Effort M. All native apps.
      `Kit/Account/Vault.swift`, `Shared/Vault.kt`. Remember each document's revision and send at once. _Gain:_ half the
      requests. _Watch:_ sync code, so it needs conflict tests.
      **Built. Unreleased.** One request a change instead of two. The revisions are kept in memory only. What leads to no
      write is still decided on a fresh copy. Tested with three devices in random order, and against the service on this Mac.
      Release only after the service of 4.3 is online: until then a cleared document starts at revision 1 again.
- [ ] **4.3 Looking for changes always fetches everything.** Checked. Effort M. TV and service. Needs a counter that
      every write raises; today's `rev` can't serve as one.
      **Built** for the service, the TV, the phones and the Mac. **Unreleased, not deployed.** Run
      `service/migrations/0003_changes.sql` before the new code goes online, and the apps last. They work with the service
      as it is now too, and then fetch everything as before.
- [ ] **4.4 Mac and iPhone: a large Xtream film library is sorted again as it arrives.** Measured. Effort S.
      `Kit/LiveTV/LiveLibrary.swift`. 50,000 films: up to 5.2 s of work where 0.4 s would do. In the background.
      **Built.** New titles are sorted and merged into the order there is.
- [ ] **4.5 Mac and iPhone: Sports reads every channel on one core.** Measured: 208 ms for 10,000 channels. Effort S.
      `Kit/Sports/ChannelMatch.swift`.
      **Built.** On every core, in the same order.
- [ ] **4.6 Mac and iPhone: writing JSON is slow.** Measured. Effort S. `Kit/Base/JSON.swift`.
      5 to 10 times faster with the same text, byte for byte (933 KB: 7.5 to 0.8 ms). Small in absolute terms.
      **Built.** A test compares it with the old way, byte for byte.
- [ ] **4.7 Mac and iPhone: TV guides are always downloaded whole.** Reported. Effort S–M. Ask whether they changed.
      **Built.** Only asks where the server names its copies, and keeps one for 12 hours at most. Many Xtream servers don't.
- [ ] **4.8 Mac: the hidden seek bar follows every frame.** Reported. Effort S–M. `HarborPlayer/PlayerState.swift`.
      **Built.** While hidden, the bar, the times and the clock hold what they last showed. `PlayerState` is as it was.

## 5. Small and safe

- [ ] 5.1 Windows: ask for audio devices only when one is chosen (`src-tauri/src/mpv.rs`). Checked.
      **Built.**
- [ ] 5.2 Windows: don't parse `anime-hero-art.json` (3.3 MB) at every launch (`src/App.tsx`). Checked.
      **Built.** An anime card on Home still loads it.
- [ ] 5.3 Windows: test mpv a few seconds after launch, not at the first Play. Reported.
      **Built.** 4 s after launch.
- [ ] 5.4 Mac: don't start the Rust engine for the first film's timeline pictures (`UI/Player/Extras.swift`). Checked.
      **Built.**
- [ ] 5.5 Mac and iPhone: read the vault key once per opening, not twice (`Kit/Account/Vault.swift`). Checked.
      **Built.**
- [ ] 5.6 Mac and iPhone: keep the date formatters of Sports (`Kit/Sports/SportsDays.swift`). Checked.
      **Built.**
- [ ] 5.7 Android phone: compile profile for networking and the player. Reported.
      **Built.**
- [ ] 5.8 Android phone: write the kept Home off the drawing thread. Reported.
      **Built.** Only the text was still made there.
- [ ] 5.9 Mac: My Library sorts its lists several times per letter typed. Reported.
      **Built.**

## 6. The owner's decisions

These change how something looks, behaves or is protected.

- [ ] 6.1 TV: jumps land up to 1–2 s off but show a picture sooner; start after 1.0 s of film instead of 1.5.
      **Built. Unreleased.** On the test TV the first picture after a jump came after about 0.9 s instead of 2.1, up to 2 s
      off (a 30 Mbit/s film with 8 s between whole pictures). Starting a film took 1.3 s both ways.
- [ ] 6.2 Windows: a shorter wait than 1.5 s before a source starts by itself, at the risk of a worse one.
      **Declined.**
- [ ] 6.3 Keep opened vault documents in memory. Faster, but decrypted data stays there longer.
      **Built. Unreleased.** On Android, see 3.7.
- [ ] 6.4 Mac: 120–160 MB for posters instead of 40, so that they don't fade in again on the way back.
      **Built. Unreleased.** 160 MB, and 120 on a Mac with less memory. The iPhone keeps 40.
- [ ] 6.5 Windows: awards appear a moment after the cards, so the first screen doesn't wait for a 4.2 MB file.
      **Built. Unreleased.** The cards were there after 221 ms instead of 250, and on a PC six times slower after 1.72 s
      instead of 1.82.
- [ ] 6.6 Buffer size Medium to Max: read ahead as far, but start at once.
      **Built. Unreleased.** On the Mac and Windows.

## 7. Find out first

- [ ] 7.1 Do the addons in use redirect? If so, resolving a link once could save 0.5 s a jump and more at the start
      (`Kit/Playback/StreamSetup.swift` does it for three hosts only).
- [ ] 7.2 Does a smaller `stream-buffer-size` than 16 MB make jumps just past the buffer quicker?
- [ ] 7.3 Do connections to TMDB fail now and then? Two of six did in one test; far too few to say.
- [ ] 7.4 Windows without a graphics card: the first film can start 10 s late. Never reported from a real PC.

## Looked at and fine

- `opt-level = "z"` in `harbor-core/Cargo.toml` is ignored when the Windows app is built.
- Reading JSON is about as fast as Apple's own parser.
- 20,000 channels are read in 42 ms, a 24 MB guide with 100,000 programmes in 265 ms.
- The awards file on the Mac costs 26 ms, in the background.
- Making search patterns anew costs 2 ms per 1,000.
- Password hashing, PIN waits and rate limits are slow on purpose.

## Not looked at

Mac: Settings, Calendar and Downloads pages. iPhone: Discover, Search, background downloads. TV: Settings and search.
Windows: what the launch script is made of, and the steps before the window appears. The relay, and the torrent engine.
No phone, TV or Windows PC was measured.
