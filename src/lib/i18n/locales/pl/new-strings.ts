const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Wybierz, co się dzieje po naciśnięciu Odtwórz przy tytule. Wybierz źródło daje pełną kontrolę nad jakością i źródłem.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor sprawdza swoje wydania na GitHubie pod kątem nowych wersji. Nic nie jest pobierane, dopóki nie zdecydujesz, a odrzucona aktualizacja nigdy więcej nie będzie ci przypominana.",
  "Checking GitHub for a newer build.": "Sprawdzanie GitHuba pod kątem nowszej wersji.",
  "Episode information is unavailable": "Informacje o odcinku są niedostępne",
  "Use TMDB for Top Match in search": "Używaj TMDB do Najlepszego dopasowania w wyszukiwaniu",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Używaj zapisanego klucza TMDB do Najlepszego dopasowania, nawet w trybie tylko z dodatkami. Jeśli jest niedostępny lub wyłączony, użyj wyników wyszukiwania dodatku metadanych o najwyższym priorytecie.",
  "Disable built-in metadata": "Wyłącz wbudowane metadane",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Używaj zainstalowanych dodatków i skonfigurowanych dostawców. Wyłącza wbudowane metadane Harbor bez klucza oraz ich źródła zapasowe. Po zmianie tej opcji uruchom Harbor ponownie.",
  "Metadata source priority": "Priorytet źródeł metadanych",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Wybierz, które dodatki i skonfigurowani dostawcy dostarczają poszczególne sekcje. Wygrywa pierwsze źródło z wartością.",
  "Configure metadata sources": "Skonfiguruj źródła metadanych",
  "Each section falls through in order until a source provides a value.":
    "Każda sekcja przechodzi po kolei do kolejnych źródeł, aż któreś poda wartość.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Każda sekcja przechodzi po kolei do kolejnych źródeł, aż któreś poda wartość. Przeciągnij źródło lub użyj strzałek, aby zmienić kolejność.",
  "fallback order": "kolejność zapasowa",
  "No sources are available for this section.": "Brak dostępnych źródeł dla tej sekcji.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Pojawiają się tu tylko skonfigurowani dostawcy. Numeracja odcinków i sezonów pochodzi zawsze z jednego źródła naraz.",
  "Reset section": "Zresetuj sekcję",
  "Episode and Seasons": "Odcinki i sezony",
  "Search / Top Match": "Wyszukiwanie / Najlepsze dopasowanie",
  "Addon and TMDB order used by search results and Top Match.":
    "Kolejność dodatków i TMDB używana w wynikach wyszukiwania i Najlepszym dopasowaniu.",
  "Show source labels on the detail page": "Pokazuj etykiety źródeł na stronie szczegółów",
  "Useful for checking which addon or provider supplied each part.":
    "Przydatne do sprawdzenia, który dodatek lub dostawca dostarczył daną część.",
  Key: "Klucz",
  Transform: "Przekształć",
  "Controlled by disabled built-in metadata": "Kontrolowane przez wyłączone wbudowane metadane",
  "Hide watched movies": "Ukrywaj obejrzane filmy",
  "Checking watched movies...": "Sprawdzanie obejrzanych filmów...",
  "No unwatched titles available": "Brak nieobejrzanych tytułów",
  "No titles available": "Brak dostępnych tytułów",
  "Season explorer": "Przeglądarka sezonów",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Pokazuje nad listą odcinków półkę sezonów z plakatami, nazwami i opisami. Anime korzysta z usługi TVDB Harbor bez klucza. Zwykłe seriale używają twojego klucza TVDB, jeśli jest ustawiony, a w przeciwnym razie metadanych TMDB. Wyłącz, aby ukryć półkę i zatrzymać jej żądania metadanych.",
  "Previous seasons": "Poprzednie sezony",
  "More seasons": "Więcej sezonów",
  "No season synopsis available.": "Brak opisu sezonu.",
  "Hide watched titles in the featured hero": "Ukrywaj obejrzane tytuły w wyróżnionej sekcji",
  "Hide watched titles": "Ukrywaj obejrzane tytuły",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Pomijaj rekomendacje tytułów, które zostały już obejrzane. Używa tej samej historii oglądania co Ukrywaj obejrzane tytuły w wyróżnionej sekcji.",
  "Hide watched titles in More like this": "Ukrywaj obejrzane tytuły w Więcej podobnych",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Obejrzane filmy i seriale z rozpoczętym oglądaniem są pomijane w wyróżnionej sekcji i zastępowane następnym nieobejrzanym tytułem z tego samego rzędu. Używa lokalnej historii oglądania, Trakt i Simkl.",
  "Rewatching on AniList": "Ponowne oglądanie w AniList",
  "Rewatched on AniList": "Obejrzane ponownie w AniList",
  "Rewatching on MyAnimeList": "Ponowne oglądanie w MyAnimeList",
  "Rewatched on MyAnimeList": "Obejrzane ponownie w MyAnimeList",
  "Count AniList rewatches": "Zliczaj ponowne oglądania w AniList",
  "Count MyAnimeList rewatches": "Zliczaj ponowne oglądania w MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Oglądanie anime, które zostało już ukończone, oznacza je jako Oglądam ponownie i zlicza ponowne obejrzenie zamiast zerować twój postęp.",
  "Turn on Sync watch progress first.": "Najpierw włącz Synchronizuj postęp oglądania.",
  "A source couldn't be reached": "Nie udało się połączyć ze źródłem",
  "{n} sources couldn't be reached": "Nie udało się połączyć z liczbą źródeł: {n}",
  "blocked by the network policy": "zablokowane przez zasady sieciowe",
  "timed out": "przekroczono limit czasu",
  "returned an error": "zwrócono błąd",
  "couldn't be reached": "nie udało się połączyć",
  "Added · refresh for updates": "Dodano · odśwież, aby zobaczyć aktualizacje",
  "Refresh subtitle": "Odśwież napisy",
  "Translating… we'll add it when it's ready": "Tłumaczenie… dodamy je, gdy będzie gotowe",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Wysyła HDR do wyświetlacza przez macOS EDR zamiast mapować go do SDR. Wymaga wyłączonego tonemappingu HDR na SDR, wbudowanego mpv i wyświetlacza z zapasem HDR. Działa od następnego wideo. Eksperymentalne: kolory mogą wyglądać płasko, a wideo SDR po HDR może wymagać zmiany rozmiaru okna.",
  "Hide this tab": "Ukryj tę kartę",
  "Show this tab": "Pokaż tę kartę",
  "Nothing hidden.": "Nic nie jest ukryte.",
  "Edit sidebar": "Edytuj pasek boczny",
  "Show all tabs": "Pokaż wszystkie karty",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Ukryj kategorie w rekomendacjach. Karty dostosujesz osobno na pasku bocznym.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Ukrywa tytuły anime na stronie głównej, w Odkrywaj, Top 10 i katalogach. Animacje zachodnie pozostają widoczne. Aby ukryć kartę Anime, edytuj pasek boczny.",
  "Could not sync your display name. Check your connection and try again.":
    "Nie udało się zsynchronizować nazwy wyświetlanej. Sprawdź połączenie i spróbuj ponownie.",
  "Syncing display name…": "Synchronizowanie nazwy wyświetlanej…",
  "Display name saved to your Harbor account.":
    "Nazwa wyświetlana została zapisana na twoim koncie Harbor.",
  "Show ignore title button": "Pokaż przycisk ignorowania tytułu",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Wyświetla na karcie ostrzeżeń o treści przycisk, który pozwala trwale zignorować tytuł.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "To manifest dodatku Stremio. Dodaj go zamiast tego ze strony Dodatki.",
  "Skipped: {reason}": "Pominięto: {reason}",
  "Share as link": "Udostępnij jako link",
  "Back in two weeks": "Wrócimy za dwa tygodnie",
  "Never shown again": "Nigdy więcej nie będzie pokazywane",
  "Directed by {name}": "Reżyseria: {name}",
  "Click to choose": "Kliknij, aby wybrać",
  Boat: "Łódź",
  GIF: "GIF",
  Use: "Użyj",
  "Highest rated on IMDb": "Najwyżej oceniane w IMDb",
  "Prefer episode still artwork": "Preferuj kadr z odcinka",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Pokazuje na karcie kadr z odcinka ze strony szczegółów zamiast zapisanej klatki. Zapisana klatka pozostaje rezerwą, gdy kadr nie istnieje.",
  "A short note about this list": "Krótka notatka o tej liście",
  "Couldn't save the update channel. Free some storage and try again.":
    "Nie udało się zapisać kanału aktualizacji. Zwolnij trochę miejsca i spróbuj ponownie.",
  "Finish the current download or installation before changing channels.":
    "Przed zmianą kanału zakończ bieżące pobieranie lub instalację.",
  "Everything from {name}": "Wszystko od {name}",
  "Filter, sort and search the full catalogue": "Filtruj, sortuj i przeszukuj cały katalog",
  Launch: "Uruchamianie",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Uruchamiaj Harbor w wygodnym na kanapie układzie Big Picture za każdym razem, gdy aplikacja się otwiera.",
  "Animate backdrop art on Big Picture screens.": "Animuj grafiki tła na ekranach Big Picture.",
  "Press Esc to stop.": "Naciśnij Esc, aby zatrzymać.",
  "Harbor and the installer": "Harbor i instalator",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "Otwarcie Big Picture i łódź, która sama się buduje podczas instalacji Harbor.",
  "The General": "Generał",
  "Anime upscalers": "Skalowanie anime",
  "Desktop notifications": "Powiadomienia na pulpicie",
  "Get a system notification on this device when something you follow drops.":
    "Otrzymuj powiadomienie systemowe na tym urządzeniu, gdy coś, co obserwujesz, się pojawi.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Powiadomienia są zablokowane dla Harbor. Włącz je w ustawieniach systemu, a potem włącz tę opcję ponownie.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Najpierw dodaj miejsce docelowe Discord lub Telegram albo włącz powiadomienia na pulpicie. Reguły potrzebują miejsca, do którego wyślą swoje alerty.",
  "Show a system notification on this device.": "Pokaż powiadomienie systemowe na tym urządzeniu.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Najpierw włącz powiadomienia na pulpicie na karcie Miejsca docelowe.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Wiadomość testowa Harbor ({service}). Jeśli to czytasz, wszystko działa.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Połącz Discord lub Telegram albo włącz powiadomienia na pulpicie, a Harbor powiadomi cię, gdy coś, co obserwujesz, wkrótce się pojawi. Najpierw naciśnij Wyślij test, aby wysłać sobie próbkę.",
  "Show cursor": "Pokaż kursor",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Gdy wyłączone, prawy drążek nie pokazuje już kursora na ekranie. Nawigacja fokusem nadal działa.",
  "Hide after idle": "Ukryj po bezczynności",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "Kursor zanika, gdy przestajesz poruszać drążkiem. Poruszaj nim ponownie, aby go przywrócić.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Wybierz, czy ostrzeżenie o treści ma być wyświetlane w pełnych kolorach, czy w stonowanej monochromatycznej tonacji.",
  "Content advisory theme": "Motyw ostrzeżenia o treści",
  Monochrome: "Monochromatyczny",
  "#": "#",
  "%": "%",
  "1 minute": "1 minuta",
  "1 second": "1 sekunda",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. Tego dotyczy przycisk Obejrzyj zwiastun.",
  "2 minutes": "2 minuty",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. Najszybszy start, najmniej ostry obraz.",
  "90 seconds": "90 sekund",
  "A Letterboxd list you added by address.": "Lista Letterboxd dodana przez adres.",
  "A list by {owner}, {n} films.": "Lista autora {owner}, filmów: {n}.",
  "A list by {owner}.": "Lista autora {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Plik pakietu wymienia twoje obrazy wraz z nazwami i zestawami. Wskaż elementy jako pliki obok JSON, linki http albo umieść je w treści jako data URI. Najedź na zaimportowany zestaw i naciśnij Eksportuj, aby go zapisać.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Pakiet zastępuje wbudowaną grafikę odznak Harbor albo dodaje zupełnie nowe odznaki.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Wyrażenie regularne, które Harbor sprawdza względem tytułu każdego strumienia. Każdy pasujący strumień otrzymuje tę odznakę.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Krótka lista ręcznie wybranych odznak oraz pole do wklejenia dowolnego otrzymanego linku badges.json.",
  "A stream row in the play picker": "Wiersz strumienia w oknie wyboru odtwarzania",
  "API-Sports": "API-Sports",
  Acknowledgements: "Podziękowania",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Najpierw dodaj adres URL webhooka Discord na karcie Miejsca docelowe.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Najpierw dodaj token bota Telegram na karcie Miejsca docelowe.",
  "Add a rule": "Dodaj regułę",
  "Add another home server": "Dodaj kolejny serwer domowy",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Najpierw dodaj osoby w menedżerze własnego kalendarza, a potem wróć do tej reguły.",
  "Add teams": "Dodaj drużyny",
  "Add to your teams": "Dodaj do swoich drużyn",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Dodaje sekcję komentarzy na stronach filmów, seriali i odcinków. Do ich czytania nie jest potrzebne konto Trakt.",
  "Adds it to the top of your list, already switched on.":
    "Dodaje go na początek listy, od razu włączonego.",
  "Advanced: use an access token": "Zaawansowane: użyj tokenu dostępu",
  "Aggregator addons": "Dodatki agregujące",
  "All listed rules": "Wszystkie wymienione reguły",
  "Animated sidebar icons": "Animowane ikony paska bocznego",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Działa dowolny adres badges.json: surowy gist, Pastebin lub plik w repozytorium. Uszkodzony JSON zostanie naprawiony automatycznie.",
  "Attach a stream": "Załącz strumień",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Automatyczny używa mpv, gdy Harbor może go uruchomić, a w przeciwnym razie wbudowanego odtwarzacza. Wybierz jeden samodzielnie, jeśli odtwarzanie sprawia problemy.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Pakiety grafik odznak zainstalowane ze sklepu społeczności. Usuń jeden, aby przywrócić jego odznaki do domyślnych ustawień Harbor.",
  "Badges you have changed": "Odznaki, które zmieniłeś",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Przenieś do Harbor swoją listę do obejrzenia, dziennik, polubione filmy i listy z Letterboxd przez most Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Utwórz pakiet w jednym z tych narzędzi, wyeksportuj JSON, umieść go jako gist, a potem wklej poniżej surowy link.",
  "Built on": "Zbudowano na",
  "Built-in format chips first, then any of your rules that match.":
    "Najpierw wbudowane etykiety formatów, potem twoje pasujące reguły.",
  "Buttons, states, and the things that live on a card.":
    "Przyciski, stany i wszystko, co znajduje się na karcie.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Zapisane pliki strumieni i pamięć podręczna DHT zostają usunięte. Następny strumień zaczyna od zera.",
  "Came off": "Zszedł",
  "Came on": "Wszedł",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Ogranicza liczbę etykiet z ocenami na plakacie. Nadmiarowe są obcinane na końcu. Masz włączonych: {n}.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Ogranicza, co Harbor prosi {name} o wysłanie. Oryginał przesyła plik dokładnie tak, jak jest zapisany.",
  "Change the ratio while watching": "Zmień proporcje obrazu podczas oglądania",
  "Change the shortcut for {name}": "Zmień skrót dla: {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Sprawdza nazwę użytkownika w Stremboxd i włącza znalezione katalogi.",
  "Chips are off, so the row stays bare.": "Etykiety są wyłączone, więc wiersz pozostaje pusty.",
  "Choose a file": "Wybierz plik",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Wybierz, czy Odtwórz pyta cię o wybór, preferuje to urządzenie, preferuje źródła online, czy od razu przechodzi do jednego z twoich serwerów domowych.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Wybierz, które usługi zasilają wiersz Oglądaj dalej. Włącz tyle, ile chcesz, a Harbor je połączy, zachowując najnowszy postęp dla każdego tytułu. Historia tego, co oglądasz, nadal jest przesyłana do każdej połączonej usługi niezależnie od tego, co tu wybierzesz.",
  "Clear home team": "Wyczyść drużynę gospodarzy",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Wyczyszczenie tego jest zawsze bezpieczne. Nic, co pobrałeś celowo, nie zostanie usunięte.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare to pojedyncze źródło, więc przy bardzo szybkim łączu wynik może być niższy niż w teście wieloserwerowym. Zużywa do 150 MB, z 90-sekundową przerwą.",
  "Comments and reviews posted by other Trakt members.":
    "Komentarze i recenzje opublikowane przez innych członków Trakt.",
  Compatibility: "Zgodność",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Połącz biblioteki Jellyfin, Emby i Plex na tym urządzeniu. Dane logowania pozostają w natywnym magazynie sekretów. Każdy serwer ma własny harmonogram odświeżania, a tytuły z pamięci podręcznej pozostają dostępne, gdy serwer jest offline.",
  "Connected. {n} catalogs are available.": "Połączono. Dostępne katalogi: {n}.",
  "Continue Watching on Home": "Oglądaj dalej na stronie głównej",
  "Continue Watching sources": "Źródła Oglądaj dalej",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Kopiuje grafikę odznak i reguły do schowka jako JSON, gotowe do wklejenia do gista i udostępnienia.",
  "Copy JSON": "Kopiuj JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Skopiuj swoją listę do obejrzenia z Harbor do Trakt albo pobierz listę do obejrzenia z Trakt do Harbor.",
  "Could not reach that page.": "Nie udało się połączyć z tą stroną.",
  "Curated packs and link import": "Wybrane pakiety i import z linku",
  "Decide whether the genres below apply to movies or to series.":
    "Zdecyduj, czy poniższe gatunki dotyczą filmów, czy seriali.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Głębokie cienie zachowują swoje stopnie, dzięki czemu ciemne sceny pozostają czytelne.",
  "Direct media link": "Bezpośredni link do multimediów",
  "Directed by {names}": "Reżyseria: {names}",
  Display: "Wyświetlanie",
  Donate: "Wesprzyj",
  "Download folder": "Folder pobierania",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Pobrano i gotowe do użycia. Pobierz ponownie, aby uzyskać nowszą wersję od autora.",
  Draws: "Remisy",
  Drew: "Zremisował",
  Elsewhere: "Gdzie indziej",
  "Embedded player": "Wbudowany odtwarzacz",
  "Enter a full http:// or https:// address.": "Wpisz pełny adres http:// lub https://.",
  Essentials: "Podstawy",
  Estimated: "Szacowane",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Każda zmiana na tej stronie najpierw pojawia się tutaj. Grafika wybrana poniżej trafia na wiersze dokładnie takie jak ten.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Każda odznaka formatu, którą Harbor może pokazać przy strumieniach. Wybierz jedną, aby zmienić jej grafikę, ukryć ją lub ją przywrócić. Zmiany obowiązują wszędzie, gdzie pojawiają się odznaki.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Wszystkie zapisane klatki zostaną usunięte. Naciśnij ponownie, aby potwierdzić, albo poczekaj, aby anulować.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Wszystko z pamięci podręcznej zostaje usunięte. Wszystko, co otworzysz ponownie, zostanie pobrane od zera.",
  "Everything else that moves": "Wszystko inne, co się rusza",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Wszystko przesunięte do środka, więc nic cię nie zaskoczy późnym wieczorem.",
  "Export again": "Eksportuj ponownie",
  "Export failed: {error}": "Eksport nie powiódł się: {error}",
  "Export log": "Eksportuj dziennik",
  "Export pack": "Eksportuj pakiet",
  "Exporting…": "Eksportowanie…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Przyciemnij tekst, jeśli zbyt mocno wyróżnia się na jasnych scenach.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Pliki trafiają do folderu nazwanego tak jak film lub serial, zamiast luzem do folderu pobierania.",
  "Find a stream on a page": "Znajdź strumień na stronie",
  "Find streams": "Znajdź strumienie",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Dokończ konfigurację na stronie konfiguracji, a potem wklej tutaj adres URL manifestu, który ci poda.",
  "Follow a club to pin its fixtures and results":
    "Obserwuj klub, aby przypiąć jego mecze i wyniki",
  "Frosts the still image on each unwatched episode in the list.":
    "Rozmywa kadr każdego nieobejrzanego odcinka na liście.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "Tryb pełny jest aktywny, więc dziennik, aktywność znajomych i twoje oceny działają.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "Tryb pełny loguje się twoim hasłem Letterboxd, dzięki czemu działa też dziennik, aktywność znajomych i osobiste oceny. Hasło trafia tylko do Stremboxd w celu pobrania tokenu, a Harbor nigdy go nie zapisuje.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Pełny opis formatu paczek: docs/avatar-packs.md w repozytorium Harbor.",
  GB: "GB",
  GD: "RB",
  GP: "M",
  "GPU (compatibility)": "GPU (zgodność)",
  "GPU next": "GPU next",
  Graphics: "Grafika",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Grupuje Odśwież obok Wstecz na początku nagłówka okna wyboru. Wyłączone zostawia go na przeciwległym końcu, naprzeciw Wstecz.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor nie hostuje żadnych multimediów ani ich nie indeksuje. Dostępne dla ciebie źródła i dodatki to te, które sam skonfigurujesz, a ich używanie podlega prawu twojej jurysdykcji i warunkom danych usług.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor jest niezależnym klientem. Nie jest powiązany z Stremio ani żadną firmą, autorem dodatku czy właścicielem znaku towarowego wymienionym w tej aplikacji, ani przez nich popierany czy sponsorowany. Wszystkie znaki towarowe są własnością ich właścicieli.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor to darmowe oprogramowanie open source wydane na licencji MIT.",
  "Harbor library": "Biblioteka Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor otwiera 4 równoległe żądania do speed.cloudflare.com, odrzuca pierwsze 1,2 sekundy, aby wolny start TCP nie zaniżył wyniku, a następnie mierzy, aż uzyska 150 MB lub 8 sekund stabilnego transferu.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor otwiera tylko adres, który tu wkleisz, i wyświetla multimedia znalezione w źródle tej strony. Nie szuka nigdzie indziej.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor wybiera najlepszy znaleziony strumień i od razu zaczyna odtwarzanie.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor wybiera rozmiar, który twoje połączenie jest w stanie obsłużyć.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor stawia na początku strumienie, ścieżki dźwiękowe i napisy w tych językach. Zostaw puste, aby akceptować wszystko.",
  "Harbor reads your display and lands between the two.":
    "Harbor odczytuje twój wyświetlacz i wybiera wartość pośrednią.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor dopasowuje monit do długości odcinka, więc krótki odcinek nie pyta tak wcześnie. Pasek pokazuje ostatnie trzy minuty.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor przesyła historię odtwarzania do Trakt i synchronizuje twoją listę do obejrzenia.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor za każdym razem pokazuje pełną listę strumieni, abyś sam wybrał.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor próbuje HTTP, HTTPS, zwrotnych serwerów proxy i domyślnego portu dostawcy. Dane logowania są przechowywane osobno.",
  "Heads-up time": "Czas wyprzedzenia",
  "Hide email address": "Ukryj adres e-mail",
  "Hide the code editors": "Ukryj edytory kodu",
  "Hides the episode name, which often gives the twist away on its own.":
    "Ukrywa tytuł odcinka, który często sam zdradza zwrot akcji.",
  "Hides the synopsis text under each unwatched episode.":
    "Ukrywa tekst opisu pod każdym nieobejrzanym odcinkiem.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Przytrzymaj Ctrl lub Cmd i przewijaj, aby płynnie zmieniać rozmiar interfejsu Harbor. Tej opcji nie można zmienić.",
  "Home team": "Drużyna gospodarzy",
  "How big the handle sits on the timeline while you scrub.":
    "Jak duży jest uchwyt na osi czasu podczas przewijania.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Jak ciemny jest gradient za wyróżnionym tytułem na stronie głównej. 100% to klasyczny wygląd.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Z jakim wyprzedzeniem przed godziną rozpoczęcia Harbor cię powiadamia. Skanuje EPG twojej playlisty co 30 minut.",
  "How heavy the stroke around each letter is.": "Jak gruby jest kontur każdej litery.",
  "How large every poster card is drawn across Home and search.":
    "Jak duża jest każda karta plakatu na stronie głównej i w wyszukiwaniu.",
  "How large subtitles are drawn on the video, at any window size.":
    "Jak duże są napisy rysowane na wideo, przy dowolnym rozmiarze okna.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Jak długo plakat powiększa się i ustabilizowuje po przejechaniu nad nim wskaźnikiem.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Ile odcinków odtwarza się automatycznie jeden po drugim, zanim Harbor się zatrzyma i zapyta.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Jak często Harbor ponownie wczytuje indeks biblioteki z {name}. Ręcznie odświeża tylko po naciśnięciu Synchronizuj teraz.",
  "How rounded the corners of every poster card are.":
    "Jak zaokrąglone są rogi każdej karty plakatu.",
  "How solid the panel behind the text looks over the video.":
    "Jak pełny wydaje się panel za tekstem na wideo.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Jak mocno zbuforowana część wyróżnia się na tle reszty paska.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Jak przyciski są przypisane w każdym kontekście. Najpierw wymienione są symbole Xbox, potem PlayStation. Układ jest stały i nie można go zmienić.",
  "How the navigation icons behave.": "Jak zachowują się ikony nawigacji.",
  "How thick the timeline sits at the bottom of the player.":
    "Jak gruba jest oś czasu u dołu odtwarzacza.",
  Hue: "Odcień",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Jeśli strumień lub odtwarzacz wideo zachowuje się nieprawidłowo, dziennik zwykle wskazuje przyczynę.",
  "Image address": "Adres obrazu",
  "Import from a file": "Importuj z pliku",
  "Import from a link": "Importuj z linku",
  "Import or export a .json pack": "Importuj lub eksportuj pakiet .json",
  "Import pack (.json)": "Importuj pakiet (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Uwzględniaj odcinki i sezony anime, nawet gdy telewizja jest wyłączona.",
  "Include film releases from every source you turned on above.":
    "Uwzględniaj premiery filmowe ze wszystkich źródeł włączonych powyżej.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Uwzględniaj premiery seriali i nowe odcinki. Anime są liczone osobno.",
  Independence: "Niezależność",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Zachowuje widoczność napisów, gdy odtwarzacz zmniejsza się do małego pływającego okna. Wyłącz, aby je tam ukryć.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd poprosił o drugi krok. Wpisz sześciocyfrowy kod, a potem połącz się ponownie.",
  "Licence texts": "Teksty licencji",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Ta aplikacja zawiera oprogramowanie GPL, więc jest dystrybuowana na licencji GNU GPL w wersji 3 lub nowszej, bez gwarancji. Własny kod Harbor jest na licencji MIT.",
  "Source code for this version": "Kod źródłowy tej wersji",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Podnieś napisy ponad pasek letterbox lub wypalone logo.",
  "Live TV, {scope}, {minutes} min lead": "Telewizja na żywo, {scope}, wyprzedzenie {minutes} min",
  "Loaders, boats, and the bits between screens.":
    "Wskaźniki ładowania, łodzie i to, co jest między ekranami.",
  "Look any of them up before you give, or find a cause of your own.":
    "Sprawdź je wszystkie, zanim coś wpłacisz, albo znajdź własną sprawę.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Podbite niskie tony, dla masy na głośnikach, które jej nie mają.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Obniżone niskie tony, łagodniejsze dla małych głośników i sąsiadów.",
  "Manage this rule": "Zarządzaj tą regułą",
  "Match preview": "Podgląd dopasowania",
  "Match report": "Raport z meczu",
  "Measure this connection": "Zmierz to połączenie",
  Meetings: "Spotkania",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Podbite środkowe tony, aby dialogi były wyraźniej słyszalne na tle muzyki i efektów.",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "Nazwa odznaki",
  "Name or pattern": "Nazwa lub wzorzec",
  "Narrow the list below by rule name or by the pattern text.":
    "Zawęź poniższą listę według nazwy reguły lub tekstu wzorca.",
  "Navigation animations": "Animacje nawigacji",
  "Needs an API-Sports key. The free plan covers it.":
    "Wymaga klucza API-Sports. Wystarczy plan darmowy.",
  "Next match": "Następny mecz",
  "No fixtures on this day.": "Brak meczów tego dnia.",
  "No fixtures scheduled": "Brak zaplanowanych meczów",
  "No number": "Brak numeru",
  "No playable media was found in that page's source.":
    "Nie znaleziono odtwarzalnych multimediów w źródle tej strony.",
  "No prompt. The episode plays out and stops.":
    "Bez monitu. Odcinek odtwarza się do końca i zatrzymuje.",
  "No shaping. The track plays exactly as it was mixed.":
    "Bez kształtowania. Ścieżka jest odtwarzana dokładnie tak, jak została zmiksowana.",
  "No subtitle addons installed yet.": "Nie zainstalowano jeszcze żadnych dodatków z napisami.",
  "No teams available for these competitions yet.": "Brak dostępnych drużyn dla tych rozgrywek.",
  "No teams match that search.": "Żadna drużyna nie pasuje do tego wyszukiwania.",
  "None of the images in that pack could be loaded.":
    "Nie udało się wczytać żadnego obrazu z tego pakietu.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Na razie brak. Otwiera Źródła strumieniowania, gdzie instaluje się dodatki z napisami.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Nie zweryfikowano jeszcze na macOS. Wymaga renderera gpu-next, który jest niezawodny w systemie Windows.",
  "Nothing in this title to badge.": "Nic w tym tytule nie nadaje się do oznaczenia odznaką.",
  OTL: "OTL",
  "Off the row": "Poza wierszem",
  "On the pad, hold {button} to stop.": "Na padzie przytrzymaj {button}, aby zatrzymać.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Szerzej robi się tylko karta. Tekst pozostaje tego samego rozmiaru, więc większe karty oznaczają większą grafikę i mniej kart na ekranie.",
  "Opens Stremio's donation page in your browser.":
    "Otwiera w przeglądarce stronę darowizn Stremio.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Otwiera stremboxd.com, społecznościowy most, który czyta Letterboxd w imieniu Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Otwiera trzy edytory: CSS, JavaScript i nakładki HTML. Zmiany stosują się w trakcie pisania.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Opcjonalne. Wskaż plik png, webp lub svg, aby pokazać obraz zamiast tekstowej odznaki.",
  P: "M",
  PCT: "%",
  PD: "RP",
  PTS: "Pkt",
  "Page metadata": "Metadane strony",
  "Page source": "Źródło strony",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Wklej link do pliku png, webp lub svg. Harbor użyje go dla tej odznaki wszędzie, gdzie strumienie pokazują etykiety formatu.",
  "Paste from clipboard": "Wklej ze schowka",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Wklej adres dowolnej publicznej listy Letterboxd, aby dodać ją jako osobny wiersz.",
  "Paste the page address": "Wklej adres strony",
  "Pattern to match": "Wzorzec do dopasowania",
  "Peek at a title on hover": "Podgląd tytułu po najechaniu",
  "Pick a badges.json that is already saved on this computer.":
    "Wybierz plik badges.json, który jest już zapisany na tym komputerze.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Wybierz, ile chcesz. Gdy nic nie wybierzesz, liczą się wszystkie gatunki.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Wybierz limit, który twoje połączenie jest w stanie utrzymać. Strumienie wymagające więcej są niżej w rankingu, więc Harbor przestaje oferować pliki, których naprawdę nie da się odtworzyć.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Wybierz kluby, które obserwujesz, a ich następny mecz i ostatni wynik zostaną tu przypięte.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Wybierz kraje pochodzenia, które obserwujesz. Gdy nic nie wybierzesz, liczą się wszystkie kraje.",
  "Pick the services you care about. With none picked, every service counts.":
    "Wybierz usługi, na których ci zależy. Gdy nic nie wybierzesz, liczą się wszystkie usługi.",
  "Pick which corner of the poster the bookmark sits in.":
    "Wybierz, w którym rogu plakatu ma się znajdować zakładka.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Wybierz, jakich języków Harbor szuka w pierwszej kolejności, a które są zapasowe.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Wybierz, kogo ta reguła obserwuje. Gdy nikogo nie wybierzesz, liczą się wszyscy śledzeni.",
  Picked: "Wybrano",
  "Pin this competition": "Przypnij te rozgrywki",
  "Play opens the stream list so you pick the release yourself.":
    "Odtwórz otwiera listę strumieni, abyś sam wybrał wydanie.",
  "Play starts the best-ranked stream straight away.":
    "Odtwórz od razu uruchamia najwyżej oceniony strumień.",
  "Player config": "Konfiguracja odtwarzacza",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Wskaż Harbor link do hostowanego pakietu, wgraj własne obrazy albo zaimportuj plik .zip. Harbor zapisuje link, więc grafika pozostaje u jej autora.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Wysyłaj alert na kanał Discord skonfigurowany na karcie Miejsca docelowe.",
  "Prefer these sources": "Preferuj te źródła",
  "Previous match": "Poprzedni mecz",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "Tryb publiczny odczytuje twoje konto, mając tylko nazwę użytkownika. Dostajesz listę do obejrzenia, polubione filmy, popularne w tym tygodniu i Top 250, bez potrzeby podawania hasła.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Pobierz do Harbor wszystkie tytuły z listy do obejrzenia w Trakt. Wszystko, co już zapisano, pozostaje bez zmian.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Dodaje do wiersza to, co częściowo obejrzano w Simkl, oznaczone logo Simkl. Wymaga połączonego konta Simkl.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Dodaje do wiersza to, co częściowo obejrzano w Trakt, oznaczone logo Trakt. Wymaga połączonego konta Trakt.",
  "Puts a small bookmark on posters you have already saved.":
    "Umieszcza małą zakładkę na plakatach, które już zapisano.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Pokazuje na ekranie bieżące przesunięcie, gdy korygujesz synchronizację napisów klawiszem Z lub X, abyś widział, o ile je przesunięto.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Umieszcza ocenę, którą wystawiono filmowi, w rogu jego plakatu, wszędzie tam, gdzie Letterboxd ją ma.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Przejrzyj kod źródłowy, zgłoś problem albo zrób fork i wyślij poprawkę.",
  "Reading your environment details…": "Odczytywanie szczegółów środowiska…",
  "Reading {host}...": "Odczytywanie {host}...",
  "Recommended: sign in with Plex": "Zalecane: zaloguj się przez Plex",
  Red: "Czerwony",
  "Red cards": "Czerwone kartki",
  "Refresh every": "Odświeżaj co",
  "Refresh this library": "Odśwież tę bibliotekę",
  "Relay update available": "Dostępna aktualizacja przekaźnika",
  "Remove from your teams": "Usuń ze swoich drużyn",
  Renderer: "Silnik renderowania",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Renderuje mpv w oknie aplikacji, dzięki czemu odtwarzanie odbywa się w samym Harbor. Wyłącz, aby otwierać je w osobnym oknie.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Renderuje napisy pogrubioną czcionką. Wyłącz, aby użyć normalnej grubości twojej czcionki.",
  "Reset size": "Zresetuj rozmiar",
  "Resolved from {host}": "Rozwiązano z {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Zatrzymaj kursor na plakacie, aby zobaczyć ocenę, fabułę i szybkie akcje bez otwierania go. Domyślnie wyłączone.",
  Role: "Rola",
  "Rule is active": "Reguła jest aktywna",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Zestawy reguł zawierają pełny zestaw odznak z własnym dopasowaniem. Podmiany grafik zmieniają tylko obrazy wbudowanych odznak Harbor. Wszystko udostępnione jako link badges.json też importuje się tutaj.",
  "Run your own relay": "Uruchom własny przekaźnik",
  "Running version {version} of the Watch Together protocol.":
    "Działa wersja {version} protokołu Watch Together.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Działa wersja {version}. Publiczny przekaźnik Harbor aktualizuje się sam, więc nie musisz nic robić.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Działa wersja {version}. Wdróż ponownie, aby uzyskać najnowsze poprawki Watch Together. Baner w aplikacji zniknie, gdy nowa wersja będzie aktywna.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Uruchamia krótki test pobierania z Cloudflare i pokazuje tu wynik, abyś mógł wybrać limit odpowiadający twojemu rzeczywistemu łączu.",
  "SUBDL API key": "Klucz API SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL nic nie zwraca, dopóki nie zapiszesz tu klucza.",
  "Saturation and brightness": "Nasycenie i jasność",
  "Save as SVG": "Zapisz jako SVG",
  "Save the rule": "Zapisz regułę",
  "Search channels": "Szukaj kanałów",
  "Search rules": "Szukaj reguł",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "Wyszukiwanie działa bez klucza. Dodanie go pozwala Harbor samodzielnie dopasować napisy do dźwięku.",
  "See which fixes are already in review before you start on one.":
    "Zobacz, które poprawki są już w trakcie przeglądu, zanim zaczniesz pracę nad jedną z nich.",
  "Seek dot": "Punkt przewijania",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Wyślij do Trakt wszystkie tytuły z listy do obejrzenia w Harbor. Można uruchomić ponownie bez ryzyka, Trakt pomija wszystko, co już ma.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Wyślij alert przez bota Telegram skonfigurowanego na karcie Miejsca docelowe.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Wysyłany jednorazowo do Stremboxd w celu uzyskania tokenu logowania. Harbor go nie przechowuje.",
  "Set as home team": "Ustaw jako drużynę gospodarzy",
  "Shader files": "Pliki shaderów",
  "Shadow strength": "Siła cienia",
  "Shots on target": "Strzały celne",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Pokaż wiersz z anime z twojej listy planowanych w Simkl.",
  "Show a row of the anime you are part way through.":
    "Pokaż wiersz z anime, które właśnie oglądasz.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Pokaż wiersz z filmami z twojej listy planowanych w Simkl.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Pokaż wiersz z serialami z twojej listy planowanych w Simkl.",
  "Show a row of the shows you are part way through.":
    "Pokaż wiersz z serialami, które właśnie oglądasz.",
  "Show email address": "Pokaż adres e-mail",
  "Show the code editors": "Pokaż edytory kodu",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Pokazuje jaśniejsze wypełnienie dla ilości danych zbuforowanych lub pobranych z wyprzedzeniem. Ukrywa się, gdy strumień jest w pełni w pamięci podręcznej (zielona kropka).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Ikony paska bocznego odtwarzają krótką animację po najechaniu. Wyłącz, aby były zwykłymi statycznymi ikonami.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Zaloguj się, aby synchronizować bibliotekę, dodatki i historię oglądania ze Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Zaloguj się w trybie pełnym, aby używać tego katalogu.",
  "Sign out of Stremio": "Wyloguj ze Stremio",
  "Signed in": "Zalogowano",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Zalogowano jako {email}. Biblioteka, dodatki i historia oglądania synchronizują się ze Stremio.",
  "Signed in. Enter your server address below.": "Zalogowano. Wpisz poniżej adres swojego serwera.",
  Daily: "Codziennie",
  Minutes: "Minuty",
  Hours: "Godziny",
  Days: "Dni",
  Weeks: "Tygodnie",
  "Refresh interval": "Interwał odświeżania",
  "Refresh unit": "Jednostka odświeżania",
  "No collections on these servers.": "Brak kolekcji na tych serwerach.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Loguje do Letterboxd i odblokowuje dziennik, aktywność znajomych i oceny.",
  "Simkl progress": "Postęp w Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Wiersze Simkl są wyłączone, więc żaden z poniższych wierszy nie pojawia się jeszcze na stronie głównej.",
  "Simple color mode": "Prosty tryb kolorów",
  "Space in use": "Zajęte miejsce",
  Starter: "Podstawowy skład",
  "Starting soon": "Wkrótce start",
  "Still watching check-in": "Pytanie „czy nadal oglądasz?”",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Zatrzymuje synchronizację na tym urządzeniu. Twoja biblioteka pozostaje bezpieczna na koncie Stremio.",
  "Streaming catalogs need a TMDB key": "Katalogi streamingowe wymagają klucza TMDB",
  "Structured data": "Dane strukturalne",
  "Subsource API key": "Klucz API Subsource",
  "Subsource returns nothing until a key is saved here.":
    "Subsource nic nie zwraca, dopóki nie zapiszesz tu klucza.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Zamień uchwyt na naklejkę, kota, cokolwiek chcesz.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Przełącz każdą regułę aktualnie widoczną na liście. Przy aktywnym wyszukiwaniu dotyczy to tylko dopasowań.",
  "Switch relay": "Zmień przekaźnik",
  T: "R",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb i RPDB dostarczają plakaty, grafiki i oceny. Dodanie własnych darmowych kluczy sprawia, że grafika ładuje się szybciej i pełniej.",
  "Test a stream title": "Przetestuj tytuł strumienia",
  "That pack could not be imported.": "Nie udało się zaimportować tego pakietu.",
  "That page answered {status} and sent nothing back.":
    "Ta strona odpowiedziała {status} i nic nie zwróciła.",
  "That page answered {status}, so there was nothing to read.":
    "Ta strona odpowiedziała {status}, więc nie było nic do odczytania.",
  "That page sent back no readable content.": "Ta strona nie zwróciła czytelnej treści.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "The Last Stand wyemitowało ostatni odcinek, więc znika z wiersza i wraca, gdy pojawi się nowy.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "The Last Stand zostaje w wierszu z bursztynowym odliczaniem do następnego odcinka.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "Przycisk Następny pojawia się {lead} przed końcem. Pasek pokazuje ostatnie trzy minuty.",
  "The account identifier Stremio uses for your library and addon collection.":
    "Identyfikator konta, którego Stremio używa dla twojej biblioteki i kolekcji dodatków.",
  "The address of the streaming server, including its port.":
    "Adres serwera strumieniowego wraz z portem.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "Pasek sięga do {pct} procent. Wszystko za znacznikiem to wzmocnienie.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "Interfejs, który abiyyu narysował dla odtwarzacza: sterowanie, napisy, shadery i reszta.",
  "The color of the panel behind the text.": "Kolor panelu za tekstem.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Najciemniejsze stopnie zlewają się, tak jak naprawdę zachowuje się LCD.",
  "The fill color of the subtitle letters themselves.": "Kolor wypełnienia samych liter napisów.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "Wypełniona część osi czasu. Domyślnie zgodna z kolorem akcentu Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Pełny tekst każdej licencji obejmującej oprogramowanie dystrybuowane z Harbor. Wybierz dowolną pozycję, aby zapisać kopię.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "Nazwa w adresie twojego profilu, letterboxd.com/twoja-nazwa.",
  "The principal open source components Harbor is built from.":
    "Główne komponenty open source, z których zbudowany jest Harbor.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Wydanie, którego szuka Harbor. Wszystko inne na tej stronie je zawęża.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "Cień sprawia, że tytuł i przyciski pozostają czytelne. Jeśli osłabisz go za bardzo, tekst zacznie konkurować z grafiką.",
  "The sidebar set. Click any one to save the SVG.":
    "Zestaw ikon paska bocznego. Kliknij dowolną, aby zapisać SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "Mały wskaźnik na ekranie, który pojawia się, gdy podczas odtwarzania korygujesz synchronizację napisów klawiszami Z i X. Automatyczna synchronizacja znajduje się na karcie Synchronizacja.",
  "The stroke or halo drawn behind the letters.": "Obrys lub poświata rysowana za literami.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Tekst, który Harbor drukuje na odznace, na przykład REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Ta czcionka nie jest dostępna dla napisów ze stylami (ASS). Zaimportuj ją ponownie jako plik TTF lub OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "Krój pisma, którym rysowane są napisy. Dodaj własny plik TTF, OTF lub WOFF, jeśli żaden z tych nie odpowiada.",
  "The volume bar stops at 100 percent. No boost is available.":
    "Pasek głośności kończy się na 100 procentach. Wzmocnienie nie jest dostępne.",
  "Then notify": "Następnie powiadom",
  "These organisations provide their services to Harbor at no cost.":
    "Te organizacje świadczą swoje usługi dla Harbor bezpłatnie.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Te wiersze są włączone, ale ukryte na twojej stronie głównej. Wybierz Pokaż, aby przywrócić jeden z nich.",
  "This badge is hidden everywhere streams show format chips.":
    "Ta odznaka jest ukryta wszędzie tam, gdzie strumienie pokazują etykiety formatu.",
  "This badge uses art you picked instead of Harbor's default.":
    "Ta odznaka używa wybranej przez ciebie grafiki zamiast domyślnej grafiki Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Tej operacji nie można cofnąć. Trzeba by wdrożyć nowy przekaźnik.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "To usuwa te pozycje z twojej biblioteki. Ponowne odtworzenie dodaje je z powrotem.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Rozłóż własną grafikę na osi czasu zamiast zwykłego wypełnienia.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Tytuły, które częściowo obejrzano z lokalnych pobranych plików, nawet offline.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Postęp w Trakt",
  Trigger: "Wyzwalacz",
  "Turn on AniList comments first.": "Najpierw włącz komentarze AniList.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Wyłącz, aby zachować regułę, ale na razie nic nie wysyłać.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Włącz, a Harbor będzie obserwować tylko kanały telewizji na żywo oznaczone gwiazdką. Wyłączone oznacza każdy kanał z twoich playlist.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Włączenie dodaje twoje katalogi Letterboxd do strony głównej oraz panel Letterboxd na każdej stronie filmu.",
  "Type any release name here to see what Harbor would badge it with.":
    "Wpisz tutaj dowolną nazwę wydania, aby zobaczyć, jaką odznaką oznaczyłby je Harbor.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Niedostępne, dopóki Oglądaj dalej jest prywatne dla każdego profilu, ponieważ postęp w Simkl jest współdzielony przez wszystkie profile na tym koncie.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Niedostępne, dopóki Oglądaj dalej jest prywatne dla każdego profilu, ponieważ postęp w Trakt jest współdzielony przez wszystkie profile na tym koncie.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Niedostępne, dopóki Oglądaj dalej jest prywatne dla każdego profilu.",
  "Unpin this competition": "Odepnij te rozgrywki",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Do 3840 × 2160, gdy źródło to oferuje. Start trwa nieco dłużej.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Wgrane pliki pozostają na tym komputerze. Plik powinien mieć mniej niż 250 KB.",
  "Use for this fixture": "Użyj dla tego meczu",
  "Using these": "Używane",
  "Video element": "Element wideo",
  "Warming up…": "Rozgrzewanie…",
  "What the sidebar icons do when you land on them.":
    "Co robią ikony paska bocznego po najechaniu na nie.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Jak ta reguła nazywa się na twojej liście. Zostaw puste, a Harbor nazwie ją według wyzwalacza.",
  "Where Play looks first": "Gdzie Odtwórz szuka w pierwszej kolejności",
  "Where a subtitle line sits across the width of the video.":
    "Gdzie wiersz napisów znajduje się na szerokości wideo.",
  "Where badges come from": "Skąd pochodzą odznaki",
  "Yellow cards": "Żółte kartki",
  "You have not added any favourites yet": "Nie dodano jeszcze żadnych ulubionych",
  "Your AniList account": "Twoje konto AniList",
  "Your Trakt account": "Twoje konto Trakt",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "Postęp na twoim własnym koncie Harbor. Główne źródło dla prawie wszystkich.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Twoje preferencje, stan układu i małe pamięci podręczne wyszukiwań. Wyczyszczenie pamięci podręcznych zmniejsza ten rozmiar.",
  at: "o",
  icons: "ikony",
  "in 4d 6h": "za 4 d 6 godz.",
  "in {d}d": "za {d} d",
  "in {d}d {h}h": "za {d} d {h} godz.",
  "in {h}h": "za {h} godz.",
  "in {h}h {m}m": "za {h} godz. {m} min",
  "in {m}m": "za {m} min",
  "in {n}m": "za {n} min",
  "in {n}s": "za {n} s",
  "nowhere yet": "jeszcze nigdzie",
  "{count} installed. Their results are merged in with everything else.":
    "Zainstalowano: {count}. Ich wyniki są łączone ze wszystkimi pozostałymi.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "Włączone: {m} z {n}",
  "{n} badges use art you picked instead of Harbor's default.":
    "Odznaki używające wybranej przez ciebie grafiki zamiast domyślnej grafiki Harbor: {n}.",
  "{n} badges, by {name}": "Odznaki: {n}, autor: {name}",
  "{n} films.": "Filmów: {n}.",
  "{n} followed": "Obserwowane: {n}",
  "{n} found": "Znaleziono: {n}",
  "{n} images in that pack could not be loaded.":
    "Nie udało się wczytać obrazów z tego pakietu: {n}.",
  "{n} seconds": "Sekundy: {n}",
  "{n}x card width": "{n}x szerokości karty",
  "{trigger}. Sends to {channels}.": "{trigger}. Wysyła do: {channels}.",
  "Player controls in Big Picture": "Elementy sterowania odtwarzaczem w Big Picture",
  Desktop: "Komputer",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Pobiera cały torrent do pamięci podręcznej strumieni Harbor w tle podczas oglądania, nawet gdy wstrzymano, aby duże remuxy były wstępnie wczytane. Tylko P2P: debrid i inne strumienie HTTPS pozostają w pamięci i nigdy nie są zapisywane na dysku. Zużywa więcej dysku i transferu; czyszczone po zmianie lub zamknięciu.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Dobiera rozmiar pamięci podręcznej do pamięci tego komputera: około 1/16 RAM, między 256 MB a 1 GB, podzielone 75% do przodu i 25% do tyłu. Zalecane dla większości połączeń.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Maksymalna pamięć używana dla zbuforowanego wideo, do przodu i do tyłu.",
  "Capped to {size} to protect memory.": "Ograniczono do {size}, aby chronić pamięć.",
  "Sign out of Nuvio": "Wyloguj z Nuvio",
  "Sign in to Nuvio": "Zaloguj się do Nuvio",
  "Sign in to Nuvio to open your profile.": "Zaloguj się do Nuvio, aby otworzyć swój profil.",
  "Paused on PublicMetaDB": "Wstrzymano w PublicMetaDB",
  "Airing soon": "Wkrótce na antenie",
  "in {days}d {hours}h": "za {days} d {hours} godz.",
  "in {hours}h {minutes}m": "za {hours} godz. {minutes} min",
  "in {minutes}m": "za {minutes} min",
  "Browse by Country": "Przeglądaj według kraju",
  "The canon": "Kanon",
  "Layout Style": "Styl układu",
  "In {n} days": "Za {n} dni",
  "In {d}d {h}h {m}m": "Za {d} d {h} godz. {m} min",
  "In {h}h {m}m": "Za {h} godz. {m} min",
  "In {n} min": "Za {n} min",
  "My Groups": "Moje grupy",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Zatwierdź Harbor w przeglądarce, a potem wróć tutaj. Jeśli Harbor nie otworzy się automatycznie, użyj Otwórz Harbor na stronie potwierdzenia albo wklej poniżej kod.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "Oczekiwanie w przeglądarce...",
  "Sign in with Nuvio": "Zaloguj się przez Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Otwiera nuvio.tv/link w przeglądarce. Wpisz kod lub zatwierdź online.",
  "Show chapter marks on seekbar": "Pokaż znaczniki rozdziałów na pasku postępu",
  "Remove profile PIN": "Usuń PIN profilu",
  "Confirm your current PIN to remove protection.":
    "Potwierdź bieżący PIN, aby usunąć zabezpieczenie.",
  "Enter PIN to delete": "Wpisz PIN, aby usunąć",
  "Nuvio account": "Konto Nuvio",
  "Use primary addons": "Używaj dodatków głównego profilu",
  "Inherit installed addons and providers configured by the primary profile.":
    "Dziedzicz zainstalowane dodatki i dostawców skonfigurowanych przez główny profil.",
  "Use separate addons": "Używaj oddzielnych dodatków",
  "Install and configure independent addons and providers for this profile.":
    "Instaluj i konfiguruj niezależne dodatki i dostawców dla tego profilu.",
  "Pick a 4-digit PIN to lock this profile.": "Wybierz 4-cyfrowy PIN, aby zablokować ten profil.",
  "Enter the 4-digit PIN to edit this profile.": "Wpisz 4-cyfrowy PIN, aby edytować ten profil.",
  "Set up Live TV to watch these events.":
    "Skonfiguruj telewizję na żywo, aby oglądać te wydarzenia.",
  "mpv could not start": "Nie udało się uruchomić mpv",
  "Playing in your mpv": "Odtwarzanie w twoim mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor synchronizuje twój postęp podczas odtwarzania. Zamknij mpv, aby tu wrócić.",
  "Bringing your Nuvio library?": "Przenosisz bibliotekę Nuvio?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Połącz Nuvio, aby synchronizować profile, listę do obejrzenia i dodatki.",
  "Open Nuvio settings": "Otwórz ustawienia Nuvio",
  "Backdrop mosaic": "Mozaika tła",
  "Backdrop zoom": "Powiększenie tła",
  "Snapshot {date}": "Migawka z {date}",
  "Inducted {year}": "Przyjęto w {year}",
  Credits: "Twórcy",
  "Essay by {name}": "Esej autorstwa {name}",
  "Essay from the Library": "Esej z Biblioteki",
  "Showing {shown} of {total} from the last snapshot.":
    "Pokazano {shown} z {total} z ostatniej migawki.",
  "Spine {n}": "Grzbiet {n}",
  "Film Registry": "Rejestr filmów",
  "One other screen version": "Jedna inna wersja ekranowa",
  "{n} other screen versions": "Inne wersje ekranowe: {n}",
  Television: "Telewizja",
  Private: "Prywatne",
  "Remove {title} from {list} on PMDB": "Usuń {title} z {list} w PMDB",
  "Add {title} to {list} on PMDB": "Dodaj {title} do {list} w PMDB",
  "In PMDB": "W PMDB",
  "Add to PMDB": "Dodaj do PMDB",
  "No Season": "Brak sezonu",
  "One episode · Apple Podcasts": "Jeden odcinek · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "Odcinki: {n} · Apple Podcasts",
  "Based on": "Na podstawie",
  Soundtrack: "Ścieżka dźwiękowa",
  "Discussed on": "Omawiane w",
  "Cinema release": "Premiera kinowa",
  "Digital release": "Premiera cyfrowa",
  "Remove from {list} on PMDB": "Usuń z {list} w PMDB",
  "Add to {list} on PMDB": "Dodaj do {list} w PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Cyfrowa",
  "Shot on": "Nakręcono na",
  Camera: "Aparat",
  Cameras: "Aparaty",
  Lens: "Obiektyw",
  Lenses: "Obiektywy",
  "Film stock": "Taśma filmowa",
  Finish: "Wykończenie",
  "Shares crew with 1 other film": "Wspólna ekipa z 1 innym filmem",
  "Shares crew with {n} other films": "Wspólna ekipa z innymi filmami: {n}",
  "Shares crew with": "Wspólna ekipa z",
  "Three or more of the same crew": "Trzy lub więcej osób z tej samej ekipy",
  "Same source": "To samo źródło",
  "Shares {n} crew": "Wspólni twórcy: {n}",
  "Synced to Nuvio Cloud": "Zsynchronizowano z Nuvio Cloud",
  Setting: "Miejsce akcji",
  Period: "Epoka",
  "The series that carried {name} beyond its own borders":
    "Seriale, które wyniosły {name} poza własne granice",
  "The films that carried {name} beyond its own borders":
    "Filmy, które wyniosły {name} poza własne granice",
  "1 title from {name}": "1 tytuł z {name}",
  "{n} titles from {name}": "{n} tytułów z {name}",
  "The country's biggest names, ranked across their whole careers":
    "Największe nazwiska kraju, uszeregowane według całej kariery",
  "The directors from {name}, ranked across their whole careers":
    "Reżyserzy z {name}, uszeregowani według całej kariery",
  "Top ten films of {year}": "Dziesięć najlepszych filmów {year}",
  "Classic layout": "Układ klasyczny",
  "Grid layout": "Układ siatki",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Zaloguj się na swoje konto Nuvio, aby synchronizować Oglądaj dalej i historię oglądania.",
  "Back to My Groups": "Wróć do Moich grup",
  "Edit group": "Edytuj grupę",
  "Add to Home": "Dodaj do strony głównej",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Usunąć tę grupę? Oryginalne listy w MDBList i Trakt nie zostaną zmienione.",
  "Enter an MDBList or Trakt list URL.": "Wpisz adres URL listy MDBList lub Trakt.",
  "This list is already in this group.": "Ta lista jest już w tej grupie.",
  "MDBList or Trakt list URL": "Adres URL listy MDBList lub Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Dodaj listę MDBList lub Trakt, aby zacząć wypełniać tę grupę.",
  "Edit list": "Edytuj listę",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Wybierz obraz PNG, JPEG lub WebP mniejszy niż 10 MB.",
  "Could not read this image.": "Nie udało się odczytać tego obrazu.",
  "This image is too large. Choose a smaller image.": "Ten obraz jest za duży. Wybierz mniejszy.",
  "New group": "Nowa grupa",
  "Use an HTTPS image URL or upload an image.": "Użyj adresu URL obrazu HTTPS lub wgraj obraz.",
  "Group name": "Nazwa grupy",
  "Group artwork": "Grafika grupy",
  "Group artwork preview": "Podgląd grafiki grupy",
  "Leave the image empty to use the Harbor logo.": "Zostaw obraz pusty, aby użyć logo Harbor.",
  "Could not load this list.": "Nie udało się wczytać tej listy.",
  "Back to group": "Wróć do grupy",
  "This list is empty.": "Ta lista jest pusta.",
  "Added 1 new title from your folders": "Dodano 1 nowy tytuł z twoich folderów",
  "Added {n} new titles from your folders": "Dodano nowe tytuły z twoich folderów: {n}",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Utwórz grupę, wybierz jej grafikę i uporządkuj w niej listy MDBList i Trakt.",
  "{n} lists": "Listy: {n}",
  "Unavailable list": "Lista niedostępna",
  "PublicMetaDB list": "Lista PublicMetaDB",
  "Default list": "Lista domyślna",
  "Set as default": "Ustaw jako domyślną",
  "Refresh PublicMetaDB lists": "Odśwież listy PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Twoja domyślna lista PublicMetaDB jest niedostępna. Wybierz listę i ustaw ją jako domyślną.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "„Dodaj do PMDB” zapisuje na twojej liście domyślnej. Przeglądanie innej listy tego nie zmienia.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Twoje pierwsze „Dodaj do PMDB” utworzy prywatną listę do obejrzenia.",
  "This PublicMetaDB list is empty.": "Ta lista PublicMetaDB jest pusta.",
  "{n} in your Nuvio library": "W twojej bibliotece Nuvio: {n}",
  "Release to place": "Upuść, aby umieścić",
  "Born today": "Urodzeni dzisiaj",
  "Seen all {total} films": "Obejrzano wszystkie filmy ({total})",
  "Seen {n} of {total} films": "Obejrzano {n} z {total} filmów",
  Editing: "Montaż",
  "Production Design": "Scenografia",
  "Costume Design": "Kostiumy",
  "Searching streams": "Wyszukiwanie strumieni",
  "Sources unavailable": "Źródła niedostępne",
  "The service refused the request, so there was nothing for the plugin to return.":
    "Usługa odrzuciła żądanie, więc wtyczka nie miała nic do zwrócenia.",
  "No synopsis yet.": "Brak jeszcze opisu.",
  "Return to playback": "Wróć do odtwarzania",
  "You just finished": "Właśnie skończono",
  "Closing in {n}s": "Zamknięcie za {n} s",
  "Arrange the plugin tab": "Uporządkuj kartę wtyczek",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "To porządkuje stronę Wszystkie wtyczki. Pojedyncza wtyczka nadal wyświetla własne wiersze tak, jak je zgłasza.",
  "No plugin has any rows to arrange.": "Żadna wtyczka nie ma wierszy do uporządkowania.",
  "All plugins": "Wszystkie wtyczki",
  "Filter plugins...": "Filtruj wtyczki...",
  "Results for {q}": "Wyniki dla: {q}",
  "Search the plugins for a title": "Szukaj tytułu we wtyczkach",
  "No plugin has anything for that title.": "Żadna wtyczka nie ma nic dla tego tytułu.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Wszystkie wiersze są ukryte. Użyj Uporządkuj, aby przywrócić jeden z nich.",
  "No plugin catalogs yet": "Brak jeszcze katalogów wtyczek",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Zainstaluj wtyczkę oferującą własne wiersze, a pojawią się tutaj jako półki z plakatami.",
  "Manage plugins": "Zarządzaj wtyczkami",
  Anyone: "Ktokolwiek",
  Selected: "Wybrane",
  "Account Provider": "Dostawca konta",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Wybierz, która usługa strumieniowa obsługuje twoją aktywną tożsamość, profile, postęp oglądania i dodatki.",
  "Connected as {email}": "Połączono jako {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Użyj chmury Stremio. Twoja biblioteka, zainstalowane dodatki strumieniowe i oficjalna historia oglądania pozostają zsynchronizowane z kontem Stremio.",
  "Single cloud account": "Jedno konto w chmurze",
  "Stremio Addon Protocol": "Protokół dodatków Stremio",
  "Harbor local profiles": "Lokalne profile Harbor",
  "Connect Stremio": "Połącz Stremio",
  "Select Stremio": "Wybierz Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Użyj chmury Nuvio. Synchronizuj do 6 profili w chmurze, blokady PIN po stronie serwera, Oglądaj dalej osobno dla każdego profilu i odziedziczone dodatki profilu głównego.",
  "6 cloud profiles": "6 profili w chmurze",
  "Cloud PIN protection": "Ochrona PIN w chmurze",
  "Isolated continue watching": "Oddzielne Oglądaj dalej",
  "Connect Nuvio": "Połącz Nuvio",
  "Select Nuvio": "Wybierz Nuvio",
  "How Account Provider works:": "Jak działa Dostawca konta:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Wybór dostawcy przenosi twoje profile, historię oglądania i dodatki do ekosystemu tego dostawcy. Oba konta pozostają zalogowane, więc możesz w każdej chwili przełączać się między nimi bez utraty danych.",
  "Profile name is synced directly with your Nuvio account.":
    "Nazwa profilu jest synchronizowana bezpośrednio z twoim kontem Nuvio.",
  "Reset to Nuvio avatar": "Przywróć awatar Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Zaloguj się lub połącz przez nuvio.tv/link, aby synchronizować profile, listę do obejrzenia i dodatki.",
  "Connected to Nuvio": "Połączono z Nuvio",
  "Nuvio Account ID": "ID konta Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Unikalny identyfikator twojego konta w chmurze Nuvio.",
  "Stops syncing with your Nuvio account on this device.":
    "Zatrzymuje synchronizację z kontem Nuvio na tym urządzeniu.",
  "Sync with Nuvio Profile": "Synchronizuj z profilem Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Połącz ten profil Harbor ({name}) z wybranym miejscem na profil w chmurze Nuvio. Postęp oglądania i Oglądaj dalej pozostaną oddzielne dla tego profilu.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio obsługuje do 6 profili w chmurze z oddzielnym Oglądaj dalej, zsynchronizowanymi dodatkami i blokadami PIN.",
  "Connect Nuvio account": "Połącz konto Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Wybierz profil, na który chcesz się przełączyć. Możesz edytować szczegóły i ustawienia własnego profilu.",
  "Sync profiles now": "Synchronizuj profile teraz",
  "Syncing...": "Synchronizowanie...",
  "Nuvio collection": "Kolekcja Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Najpierw połącz swoje konto Nuvio. Zainstalowane dodatki są stamtąd synchronizowane.",
  "Pulled from your Nuvio account.": "Pobrano z twojego konta Nuvio.",
  "Addon collection mode": "Tryb kolekcji dodatków",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Wybierz, czy Nuvio działa z własnymi, oddzielnymi dodatkami, czy łączy się z twoją biblioteką Stremio.",
  "Maintain separate addons": "Utrzymuj oddzielne dodatki",
  Isolated: "Oddzielone",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Utrzymuj niezależną listę dodatków dla Nuvio. Dodatki Stremio pozostają oddzielne i nie przenikają na strony Nuvio ani do źródeł strumieni odtwarzania.",
  "Display combined addons": "Pokaż połączone dodatki",
  "With tags": "Z etykietami",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Pokazuj dodatki Nuvio i Stremio razem w bibliotece, z etykietami pochodzenia [Nuvio] i [Stremio] w menedżerze dodatków i źródłach strumieniowania.",
  "Privileges for secondary profiles": "Uprawnienia dla profili dodatkowych",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Domyślnie profile dodatkowe mogą dostosowywać tylko własny profil i preferencje. Możesz przyznać profilom dodatkowym uprawnienie do wykonywania poniższych czynności administracyjnych.",
  "Allow adding new profiles": "Zezwól na dodawanie nowych profili",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Wyświetla przycisk „+ Dodaj profil” w Ustawieniach i w „Kto ogląda?” dla profili dodatkowych.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Ten plik jest w OneDrive. Jeśli „Pliki na żądanie” jest włączone, plik jest symbolem zastępczym w chmurze, dopóki nie zostanie pobrany. Kliknij go z klawiszem Control w Finderze i wybierz",
  "Allow configuring the profile prompt": "Zezwól na konfigurowanie monitu o profil",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Pozwala profilom dodatkowym zmieniać, kiedy Harbor pyta, kto ogląda, i czy odtwarzany jest dźwięk profilu.",
  "Allow switching account provider": "Zezwól na zmianę dostawcy konta",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Pozwala profilom dodatkowym uzyskać dostęp do karty Dostawca konta i przełączać się między trybami Stremio i Nuvio.",
  "Allow managing Harbor account": "Zezwól na zarządzanie kontem Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Pozwala profilom dodatkowym uzyskać dostęp do karty konta Harbor, aby zobaczyć stan synchronizacji i zarządzać danymi logowania w chmurze.",
  "Allow managing Stremio & Nuvio account": "Zezwól na zarządzanie kontem Stremio i Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Pozwala profilom dodatkowym uzyskać dostęp do karty konta Stremio lub Nuvio, aby zobaczyć dane logowania, mapowanie profili, linki instalacyjne i zsynchronizowane dodatki.",
  "Allow signing out of Stremio & Nuvio from menu":
    "Zezwól na wylogowanie ze Stremio i Nuvio z menu",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Pozwala profilom dodatkowym odłączyć lub wylogować główne konto Stremio albo Nuvio z menu profilu w prawym górnym rogu.",
  "Account provider": "Dostawca konta",
  "Accessible for primary profile": "Dostępne dla profilu głównego",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Ustawienia dostawcy konta pozwalają przełączać się między Stremio i Nuvio. Ta czynność jest ograniczona do profilu głównego.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Zarządzanie głównym kontem Harbor w chmurze jest ograniczone do profilu głównego.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Dane logowania do konta Nuvio, mapowanie miejsc na profile i dodatki w chmurze są ograniczone do profilu głównego.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Dane logowania do konta Stremio, linki instalacyjne i zsynchronizowane dodatki są ograniczone do profilu głównego.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Aby uzyskać dostęp do administracyjnych ustawień konta, przełącz się na profil główny albo poproś profil główny o włączenie uprawnień w Ustawienia > Profile > Uprawnienia dla profili dodatkowych.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Połącz konto Nuvio, aby synchronizować postęp oglądania, miejsca na profile i dodatki.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor pobiera dodatki skonfigurowane w twoim profilu Nuvio.",
  "Smoothed frame rate": "Wygładzona liczba klatek",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Podwojenie jest najczystsze: film 24 kl./s staje się dokładnie 48, więc każda klatka jest równomiernie rozmieszczona. Stałe 60 dzieli 24 nierówno i jest zwykłą przyczyną migotania lub poszarpanego ruchu.",
  "Turn on SVP above to choose the frame rate.": "Włącz SVP powyżej, aby wybrać liczbę klatek.",
  "48 fps": "48 kl./s",
  "60 fps": "60 kl./s",
  "Match display": "Dopasuj do wyświetlacza",
  "Autoplay trailer resolution": "Rozdzielczość automatycznie odtwarzanych zwiastunów",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Rozdzielczość zwiastunów odtwarzanych automatycznie na stronie głównej i stronach szczegółów. Wyższe rozdzielczości mogą dłużej się uruchamiać.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Preferowany język tytułów anime wyświetlanych na kartach, w oknie wyboru i w twojej obecności na Discordzie.",
  "Nuvio library": "Biblioteka Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "Postęp na twoim własnym koncie Nuvio. Główne źródło dla prawie wszystkich.",
  "PublicMetaDB progress": "Postęp w PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Dodaje do wiersza to, co częściowo obejrzano w PublicMetaDB, oznaczone logo PublicMetaDB. Wymaga połączonego konta PublicMetaDB.",
  "Keep folders up to date": "Aktualizuj foldery",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Sprawdza foldery już obecne w bibliotece przy jej otwarciu i dodaje wszystko, co nowe. Tytuły, które już masz, pozostają bez zmian, także te poprawione przez Rozpoznaj.",
  "mpv window": "Okno mpv",
  "External player": "Odtwarzacz zewnętrzny",
  "Play in my own mpv": "Odtwarzaj w moim mpv",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Otwiera wideo w zainstalowanym mpv z twoim mpv.conf, skryptami i skrótami. Harbor go śledzi, aby zapisywać postęp i oznaczać odcinki jako obejrzane.",
  "mpv location": "Lokalizacja mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "Program mpv do otwarcia. Zostaw puste, aby użyć mpv ze zmiennej PATH.",
  "mpv options": "Opcje mpv",
  "Extra command line options passed to mpv. Optional.":
    "Dodatkowe opcje wiersza poleceń przekazywane do mpv. Opcjonalne.",
  "Picture in picture": "Obraz w obrazie",
  "Picture in picture style": "Styl obrazu w obrazie",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "Zmiana rozmiaru zmniejsza samo okno Harbor, więc aplikacja zmniejsza się razem z nim. Odłączone przenosi wideo do osobnego pływającego okna i zwraca ci Harbor, abyś mógł dalej przeglądać podczas odtwarzania.",
  Resize: "Zmiana rozmiaru",
  Detached: "Odłączone",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor nie mógł uruchomić środowiska wymaganego przez rozszerzenia Android. Zainstaluj Harbor ponownie albo zainstaluj Java 17 lub nowszą, a potem spróbuj ponownie.",
  "Plugins are disabled for this installation.": "Wtyczki są wyłączone dla tej instalacji.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "To nie wygląda na repozytorium wtyczek. Harbor odczytuje własne manifesty wtyczek, manifesty skryptów dostawców i repozytoria rozszerzeń Android.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "To link aplikacji, a nie adres internetowy. Otwórz repozytorium w przeglądarce i wklej link https do jego pliku JSON.",
  "This kind of extension can only be installed in the desktop app.":
    "Ten rodzaj rozszerzenia można zainstalować tylko w aplikacji na komputer.",
  "Could not install: {error}": "Nie udało się zainstalować: {error}",
  "Stopped after {n} failures.": "Zatrzymano po {n} niepowodzeniach.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Wtyczki szukają strumieni na stronach nieznanych Harbor. Wszystko tutaj zostało zainstalowane przez ciebie z repozytoriów, które wybrałeś.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Wstrzymaj lub wznów wszystkie wtyczki naraz, niczego nie usuwając. Przełącznik poniżej decyduje, gdzie są odpytywane.",
  "Use plugins outside the Plugins page": "Używaj wtyczek poza stroną Wtyczki",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Pozwól, aby rozszerzenia Android, które tworzą własne wiersze, były odpytywane także ze strony głównej, Odkrywaj, Katalogów, wyszukiwania i przycisku Odtwórz. Wtyczka bez własnych wierszy nie ma innego miejsca, w którym można ją znaleźć, więc jest odpytywana w każdym przypadku.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Pozwól, aby automatyczne pobieranie i wstępne wczytywanie następnego odcinka też odpytywały wtyczki. Wyłączone trzyma wtyczki z dala od pracy w tle.",
  "Show languages on plugin posters": "Pokazuj języki na plakatach wtyczek",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Niektóre wtyczki nazywają pozycję wszystkim, co zawiera, więc języki są w tytule. Harbor odczytuje je z powrotem i oznacza plakat odznaką. Pokazywane tylko wtedy, gdy wtyczka je udostępnia.",
  "Show quality on plugin posters": "Pokazuj jakość na plakatach wtyczek",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Oznacz odznaką rozdzielczości wymienione w pozycji wtyczki, od najlepszej, i policz pozostałe. Pokazywane tylko wtedy, gdy wtyczka je udostępnia.",
  "Refresh all": "Odśwież wszystko",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Uruchamia każdą wtyczkę, którą Harbor wyłączył. Ta, która odpowie, wraca; pozostałe zostają wstrzymane.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Wklej link do manifestu repozytorium, któremu ufasz. Harbor odczytuje własne repozytoria wtyczek, repozytoria skryptów dostawców i repozytoria rozszerzeń Android w niezmienionej postaci i nic nie instaluje, dopóki nie zdecydujesz.",
  "Reopen playing broadcasts after changing this setting.":
    "Otwórz ponownie odtwarzane transmisje po zmianie tego ustawienia.",
  "Please enter your PublicMetaDB API key": "Wpisz swój klucz API PublicMetaDB",
  "Invalid API key or unable to reach PublicMetaDB":
    "Nieprawidłowy klucz API lub nie można połączyć się z PublicMetaDB",
  "Connection failed. Check your network or API key":
    "Połączenie nie powiodło się. Sprawdź sieć lub klucz API",
  "Connection verified": "Połączenie zweryfikowano",
  "Connection failed": "Połączenie nie powiodło się",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Śledź historię oglądania i synchronizuj punkty wznowienia odtwarzania z PublicMetaDB. Wygeneruj klucz API w ustawieniach profilu PublicMetaDB, aby się połączyć.",
  "Username (optional)": "Nazwa użytkownika (opcjonalnie)",
  "e.g. username": "np. nazwa_użytkownika",
  "API Key": "Klucz API",
  "Hide key": "Ukryj klucz",
  "Show key": "Pokaż klucz",
  "Connect PublicMetaDB": "Połącz PublicMetaDB",
  "Get an API key": "Uzyskaj klucz API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor będzie przesyłać postęp odtwarzania i synchronizować historię oglądania z PublicMetaDB.",
  "Tracking & Scrobble": "Śledzenie i przesyłanie historii",
  "Scrobble playback progress": "Przesyłaj postęp odtwarzania",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Automatycznie zapisuj punkty wznowienia i oznaczaj ukończone pozycje w PublicMetaDB podczas oglądania.",
  "Show in Continue Watching": "Pokazuj w Oglądaj dalej",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Uwzględniaj punkty wznowienia z PublicMetaDB w wierszu Oglądaj dalej na stronie głównej Harbor.",
  "Account & Connection": "Konto i połączenie",
  "PublicMetaDB username": "Nazwa użytkownika PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Profil połączony z publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Ustaw nazwę użytkownika, aby połączyć bezpośrednio z publicznym profilem.",
  "Set username": "Ustaw nazwę użytkownika",
  "Verify connection": "Zweryfikuj połączenie",
  "Test that your stored API key is still valid and reachable.":
    "Sprawdź, czy zapisany klucz API jest nadal ważny i osiągalny.",
  "Testing...": "Testowanie...",
  "Test Connection": "Przetestuj połączenie",
  "Disconnect PublicMetaDB?": "Rozłączyć PublicMetaDB?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "Przesyłanie postępu odtwarzania i synchronizacja punktów wznowienia z PublicMetaDB zostaną zatrzymane dla tego profilu.",
  "Choose trailer playback quality.": "Wybierz jakość odtwarzania zwiastunów.",
  Seconds: "Sekundy",
  sec: "s",
  "More like this at the end": "Więcej podobnych na końcu",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Pokazuj rekomendacje po zakończeniu filmu, finału serialu lub filmu anime. Na końcu karta wypełnia ekran; przed końcem film zmniejsza się do rogu i nadal odtwarza się za nią.",
  "Custom lead time": "Własny czas wyprzedzenia",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Wpisz dokładny czas do 30 minut. Same minuty liczą się jako 00 sekund; same sekundy liczą się jako 0 minut.",
  Countdown: "Odliczanie",
  "Act automatically if nothing is chosen before time runs out.":
    "Działaj automatycznie, jeśli nic nie zostanie wybrane przed upływem czasu.",
  "Countdown length": "Długość odliczania",
  "How long Harbor waits before acting on the countdown.":
    "Jak długo Harbor czeka, zanim zadziała po odliczaniu.",
  "{n}s": "{n} s",
  "When the countdown ends": "Gdy odliczanie się skończy",
  "Close the player, or start whichever recommendation is focused.":
    "Zamknij odtwarzacz albo uruchom zaznaczoną rekomendację.",
  "Play focused": "Odtwórz zaznaczone",
  "Episode and season metadata": "Metadane odcinków i sezonów",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Zapisane w pamięci podręcznej listy odcinków, szczegóły sezonów i odwołania do grafik. Odbudowuje się podczas przeglądania.",
  "{n} entries": "Wpisy: {n}",
  "{n} cache hits": "Trafienia w pamięci podręcznej: {n}",
  "{n} cache misses": "Chybienia w pamięci podręcznej: {n}",
  "Poster thumbnails": "Miniatury plakatów",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Miniatury odcinków i plakaty, przechowywane do 30 dni w limicie 2 GB. Odbudowuje się podczas przeglądania.",
  "{size} across {n} files": "{size} w {n} plikach",
  "How often Harbor re-reads this library automatically.":
    "Jak często Harbor automatycznie ponownie odczytuje tę bibliotekę.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Jeśli chcesz coś wysłać, wyślij do Stremio powyżej albo do jednej z organizacji charytatywnych poniżej. Wszystkie wykorzystają to z większym pożytkiem.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Wesprzyj Stremio albo dowolną organizację charytatywną poniżej, a odznaka trafi na twój profil.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.": "Tymczasowe ustawienia sezonowe dla Spooktober.",
  "Spooktober banner": "Baner Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Ukryj baner, zostaw go małym w prawym górnym rogu sekcji głównej albo pokaż pełny baner pod nią.",
  "Small - Top Right": "Mały - prawy górny róg",
  "Below hero": "Pod sekcją główną",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Zmieniaj niezależnie rozmiar nagłówków wierszy, tytułów pod kartami plakatów i tytułu odtwarzacza. Możesz też zacząć tytuł odtwarzacza od nazwy serialu zamiast odcinka.",
  "Card title size": "Rozmiar tytułu karty",
  "Movie and TV show titles beneath poster cards.": "Tytuły filmów i seriali pod kartami plakatów.",
  "Card title preview": "Podgląd tytułu karty",
  "The Lord of the Rings: The Fellowship of the Ring": "Władca Pierścieni: Drużyna Pierścienia",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Najpierw zaloguj się do Nuvio, aby Harbor wiedział, którą listę do obejrzenia synchronizować.",
  "Prize pool": "Pula nagród",
  "Match list only; bracket structure is not available for this title.":
    "Tylko lista meczów; struktura drabinki jest niedostępna dla tego tytułu.",
  "Race time": "Czas wyścigu",
  "Average speed (mph)": "Średnia prędkość (mph)",
  Leader: "Lider",
  "Full score": "Pełny wynik",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Usunięto na tym urządzeniu. Nie udało się wyczyścić części postępu odtwarzania dostawców.",
  "Also clear provider playback progress": "Wyczyść także postęp odtwarzania dostawców",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Gdy odrzucisz kartę Oglądaj dalej, usuń też zapisaną pozycję odtwarzania u każdego połączonego dostawcy. Historia oglądania, oceny i statusy listy do obejrzenia nie zmieniają się.",
  "Search audio language": "Szukaj języka dźwięku",
  "No audio track in that language.": "Brak ścieżki dźwiękowej w tym języku.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Brak źródła przewodnika dla tej playlisty. Dodaj adres URL EPG, aby zobaczyć programy.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Przewodnik niedostępny. Sprawdź źródło EPG lub odśwież playlistę.",
  "Move subtitles above player controls": "Przesuń napisy nad elementy sterowania odtwarzaczem",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Podnosi napisy, gdy widoczne są elementy sterowania odtwarzaczem, aby ich nie zasłaniały. Napisy, które już umieszczono wyżej, pozostają na miejscu.",
  "Seekr · preview thumbnails": "Seekr · miniatury podglądu",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Opcjonalne. Wklej własny darmowy klucz API Seekr, aby najpierw pokazywać miniatury podglądu Seekr, a gdy Seekr nie ma dopasowania, użyć lokalnego trickplay FFmpeg. Zostaw puste, aby używać tylko lokalnych podglądów.",
  "Get a key at seekr.tv": "Uzyskaj klucz na seekr.tv",
  "Seekr preview thumbnails": "Miniatury podglądu Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "„{title}” zostanie usunięte z Oglądaj dalej i oznaczone jako Porzucone w połączonych trackerach, które to obsługują.",
  "Allow playing unreleased episodes": "Zezwól na odtwarzanie jeszcze niewydanych odcinków",
  "Also remove hardcoded styling": "Usuń też zakodowany na stałe styl",
  "Auto pre-download next episode": "Automatycznie pobieraj następny odcinek",
  "Automatic (audio track)": "Automatycznie (ścieżka dźwiękowa)",
  "Automatic (Silero → Moonshine)": "Automatycznie (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Automatyczne pobieranie następnego odcinka wyłączone",
  "Automatic next-episode downloads turned on":
    "Automatyczne pobieranie następnego odcinka włączone",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "Automatycznie używa najpierw Silero, a w razie potrzeby Moonshine. Moonshine bezpośrednio pomija dopasowanie czasowe Silero w testach Synchronizuj z odtwarzania.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "Automatycznie używa aktualnie wybranej ścieżki dźwiękowej. Nigdy nie zgaduje na podstawie napisów ani nie pobiera modelu bez zgody. Zmień to, jeśli ścieżka dźwiękowa ma błędne metadane języka.",
  "Award badge": "Odznaka nagrody",
  "Award display mode": "Tryb wyświetlania nagród",
  "Award tabs": "Karty nagród",
  "Cached pages": "Strony w pamięci podręcznej",
  "Catalogs only": "Tylko katalogi",
  "Checking Moonshine…": "Sprawdzanie Moonshine…",
  "Checking speech model…": "Sprawdzanie modelu mowy…",
  "Choose external subtitle for Auto sync":
    "Wybierz zewnętrzne napisy do automatycznej synchronizacji",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Wybierz, jak wygrane nagrody pojawiają się na kartach. Karty nagród w telewizji są zawsze pokazywane u góry.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Wybierz, jak wygrane nagrody pojawiają się na kartach. Poniżej możesz ustawić położenie kart nagród.",
  "Connecting to model server…": "Łączenie z serwerem modelu…",
  "Could not find a source for the next episode.": "Nie znaleziono źródła następnego odcinka.",
  "Could not prepare the next-episode download.":
    "Nie udało się przygotować pobierania następnego odcinka.",
  "Could not start the next-episode download.":
    "Nie udało się rozpocząć pobierania następnego odcinka.",
  "Couldn't prepare this download. Try another source.":
    "Nie udało się przygotować tego pobierania. Spróbuj innego źródła.",
  "Couldn't start this download. Try another source.":
    "Nie udało się rozpocząć tego pobierania. Spróbuj innego źródła.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Utwórz tutaj sekcje, a potem wybierz sekcję strony głównej podczas edycji grupy. Użyj Dostosuj stronę główną, aby uporządkować wiersze.",
  "Done selecting": "Zakończono wybieranie",
  "Download {language} model": "Pobierz model {language}",
  "Download a Moonshine language model?": "Pobrać model językowy Moonshine?",
  "Download completed": "Pobieranie zakończone",
  "Download language model": "Pobierz model językowy",
  "Download model": "Pobierz model",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Pobieraj tylko wybrane języki. Modele pozostają zainstalowane między sesjami odtwarzania; zmiana języka nie uruchamia pobierania. Silero działa bez modeli Moonshine.",
  "Download preparation timed out. Choose another source.":
    "Przygotowanie pobierania przekroczyło limit czasu. Wybierz inne źródło.",
  "Download queued · {pct}%": "Pobieranie w kolejce · {pct}%",
  "Downloading model": "Pobieranie modelu",
  "Drop show": "Porzuć serial",
  "Drop show?": "Porzucić serial?",
  "Dropped {title}": "Porzucono {title}",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "Wbudowane napisy zmieniają rozmiar między tytułami albo pokazują puste kwadraty? Wybierz Użyj mojego stylu. Jeśli tekst nadal zachowuje własną czcionkę lub kolory, włącz Usuń też zakodowany na stałe styl. W przypadku kwadratów wybierz też arabski w Czcionka.",
  "Estimated timing applied": "Zastosowano szacowaną synchronizację",
  "Failed to transfer primary profile.": "Nie udało się przenieść profilu głównego.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Nie udało się przenieść profilu głównego. Sprawdź dane logowania i spróbuj ponownie.",
  Fast: "Szybko",
  Feed: "Kanał",
  "Find external subtitles for Auto sync":
    "Znajdź zewnętrzne napisy do automatycznej synchronizacji",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Wymuś swój rozmiar, czcionkę i kolor w napisach ze stylami, aby każdy plik wyglądał spójnie. Najlepsze dla arabskiego lub napisów pokazujących kwadraty.",
  "Hide advanced": "Ukryj zaawansowane",
  "Hide group title on Home": "Ukryj tytuł grupy na stronie głównej",
  "Home section": "Sekcja strony głównej",
  "Home sections": "Sekcje strony głównej",
  "Install Moonshine test runtime": "Zainstaluj środowisko testowe Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Zainstalowano lokalnie. Model jest używany przy trudnych próbach synchronizacji napisów.",
  "Installed size": "Zainstalowany rozmiar",
  "Keep the file's look": "Zachowaj wygląd pliku",
  "Language model installed": "Model językowy zainstalowany",
  "Language model not installed": "Model językowy niezainstalowany",
  "Language model to manage": "Model językowy do zarządzania",
  "Listening to playback": "Nasłuchiwanie odtwarzania",
  "Manage Moonshine models": "Zarządzaj modelami Moonshine",
  "Manually stopped for this episode": "Zatrzymano ręcznie dla tego odcinka",
  "Match my size": "Dopasuj do mojego rozmiaru",
  "Matched embedded subtitles": "Dopasowano wbudowane napisy",
  "Matching source": "Pasujące źródło",
  "Moonshine direct (testing)": "Moonshine bezpośrednio (test)",
  "Moonshine language": "Język Moonshine",
  "Moonshine language selection": "Wybór języka Moonshine",
  "Moonshine operation failed": "Operacja Moonshine nie powiodła się",
  "Moonshine's manual language override is set to":
    "Ręczne wymuszenie języka w Moonshine jest ustawione na",
  "New Home section": "Nowa sekcja strony głównej",
  "Next episode downloaded": "Pobrano następny odcinek",
  "Next episode: no matching source found": "Następny odcinek: nie znaleziono pasującego źródła",
  "No award": "Bez nagrody",
  "No downloadable next-episode source is available.":
    "Brak źródła do pobrania dla następnego odcinka.",
  "No matching release found for the next episode.":
    "Nie znaleziono pasującego wydania następnego odcinka.",
  "No matching source": "Brak pasującego źródła",
  "Not available while only the font changes.": "Niedostępne, gdy zmienia się tylko czcionka.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Domyślnie włączone: Oglądaj dalej pozwala odtworzyć następny odcinek, nawet gdy data jego premiery jest jeszcze w przyszłości. Wyłącz, aby zablokować Odtwórz do czasu emisji. Odliczanie i etykieta Wkrótce pozostają widoczne w obu przypadkach.",
  "On still-airing series": "W emitowanych serialach",
  "On the TV": "Na telewizorze",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Opcjonalne jednorazowe pobranie. Rozpoznawanie mowy działa na twoim urządzeniu; model jest zachowywany między aktualizacjami aplikacji.",
  "Pre-download notifications": "Powiadomienia o wstępnym pobieraniu",
  "Pre-download skipped to protect the currently playing torrent.":
    "Pominięto wstępne pobieranie, aby chronić aktualnie odtwarzany torrent.",
  "Pre-downloading {episode}": "Wstępne pobieranie: {episode}",
  "Preparing in the background": "Przygotowywanie w tle",
  "Primary profile PIN": "PIN profilu głównego",
  "Processing Moonshine request…": "Przetwarzanie żądania Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB oznaczy ten serial jako Porzucony, usunie go z twojej listy do obejrzenia PMDB, jeśli tam jest, i wyczyści zapisany postęp wznowienia. Historia obejrzanych odcinków zostaje zachowana.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "Napisy referencyjne sugerują przesunięcie, ale weryfikacja z dźwiękiem wideo była niedostępna. Potwierdź synchronizację przed jej zachowaniem.",
  "Remove model": "Usuń model",
  "Remove section": "Usuń sekcję",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Usuwa znaczniki, które napisy wymuszają w każdym wierszu, takie jak własna czcionka lub kolory. Potrzebne, gdy Użyj mojego stylu nie zmienia tekstu. Psuje napisy w kadrze i karaoke.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Usunięcie sekcji przenosi jej grupy z powrotem do Moich grup. Twoje grupy i listy zostają zachowane.",
  "Searching in the background": "Wyszukiwanie w tle",
  "Section name": "Nazwa sekcji",
  "Select best available source automatically": "Wybieraj automatycznie najlepsze dostępne źródło",
  "Select downloads for {title}": "Wybierz pobrania dla {title}",
  "Select multiple": "Wybierz kilka",
  "Selected downloads": "Wybrane pobrania",
  "Show in": "Pokaż w",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Pokazuj Więcej podobnych po ostatnim wyemitowanym odcinku, nawet gdy wymieniono przyszłe odcinki. Nadal nie pojawi się przed ostatnim wyemitowanym odcinkiem.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Pokazuj logo filmu lub serialu zamiast nazwy u góry odtwarzacza, gdy dostępna jest grafika.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero może nadal synchronizować bez niego. Ten model zostanie pobrany tylko za twoją zgodą. Jeśli język dźwięku jest błędny, zmień wymuszenie Moonshine w Ustawieniach.",
  "Speech engine": "Silnik mowy",
  "Speech engine (testing)": "Silnik mowy (test)",
  "Speech model operation failed": "Operacja modelu mowy nie powiodła się",
  "Sync from playback": "Synchronizuj z odtwarzania",
  "Target profile PIN": "PIN profilu docelowego",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "Środowisko eksperymentalne wymaga Pythona 3. Dołączanie natywnego środowiska nie jest jeszcze dostępne w tej wersji.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Etykiety Nowość, W kinach, Powtórka. Wyłącz, aby uzyskać bardziej przejrzystą siatkę. Etykiety ocen są osobno, poniżej.",
  "The next-episode source is not downloadable.":
    "Źródło następnego odcinka nie nadaje się do pobrania.",
  "The selected audio track is labeled": "Wybrana ścieżka dźwiękowa jest oznaczona jako",
  "The show could not be dropped.": "Nie udało się porzucić serialu.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "To oszacowanie pasuje do napisów wbudowanych w wideo. One również mogą być przesunięte względem mowy.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "To przesunięcie zmierzono względem wbudowanych dialogów w pobliżu bieżącej sceny. Zastosowanie go przesuwa całą ścieżkę napisów; inne sceny mogą nadal wymagać innej synchronizacji.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "To źródło otwiera stronę internetową i nie może zostać pobrane. Wybierz inne źródło.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Ten torrent jest już odtwarzany. Wybierz inne źródło, aby nie przerywać odtwarzania.",
  "to a template to switch between landscape and poster.":
    "do szablonu, aby przełączać się między poziomym a plakatem.",
  "Toggle off and on to retry": "Wyłącz i włącz, aby spróbować ponownie",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Transkrybuje krótkie próbki mowy na twoim urządzeniu, aby zsynchronizować trudne napisy. Harbor używa zainstalowanego modelu pasującego do twojej ścieżki dźwiękowej i pyta przed pobraniem brakującego.",
  "Transferring...": "Przenoszenie...",
  "Turn off pre-download notifications": "Wyłącz powiadomienia o wstępnym pobieraniu",
  "Turn on pre-download notifications": "Włącz powiadomienia o wstępnym pobieraniu",
  "TV cards use 16:9 art when the service supports it; add":
    "Karty telewizyjne używają grafiki 16:9, gdy usługa ją obsługuje; dodaj",
  "Use same release as current playback": "Użyj tego samego wydania co bieżące odtwarzanie",
  "Use title artwork in the player": "Używaj grafiki tytułu w odtwarzaczu",
  "Using remembered online source": "Używanie zapamiętanego źródła online",
  "Video type": "Typ wideo",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Gdy języki się różnią, Harbor może użyć napisów z tego samego wydania jako odniesienia czasowego. Przy włączonym rozpoznawaniu mowy i zainstalowanym modelu Automatyczna synchronizacja oraz Synchronizuj z odtwarzania mogą też porównywać mowę i pauzy, aby zaproponować przesunięcie do sprawdzenia.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper nie jest dołączony do tej wersji. Zainstaluj wersję Harbor dla Windows z obsługą Whisper.",
  "Whisper model download progress": "Postęp pobierania modelu Whisper",
  "Whisper Tiny speech model": "Model mowy Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Możesz dodać do {count} katalogów. Najpierw usuń jeden.",
  "Sync watch progress with AniList": "Synchronizuj postęp oglądania z AniList",
  "Sync watch progress with MyAnimeList": "Synchronizuj postęp oglądania z MyAnimeList",
  "Offset badge position": "Położenie odznaki przesunięcia",
  "Offset badge size": "Rozmiar odznaki przesunięcia",
  "Sync badge position": "Położenie odznaki synchronizacji",
  "Your library is empty": "Twoja biblioteka jest pusta",
  "Titles you save show up here. What you have watched is under History.":
    "Zapisane tytuły pojawiają się tutaj. To, co obejrzano, znajdziesz w Historii.",
  "End of film": "Koniec filmu",
  "The filled part of the timeline. White unless you pick a color.":
    "Wypełniona część osi czasu. Biała, dopóki nie wybierzesz koloru.",
  "Default (white)": "Domyślny (biały)",
  "Image subtitles": "Napisy obrazkowe",
  "Drawn as pictures: only their position and size can be changed.":
    "Rysowane jako obrazy: można zmienić tylko ich położenie i rozmiar.",
  "Picture and aspect ratio": "Obraz i proporcje",
  "Anime4K and shaders": "Anime4K i shadery",
  "Unknown quality": "Nieznana jakość",
  "Signed in as {name}.": "Zalogowano jako {name}.",
  "Not signed in. You can sign in from Settings.":
    "Nie zalogowano. Możesz zalogować się w Ustawieniach.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Brak jeszcze źródła strumieniowania. Harbor poprosi o nie przy pierwszym naciśnięciu Odtwórz.",
  "One streaming source is ready.": "Jedno źródło strumieniowania jest gotowe.",
  "{n} streaming sources are ready.": "Gotowe źródła strumieniowania: {n}.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Języki napisów, usługi strumieniowe i klucz TMDB znajdziesz w Ustawieniach.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Dla menu i etykiet Harbor. Możesz to zmienić w Ustawieniach.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Zabiera ze sobą bibliotekę, Oglądaj dalej i dodatki. Możesz to pominąć i zalogować się później w Ustawieniach.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name} dodano, ale nie znajduje strumieni. Dodaj taki, który je znajduje.",
  "Add a streaming source": "Dodaj źródło strumieniowania",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor wyświetla filmy i seriale, ale nie przechowuje wideo. Źródło strumieniowania to dodatek, który je znajduje.",
  "These are ready:": "Gotowe są:",
  "You need one to play {title}.": "Potrzebujesz jednego, aby odtworzyć {title}.",
  "You need one to play anything.": "Potrzebujesz jednego, aby cokolwiek odtworzyć.",
  "Looking for your addons…": "Szukanie twoich dodatków…",
  "Addon link": "Link do dodatku",
  "Adding…": "Dodawanie…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Twoje konto Stremio nie ma jeszcze źródła strumieniowania. Wklej link ze strony dodatku; działa też link stremio://.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Wklej link ze strony dodatku; działa też link stremio://.",
  "Customize pages": "Dostosuj strony",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Zmieniaj kolejność, ukrywaj i zmieniaj nazwy wierszy na stronie. Strona otwiera się gotowa do edycji; po skończeniu wybierz Zakończ edycję.",
  "Show all settings": "Pokaż wszystkie ustawienia",
  "More settings": "Więcej ustawień",
  "Fewer settings": "Mniej ustawień",
  "On the wide card": "Na szerokiej karcie",
  "Show release filenames in the Condensed picker.":
    "Pokazuj nazwy plików wydań w kompaktowym oknie wyboru.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Pokazuj pełne opisy dodatków w oknie wyboru Stremio i pobraniach.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Ranking Harbor stawia na początku źródła z najlepszym wynikiem. Kolejność dodatków zachowuje wyniki każdego dodatku w kolejności, w jakiej je zwrócił, tak jak Stremio. Priorytet strumieni poniżej decyduje, który dodatek jest pierwszy, w obu trybach.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Pokazuj wyniki każdego dodatku w kolejności, w jakiej je zwrócił, pogrupowane według listy dodatków, tak jak Stremio.",
  "Move focus with the arrow keys and Return.": "Przesuwaj fokus klawiszami strzałek i Enter.",
  "Keyboard navigation": "Nawigacja klawiaturą",
  "Keyboard navigation in the player": "Nawigacja klawiaturą w odtwarzaczu",
  "Turn on keyboard navigation above to use it in the player.":
    "Włącz powyżej nawigację klawiaturą, aby używać jej w odtwarzaczu.",
  "During playback": "Podczas odtwarzania",
  "Title pages": "Strony tytułów",
  "Keep unwatched episode details hidden.": "Zachowaj ukryte szczegóły nieobejrzanych odcinków.",
  "Card previews": "Podglądy na kartach",
  "Play previews on cards": "Odtwarzaj podglądy na kartach",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Zatrzymaj wskaźnik na karcie, a rozwinie się na bok, aby odtworzyć zwiastun, z przyciskiem Odtwórz obok. Wyłączone: karty pozostają bez zmian.",
  "All films": "Wszystkie filmy",
  "Choose where videos are saved, and how their folders are organized.":
    "Wybierz, gdzie zapisywać wideo i jak organizować ich foldery.",
  "The icon in the Dock updates right away.": "Ikona w Docku aktualizuje się od razu.",
  "Re-apply to the Dock now": "Zastosuj ponownie w Docku teraz",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Wypełnia ekran, ale pasek tytułu, pasek menu i Dock pozostają.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "To samo pokrycie, ale nadal okno, więc przełączanie aplikacji pozostaje natychmiastowe.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Zasłania wszystko. Pasek menu i Dock są ukryte.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 odtwarza wszystko, co obsługuje systemowy widok internetowy. mpv obsługuje TrueHD, DTS-HD, AV1, nietypowe kontenery i HDR. Automatycznie wybiera na podstawie źródła.",
  "Video downloads are managed on the Downloads page.":
    "Pobieranie wideo jest zarządzane na stronie Pobrane.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Zatrzymaj odtwarzanie, gdy zminimalizujesz Harbor do Docka.",
  "API keys": "Klucze API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Klucze i tokeny wpisane w Ustawieniach: TMDB, usługi debrid, napisy i reszta.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Zapisane logowania do Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm i serwerów multimediów oraz konto Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Logowania i klucze są zaszyfrowane w pliku hasłem. Ich przywrócenie wymaga tego samego hasła; jeśli je zgubisz, nic go nie odzyska.",
  Passphrase: "Hasło",
  "Passphrase again": "Hasło ponownie",
  "The two passphrases are not the same.": "Oba hasła nie są takie same.",
  "Use at least {n} characters.": "Użyj co najmniej {n} znaków.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Jego logowania i klucze są zaszyfrowane hasłem. Wpisz je, aby też je przywrócić, albo przywróć całą resztę bez nich.",
  "That passphrase does not open this backup's sign-ins.":
    "To hasło nie otwiera logowań z tej kopii zapasowej.",
  "Restore without sign-ins": "Przywróć bez logowań",
  "Restore with sign-ins": "Przywróć z logowaniami",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Część historii lub ustawień jest za duża do synchronizacji. To, co się mieści, nadal się synchronizuje; reszta pozostaje zapisana na tym komputerze.",
  "Request log": "Dziennik żądań",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Jeśli tytuły, grafiki lub obrazy odcinków ładują się wolno, ten dziennik pokazuje, które żądania były wolne.",
  "Request timing log": "Dziennik czasów żądań",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Jak długo trwały ostatnie żądania, od najwolniejszych. Pozostaje na tym urządzeniu, dopóki nie wyślesz go komuś, a adresy są skrócone, aby pominąć klucze i dane konta.",
  "Copy request log": "Kopiuj dziennik żądań",
  "Save request log…": "Zapisz dziennik żądań…",
  "Request log copied.": "Skopiowano dziennik żądań.",
  "Request log saved.": "Zapisano dziennik żądań.",
  "Could not copy the request log.": "Nie udało się skopiować dziennika żądań.",
  "nav.sports": "Sport",
  "{award} Winner": "Zwycięzca: {award}",
  "{award} Nominee": "Nominowany: {award}",
  MT: "TM",
  "Press Enter or Space to type": "Naciśnij Enter lub Spację, aby pisać",
  "Text mode — Esc to exit": "Tryb tekstowy — Esc, aby wyjść",
  "Saudi Pro League": "Saudi Pro League",
  "Saudi King's Cup": "Puchar Króla Arabii Saudyjskiej",
  "Arabian Gulf Cup": "Puchar Zatoki Arabskiej",
  "AFC Asian Cup": "Puchar Azji AFC",
  "AFC Champions League Elite": "Liga Mistrzów AFC Elite",
  "AFC Champions League Two": "Liga Mistrzów AFC Two",
  "AFC Champions League Qualifying": "Kwalifikacje Ligi Mistrzów AFC",
  "CAF Champions League": "Liga Mistrzów CAF",
  "CAF Confederation Cup": "Puchar Konfederacji CAF",
  "Africa Cup of Nations": "Puchar Narodów Afryki",
  "Brasileirao Serie A": "Brasileirão Série A",
  "Brasileirao Serie B": "Brasileirão Série B",
  "Copa do Brasil": "Copa do Brasil",
  "Campeonato Paulista": "Campeonato Paulista",
  "Campeonato Carioca": "Campeonato Carioca",
  "Campeonato Mineiro": "Campeonato Mineiro",
  "Campeonato Gaucho": "Campeonato Gaúcho",
  "Copa Libertadores": "Copa Libertadores",
  "Copa Sudamericana": "Copa Sudamericana",
  "Copa America": "Copa América",
  "World Cup Qualifying: CONMEBOL": "Eliminacje Mistrzostw Świata: CONMEBOL",
  "World Cup Qualifying: CAF": "Eliminacje Mistrzostw Świata: CAF",
  "World Cup Qualifying: AFC": "Eliminacje Mistrzostw Świata: AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "Puchar Azji Kobiet AFC",
  "Women's Africa Cup of Nations": "Puchar Narodów Afryki Kobiet",
  "Africa Cup of Nations Qualifying": "Eliminacje Pucharu Narodów Afryki",
  "Brasileirão Série C": "Brasileirão Série C",
  "Brasileirão Série D": "Brasileirão Série D",
  "Brasileirão Feminino": "Brasileirão Feminino",
  "Copa do Nordeste": "Copa do Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Egipska Premier League",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Algierska Ligue 1",
  "Tunisian Ligue 1": "Tunezyjska Ligue 1",
  "UAE Pro League": "UAE Pro League",
  "Qatar Stars League": "Qatar Stars League",
  "Saudi First Division": "Pierwsza liga saudyjska",
  "Saudi Super Cup": "Superpuchar Arabii Saudyjskiej",
  "Iraq Stars League": "Iraq Stars League",
  "Jordanian Pro League": "Jordańska Pro League",
  "{n} titles from {name}#one": "{n} tytuł z {name}",
  "{n} titles from {name}#few": "{n} tytuły z {name}",
};
export default newStrings;
