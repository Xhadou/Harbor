# Storage and Data usage

Status: approved 2026-12-30, with Windows included.

Two pages in Settings, after Telegram's Storage Usage and Network Usage, made for an app that plays films.

## Why

- Storage today is a thin bar on the Mac, a list of sizes with one button on the phones, nothing on the TV.
- "Delete after I finish watching" covers streamed torrents only, not downloads.
- Nothing counts data anywhere. A film can cost 2 GB or 60 GB, and nobody is told.

## Storage

    Storage                                  Data usage                  [Today] Month  All
              ( ring )                                  ( ring )
               48.2 GB                                   112 GB
            61 GB still free                  Wi-Fi 96 GB  ·  Mobile 16 GB

    [x] Downloads          41.0 GB            Films and episodes     98 GB
    [x] Stream cache        5.1 GB            Downloads              11 GB
    [x] Pictures            1.4 GB            Trailers, Live TV       2 GB
    [ ] Lists and pages     0.6 GB            Pictures and lists      1 GB
    Settings, 12 MB (always kept)
    [ Clear 47.5 GB ]                         What cost the most
                                              Film A   2160p   31 GB   14 GB an hour
    Downloads, biggest first                  Show B   1080p   12 GB    3 GB an hour
    Film A       31 GB   Watched
    Show B, 6    12 GB   4 watched            Mobile limit    20 GB a month  >
    [ Delete what I've watched, 35 GB ]

- One ring, a colour per part. Ticking a part changes the ring and the button's number.
- Downloads are never ticked when the page opens; the caches are. Clearing downloads always asks first.
- Downloads by title, biggest first; a show opens to its episodes. "Watched" is the profile's own mark.
- Delete what I've watched: by hand, or by itself: never (as now), at once, after a day, after a week.
  A film being played, or one another profile saved, is never deleted by itself.
- Limits: a size for the stream cache (there today) and one for all downloads. At the limit, new
  automatic downloads wait and say why. Nothing is deleted to make room without being asked.

## Data usage

- Today, this month, all time; Wi-Fi and mobile apart. Counting starts with the version that brings
  it, and the page says since when. Reset asks first.
- By kind: films and episodes, downloads, trailers, Live TV, pictures and lists.
- By title, with its quality and what an hour of it costs.
- Phones only, a mobile limit per month: a notice at 80%. At the limit Harbor asks before it plays on
  mobile data, or picks smaller sources by itself, whichever was chosen. Off until switched on.
- Torrents count both ways: what came and what was sent.

## Privacy

Everything stays on the device: not in the account, not synced. Totals are the device's. Titles are
shown for the open profile only, so nobody sees what a profile with a PIN has watched. A child's
profile has neither page.

## How it is counted

| Way                                    | For                                       | Against                                      |
| -------------------------------------- | ----------------------------------------- | -------------------------------------------- |
| **Each part counts its own (chosen)**  | knows the title, the kind and the network | every way out has to be found                |
| The system's total for the app         | exact, little work                        | no titles or kinds; Apple gives none per app |
| Reckoned from size and minutes watched | least work                                | wrong whenever someone jumps or stops        |

The player reports what it has read, the downloads and the torrent engine what they received, the
web clients the rest. Android's own total is held against ours in tests. Sums are kept per day,
network, kind and title, and written every half minute, never from the player's own thread. Days
older than a year fold into months.

## Where

1. Mac, iPhone, Android phone and Windows: both pages. Windows has no mobile limit, like the Mac.
2. TV: Storage without the title list, Data usage without mobile. Afterwards.

## Left out

Telegram's "keep media for" per kind of chat, sent against received for everything but torrents, and
comparing with other people.
