# Privacy Policy

Effective 30 December 2026. This covers **Harbor** for the Mac, the
iPhone, Android phones, Windows and Android TV, the apps published at <https://github.com/Xhadou/Harbor>.

## The short version

- Harbor has no ads, no analytics and no tracking, and we never sell data.
- Almost everything stays on your device: your profiles, settings, watch progress and library.
- Data leaves your device only when you use a feature that needs it. Each one is listed below, with
  what is sent and who receives it.

## Who we are

These apps are maintained by the individual developer behind
<https://github.com/Xhadou/Harbor> ("we"). They are an independent fork of Harbor. They are not
made by, or endorsed by, Stremio, Trakt, Simkl, MyAnimeList, AniList, TMDB or the original Harbor
project.

## What stays on your device

- Your profiles, settings, watch progress, library marks and preferences.
- A profile's parent PIN, kept as a one-way hash rather than the PIN itself. It is a convenience
  lock for a household, not strong security.
- Sign-in tokens for the services you connect. On the Mac and the iPhone they are kept in the system's Keychain; on
  Windows, in a file that Windows encrypts for your Windows account; on the TV, in the app's private
  storage; on an Android phone, in the app's private storage, encrypted with a key kept by Android's
  Keystore.
- Videos you download.

The Android phone app keeps its data out of Android's backups and phone-to-phone transfer. It shows its
notifications itself, such as what is playing, how a download is going and reminders you asked for;
they are made on the phone, and no notification service is used.

Signing out of Harbor hides this data on the device: it stays there, but is only shown again when the
same Harbor account signs in. Another account signing in on the device doesn't see it.

Uninstalling the app removes this data from the device. On Windows, tick "Delete the application
data" in the uninstaller for that.

## What is sent, and to whom

**Services you connect.** All of them are optional. When you connect one, you sign in on that
service's own page, and Harbor never sees your password. Stremio is the exception where you type its
email and password into the app: they go to Stremio only, and are not kept. After that, Harbor reads your lists from it and, when you watch,
sends what is needed to keep it up to date: the title, the episode and how far you got.

- Stremio account: your library, add-ons and watch state. Without one, your watchlist, add-ons and
  watch state stay in Harbor: on your device, and sealed in your Harbor account as described below.
- Trakt, Simkl, MyAnimeList and AniList: your lists and what you watch.
- Others you set up in Settings, such as Nuvio.

**Harbor account and sync.** The apps need a Harbor account. It lets your profiles follow you
between a Mac, an iPhone, an Android phone, a PC and a TV. The account service is run by us on Cloudflare. It keeps:

- Your username, and a salted one-way hash of a value your device works out from your password;
  the password itself is not sent to us. An account made with an older app (before Mac 1.0.37 or
  TV 0.9.5) is sent its password one last time, when a newer app first signs in to it. Also a
  one-way hash of your recovery code, and a record of each device that is signed in.
- Your synced profiles: each profile's name, chosen picture, whether it is a kids profile, and a
  kids profile's age setting and daily limit, which we can read; and your settings and layouts,
  which we can also read. Your sign-ins to other services, library, watch history and parent PIN
  hash are sealed on your device with a key we are never given. A copy of that key is kept with
  your account, locked with your password and your recovery key, so we cannot read them. Anyone
  who took the stored data could try to guess a weak password, so use a strong one.
- Technical details any service sees: your internet address and the size and timing of requests.
  To find faults and slow answers, the service keeps a log for up to seven days: for each request,
  which kind of request it was, whether it worked and how long it took, and the technical details of
  any error. We do not write your username, your internet address or anything you sent into it.
  Failed sign-in attempts are counted for a short time to slow down guessing.

**Setting up a TV from your phone.** The TV shows a code, and the phone's camera reads it. The apps use
the camera only while that page is open; the picture is read on the phone and isn't kept or sent. What
the phone then sends (a sign-in for the TV, and the key to your synced sign-ins if the phone has it; or
your password, if you type it on our web page instead of in the app) is sealed on the phone so that only
the TV showing that code can open it. Our service passes it on without being able to read it. A code works
for ten minutes; the request, with the TV's name, is deleted once the TV has its answer, or else within
about a day.

**Public profile, status and friends (with a Harbor account).** Every Harbor account has a profile
page, and its address is the account's username, so **a username is public**: anyone can open the
page, and anyone signed in can find the username by searching (a private profile is found only by its
friends). The page can show the following,
all of which we store and can read:

- A display name, a short line about you, a longer description, a location and pronouns, if you
  fill them in, and a picture if you add one.
- Your presence (online, away, do not disturb), and the title, episode and picture of what you are
  watching now. This is kept for a few minutes after the last update and then ignored.
- Counts: titles watched, movies, episodes and hours watched; and a short list of your
  recent activity (title, picture, and when you watched or finished it).
- Your friends list and the requests sent to you, with a notification for each request.
- Collections you send to a friend. You choose the collection and the friend (only people on your
  friends list). We keep a copy of its name, description and titles (with the picture links the
  app already shows) and a notification for the friend, until they save or decline it, or for 30
  days at most. A friend who saves it gets their own copy on their device; what you change in your
  collection later does not reach them. Apart from this, your collections reach us only inside the
  sealed sync data above, which we cannot read.

In Settings you can make your profile private (only friends see it), switch your activity off, and
choose who sees your friends list: everyone, friends or only you. Friends are added by request and
need to be accepted. Your profile, status and friends are separate from the sealed data above; we
do not read your library or watch history, only what the profile page shows. Pictures on the page
are accepted only from a short list of artwork sites.

**Rules and reports.** Usernames and the text on a profile are checked against a list of words
that are not allowed. Anyone signed in can report a profile from its page. A report keeps who
sent it, which profile it is about, the reason, any note you add, and a copy of what the profile
said at that moment, so it can still be judged if the text changes. Reports are read by hand by
the person who runs Harbor. A profile can then be hidden, cleared, or renamed, or the account
deleted, and the owner is told in the app. Reports are used for nothing else. A report is
deleted automatically 30 days after it was sent if it was dealt with or dismissed, and after 90
days if nobody has looked at it. To have one removed sooner, write to <foreverwillin1@gmail.com>.

**Watch Together (optional).** Harbor's public relay, also run by us on Cloudflare, passes play,
pause, seek, chat and presence between the people in a room, which is a six-character code. It
does not store what passes through it and it does not carry video: each person streams their own
copy. The people in a room see the names and pictures you chose for it. You can use your own relay
instead.

**Catalogues, artwork and ratings.** Harbor's own service answers most questions about films and
shows: the lists on Home, what you search for, and the titles you open. It takes them from TMDB and
TheTVDB. These requests carry no account. The service sees your internet address, as every server
does, but does not write down who asked what. Cloudflare, where it runs, keeps the answers, for
some days and at most five weeks, so that the next person gets them faster; nothing is kept about
who asked. Harbor also asks
services such as Cinemeta, Metahub, TMDB, OMDb, MDBList, TVDB and Kitsu about the titles you browse,
and they see your internet address.
If you enter your own key for one of them, it is sent to that service only.

**Subtitles.** To find subtitles, Harbor asks OpenSubtitles, or Podnapisi and Gestdown when it
doesn't answer, about the title you play. They see your internet address.

**Add-ons and streaming sources you choose.** Add-ons are run by third parties. They see the
titles you open and your internet address. Debrid or similar services you configure see what you
ask them for. On the Mac and on Windows, torrents are off unless you turn them on; when they are on, other
people in the swarm can see your internet address. The TV, iPhone and Android phone apps do not use torrents.

**Trailers.** Trailers are played from YouTube, which can see your internet address.

**Games.** The Play page of a kids profile on Windows shows small games made by people on Scratch.
Opening the page loads their pictures from Scratch, and a game runs inside Scratch's own player. Scratch
(scratch.mit.edu) can see your internet address and that the page or a game was opened. Harbor sends
it nothing about the child or the profile. The other apps have no games.

**Updates.** The apps ask GitHub whether a newer release exists, so GitHub sees your internet
address.

**Reports and announcements.** If you send a bug report, our service keeps what you wrote and the
app's diagnostic details (app version, system, recent errors); the report form has no attachments,
so none are sent. Reports are deleted automatically 90 days after they are sent. If you
submit the rating prompt, the app sends its version, build and your rating, with no account or
device identifier. Those answers are deleted after 90 days too. The app also asks our service at launch for announcements, and when you open People for the
weekly people rankings (public lists built from TMDB); these requests carry no account, and the
service sees your internet address.

Each service above has its own privacy policy for what it does with data it receives.

## Children

Kids profiles are a parental control inside the app: a restricted set of titles, a daily limit
and a parent PIN to leave. Harbor does not ask a child for personal information, and a kids
profile holds only a name, a picture, an age setting and a limit. Harbor accounts and the
services you connect are meant for adults.

## Your choices

- Disconnect any service in Settings. Signing out of Harbor sets your profiles and settings aside on
  the device; they come back when the same account signs in again.
- Switch off optional features you do not want, such as torrents.
- Delete your Harbor account in the app, from the primary profile: "Delete Harbor account" is in
  Settings under Harbor account on the Mac, the iPhone, Android phones and Windows, and under Account & profiles on the TV. It asks for your
  password, and can't be undone. It removes the account, its recovery code, its signed-in devices, its synced profiles and settings, its
  profile page, status, activity and friends, collections sent or received that are still waiting,
  and reports about it. A report you sent about someone else is kept without your name until it is
  deleted as described above. The account's profiles are also removed from the device you delete it on;
  videos you downloaded stay in their folder. If the earlier React app is
  still on that Mac, it removes its copy the next time you open it. Your other devices are signed out.
  Cloudflare, which hosts the database, keeps its recent history for up to 30 days so it can be
  restored after a fault; what you deleted is gone from there too once that time is over.
  We also keep backup copies of the account database, without the list of signed-in devices, on an
  encrypted computer of ours, in case Cloudflare loses it. What you deleted is gone from those copies
  within about 60 days. If we ever have to restore one, an account deleted after that copy was made
  comes back with it. We delete again every such account we can identify, but if the database itself
  was lost we may not know about the most recent deletions. We would then say publicly which day the
  data is from, so you can delete your account again or write to us to have it done.
- If you have an older version of the app, or have lost both your password and your recovery key,
  write to <foreverwillin1@gmail.com> and give your account's name. Never send a password or a
  recovery key; we don't need them.
- Deleting a Harbor account does not touch Stremio, Trakt, Simkl, MyAnimeList, AniList or any other
  service you connected. For the data they hold, use those services.

## Changes

If this policy changes, the new version is published here with its date. The history is in the
repository.

## Contact

Anything private, including a question about your data or a request to delete it: <foreverwillin1@gmail.com>.

Anything that can be public: <https://github.com/Xhadou/Harbor/issues>.
