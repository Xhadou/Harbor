const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Lege fest, was passiert, wenn du bei einem Titel auf „Abspielen“ drückst. „Quelle auswählen“ gibt dir die volle Kontrolle über Qualität und Quelle.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor sucht auf GitHub nach neuen Versionen. Es wird nichts heruntergeladen, bevor du es willst, und ein verworfenes Update erscheint nie wieder.",
  "Checking GitHub for a newer build.": "GitHub wird auf einen neueren Build geprüft.",
  "Episode information is unavailable": "Folgeninformationen sind nicht verfügbar",
  "Use TMDB for Top Match in search": "TMDB für den Top-Treffer in der Suche verwenden",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Verwende deinen gespeicherten TMDB-Schlüssel für den Top-Treffer, auch im reinen Add-on-Modus. Ist er nicht verfügbar oder ausgeschaltet, werden die Suchergebnisse deines Metadaten-Add-ons mit der höchsten Priorität verwendet.",
  "Disable built-in metadata": "Integrierte Metadaten deaktivieren",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Nutze installierte Add-ons und von dir eingerichtete Anbieter. Harbors schlüsselfreie integrierte Metadaten und Ausweichquellen werden deaktiviert. Starte Harbor nach dieser Änderung neu.",
  "Metadata source priority": "Priorität der Metadatenquellen",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Lege fest, welche Add-ons und eingerichteten Anbieter die einzelnen Bereiche liefern. Die erste Quelle mit einem Wert gewinnt.",
  "Configure metadata sources": "Metadatenquellen konfigurieren",
  "Each section falls through in order until a source provides a value.":
    "Jeder Bereich geht der Reihe nach durch, bis eine Quelle einen Wert liefert.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Jeder Bereich geht der Reihe nach durch, bis eine Quelle einen Wert liefert. Ziehe eine Quelle oder nutze die Pfeile, um die Reihenfolge zu ändern.",
  "fallback order": "Ausweichreihenfolge",
  "No sources are available for this section.": "Für diesen Bereich sind keine Quellen verfügbar.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Hier erscheinen nur eingerichtete Anbieter. Folgen- und Staffelnummerierung stammen jeweils aus einer einzigen Quelle.",
  "Reset section": "Bereich zurücksetzen",
  "Episode and Seasons": "Folgen und Staffeln",
  "Search / Top Match": "Suche / Top-Treffer",
  "Addon and TMDB order used by search results and Top Match.":
    "Reihenfolge von Add-ons und TMDB für Suchergebnisse und den Top-Treffer.",
  "Show source labels on the detail page": "Quellenangaben auf der Detailseite anzeigen",
  "Useful for checking which addon or provider supplied each part.":
    "Praktisch, um zu prüfen, welches Add-on oder welcher Anbieter welchen Teil geliefert hat.",
  Key: "Schlüssel",
  Transform: "Umwandeln",
  "Controlled by disabled built-in metadata": "Gesteuert durch deaktivierte integrierte Metadaten",
  "Hide watched movies": "Gesehene Filme ausblenden",
  "Checking watched movies...": "Gesehene Filme werden geprüft…",
  "No unwatched titles available": "Keine ungesehenen Titel verfügbar",
  "No titles available": "Keine Titel verfügbar",
  "Season explorer": "Staffel-Explorer",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Zeigt über der Folgenliste ein Staffelregal mit Postern, Namen und Kurzbeschreibungen. Anime nutzt Harbors TVDB-Dienst ohne Schlüssel. Normale Serien nutzen deinen TVDB-Schlüssel, falls vorhanden, sonst ihre TMDB-Metadaten. Schalte die Option aus, um das Regal auszublenden und die zugehörigen Metadatenabfragen zu stoppen.",
  "Previous seasons": "Vorherige Staffeln",
  "More seasons": "Weitere Staffeln",
  "No season synopsis available.": "Keine Staffelbeschreibung verfügbar.",
  "Hide watched titles in the featured hero": "Gesehene Titel im Hauptbereich ausblenden",
  "Hide watched titles": "Gesehene Titel ausblenden",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Überspringt Empfehlungen, die du schon gesehen hast. Nutzt denselben Wiedergabeverlauf wie „Gesehene Titel im Hauptbereich ausblenden“.",
  "Hide watched titles in More like this": "Gesehene Titel in „Mehr davon“ ausblenden",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Gesehene Filme und Serien, bei denen du schon Fortschritt hast, werden im Hauptbereich übersprungen und durch den nächsten ungesehenen Vorschlag aus derselben Reihe ersetzt. Nutzt deinen lokalen Wiedergabeverlauf, Trakt und Simkl.",
  "Rewatching on AniList": "Rewatch auf AniList",
  "Rewatched on AniList": "Erneut gesehen auf AniList",
  "Rewatching on MyAnimeList": "Rewatch auf MyAnimeList",
  "Rewatched on MyAnimeList": "Erneut gesehen auf MyAnimeList",
  "Count AniList rewatches": "AniList-Rewatches zählen",
  "Count MyAnimeList rewatches": "MyAnimeList-Rewatches zählen",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Wenn du einen bereits abgeschlossenen Anime erneut schaust, wird er als „Rewatching“ markiert und der Rewatch gezählt, statt deinen Fortschritt zurückzusetzen.",
  "Turn on Sync watch progress first.": "Aktiviere zuerst „Wiedergabefortschritt synchronisieren“.",
  "A source couldn't be reached": "Eine Quelle war nicht erreichbar",
  "{n} sources couldn't be reached": "{n} Quellen waren nicht erreichbar",
  "blocked by the network policy": "von der Netzwerkrichtlinie blockiert",
  "timed out": "Zeitüberschreitung",
  "returned an error": "hat einen Fehler zurückgegeben",
  "couldn't be reached": "war nicht erreichbar",
  "Added · refresh for updates": "Hinzugefügt · aktualisieren für Updates",
  "Refresh subtitle": "Untertitel aktualisieren",
  "Translating… we'll add it when it's ready":
    "Wird übersetzt… wir fügen ihn hinzu, sobald er fertig ist",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Sendet HDR über macOS EDR an das Display, statt es auf SDR herunterzurechnen. Erfordert, dass die HDR-zu-SDR-Tonemapping-Option aus ist, mpv eingebettet ist und das Display HDR-Spielraum hat. Gilt ab dem nächsten Video. Experimentell: Farben können flach wirken, und ein SDR-Video nach einem HDR-Video braucht eventuell eine Größenänderung des Fensters.",
  "Hide this tab": "Diesen Tab ausblenden",
  "Show this tab": "Diesen Tab anzeigen",
  "Nothing hidden.": "Nichts ausgeblendet.",
  "Edit sidebar": "Seitenleiste bearbeiten",
  "Show all tabs": "Alle Tabs anzeigen",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Kategorien aus den Empfehlungen ausblenden. Tabs passt du separat in der Seitenleiste an.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Blendet Anime-Titel auf Start, Entdecken, Top 10 und in Katalogen aus. Westliche Animation bleibt sichtbar. Um den Anime-Tab auszublenden, bearbeite die Seitenleiste.",
  "Could not sync your display name. Check your connection and try again.":
    "Dein Anzeigename konnte nicht synchronisiert werden. Prüfe deine Verbindung und versuche es erneut.",
  "Syncing display name…": "Anzeigename wird synchronisiert…",
  "Display name saved to your Harbor account.": "Anzeigename in deinem Harbor-Konto gespeichert.",
  "Show ignore title button": "Button „Titel ignorieren“ anzeigen",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Zeigt auf der Inhaltshinweis-Karte einen Button an, um den Titel dauerhaft zu ignorieren.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Das ist ein Stremio-Add-on-Manifest. Füge es stattdessen über die Add-ons-Seite hinzu.",
  "Skipped: {reason}": "Übersprungen: {reason}",
  "Share as link": "Als Link teilen",
  "Back in two weeks": "In zwei Wochen wieder",
  "Never shown again": "Nie wieder anzeigen",
  "Directed by {name}": "Regie: {name}",
  "Click to choose": "Zum Auswählen klicken",
  Boat: "Boot",
  GIF: "GIF",
  Use: "Verwenden",
  "Highest rated on IMDb": "Bestbewertet auf IMDb",
  "Prefer episode still artwork": "Folgen-Standbild als Artwork bevorzugen",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Zeigt das Folgen-Standbild der Detailseite auf der Karte statt deines gespeicherten Bildes. Das gespeicherte Bild bleibt als Ersatz erhalten, falls kein Standbild existiert.",
  "A short note about this list": "Eine kurze Notiz zu dieser Liste",
  "Couldn't save the update channel. Free some storage and try again.":
    "Der Update-Kanal konnte nicht gespeichert werden. Gib Speicherplatz frei und versuche es erneut.",
  "Finish the current download or installation before changing channels.":
    "Schließe zuerst den aktuellen Download oder die Installation ab, bevor du den Kanal wechselst.",
  "Everything from {name}": "Alles von {name}",
  "Filter, sort and search the full catalogue":
    "Den gesamten Katalog filtern, sortieren und durchsuchen",
  Launch: "Start",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Harbor beim Öffnen der App im Sofa-freundlichen Big-Picture-Layout starten.",
  "Animate backdrop art on Big Picture screens.":
    "Hintergrundbilder auf Big-Picture-Bildschirmen animieren.",
  "Press Esc to stop.": "Zum Beenden Esc drücken.",
  "Harbor and the installer": "Harbor und das Installationsprogramm",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "Der Big-Picture-Opener und das Boot, das sich beim Installieren von Harbor selbst baut.",
  "The General": "Der General",
  "Anime upscalers": "Anime-Upscaler",
  "Desktop notifications": "Desktop-Benachrichtigungen",
  "Get a system notification on this device when something you follow drops.":
    "Erhalte auf diesem Gerät eine Systembenachrichtigung, wenn etwas erscheint, dem du folgst.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Benachrichtigungen sind für Harbor blockiert. Aktiviere sie in den Systemeinstellungen und schalte dies dann wieder ein.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Füge zuerst ein Discord- oder Telegram-Ziel hinzu oder aktiviere Desktop-Benachrichtigungen. Regeln brauchen einen Ort, an den sie ihre Hinweise senden können.",
  "Show a system notification on this device.":
    "Eine Systembenachrichtigung auf diesem Gerät anzeigen.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Aktiviere zuerst Desktop-Benachrichtigungen im Tab „Ziele“.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Harbor-Testnachricht ({service}). Wenn du das liest, funktioniert alles.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Verbinde Discord oder Telegram oder aktiviere Desktop-Benachrichtigungen, und Harbor meldet dir, wenn bald etwas erscheint, dem du folgst. Sende dir zuerst mit „Test senden“ eine Beispielnachricht.",
  "Show cursor": "Cursor anzeigen",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Wenn aus, zeigt der rechte Stick keinen Cursor mehr auf dem Bildschirm. Die Fokusnavigation funktioniert weiterhin.",
  "Hide after idle": "Nach Inaktivität ausblenden",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "Der Cursor verblasst, wenn du den Stick nicht mehr bewegst. Bewege ihn erneut, um ihn zurückzuholen.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Lege fest, ob der Inhaltshinweis in voller Farbe oder in einem dezenten Einfarbton erscheint.",
  "Content advisory theme": "Design des Inhaltshinweises",
  Monochrome: "Einfarbig",
  "#": "#",
  "%": "%",
  "1 minute": "1 Minute",
  "1 second": "1 Sekunde",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. Darauf zielt der Button „Trailer ansehen“.",
  "2 minutes": "2 Minuten",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. Startet am schnellsten, mit dem weichsten Bild.",
  "90 seconds": "90 Sekunden",
  "A Letterboxd list you added by address.":
    "Eine Letterboxd-Liste, die du per Adresse hinzugefügt hast.",
  "A list by {owner}, {n} films.": "Eine Liste von {owner}, {n} Filme.",
  "A list by {owner}, {n} films.#one": "Eine Liste von {owner}, {n} Film.",
  "A list by {owner}.": "Eine Liste von {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Eine Pack-Datei listet deine Bilder mit Namen und Sets auf. Verweise bei Einträgen auf Dateien neben der JSON, auf http-Links oder bette sie als Data-URIs ein. Fahre über ein importiertes Set und klicke auf „Exportieren“, um eines auszugeben.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Ein Pack ersetzt Harbors integrierte Badge-Grafiken oder fügt ganz neue Badges hinzu.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Ein regulärer Ausdruck, den Harbor auf jeden Stream-Titel anwendet. Jeder passende Stream erhält dieses Badge.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Eine kurze handverlesene Liste und ein Feld zum Einfügen eines beliebigen badges.json-Links, den du bekommen hast.",
  "A stream row in the play picker": "Eine Stream-Zeile in der Wiedergabeauswahl",
  "API-Sports": "API-Sports",
  Acknowledgements: "Danksagungen",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Füge zuerst im Tab „Ziele“ eine Discord-Webhook-URL hinzu.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Füge zuerst im Tab „Ziele“ ein Telegram-Bot-Token hinzu.",
  "Add a rule": "Regel hinzufügen",
  "Add another home server": "Weiteren Heimserver hinzufügen",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Füge zuerst im eigenen Kalender-Manager Personen hinzu und kehre dann zu dieser Regel zurück.",
  "Add teams": "Teams hinzufügen",
  "Add to your teams": "Zu deinen Teams hinzufügen",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Fügt Film-, Serien- und Folgenseiten einen Kommentarbereich hinzu. Zum Lesen ist kein Trakt-Konto nötig.",
  "Adds it to the top of your list, already switched on.":
    "Fügt es oben in deine Liste ein, bereits aktiviert.",
  "Advanced: use an access token": "Erweitert: Zugriffstoken verwenden",
  "Aggregator addons": "Aggregator-Add-ons",
  "All listed rules": "Alle aufgelisteten Regeln",
  "Animated sidebar icons": "Animierte Seitenleisten-Symbole",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Jede badges.json-Adresse funktioniert: ein Raw-Gist, Pastebin oder eine Datei in einem Repository. Fehlerhaftes JSON wird automatisch repariert.",
  "Attach a stream": "Stream anhängen",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "„Auto“ verwendet mpv, wenn Harbor es erreichen kann, und fällt sonst auf den integrierten Player zurück. Wähle selbst einen aus, wenn die Wiedergabe Probleme macht.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Badge-Packs, die du aus dem Community-Store installiert hast. Entferne eines, um die Badges wieder auf Harbors Standard zurückzusetzen.",
  "Badges you have changed": "Von dir geänderte Badges",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Hole deine Letterboxd-Merkliste, dein Tagebuch, gelikte Filme und Listen über die Stremboxd-Brücke in Harbor.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Erstelle ein Pack in einem dieser Tools, exportiere die JSON, hoste sie als Gist und füge unten den Raw-Link ein.",
  "Built on": "Entwickelt mit",
  "Built-in format chips first, then any of your rules that match.":
    "Zuerst die integrierten Format-Chips, dann alle deine passenden Regeln.",
  "Buttons, states, and the things that live on a card.":
    "Buttons, Zustände und alles, was auf einer Karte sitzt.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Zwischengespeicherte Stream-Dateien und der DHT-Cache werden gelöscht. Der nächste Stream beginnt von vorn.",
  "Came off": "Ausgewechselt",
  "Came on": "Eingewechselt",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Begrenzt, wie viele Wertungs-Chips ein Poster zeigt. Überzählige fallen am Ende weg. Du hast {n} aktiviert.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Begrenzt, was Harbor bei {name} anfordert. „Original“ streamt die Datei genau so, wie sie gespeichert ist.",
  "Change the ratio while watching": "Seitenverhältnis während des Schauens ändern",
  "Change the shortcut for {name}": "Tastenkürzel für {name} ändern",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Prüft den Benutzernamen bei Stremboxd und aktiviert die gefundenen Kataloge.",
  "Chips are off, so the row stays bare.": "Chips sind aus, deshalb bleibt die Zeile leer.",
  "Choose a file": "Datei auswählen",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Lege fest, ob „Abspielen“ dich fragt, dieses Gerät bevorzugt, Online-Quellen bevorzugt oder direkt einen deiner Heimserver nutzt.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Wähle, welche Dienste deine Reihe „Weiterschauen“ speisen. Aktiviere so viele, wie du möchtest, und Harbor führt sie zusammen und behält pro Titel den neuesten Fortschritt. Was du schaust, wird unabhängig von dieser Auswahl weiterhin an jeden verbundenen Dienst gescrobbelt.",
  "Clear home team": "Heimteam entfernen",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Das Leeren ist immer unbedenklich. Nichts, was du absichtlich heruntergeladen hast, wird entfernt.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare ist ein einzelner Ursprung, daher kann der Wert bei sehr schnellen Leitungen niedriger ausfallen als bei einem Test mit mehreren Servern. Nutzt bis zu 150 MB, mit 90 Sekunden Abklingzeit.",
  "Comments and reviews posted by other Trakt members.":
    "Kommentare und Rezensionen anderer Trakt-Mitglieder.",
  Compatibility: "Kompatibilität",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Verbinde Jellyfin-, Emby- und Plex-Mediatheken auf diesem Gerät. Die Zugangsdaten bleiben im nativen Geheimnisspeicher. Jeder Server hat seinen eigenen Aktualisierungsplan, und zwischengespeicherte Titel bleiben verfügbar, während ein Server offline ist.",
  "Connected. {n} catalogs are available.": "Verbunden. {n} Kataloge verfügbar.",
  "Connected. {n} catalogs are available.#one": "Verbunden. {n} Katalog ist verfügbar.",
  "Continue Watching on Home": "Weiterschauen auf der Startseite",
  "Continue Watching sources": "Quellen für „Weiterschauen“",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Kopiert deine Badge-Grafiken und Regeln als JSON in die Zwischenablage, bereit zum Einfügen in ein Gist und zum Teilen.",
  "Copy JSON": "JSON kopieren",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Kopiere deine Harbor-Merkliste zu Trakt oder hole deine Trakt-Merkliste in Harbor.",
  "Could not reach that page.": "Diese Seite war nicht erreichbar.",
  "Curated packs and link import": "Kuratierte Packs und Link-Import",
  "Decide whether the genres below apply to movies or to series.":
    "Lege fest, ob die folgenden Genres für Filme oder für Serien gelten.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Tiefe Schatten behalten ihre Abstufungen, damit dunkle Szenen lesbar bleiben.",
  "Direct media link": "Direkter Medienlink",
  "Directed by {names}": "Regie: {names}",
  Display: "Anzeige",
  Donate: "Spenden",
  "Download folder": "Download-Ordner",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Heruntergeladen und einsatzbereit. Lade erneut herunter, um eine neuere Version vom Autor zu erhalten.",
  Draws: "Unentschieden",
  Drew: "Unentschieden",
  Elsewhere: "Anderswo",
  "Embedded player": "Eingebetteter Player",
  "Enter a full http:// or https:// address.":
    "Gib eine vollständige http://- oder https://-Adresse ein.",
  Essentials: "Grundlagen",
  Estimated: "Geschätzt",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Jede Änderung auf dieser Seite erscheint zuerst hier. Die unten gewählten Grafiken erscheinen in Zeilen genau wie dieser.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Jedes Format-Badge, das Harbor bei Streams zeigen kann. Wähle eines, um die Grafik zu ersetzen, es auszublenden oder zurückzusetzen. Änderungen gelten überall, wo Badges erscheinen.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Alle gespeicherten Bilder werden entfernt. Drücke erneut zum Bestätigen oder warte, um abzubrechen.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Alles im Cache wird entfernt. Alles, was du erneut öffnest, wird von vorn heruntergeladen.",
  "Everything else that moves": "Alles andere, was sich bewegt",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Alles wird zur Mitte hin angeglichen, damit dich spät abends nichts aus dem Sitz reißt.",
  "Export again": "Erneut exportieren",
  "Export failed: {error}": "Export fehlgeschlagen: {error}",
  "Export log": "Exportprotokoll",
  "Export pack": "Pack exportieren",
  "Exporting…": "Wird exportiert…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Blende den Text aus, wenn er zu stark über hellen Szenen liegt.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Dateien landen in einem Ordner mit dem Namen des Films oder der Serie, statt lose im Download-Ordner.",
  "Find a stream on a page": "Stream auf einer Seite finden",
  "Find streams": "Streams finden",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Schließe die Einrichtung auf der Konfigurationsseite ab und füge die zurückgegebene Manifest-URL hier ein.",
  "Follow a club to pin its fixtures and results":
    "Folge einem Verein, um dessen Spiele und Ergebnisse anzuheften",
  "Frosts the still image on each unwatched episode in the list.":
    "Verwischt das Standbild jeder ungesehenen Folge in der Liste.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "Der Vollmodus ist aktiv, daher funktionieren Tagebuch, Freundesaktivität und deine Wertungen.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "Der Vollmodus meldet sich mit deinem Letterboxd-Passwort an, damit auch dein Tagebuch, die Freundesaktivität und deine persönlichen Wertungen funktionieren. Das Passwort geht nur an Stremboxd, um ein Token abzuholen, und Harbor speichert es nie.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Vollständige Pack-Format-Referenz: docs/avatar-packs.md im Harbor-Repository.",
  GB: "Rück.",
  GD: "TD",
  GP: "Sp",
  "GPU (compatibility)": "GPU (Kompatibilität)",
  "GPU next": "GPU next",
  Graphics: "Grafik",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Gruppiert „Aktualisieren“ neben „Zurück“ am Anfang der Auswahlkopfzeile. Bei „Aus“ steht es am anderen Ende, gegenüber von „Zurück“.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor hostet keine Medien und indiziert keine Medien. Die Quellen und Add-ons, die dir zur Verfügung stehen, richtest du selbst ein, und ihre Nutzung unterliegt den Gesetzen deiner Rechtsordnung und den Bedingungen der jeweiligen Dienste.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor ist ein unabhängiger Client. Es steht in keiner Verbindung zu Stremio oder zu einem in dieser Anwendung genannten Unternehmen, Add-on-Autor oder Markeninhaber und wird von diesen weder unterstützt noch gesponsert. Alle Marken sind Eigentum ihrer jeweiligen Inhaber.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor ist freie Open-Source-Software und steht unter der MIT-Lizenz.",
  "Harbor library": "Harbor-Mediathek",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor öffnet 4 parallele Anfragen an speed.cloudflare.com, verwirft die ersten 1,2 Sekunden, damit der TCP-Slow-Start das Ergebnis nicht verfälscht, und misst dann, bis 150 MB oder 8 Sekunden stabile Übertragung erreicht sind.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor öffnet nur die hier eingefügte Adresse und listet die Medien auf, die es im Quelltext dieser Seite findet. Es sucht nirgendwo sonst.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor wählt den besten gefundenen Stream und startet sofort die Wiedergabe.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor wählt die Größe, die deine Verbindung bewältigen kann.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor stellt Streams, Tonspuren und Untertitel in diesen Sprachen an die erste Stelle. Lass das Feld leer, um alles zu akzeptieren.",
  "Harbor reads your display and lands between the two.":
    "Harbor liest dein Display aus und landet zwischen den beiden.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor passt die Einblendung an die Folgenlänge an, sodass eine kurze Folge nicht so früh danach fragt. Die Leiste zeigt die letzten drei Minuten.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor scrobbelt deine Wiedergabe zu Trakt und hält deine Merkliste synchron.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor zeigt jedes Mal die vollständige Streamliste, damit du selbst einen auswählst.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor probiert HTTP, HTTPS, Reverse-Proxys und den Standardport des Anbieters. Die Zugangsdaten werden getrennt gespeichert.",
  "Heads-up time": "Vorlaufzeit",
  "Hide email address": "E-Mail-Adresse ausblenden",
  "Hide the code editors": "Code-Editoren ausblenden",
  "Hides the episode name, which often gives the twist away on its own.":
    "Blendet den Folgentitel aus, der oft allein schon die Wendung verrät.",
  "Hides the synopsis text under each unwatched episode.":
    "Blendet den Beschreibungstext unter jeder ungesehenen Folge aus.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Halte Strg oder Cmd gedrückt und scrolle, um Harbors Oberfläche stufenlos zu skalieren. Das lässt sich nicht ändern.",
  "Home team": "Heimteam",
  "How big the handle sits on the timeline while you scrub.":
    "Wie groß der Griff auf der Zeitleiste beim Vor- und Zurückspulen ist.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Wie dunkel der Verlauf hinter dem Hauptbereich-Titel auf der Startseite ist. 100 % ist der klassische Look.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Wie weit vor der Startzeit Harbor dich benachrichtigt. Dein Playlist-EPG wird alle 30 Minuten durchsucht.",
  "How heavy the stroke around each letter is.": "Wie stark die Kontur um jeden Buchstaben ist.",
  "How large every poster card is drawn across Home and search.":
    "Wie groß jede Posterkarte auf Start und in der Suche dargestellt wird.",
  "How large subtitles are drawn on the video, at any window size.":
    "Wie groß Untertitel auf dem Video dargestellt werden, bei jeder Fenstergröße.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Wie lange ein Poster braucht, um zu wachsen und sich zu setzen, wenn der Zeiger darüberfährt.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Wie viele Folgen direkt hintereinander automatisch abgespielt werden, bevor Harbor nachfragt.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Wie oft Harbor den Mediathek-Index von {name} neu einliest. Bei „Nur manuell“ wird nur aktualisiert, wenn du auf „Jetzt synchronisieren“ klickst.",
  "How rounded the corners of every poster card are.":
    "Wie stark die Ecken jeder Posterkarte abgerundet sind.",
  "How solid the panel behind the text looks over the video.":
    "Wie deckend das Feld hinter dem Text über dem Video wirkt.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Wie stark sich der gepufferte Teil vom Rest der Leiste abhebt.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Wie die Tasten in jedem Kontext belegt sind. Zuerst stehen die Xbox-Symbole, dann die PlayStation-Symbole. Das Layout ist fest und lässt sich nicht ändern.",
  "How the navigation icons behave.": "Wie sich die Navigationssymbole verhalten.",
  "How thick the timeline sits at the bottom of the player.":
    "Wie dick die Zeitleiste am unteren Rand des Players ist.",
  Hue: "Farbton",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Wenn ein Stream oder der Videoplayer Probleme macht, nennt das Protokoll meist die Ursache.",
  "Image address": "Bildadresse",
  "Import from a file": "Aus einer Datei importieren",
  "Import from a link": "Über einen Link importieren",
  "Import or export a .json pack": "Ein .json-Pack importieren oder exportieren",
  "Import pack (.json)": "Pack importieren (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Anime-Folgen und -Staffeln einbeziehen, auch wenn „TV“ ausgeschaltet ist.",
  "Include film releases from every source you turned on above.":
    "Filmveröffentlichungen aus allen oben aktivierten Quellen einbeziehen.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Serienpremieren und neue Folgen einbeziehen. Anime werden separat gezählt.",
  Independence: "Unabhängigkeit",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Hält Untertitel sichtbar, wenn der Player zum kleinen schwebenden Fenster schrumpft. Schalte die Option aus, um sie dort auszublenden.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd hat einen zweiten Schritt verlangt. Gib den sechsstelligen Code ein und verbinde dich dann erneut.",
  "Licence texts": "Lizenztexte",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Diese App enthält GPL-Software und wird daher unter der GNU GPL, Version 3 oder später, ohne Gewährleistung vertrieben. Harbors eigener Code steht unter der MIT-Lizenz.",
  "Source code for this version": "Quellcode dieser Version",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Hebt Untertitel über einen Letterbox-Balken oder ein eingebranntes Logo.",
  "Live TV, {scope}, {minutes} min lead": "Live-TV, {scope}, {minutes} Min. Vorlauf",
  "Loaders, boats, and the bits between screens.":
    "Ladeanzeigen, Boote und alles zwischen den Bildschirmen.",
  "Look any of them up before you give, or find a cause of your own.":
    "Recherchiere jede davon, bevor du spendest, oder finde einen eigenen Anlass.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Tiefen werden angehoben, für mehr Wucht bei Lautsprechern, denen sie fehlen.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Tiefen werden zurückgenommen, schonender für kleine Lautsprecher und die Nachbarn.",
  "Manage this rule": "Diese Regel verwalten",
  "Match preview": "Spielvorschau",
  "Match report": "Spielbericht",
  "Measure this connection": "Diese Verbindung messen",
  Meetings: "Meetings",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Mitten werden angehoben, damit Dialoge vor Musik und Effekten stehen.",
  NR: "KE",
  NRR: "NRR",
  "Name of the badge": "Name des Badges",
  "Name or pattern": "Name oder Muster",
  "Narrow the list below by rule name or by the pattern text.":
    "Grenze die Liste unten nach Regelname oder Mustertext ein.",
  "Navigation animations": "Navigationsanimationen",
  "Needs an API-Sports key. The free plan covers it.":
    "Erfordert einen API-Sports-Schlüssel. Der kostenlose Tarif reicht dafür aus.",
  "Next match": "Nächstes Spiel",
  "No fixtures on this day.": "An diesem Tag keine Spiele.",
  "No fixtures scheduled": "Keine Spiele angesetzt",
  "No number": "Keine Nummer",
  "No playable media was found in that page's source.":
    "Im Quelltext dieser Seite wurden keine abspielbaren Medien gefunden.",
  "No prompt. The episode plays out and stops.":
    "Keine Einblendung. Die Folge läuft zu Ende und stoppt.",
  "No shaping. The track plays exactly as it was mixed.":
    "Keine Formung. Der Titel wird genau so abgespielt, wie er gemischt wurde.",
  "No subtitle addons installed yet.": "Noch keine Untertitel-Add-ons installiert.",
  "No teams available for these competitions yet.":
    "Für diese Wettbewerbe sind noch keine Teams verfügbar.",
  "No teams match that search.": "Kein Team passt zu dieser Suche.",
  "None of the images in that pack could be loaded.":
    "Keines der Bilder in diesem Pack konnte geladen werden.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Noch keine. Das öffnet „Streaming-Quellen“, wo Untertitel-Add-ons installiert werden.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Unter macOS noch nicht überprüft. Es benötigt den gpu-next-Renderer, der unter Windows zuverlässig läuft.",
  "Nothing in this title to badge.": "In diesem Titel gibt es nichts zu kennzeichnen.",
  OTL: "NnV",
  "Off the row": "Nicht in der Reihe",
  "On the pad, hold {button} to stop.": "Halte am Gamepad {button} gedrückt, um zu stoppen.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Nur die Karte wird breiter. Der Text behält seine Größe, größere Karten bedeuten also größere Bilder und weniger davon auf dem Bildschirm.",
  "Opens Stremio's donation page in your browser.":
    "Öffnet die Spendenseite von Stremio in deinem Browser.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Öffnet stremboxd.com, die Community-Brücke, die Letterboxd im Auftrag von Harbor ausliest.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Öffnet drei Editoren für CSS, JavaScript und ein HTML-Overlay. Änderungen werden beim Tippen übernommen.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Optional. Verweise auf eine PNG-, WebP- oder SVG-Datei, um statt eines Text-Badges ein Bild zu zeigen.",
  P: "Sp",
  PCT: "Quote",
  PD: "Diff.",
  PTS: "Pkt",
  "Page metadata": "Seitenmetadaten",
  "Page source": "Seitenquelle",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Füge einen Link zu einer PNG-, WebP- oder SVG-Datei ein. Harbor verwendet sie für dieses Badge überall dort, wo Streams Format-Chips zeigen.",
  "Paste from clipboard": "Aus der Zwischenablage einfügen",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Füge die Adresse einer beliebigen öffentlichen Letterboxd-Liste ein, um sie als eigene Reihe hinzuzufügen.",
  "Paste the page address": "Seitenadresse einfügen",
  "Pattern to match": "Zu suchendes Muster",
  "Peek at a title on hover": "Titel beim Darüberfahren ansehen",
  "Pick a badges.json that is already saved on this computer.":
    "Wähle eine badges.json, die bereits auf diesem Computer gespeichert ist.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Wähle beliebig viele. Ohne Auswahl zählen alle Genres.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Wähle die Obergrenze, die deine Verbindung dauerhaft schafft. Streams, die mehr brauchen, werden schlechter eingestuft, sodass Harbor dir keine Dateien mehr anbietet, die du gar nicht abspielen kannst.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Wähle die Vereine, denen du folgst, und ihr nächstes Spiel und letztes Ergebnis bleiben hier angeheftet.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Wähle die Herkunftsländer, denen du folgst. Ohne Auswahl zählen alle Länder.",
  "Pick the services you care about. With none picked, every service counts.":
    "Wähle die Dienste, die dich interessieren. Ohne Auswahl zählen alle Dienste.",
  "Pick which corner of the poster the bookmark sits in.":
    "Wähle, in welcher Ecke des Posters das Lesezeichen sitzt.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Wähle, nach welchen Sprachen Harbor zuerst sucht und auf welche es zurückfällt.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Wähle, wen diese Regel beobachtet. Ohne Auswahl zählen alle, denen du folgst.",
  Picked: "Ausgewählt",
  "Pin this competition": "Diesen Wettbewerb anheften",
  "Play opens the stream list so you pick the release yourself.":
    "„Abspielen“ öffnet die Streamliste, damit du die Veröffentlichung selbst auswählst.",
  "Play starts the best-ranked stream straight away.":
    "„Abspielen“ startet sofort den bestbewerteten Stream.",
  "Player config": "Player-Konfiguration",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Verweise Harbor auf einen gehosteten Pack-Link, lade eigene Bilder hoch oder importiere eine .zip. Harbor speichert den Link, daher bleibt die Grafik beim Urheber.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Sendet den Hinweis an den Discord-Kanal, der im Tab „Ziele“ eingerichtet ist.",
  "Prefer these sources": "Diese Quellen bevorzugen",
  "Previous match": "Letztes Spiel",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "Der öffentliche Modus liest dein Konto allein mit deinem Benutzernamen aus. Du bekommst deine Merkliste, gelikte Filme, die Beliebtesten dieser Woche und die Top 250, ohne Passwort.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Holt jeden Titel deiner Trakt-Merkliste in Harbor. Bereits Gespeichertes bleibt unberührt.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Holt, was du bei Simkl teilweise gesehen hast, in die Reihe, gekennzeichnet mit dem Simkl-Logo. Erfordert ein verbundenes Simkl-Konto.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Holt, was du bei Trakt teilweise gesehen hast, in die Reihe, gekennzeichnet mit dem Trakt-Logo. Erfordert ein verbundenes Trakt-Konto.",
  "Puts a small bookmark on posters you have already saved.":
    "Setzt ein kleines Lesezeichen auf Poster, die du bereits gespeichert hast.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Zeigt den aktuellen Versatz auf dem Bildschirm an, während du das Untertitel-Timing mit Z oder X verschiebst, damit du siehst, wie weit du sie verschoben hast.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Zeigt deine Wertung für einen Film in der Ecke seines Posters, wo immer Letterboxd eine für dich hat.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Lies den Quellcode, melde ein Problem oder forke ihn und sende einen Patch.",
  "Reading your environment details…": "Deine Umgebungsdetails werden gelesen…",
  "Reading {host}...": "{host} wird gelesen...",
  "Recommended: sign in with Plex": "Empfohlen: Mit Plex anmelden",
  Red: "Rot",
  "Red cards": "Rote Karten",
  "Refresh every": "Aktualisieren alle",
  "Refresh this library": "Diese Mediathek aktualisieren",
  "Relay update available": "Relay-Update verfügbar",
  "Remove from your teams": "Aus deinen Teams entfernen",
  Renderer: "Renderer",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Rendert mpv eingebettet, sodass die Wiedergabe in Harbor selbst stattfindet. Schalte die Option aus, um mpv stattdessen in einem eigenen Fenster zu öffnen.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Rendert Untertitel in einer kräftigeren Schriftstärke. Schalte die Option aus, um die normale Stärke deiner Schrift zu verwenden.",
  "Reset size": "Größe zurücksetzen",
  "Resolved from {host}": "Aufgelöst von {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Lass den Cursor auf einem Poster ruhen, um Wertung, Handlung und Schnellaktionen anzusehen, ohne es zu öffnen. Standardmäßig aus.",
  Role: "Rolle",
  "Rule is active": "Regel ist aktiv",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Regelsätze bringen ein komplettes Badge-Set mit eigener Zuordnung mit. Grafik-Zuordnungen ersetzen nur die Bilder von Harbors integrierten Badges. Alles, was als badges.json-Link geteilt wird, lässt sich auch hier importieren.",
  "Run your own relay": "Eigenes Relay betreiben",
  "Running version {version} of the Watch Together protocol.":
    "Es läuft Version {version} des Watch-Together-Protokolls.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Es läuft Version {version}. Harbors öffentliches Relay aktualisiert sich selbst, du musst also nichts tun.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Es läuft Version {version}. Stelle es erneut bereit, um die neuesten Watch-Together-Korrekturen zu erhalten. Das Banner in der App verschwindet, sobald die neue Version live ist.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Führt einen kurzen Download-Test gegen Cloudflare aus und zeigt das Ergebnis hier an, damit du eine Obergrenze passend zu deiner echten Leitung wählen kannst.",
  "SUBDL API key": "SUBDL-API-Schlüssel",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL liefert nichts, bevor hier ein Schlüssel gespeichert ist.",
  "Saturation and brightness": "Sättigung und Helligkeit",
  "Save as SVG": "Als SVG speichern",
  "Save the rule": "Regel speichern",
  "Search channels": "Kanäle suchen",
  "Search rules": "Regeln suchen",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "Die Suche funktioniert ohne Schlüssel. Mit einem Schlüssel kann Harbor Untertitel selbstständig am Ton ausrichten.",
  "See which fixes are already in review before you start on one.":
    "Sieh nach, welche Korrekturen bereits in Prüfung sind, bevor du mit einer beginnst.",
  "Seek dot": "Positionspunkt",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Sendet jeden Titel deiner Harbor-Merkliste an Trakt. Kann gefahrlos erneut ausgeführt werden, Trakt überspringt, was es schon hat.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Sendet den Hinweis über den Telegram-Bot, der im Tab „Ziele“ eingerichtet ist.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Wird einmal an Stremboxd gesendet, um ein Anmelde-Token zu erhalten. Harbor behält es nie.",
  "Set as home team": "Als Heimteam festlegen",
  "Shader files": "Shader-Dateien",
  "Shadow strength": "Schattenstärke",
  "Shots on target": "Schüsse aufs Tor",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Zeigt eine Reihe der Anime auf deiner Simkl-Plan-to-Watch-Liste.",
  "Show a row of the anime you are part way through.":
    "Zeigt eine Reihe der Anime, die du gerade schaust.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Zeigt eine Reihe der Filme auf deiner Simkl-Plan-to-Watch-Liste.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Zeigt eine Reihe der Serien auf deiner Simkl-Plan-to-Watch-Liste.",
  "Show a row of the shows you are part way through.":
    "Zeigt eine Reihe der Serien, die du gerade schaust.",
  "Show email address": "E-Mail-Adresse anzeigen",
  "Show the code editors": "Code-Editoren anzeigen",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Zeigt eine hellere Füllung dafür, wie viel gepuffert oder im Voraus heruntergeladen ist. Sie blendet sich aus, sobald ein Stream vollständig im Cache liegt (grüner Punkt).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Seitenleisten-Symbole spielen beim Darüberfahren eine kurze Animation ab. Schalte die Option aus, damit sie schlichte, statische Symbole bleiben.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Melde dich an, um deine Mediathek, Add-ons und deinen Wiedergabeverlauf mit Stremio zu synchronisieren.",
  "Sign in with Full mode to use this catalog.":
    "Melde dich im Vollmodus an, um diesen Katalog zu nutzen.",
  "Sign out of Stremio": "Von Stremio abmelden",
  "Signed in": "Angemeldet",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Angemeldet als {email}. Deine Mediathek, Add-ons und dein Wiedergabeverlauf werden mit Stremio synchronisiert.",
  "Signed in. Enter your server address below.": "Angemeldet. Gib unten deine Serveradresse ein.",
  Daily: "Täglich",
  Minutes: "Minuten",
  Hours: "Stunden",
  Days: "Tage",
  Weeks: "Wochen",
  "Refresh interval": "Aktualisierungsintervall",
  "Refresh unit": "Aktualisierungseinheit",
  "No collections on these servers.": "Keine Sammlungen auf diesen Servern.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Meldet sich bei Letterboxd an und schaltet dein Tagebuch, die Freundesaktivität und Wertungen frei.",
  "Simkl progress": "Simkl-Fortschritt",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Simkl-Reihen sind ausgeschaltet, daher erscheint noch keine der folgenden Reihen auf der Startseite.",
  "Simple color mode": "Einfacher Farbmodus",
  "Space in use": "Belegter Speicher",
  Starter: "Startelf",
  "Starting soon": "Gleich geht’s los",
  "Still watching check-in": "Nachfrage „Schaust du noch?“",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Beendet die Synchronisierung auf diesem Gerät. Deine Mediathek bleibt in deinem Stremio-Konto sicher.",
  "Streaming catalogs need a TMDB key": "Streaming-Kataloge benötigen einen TMDB-Schlüssel",
  "Structured data": "Strukturierte Daten",
  "Subsource API key": "Subsource-API-Schlüssel",
  "Subsource returns nothing until a key is saved here.":
    "Subsource liefert nichts, bevor hier ein Schlüssel gespeichert ist.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Ersetze den Griff durch einen Sticker, eine Katze, was immer du magst.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Schaltet jede Regel um, die die Liste gerade zeigt. Bei aktiver Suche betrifft das nur die Treffer.",
  "Switch relay": "Relay wechseln",
  T: "U",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb und RPDB liefern Poster, Artwork und Wertungen. Mit eigenen kostenlosen Schlüsseln laden Grafiken schneller und vollständiger.",
  "Test a stream title": "Stream-Titel testen",
  "That pack could not be imported.": "Dieses Pack konnte nicht importiert werden.",
  "That page answered {status} and sent nothing back.":
    "Die Seite antwortete mit {status} und sendete nichts zurück.",
  "That page answered {status}, so there was nothing to read.":
    "Die Seite antwortete mit {status}, daher gab es nichts zu lesen.",
  "That page sent back no readable content.":
    "Die Seite hat keinen lesbaren Inhalt zurückgesendet.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "„Der letzte Widerstand“ hat seine letzte Folge ausgestrahlt, daher verschwindet die Serie aus der Reihe und kehrt zurück, sobald eine neue erscheint.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "„Der letzte Widerstand“ bleibt in der Reihe, mit einem bernsteinfarbenen Countdown bis zur nächsten Folge.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "Die „Als Nächstes“-Pille erscheint {lead} vor dem Ende. Die Leiste zeigt die letzten drei Minuten.",
  "The account identifier Stremio uses for your library and addon collection.":
    "Die Konto-Kennung, die Stremio für deine Mediathek und deine Add-on-Sammlung verwendet.",
  "The address of the streaming server, including its port.":
    "Die Adresse des Streaming-Servers, einschließlich Port.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "Die Leiste reicht bis {pct} Prozent. Alles hinter der Markierung ist Verstärkung.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "Die von abiyyu gestaltete Oberfläche für den Player: Steuerleiste, Untertitel, Shader und alles andere.",
  "The color of the panel behind the text.": "Die Farbe des Feldes hinter dem Text.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Die dunkelsten Stufen verschmelzen, so verhält sich ein LCD tatsächlich.",
  "The fill color of the subtitle letters themselves.":
    "Die Füllfarbe der Untertitel-Buchstaben selbst.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "Der gefüllte Teil der Zeitleiste. Standardmäßig folgt er deiner Harbor-Akzentfarbe.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Der vollständige Text jeder Lizenz für die mit Harbor ausgelieferte Software. Wähle einen Eintrag, um eine Kopie zu speichern.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "Der Name in deiner Profiladresse, letterboxd.com/dein-name.",
  "The principal open source components Harbor is built from.":
    "Die wichtigsten Open-Source-Komponenten, aus denen Harbor besteht.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Die Veröffentlichung, auf die Harbor achtet. Alles andere auf dieser Seite grenzt sie weiter ein.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "Der Schatten sorgt dafür, dass Titel und Buttons lesbar bleiben. Wird er zu stark reduziert, kämpft der Text mit dem Artwork.",
  "The sidebar set. Click any one to save the SVG.":
    "Das Seitenleisten-Set. Klicke auf eines, um das SVG zu speichern.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "Die kleine Einblendung auf dem Bildschirm, die erscheint, während du während der Wiedergabe das Untertitel-Timing mit Z und X verschiebst. Die automatische Synchronisierung findest du im Tab „Sync“.",
  "The stroke or halo drawn behind the letters.":
    "Die Kontur oder der Schein hinter den Buchstaben.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Der Text, den Harbor auf das Badge schreibt, zum Beispiel REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Diese Schrift ist für formatierte (ASS-)Untertitel nicht verfügbar. Importiere sie erneut als TTF- oder OTF-Datei.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "Die Schrift, in der Untertitel dargestellt werden. Füge eine eigene TTF-, OTF- oder WOFF-Datei hinzu, wenn keine davon passt.",
  "The volume bar stops at 100 percent. No boost is available.":
    "Die Lautstärkeleiste endet bei 100 Prozent. Keine Verstärkung verfügbar.",
  "Then notify": "Dann benachrichtigen",
  "These organisations provide their services to Harbor at no cost.":
    "Diese Organisationen stellen Harbor ihre Dienste kostenlos zur Verfügung.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Diese Reihen sind eingeschaltet, aber auf deiner Startseite ausgeblendet. Wähle „Anzeigen“, um eine zurückzuholen.",
  "This badge is hidden everywhere streams show format chips.":
    "Dieses Badge ist überall ausgeblendet, wo Streams Format-Chips zeigen.",
  "This badge uses art you picked instead of Harbor's default.":
    "Dieses Badge verwendet ein von dir gewähltes Bild statt Harbors Standard.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Das lässt sich nicht rückgängig machen. Du müsstest ein neues Relay bereitstellen.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Dadurch werden diese Einträge aus deiner Mediathek gelöscht. Beim erneuten Abspielen werden sie wieder hinzugefügt.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Kachele dein eigenes Artwork über die Zeitleiste, statt einer einfarbigen Füllung.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Titel, die du in deinen lokalen Downloads teilweise gesehen hast, auch offline.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Trakt-Fortschritt",
  Trigger: "Auslöser",
  "Turn on AniList comments first.": "Schalte zuerst die AniList-Kommentare ein.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Schalte die Option aus, um die Regel zu behalten, sie aber vorerst nichts mehr senden zu lassen.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Wenn eingeschaltet, überwacht Harbor nur die Live-TV-Kanäle, die du mit einem Stern markiert hast. Aus bedeutet alle Kanäle in deinen Playlists.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Wenn du das einschaltest, erscheinen deine Letterboxd-Kataloge auf der Startseite und auf jeder Filmseite ein Letterboxd-Bereich.",
  "Type any release name here to see what Harbor would badge it with.":
    "Gib hier einen beliebigen Release-Namen ein, um zu sehen, mit welchem Badge Harbor ihn kennzeichnen würde.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Nicht verfügbar, solange „Weiterschauen“ für jedes Profil privat bleibt, da der Simkl-Fortschritt von allen Profilen dieses Kontos geteilt wird.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Nicht verfügbar, solange „Weiterschauen“ für jedes Profil privat bleibt, da der Trakt-Fortschritt von allen Profilen dieses Kontos geteilt wird.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Nicht verfügbar, solange „Weiterschauen“ für jedes Profil privat bleibt.",
  "Unpin this competition": "Diesen Wettbewerb lösen",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Bis zu 3840 × 2160, wenn die Quelle das hergibt. Der Start dauert einen Moment länger.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Uploads bleiben auf diesem Computer. Halte die Datei unter 250 KB.",
  "Use for this fixture": "Für dieses Spiel verwenden",
  "Using these": "Verwendet werden",
  "Video element": "Videoelement",
  "Warming up…": "Wird aufgewärmt…",
  "What the sidebar icons do when you land on them.":
    "Was die Seitenleisten-Symbole tun, wenn du auf sie triffst.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Wie diese Regel in deiner Liste heißt. Lass das Feld leer, und Harbor benennt sie nach dem Auslöser.",
  "Where Play looks first": "Wo „Abspielen“ zuerst sucht",
  "Where a subtitle line sits across the width of the video.":
    "Wo eine Untertitelzeile über die Breite des Videos sitzt.",
  "Where badges come from": "Woher Badges kommen",
  "Yellow cards": "Gelbe Karten",
  "You have not added any favourites yet": "Du hast noch keine Favoriten hinzugefügt",
  "Your AniList account": "Dein AniList-Konto",
  "Your Trakt account": "Dein Trakt-Konto",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "Dein eigener Fortschritt im Harbor-Konto. Für fast alle die Hauptquelle.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Deine Einstellungen, der Layoutzustand und kleine Nachschlage-Caches. Das Leeren der Caches verkleinert diesen Wert.",
  at: "bei",
  icons: "Symbole",
  "in 4d 6h": "in 4 T 6 Std.",
  "in {d}d": "in {d} T",
  "in {d}d {h}h": "in {d} T {h} Std.",
  "in {h}h": "in {h} Std.",
  "in {h}h {m}m": "in {h} Std. {m} Min.",
  "in {m}m": "in {m} Min.",
  "in {n}m": "in {n} Min.",
  "in {n}s": "in {n} Sek.",
  "nowhere yet": "noch nirgends",
  "{count} installed. Their results are merged in with everything else.":
    "{count} installiert. Ihre Ergebnisse werden mit allem anderen zusammengeführt.",
  "{count} installed. Their results are merged in with everything else.#one":
    "{count} installiert. Seine Ergebnisse werden mit allem anderen zusammengeführt.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} von {n} an",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} Badges verwenden ein von dir gewähltes Bild statt Harbors Standard.",
  "{n} badges use art you picked instead of Harbor's default.#one":
    "{n} Badge verwendet ein von dir gewähltes Bild statt Harbors Standard.",
  "{n} badges, by {name}": "{n} Badges, von {name}",
  "{n} badges, by {name}#one": "{n} Badge, von {name}",
  "{n} films.": "{n} Filme.",
  "{n} films.#one": "{n} Film.",
  "{n} followed": "{n} gefolgt",
  "{n} found": "{n} gefunden",
  "{n} images in that pack could not be loaded.":
    "{n} Bilder in diesem Pack konnten nicht geladen werden.",
  "{n} images in that pack could not be loaded.#one":
    "{n} Bild in diesem Pack konnte nicht geladen werden.",
  "{n} seconds": "{n} Sekunden",
  "{n} seconds#one": "{n} Sekunde",
  "{n}x card width": "{n}x Kartenbreite",
  "{trigger}. Sends to {channels}.": "{trigger}. Sendet an {channels}.",
  "Player controls in Big Picture": "Player-Steuerung in Big Picture",
  Desktop: "Desktop",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Lädt den gesamten Torrent während des Schauens im Hintergrund in Harbors Stream-Cache, auch bei Pause, damit große Remuxes vorab geladen werden. Nur P2P: Debrid- und andere HTTPS-Streams bleiben im Arbeitsspeicher und werden nie auf die Festplatte geschrieben. Braucht mehr Speicherplatz und Bandbreite; wird beim Wechseln oder Schließen geleert.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Bemisst den Cache nach dem Arbeitsspeicher dieses Computers: etwa 1/16 des RAM, zwischen 256 MB und 1 GB, aufgeteilt in 75 % voraus und 25 % zurück. Für die meisten Verbindungen empfohlen.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Maximaler Arbeitsspeicher für gepuffertes Video, vorwärts und rückwärts.",
  "Capped to {size} to protect memory.": "Auf {size} begrenzt, um den Arbeitsspeicher zu schützen.",
  "Sign out of Nuvio": "Von Nuvio abmelden",
  "Sign in to Nuvio": "Bei Nuvio anmelden",
  "Sign in to Nuvio to open your profile.": "Melde dich bei Nuvio an, um dein Profil zu öffnen.",
  "Paused on PublicMetaDB": "Pausiert bei PublicMetaDB",
  "Airing soon": "Bald im Programm",
  "in {days}d {hours}h": "in {days} T {hours} Std.",
  "in {hours}h {minutes}m": "in {hours} Std. {minutes} Min.",
  "in {minutes}m": "in {minutes} Min.",
  "Browse by Country": "Nach Land stöbern",
  "The canon": "Der Kanon",
  "Layout Style": "Layout-Stil",
  "In {n} days": "In {n} Tagen",
  "In {d}d {h}h {m}m": "In {d} T {h} Std. {m} Min.",
  "In {h}h {m}m": "In {h} Std. {m} Min.",
  "In {n} min": "In {n} Min.",
  "My Groups": "Meine Gruppen",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Bestätige Harbor in deinem Browser und kehre dann hierher zurück. Wenn sich Harbor nicht automatisch öffnet, nutze „Harbor öffnen“ auf der Bestätigungsseite oder füge den Code unten ein.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "Warte auf den Browser...",
  "Sign in with Nuvio": "Mit Nuvio anmelden",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Öffnet nuvio.tv/link in deinem Browser. Gib den Code ein oder bestätige online.",
  "Show chapter marks on seekbar": "Kapitelmarken auf der Suchleiste anzeigen",
  "Remove profile PIN": "Profil-PIN entfernen",
  "Confirm your current PIN to remove protection.":
    "Bestätige deine aktuelle PIN, um den Schutz zu entfernen.",
  "Enter PIN to delete": "PIN zum Löschen eingeben",
  "Nuvio account": "Nuvio-Konto",
  "Use primary addons": "Haupt-Add-ons verwenden",
  "Inherit installed addons and providers configured by the primary profile.":
    "Übernimmt die installierten Add-ons und eingerichteten Anbieter des Hauptprofils.",
  "Use separate addons": "Eigene Add-ons verwenden",
  "Install and configure independent addons and providers for this profile.":
    "Installiere und konfiguriere unabhängige Add-ons und Anbieter für dieses Profil.",
  "Pick a 4-digit PIN to lock this profile.":
    "Wähle eine 4-stellige PIN, um dieses Profil zu sperren.",
  "Enter the 4-digit PIN to edit this profile.":
    "Gib die 4-stellige PIN ein, um dieses Profil zu bearbeiten.",
  "Set up Live TV to watch these events.": "Richte Live-TV ein, um diese Events zu schauen.",
  "mpv could not start": "mpv konnte nicht gestartet werden",
  "Playing in your mpv": "Wiedergabe in deinem mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor hält deinen Fortschritt während der Wiedergabe synchron. Schließe mpv, um hierher zurückzukehren.",
  "Bringing your Nuvio library?": "Bringst du deine Nuvio-Mediathek mit?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Verbinde Nuvio, um deine Profile, deine Merkliste und Add-ons zu synchronisieren.",
  "Open Nuvio settings": "Nuvio-Einstellungen öffnen",
  "Backdrop mosaic": "Hintergrundmosaik",
  "Backdrop zoom": "Hintergrundzoom",
  "Snapshot {date}": "Schnappschuss {date}",
  "Inducted {year}": "Aufgenommen {year}",
  Credits: "Credits",
  "Essay by {name}": "Essay von {name}",
  "Essay from the Library": "Essay der Library of Congress",
  "Showing {shown} of {total} from the last snapshot.":
    "{shown} von {total} aus dem letzten Schnappschuss.",
  "Spine {n}": "Spine {n}",
  "Film Registry": "Film Registry",
  "One other screen version": "Eine weitere Verfilmung",
  "{n} other screen versions": "{n} weitere Verfilmungen",
  Television: "Fernsehen",
  Private: "Privat",
  "Remove {title} from {list} on PMDB": "{title} aus {list} auf PMDB entfernen",
  "Add {title} to {list} on PMDB": "{title} zu {list} auf PMDB hinzufügen",
  "In PMDB": "In PMDB",
  "Add to PMDB": "Zu PMDB hinzufügen",
  "No Season": "Keine Staffel",
  "One episode · Apple Podcasts": "Eine Folge · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} Folgen · Apple Podcasts",
  "Based on": "Basiert auf",
  Soundtrack: "Soundtrack",
  "Discussed on": "Besprochen bei",
  "Cinema release": "Kinostart",
  "Digital release": "Digitaler Start",
  "Remove from {list} on PMDB": "Aus {list} auf PMDB entfernen",
  "Add to {list} on PMDB": "Zu {list} auf PMDB hinzufügen",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Digital",
  "Shot on": "Gedreht mit",
  Camera: "Kamera",
  Cameras: "Kameras",
  Lens: "Objektiv",
  Lenses: "Objektive",
  "Film stock": "Filmmaterial",
  Finish: "Finish",
  "Shares crew with 1 other film": "Teilt Crew mit 1 anderen Film",
  "Shares crew with {n} other films": "Teilt Crew mit {n} anderen Filmen",
  "Shares crew with": "Teilt Crew mit",
  "Three or more of the same crew": "Drei oder mehr aus derselben Crew",
  "Same source": "Gleiche Quelle",
  "Shares {n} crew": "Teilt {n} Crewmitglieder",
  "Shares {n} crew#one": "Teilt {n} Crewmitglied",
  "Synced to Nuvio Cloud": "Mit Nuvio Cloud synchronisiert",
  Setting: "Schauplatz",
  Period: "Epoche",
  "The series that carried {name} beyond its own borders":
    "Die Serien, die {name} über die eigenen Grenzen hinausgetragen haben",
  "The films that carried {name} beyond its own borders":
    "Die Filme, die {name} über die eigenen Grenzen hinausgetragen haben",
  "1 title from {name}": "1 Titel aus {name}",
  "{n} titles from {name}": "{n} Titel aus {name}",
  "The country's biggest names, ranked across their whole careers":
    "Die größten Namen des Landes, gereiht über ihre gesamte Karriere",
  "The directors from {name}, ranked across their whole careers":
    "Die Regisseure aus {name}, gereiht über ihre gesamte Karriere",
  "Top ten films of {year}": "Die zehn besten Filme des Jahres {year}",
  "Classic layout": "Klassisches Layout",
  "Grid layout": "Rasterlayout",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Melde dich in deinem Nuvio-Konto an, um „Weiterschauen“ und den Wiedergabeverlauf zu synchronisieren.",
  "Back to My Groups": "Zurück zu „Meine Gruppen“",
  "Edit group": "Gruppe bearbeiten",
  "Add to Home": "Zur Startseite hinzufügen",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Diese Gruppe löschen? Die ursprünglichen Listen auf MDBList und Trakt bleiben unverändert.",
  "Enter an MDBList or Trakt list URL.": "Gib die URL einer MDBList- oder Trakt-Liste ein.",
  "This list is already in this group.": "Diese Liste ist bereits in dieser Gruppe.",
  "MDBList or Trakt list URL": "URL einer MDBList- oder Trakt-Liste",
  "Add an MDBList or Trakt list to start filling this group.":
    "Füge eine MDBList- oder Trakt-Liste hinzu, um diese Gruppe zu füllen.",
  "Edit list": "Liste bearbeiten",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Wähle ein PNG-, JPEG- oder WebP-Bild unter 10 MB.",
  "Could not read this image.": "Dieses Bild konnte nicht gelesen werden.",
  "This image is too large. Choose a smaller image.":
    "Dieses Bild ist zu groß. Wähle ein kleineres Bild.",
  "New group": "Neue Gruppe",
  "Use an HTTPS image URL or upload an image.":
    "Verwende eine HTTPS-Bild-URL oder lade ein Bild hoch.",
  "Group name": "Gruppenname",
  "Group artwork": "Gruppen-Artwork",
  "Group artwork preview": "Vorschau des Gruppen-Artworks",
  "Leave the image empty to use the Harbor logo.":
    "Lass das Bild leer, um das Harbor-Logo zu verwenden.",
  "Could not load this list.": "Diese Liste konnte nicht geladen werden.",
  "Back to group": "Zurück zur Gruppe",
  "This list is empty.": "Diese Liste ist leer.",
  "Added 1 new title from your folders": "1 neuer Titel aus deinen Ordnern hinzugefügt",
  "Added {n} new titles from your folders": "{n} neue Titel aus deinen Ordnern hinzugefügt",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Erstelle eine Gruppe, wähle ihr Artwork und ordne MDBList- und Trakt-Listen darin an.",
  "{n} lists": "{n} Listen",
  "{n} lists#one": "{n} Liste",
  "Unavailable list": "Nicht verfügbare Liste",
  "PublicMetaDB list": "PublicMetaDB-Liste",
  "Default list": "Standardliste",
  "Set as default": "Als Standard festlegen",
  "Refresh PublicMetaDB lists": "PublicMetaDB-Listen aktualisieren",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Deine PublicMetaDB-Standardliste ist nicht verfügbar. Wähle eine Liste und lege sie als Standard fest.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "„Zu PMDB hinzufügen“ speichert in deiner Standardliste. Das Stöbern in einer anderen Liste ändert daran nichts.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Dein erstes „Zu PMDB hinzufügen“ erstellt eine private Merkliste.",
  "This PublicMetaDB list is empty.": "Diese PublicMetaDB-Liste ist leer.",
  "{n} in your Nuvio library": "{n} in deiner Nuvio-Mediathek",
  "Release to place": "Zum Ablegen loslassen",
  "Born today": "Heute geboren",
  "Seen all {total} films": "Alle {total} Filme gesehen",
  "Seen {n} of {total} films": "{n} von {total} Filmen gesehen",
  Editing: "Schnitt",
  "Production Design": "Szenenbild",
  "Costume Design": "Kostümdesign",
  "Searching streams": "Streams werden gesucht",
  "Sources unavailable": "Quellen nicht verfügbar",
  "The service refused the request, so there was nothing for the plugin to return.":
    "Der Dienst hat die Anfrage abgelehnt, daher hatte das Plugin nichts zurückzugeben.",
  "No synopsis yet.": "Noch keine Handlungsangabe.",
  "Return to playback": "Zurück zur Wiedergabe",
  "You just finished": "Du hast gerade gesehen",
  "Closing in {n}s": "Schließt in {n} Sek.",
  "Arrange the plugin tab": "Plugin-Tab anordnen",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Das ordnet die Seite „Alle Plugins“ an. Ein einzelnes Plugin listet weiterhin seine eigenen Reihen so auf, wie es sie meldet.",
  "No plugin has any rows to arrange.": "Kein Plugin hat Reihen zum Anordnen.",
  "All plugins": "Alle Plugins",
  "Filter plugins...": "Plugins filtern...",
  "Results for {q}": "Ergebnisse für {q}",
  "Search the plugins for a title": "Die Plugins nach einem Titel durchsuchen",
  "No plugin has anything for that title.": "Kein Plugin hat etwas zu diesem Titel.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Alle Reihen sind ausgeblendet. Nutze „Anordnen“, um eine zurückzuholen.",
  "No plugin catalogs yet": "Noch keine Plugin-Kataloge",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Installiere ein Plugin mit eigenen Reihen, dann erscheinen sie hier als Poster-Reihen.",
  "Manage plugins": "Plugins verwalten",
  Anyone: "Alle",
  Selected: "Ausgewählt",
  "Account Provider": "Konto-Anbieter",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Wähle, welcher Streaming-Dienst deine aktive Identität, Profile, deinen Wiedergabefortschritt und deine Add-ons bereitstellt.",
  "Connected as {email}": "Verbunden als {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Nutzt das Cloud-Backend von Stremio. Deine Mediathek, installierte Streaming-Add-ons und der offizielle Wiedergabeverlauf bleiben mit deinem Stremio-Konto synchron.",
  "Single cloud account": "Ein einziges Cloud-Konto",
  "Stremio Addon Protocol": "Stremio-Add-on-Protokoll",
  "Harbor local profiles": "Lokale Harbor-Profile",
  "Connect Stremio": "Stremio verbinden",
  "Select Stremio": "Stremio auswählen",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Nutzt das Cloud-Backend von Nuvio. Synchronisiere bis zu 6 Cloud-Profile, serverseitige PIN-Sperren, „Weiterschauen“ pro Profil und übernommene Add-ons des Hauptprofils.",
  "6 cloud profiles": "6 Cloud-Profile",
  "Cloud PIN protection": "Cloud-PIN-Schutz",
  "Isolated continue watching": "Getrenntes „Weiterschauen“",
  "Connect Nuvio": "Nuvio verbinden",
  "Select Nuvio": "Nuvio auswählen",
  "How Account Provider works:": "So funktioniert der Konto-Anbieter:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Mit der Wahl eines Anbieters wandern deine Profile, dein Wiedergabeverlauf und deine Add-ons ins Ökosystem dieses Anbieters. Beide Konten bleiben angemeldet, sodass du jederzeit ohne Datenverlust zwischen ihnen wechseln kannst.",
  "Profile name is synced directly with your Nuvio account.":
    "Der Profilname wird direkt mit deinem Nuvio-Konto synchronisiert.",
  "Reset to Nuvio avatar": "Auf Nuvio-Avatar zurücksetzen",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Melde dich über nuvio.tv/link an oder verknüpfe dich, um Profile, Merkliste und Add-ons zu synchronisieren.",
  "Connected to Nuvio": "Mit Nuvio verbunden",
  "Nuvio Account ID": "Nuvio-Konto-ID",
  "Unique identifier for your Nuvio cloud account.":
    "Eindeutige Kennung deines Nuvio-Cloud-Kontos.",
  "Stops syncing with your Nuvio account on this device.":
    "Beendet die Synchronisierung mit deinem Nuvio-Konto auf diesem Gerät.",
  "Sync with Nuvio Profile": "Mit Nuvio-Profil synchronisieren",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Verknüpfe dieses Harbor-Profil ({name}) mit einem bestimmten Nuvio-Cloud-Profilplatz. Wiedergabefortschritt und „Weiterschauen“ bleiben auf dieses Profil beschränkt.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio unterstützt bis zu 6 Cloud-Profile mit getrenntem „Weiterschauen“, synchronisierten Add-ons und PIN-Sperren.",
  "Connect Nuvio account": "Nuvio-Konto verbinden",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Wähle ein Profil zum Wechseln. Du kannst die Details und Einstellungen deines eigenen Profils bearbeiten.",
  "Sync profiles now": "Profile jetzt synchronisieren",
  "Syncing...": "Wird synchronisiert...",
  "Nuvio collection": "Nuvio-Sammlung",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Verbinde zuerst dein Nuvio-Konto. Deine installierten Add-ons werden von dort synchronisiert.",
  "Pulled from your Nuvio account.": "Aus deinem Nuvio-Konto geholt.",
  "Addon collection mode": "Add-on-Sammlungsmodus",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Lege fest, ob Nuvio mit eigenen, getrennten Add-ons arbeitet oder sich mit deiner Stremio-Mediathek zusammenführt.",
  "Maintain separate addons": "Getrennte Add-ons führen",
  Isolated: "Getrennt",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Führe eine eigenständige Add-on-Liste für Nuvio. Stremio-Add-ons bleiben getrennt und gelangen weder auf Nuvio-Seiten noch in Wiedergabequellen von Nuvio.",
  "Display combined addons": "Kombinierte Add-ons anzeigen",
  "With tags": "Mit Tags",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Zeigt Nuvio- und Stremio-Add-ons gemeinsam in deiner Mediathek, mit den Herkunfts-Tags [Nuvio] und [Stremio] im Add-on-Manager und in den Streaming-Quellen.",
  "Privileges for secondary profiles": "Berechtigungen für Zweitprofile",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Standardmäßig können Zweitprofile nur ihr eigenes Profil und ihre eigenen Einstellungen anpassen. Du kannst Zweitprofilen die Erlaubnis für die folgenden Verwaltungsaktionen erteilen.",
  "Allow adding new profiles": "Hinzufügen neuer Profile erlauben",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Zeigt für Zweitprofile den Button „+ Profil hinzufügen“ in den Einstellungen und bei „Wer schaut gerade?“ an.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Diese Datei liegt in OneDrive. Ist „Dateien bei Bedarf“ aktiviert, ist die Datei ein Cloud-Platzhalter, bis sie heruntergeladen wird. Klicke im Finder mit gedrückter Ctrl-Taste darauf und wähle",
  "Allow configuring the profile prompt": "Konfiguration der Profilabfrage erlauben",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Erlaubt Zweitprofilen zu ändern, wann Harbor fragt, wer schaut, und ob der Profilton abgespielt wird.",
  "Allow switching account provider": "Wechsel des Konto-Anbieters erlauben",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Erlaubt Zweitprofilen den Zugriff auf den Tab „Konto-Anbieter“ und den Wechsel zwischen Stremio- und Nuvio-Modus.",
  "Allow managing Harbor account": "Verwaltung des Harbor-Kontos erlauben",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Erlaubt Zweitprofilen den Zugriff auf den Tab „Harbor-Konto“, um den Sync-Status einzusehen und Cloud-Zugangsdaten zu verwalten.",
  "Allow managing Stremio & Nuvio account": "Verwaltung des Stremio- und Nuvio-Kontos erlauben",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Erlaubt Zweitprofilen den Zugriff auf den Tab „Stremio-“ oder „Nuvio-Konto“, um Zugangsdaten, Profilzuordnung, Installationslinks und synchronisierte Add-ons einzusehen.",
  "Allow signing out of Stremio & Nuvio from menu":
    "Abmeldung von Stremio und Nuvio über das Menü erlauben",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Erlaubt Zweitprofilen, das Stammkonto von Stremio oder Nuvio über das Profil-Dropdown oben rechts zu trennen oder abzumelden.",
  "Account provider": "Konto-Anbieter",
  "Accessible for primary profile": "Zugänglich für das Hauptprofil",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Die Einstellungen des Konto-Anbieters erlauben den Wechsel zwischen Stremio und Nuvio. Diese Aktion ist dem Hauptprofil vorbehalten.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Die Verwaltung des Harbor-Hauptkontos in der Cloud ist dem Hauptprofil vorbehalten.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Nuvio-Zugangsdaten, Profilplatz-Zuordnung und Cloud-Add-ons sind dem Hauptprofil vorbehalten.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Stremio-Zugangsdaten, Installationslinks und synchronisierte Add-ons sind dem Hauptprofil vorbehalten.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Um auf die Konto-Einstellungen für Administratoren zuzugreifen, wechsle zum Hauptprofil oder lass es unter Einstellungen > Profile > Berechtigungen für Zweitprofile die Berechtigungen aktivieren.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Verbinde dein Nuvio-Konto, um Wiedergabefortschritt, Profilplätze und Add-ons zu synchronisieren.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor holt die Add-ons, die in deinem Nuvio-Profil eingerichtet sind.",
  "Smoothed frame rate": "Geglättete Bildrate",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Verdoppeln ist am saubersten: Ein Film mit 24 fps wird zu exakt 48, sodass jedes Bild gleichmäßig verteilt ist. Festes 60 teilt 24 ungleichmäßig und ist die übliche Ursache für Flimmern oder abgerissene Bewegung.",
  "Turn on SVP above to choose the frame rate.": "Schalte oben SVP ein, um die Bildrate zu wählen.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "An Display anpassen",
  "Autoplay trailer resolution": "Auflösung für Trailer mit Autoplay",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Auflösung für Trailer, die auf Startseite und Detailseiten automatisch abgespielt werden. Höhere Auflösungen brauchen eventuell länger zum Starten.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Bevorzugte Sprache für Anime-Titel auf Karten, in der Auswahl und in deiner Discord-Präsenz.",
  "Nuvio library": "Nuvio-Mediathek",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "Dein eigener Fortschritt im Nuvio-Konto. Für fast alle die Hauptquelle.",
  "PublicMetaDB progress": "PublicMetaDB-Fortschritt",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Holt, was du bei PublicMetaDB teilweise gesehen hast, in die Reihe, gekennzeichnet mit dem PublicMetaDB-Logo. Erfordert ein verbundenes PublicMetaDB-Konto.",
  "Keep folders up to date": "Ordner aktuell halten",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Prüft beim Öffnen die Ordner, die bereits in deiner Mediathek sind, und fügt neu Gefundenes hinzu. Bereits vorhandene Titel bleiben unberührt, auch solche, die du mit „Identifizieren“ korrigiert hast.",
  "mpv window": "mpv-Fenster",
  "External player": "Externer Player",
  "Play in my own mpv": "In meinem eigenen mpv abspielen",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Öffnet Videos in deinem installierten mpv mit deiner eigenen mpv.conf, deinen Skripten und Tasten. Harbor folgt ihm, um deinen Fortschritt zu speichern und Folgen als gesehen zu markieren.",
  "mpv location": "mpv-Speicherort",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "Das zu öffnende mpv-Programm. Lass das Feld leer, um mpv aus deinem PATH zu verwenden.",
  "mpv options": "mpv-Optionen",
  "Extra command line options passed to mpv. Optional.":
    "Zusätzliche Befehlszeilenoptionen, die an mpv übergeben werden. Optional.",
  "Picture in picture": "Bild-in-Bild",
  "Picture in picture style": "Bild-in-Bild-Stil",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "„Größe ändern“ verkleinert das Harbor-Fenster selbst, die App geht also mit. „Abgelöst“ verschiebt das Video in ein eigenes schwebendes Fenster und gibt dir Harbor zurück, sodass du weiterstöbern kannst, während es läuft.",
  Resize: "Größe ändern",
  Detached: "Abgelöst",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor konnte die Laufzeitumgebung nicht starten, die Android-Erweiterungen benötigen. Installiere Harbor neu oder installiere Java 17 oder neuer und versuche es dann erneut.",
  "Plugins are disabled for this installation.": "Plugins sind für diese Installation deaktiviert.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Das sieht nicht nach einem Plugin-Repository aus. Harbor liest seine eigenen Plugin-Manifeste, Provider-Skript-Manifeste und Android-Erweiterungs-Repositories.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Das ist ein App-Link, keine Webadresse. Öffne das Repository in einem Browser und füge den https-Link zu seiner JSON-Datei ein.",
  "This kind of extension can only be installed in the desktop app.":
    "Diese Art von Erweiterung lässt sich nur in der Desktop-App installieren.",
  "Could not install: {error}": "Installation nicht möglich: {error}",
  "Stopped after {n} failures.": "Nach {n} Fehlschlägen gestoppt.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Plugins suchen Streams auf Seiten, die Harbor nicht kennt. Alles hier hast du selbst aus Repositories installiert, die du ausgewählt hast.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Pausiere oder starte alle Plugins auf einmal, ohne etwas zu entfernen. Der Schalter unten legt fest, wo sie abgefragt werden.",
  "Use plugins outside the Plugins page": "Plugins außerhalb der Plugin-Seite verwenden",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Lass Android-Erweiterungen, die eigene Reihen bereitstellen, auch von Start, Entdecken, Katalogen, der Suche und dem Abspielen-Button abfragen. Ein Plugin ohne eigene Reihen ist sonst nirgends zu finden, daher wird es in jedem Fall abgefragt.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Lass auch den automatischen Download und das Vorladen der nächsten Folge Plugins abfragen. Bei „Aus“ bleiben Plugins aus der Hintergrundarbeit heraus.",
  "Show languages on plugin posters": "Sprachen auf Plugin-Postern anzeigen",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Manche Plugins benennen einen Eintrag nach allem, was er enthält, sodass die Sprachen im Titel stehen. Harbor liest sie wieder aus und kennzeichnet das Poster. Wird nur angezeigt, wenn das Plugin sie liefert.",
  "Show quality on plugin posters": "Qualität auf Plugin-Postern anzeigen",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Kennzeichnet die Auflösungen, die der Eintrag eines Plugins nennt, die beste zuerst, und zählt den Rest. Wird nur angezeigt, wenn das Plugin sie liefert.",
  "Refresh all": "Alle aktualisieren",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Fragt jedes Plugin ab, das Harbor stillgelegt hat. Eines, das antwortet, kehrt zurück; die anderen bleiben pausiert.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Füge den Manifest-Link eines Repositorys ein, dem du vertraust. Harbor liest seine eigenen Plugin-Repositories, Provider-Skript-Repositories und Android-Erweiterungs-Repositories unverändert und installiert nichts, bevor du es willst.",
  "Reopen playing broadcasts after changing this setting.":
    "Öffne laufende Übertragungen nach Änderung dieser Einstellung erneut.",
  "Please enter your PublicMetaDB API key": "Bitte gib deinen PublicMetaDB-API-Schlüssel ein",
  "Invalid API key or unable to reach PublicMetaDB":
    "Ungültiger API-Schlüssel oder PublicMetaDB nicht erreichbar",
  "Connection failed. Check your network or API key":
    "Verbindung fehlgeschlagen. Prüfe dein Netzwerk oder den API-Schlüssel",
  "Connection verified": "Verbindung bestätigt",
  "Connection failed": "Verbindung fehlgeschlagen",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Verfolge deinen Wiedergabeverlauf und synchronisiere Fortsetzungspunkte mit PublicMetaDB. Erzeuge zum Verbinden einen API-Schlüssel in deinen PublicMetaDB-Profileinstellungen.",
  "Username (optional)": "Benutzername (optional)",
  "e.g. username": "z. B. benutzername",
  "API Key": "API-Schlüssel",
  "Hide key": "Schlüssel ausblenden",
  "Show key": "Schlüssel anzeigen",
  "Connect PublicMetaDB": "PublicMetaDB verbinden",
  "Get an API key": "API-Schlüssel holen",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor scrobbelt deinen Wiedergabefortschritt und synchronisiert den Wiedergabeverlauf mit PublicMetaDB.",
  "Tracking & Scrobble": "Tracking & Scrobbeln",
  "Scrobble playback progress": "Wiedergabefortschritt scrobbeln",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Speichert beim Schauen automatisch Fortsetzungspunkte und markiert abgeschlossene Titel in PublicMetaDB.",
  "Show in Continue Watching": "In „Weiterschauen“ anzeigen",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Bezieht PublicMetaDB-Fortsetzungspunkte in Harbors Startseiten-Reihe „Weiterschauen“ ein.",
  "Account & Connection": "Konto & Verbindung",
  "PublicMetaDB username": "PublicMetaDB-Benutzername",
  "Profile linked to publicmetadb.com/u/{username}":
    "Profil verknüpft mit publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Lege deinen Benutzernamen fest, um direkt auf dein öffentliches Profil zu verlinken.",
  "Set username": "Benutzernamen festlegen",
  "Verify connection": "Verbindung überprüfen",
  "Test that your stored API key is still valid and reachable.":
    "Teste, ob dein gespeicherter API-Schlüssel noch gültig und erreichbar ist.",
  "Testing...": "Wird getestet...",
  "Test Connection": "Verbindung testen",
  "Disconnect PublicMetaDB?": "PublicMetaDB trennen?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "Das Scrobbeln der Wiedergabe und die Synchronisierung von Fortsetzungspunkten mit PublicMetaDB enden für dieses Profil.",
  "Choose trailer playback quality.": "Wähle die Wiedergabequalität der Trailer.",
  Seconds: "Sekunden",
  sec: "Sek.",
  "More like this at the end": "„Mehr davon“ am Ende",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Zeigt Empfehlungen, wenn ein Film, ein Serienfinale oder ein Anime-Film endet. Am Ende füllt die Karte den Bildschirm; davor schrumpft der Film in eine Ecke und läuft dahinter weiter.",
  "Custom lead time": "Eigene Vorlaufzeit",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Gib eine genaue Zeit bis 30 Minuten ein. Minuten allein zählen als 00 Sekunden, Sekunden allein als 0 Minuten.",
  Countdown: "Countdown",
  "Act automatically if nothing is chosen before time runs out.":
    "Automatisch handeln, wenn vor Ablauf der Zeit nichts ausgewählt wird.",
  "Countdown length": "Countdown-Dauer",
  "How long Harbor waits before acting on the countdown.":
    "Wie lange Harbor wartet, bevor es nach dem Countdown handelt.",
  "{n}s": "{n} s",
  "When the countdown ends": "Wenn der Countdown endet",
  "Close the player, or start whichever recommendation is focused.":
    "Den Player schließen oder die fokussierte Empfehlung starten.",
  "Play focused": "Fokussierte abspielen",
  "Episode and season metadata": "Folgen- und Staffel-Metadaten",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Zwischengespeicherte Folgenlisten, Staffeldetails und Artwork-Verweise. Wird beim Stöbern neu aufgebaut.",
  "{n} entries": "{n} Einträge",
  "{n} entries#one": "{n} Eintrag",
  "{n} cache hits": "{n} Cache-Treffer",
  "{n} cache misses": "{n} Cache-Fehlzugriffe",
  "{n} cache misses#one": "{n} Cache-Fehlzugriff",
  "Poster thumbnails": "Poster-Vorschaubilder",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Folgen-Vorschaubilder und Poster, bis zu 30 Tage in einem Limit von 2 GB aufbewahrt. Wird beim Stöbern neu aufgebaut.",
  "{size} across {n} files": "{size} in {n} Dateien",
  "{size} across {n} files#one": "{size} in {n} Datei",
  "How often Harbor re-reads this library automatically.":
    "Wie oft Harbor diese Mediathek automatisch neu einliest.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Wenn du etwas senden wolltest, sende es an Stremio oben oder an eine der Wohltätigkeitsorganisationen unten. Alle bewirken damit mehr Gutes.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Unterstütze Stremio oder spende an eine der Organisationen unten, und das Abzeichen landet auf deinem Profil.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.":
    "Vorübergehende saisonale Einstellungen für Spooktober.",
  "Spooktober banner": "Spooktober-Banner",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Blende das Banner aus, halte es klein in der oberen rechten Ecke des Hauptbereichs oder zeige das ganze Banner unter dem Hauptbereich.",
  "Small - Top Right": "Klein – oben rechts",
  "Below hero": "Unter dem Hauptbereich",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Passe Reihenüberschriften, Titel unter Poster-Karten und den Player-Titel unabhängig voneinander in der Größe an. Du kannst den Player-Titel auch mit dem Serienamen statt der Folge beginnen lassen.",
  "Card title size": "Größe der Kartentitel",
  "Movie and TV show titles beneath poster cards.":
    "Film- und Serientitel unter den Poster-Karten.",
  "Card title preview": "Vorschau des Kartentitels",
  "The Lord of the Rings: The Fellowship of the Ring": "Der Herr der Ringe: Die Gefährten",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Melde dich zuerst bei Nuvio an, damit Harbor weiß, welche Merkliste synchronisiert werden soll.",
  "Prize pool": "Preisgeld",
  "Match list only; bracket structure is not available for this title.":
    "Nur Spielliste; für diesen Titel ist keine Turnierbaum-Struktur verfügbar.",
  "Race time": "Rennzeit",
  "Average speed (mph)": "Durchschnittsgeschwindigkeit (mph)",
  Leader: "Führender",
  "Full score": "Gesamtergebnis",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Auf diesem Gerät entfernt. Der Wiedergabefortschritt bei einigen Anbietern konnte nicht gelöscht werden.",
  "Also clear provider playback progress": "Auch den Wiedergabefortschritt bei Anbietern löschen",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Wenn du eine „Weiterschauen“-Karte verwirfst, wird auch ihre gespeicherte Wiedergabeposition bei jedem verbundenen Anbieter gelöscht. Wiedergabeverlauf, Wertungen und Merklisten-Status bleiben unverändert.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Keine Programmquelle für diese Playlist. Füge eine EPG-URL hinzu, um Programminfos zu sehen.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Programmführer nicht verfügbar. Prüfe die EPG-Quelle oder aktualisiere die Playlist.",
  "Move subtitles above player controls": "Untertitel über die Player-Steuerung verschieben",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Hebt Untertitel an, solange die Player-Steuerung sichtbar ist, damit sie nie verdeckt werden. Untertitel, die du bereits höher platziert hast, bleiben dort.",
  "Seekr · preview thumbnails": "Seekr · Vorschaubilder",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Optional. Füge deinen eigenen kostenlosen Seekr-API-Schlüssel ein, um zuerst Seekrs Vorschaubilder zu zeigen und auf lokales FFmpeg-Trickplay zurückzufallen, wenn Seekr keinen Treffer hat. Lass das Feld leer, um nur lokale Vorschauen zu verwenden.",
  "Get a key at seekr.tv": "Schlüssel auf seekr.tv holen",
  "Seekr preview thumbnails": "Seekr-Vorschaubilder",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "„{title}“ wird aus „Weiterschauen“ entfernt und bei verbundenen Trackern, die es unterstützen, als „Abgebrochen“ markiert.",
  "Allow playing unreleased episodes": "Abspielen unveröffentlichter Folgen erlauben",
  "Also remove hardcoded styling": "Auch fest einprogrammierte Formatierung entfernen",
  "Auto pre-download next episode": "Nächste Folge automatisch vorab herunterladen",
  "Automatic (audio track)": "Automatisch (Tonspur)",
  "Automatic (Silero → Moonshine)": "Automatisch (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Automatische Downloads der nächsten Folge ausgeschaltet",
  "Automatic next-episode downloads turned on":
    "Automatische Downloads der nächsten Folge eingeschaltet",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "„Automatisch“ nutzt zuerst Silero, bei Bedarf dann Moonshine. „Moonshine direkt“ überspringt das Silero-Timing-Matching bei den Tests für „Aus der Wiedergabe synchronisieren“.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "„Automatisch“ nutzt die aktuell gewählte Tonspur. Es rät nie anhand der Untertitel und lädt ohne Zustimmung kein Modell herunter. Überschreibe dies, wenn eine Tonspur falsche Sprachmetadaten hat.",
  "Award badge": "Auszeichnungs-Badge",
  "Award display mode": "Anzeigemodus für Auszeichnungen",
  "Award tabs": "Auszeichnungs-Tabs",
  "Cached pages": "Zwischengespeicherte Seiten",
  "Catalogs only": "Nur Kataloge",
  "Checking Moonshine…": "Moonshine wird geprüft…",
  "Checking speech model…": "Sprachmodell wird geprüft…",
  "Choose external subtitle for Auto sync":
    "Externen Untertitel für die Auto-Synchronisierung wählen",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Lege fest, wie Auszeichnungen auf Karten erscheinen. TV-Auszeichnungs-Tabs werden immer oben angezeigt.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Lege fest, wie Auszeichnungen auf Karten erscheinen. Die Auszeichnungs-Tabs kannst du unten positionieren.",
  "Connecting to model server…": "Verbindung zum Modellserver wird hergestellt…",
  "Could not find a source for the next episode.":
    "Für die nächste Folge wurde keine Quelle gefunden.",
  "Could not prepare the next-episode download.":
    "Der Download der nächsten Folge konnte nicht vorbereitet werden.",
  "Could not start the next-episode download.":
    "Der Download der nächsten Folge konnte nicht gestartet werden.",
  "Couldn't prepare this download. Try another source.":
    "Dieser Download konnte nicht vorbereitet werden. Versuche eine andere Quelle.",
  "Couldn't start this download. Try another source.":
    "Dieser Download konnte nicht gestartet werden. Versuche eine andere Quelle.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Erstelle hier Bereiche und wähle beim Bearbeiten einer Gruppe einen Startseiten-Bereich. Mit „Startseite anpassen“ ordnest du die Reihen an.",
  "Done selecting": "Auswahl beenden",
  "Download {language} model": "{language}-Modell herunterladen",
  "Download a Moonshine language model?": "Ein Moonshine-Sprachmodell herunterladen?",
  "Download completed": "Download abgeschlossen",
  "Download language model": "Sprachmodell herunterladen",
  "Download model": "Modell herunterladen",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Lade nur die gewünschten Sprachen herunter. Modelle bleiben zwischen Wiedergabesitzungen installiert; ein Sprachwechsel löst keinen Download aus. Silero funktioniert ohne Moonshine-Modelle.",
  "Download preparation timed out. Choose another source.":
    "Zeitüberschreitung bei der Download-Vorbereitung. Wähle eine andere Quelle.",
  "Download queued · {pct}%": "Download eingereiht · {pct} %",
  "Downloading model": "Modell wird heruntergeladen",
  "Drop show": "Serie abbrechen",
  "Drop show?": "Serie abbrechen?",
  "Dropped {title}": "{title} abgebrochen",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "Eingebettete Untertitel ändern zwischen Titeln die Größe oder zeigen leere Kästchen? Wähle „Meinen Stil verwenden“. Behält der Text weiterhin seine eigene Schrift oder Farben, aktiviere „Auch fest einprogrammierte Formatierung entfernen“. Bei Kästchen wähle unter „Schrift“ zusätzlich Arabisch.",
  "Estimated timing applied": "Geschätztes Timing angewendet",
  "Failed to transfer primary profile.": "Übertragung des Hauptprofils fehlgeschlagen.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Übertragung des Hauptprofils fehlgeschlagen. Prüfe die Zugangsdaten und versuche es erneut.",
  Fast: "Schnell",
  Feed: "Feed",
  "Find external subtitles for Auto sync":
    "Externe Untertitel für die Auto-Synchronisierung finden",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Erzwingt deine Größe, Schrift und Farbe bei formatierten Untertiteln, damit jede Datei einheitlich aussieht. Am besten für Arabisch oder Untertitel mit Kästchen.",
  "Hide advanced": "Erweiterte Optionen ausblenden",
  "Hide group title on Home": "Gruppentitel auf der Startseite ausblenden",
  "Home section": "Startseiten-Bereich",
  "Home sections": "Startseiten-Bereiche",
  "Install Moonshine test runtime": "Moonshine-Testlaufzeit installieren",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Lokal installiert. Das Modell wird bei schwierigen Versuchen der Untertitel-Synchronisierung verwendet.",
  "Installed size": "Installierte Größe",
  "Keep the file's look": "Den Look der Datei beibehalten",
  "Language model installed": "Sprachmodell installiert",
  "Language model not installed": "Sprachmodell nicht installiert",
  "Language model to manage": "Zu verwaltendes Sprachmodell",
  "Listening to playback": "Wiedergabe wird abgehört",
  "Manage Moonshine models": "Moonshine-Modelle verwalten",
  "Manually stopped for this episode": "Für diese Folge manuell gestoppt",
  "Match my size": "Meine Größe übernehmen",
  "Matched embedded subtitles": "Eingebettete Untertitel abgeglichen",
  "Matching source": "Passende Quelle",
  "Moonshine direct (testing)": "Moonshine direkt (Test)",
  "Moonshine language": "Moonshine-Sprache",
  "Moonshine language selection": "Moonshine-Sprachauswahl",
  "Moonshine operation failed": "Moonshine-Vorgang fehlgeschlagen",
  "Moonshine's manual language override is set to":
    "Die manuelle Sprachüberschreibung von Moonshine ist gesetzt auf",
  "New Home section": "Neuer Startseiten-Bereich",
  "Next episode downloaded": "Nächste Folge heruntergeladen",
  "Next episode: no matching source found": "Nächste Folge: keine passende Quelle gefunden",
  "No award": "Keine Auszeichnung",
  "No downloadable next-episode source is available.":
    "Es ist keine herunterladbare Quelle für die nächste Folge verfügbar.",
  "No matching release found for the next episode.":
    "Für die nächste Folge wurde keine passende Veröffentlichung gefunden.",
  "No matching source": "Keine passende Quelle",
  "Not available while only the font changes.":
    "Nicht verfügbar, solange sich nur die Schrift ändert.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Standardmäßig an: „Weiterschauen“ lässt dich die nächste Folge auch dann abspielen, wenn ihr Veröffentlichungsdatum noch in der Zukunft liegt. Schalte die Option aus, um „Abspielen“ bis zur Ausstrahlung zu sperren. Der Countdown und das Label „Demnächst“ bleiben in beiden Fällen sichtbar.",
  "On still-airing series": "Bei noch laufenden Serien",
  "On the TV": "Auf dem Fernseher",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Optionaler einmaliger Download. Die Spracherkennung läuft auf deinem Gerät; das Modell bleibt bei App-Updates erhalten.",
  "Pre-download notifications": "Benachrichtigungen zum Vorab-Download",
  "Pre-download skipped to protect the currently playing torrent.":
    "Vorab-Download übersprungen, um den aktuell laufenden Torrent zu schützen.",
  "Pre-downloading {episode}": "{episode} wird vorab heruntergeladen",
  "Preparing in the background": "Wird im Hintergrund vorbereitet",
  "Primary profile PIN": "PIN des Hauptprofils",
  "Processing Moonshine request…": "Moonshine-Anfrage wird verarbeitet…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB markiert diese Serie als „Abgebrochen“, entfernt sie aus deiner PMDB-Merkliste, falls vorhanden, und löscht den gespeicherten Fortsetzungsfortschritt. Der Verlauf gesehener Folgen bleibt erhalten.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "Die Referenz-Untertitel legen eine Verschiebung nahe, aber die Überprüfung anhand des Videotons war nicht verfügbar. Bestätige das Timing, bevor du es behältst.",
  "Remove model": "Modell entfernen",
  "Remove section": "Bereich entfernen",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Entfernt Tags, die der Untertitel zeilenweise fest vorgibt, etwa eigene Schrift oder Farben. Nötig, wenn „Meinen Stil verwenden“ den Text nicht ändert. Zerstört Schilder und Karaoke.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Beim Entfernen eines Bereichs wandern seine Gruppen zurück zu „Meine Gruppen“. Deine Gruppen und Listen bleiben erhalten.",
  "Searching in the background": "Suche im Hintergrund",
  "Section name": "Bereichsname",
  "Select best available source automatically": "Beste verfügbare Quelle automatisch wählen",
  "Select downloads for {title}": "Downloads für {title} auswählen",
  "Select multiple": "Mehrere auswählen",
  "Selected downloads": "Ausgewählte Downloads",
  "Show in": "Anzeigen in",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Zeigt „Mehr davon“ nach der zuletzt ausgestrahlten Folge, auch wenn künftige Folgen gelistet sind. Es erscheint trotzdem nie vor der zuletzt ausgestrahlten Folge.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Zeigt oben im Player das Logo des Films oder der Serie statt des Namens, wenn Artwork verfügbar ist.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero kann auch ohne es synchronisieren. Dieses Modell wird nur mit deiner Zustimmung heruntergeladen. Ist die Tonsprache falsch, ändere die Überschreibung von Moonshine in den Einstellungen.",
  "Speech engine": "Sprach-Engine",
  "Speech engine (testing)": "Sprach-Engine (Test)",
  "Speech model operation failed": "Vorgang des Sprachmodells fehlgeschlagen",
  "Sync from playback": "Aus der Wiedergabe synchronisieren",
  "Target profile PIN": "PIN des Zielprofils",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "Die experimentelle Laufzeit benötigt Python 3. Das native Einbinden der Laufzeit ist in diesem Build noch nicht verfügbar.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Die Badges „Neu“, „Im Kino“ und „Wiederholung“. Schalte die Option aus für ein ruhigeres Raster. Wertungs-Chips sind separat, weiter unten.",
  "The next-episode source is not downloadable.":
    "Die Quelle der nächsten Folge kann nicht heruntergeladen werden.",
  "The selected audio track is labeled": "Die gewählte Tonspur ist gekennzeichnet als",
  "The show could not be dropped.": "Die Serie konnte nicht abgebrochen werden.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Diese Schätzung entspricht den im Video eingebetteten Untertiteln. Sie können gegenüber der Sprache ebenfalls zeitlich versetzt sein.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Dieser Versatz wurde anhand des eingebetteten Dialogs nahe deiner aktuellen Szene gemessen. Wenn du ihn anwendest, verschiebt sich die gesamte Untertitelspur; andere Szenen brauchen eventuell ein anderes Timing.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Diese Quelle öffnet eine Website und kann nicht heruntergeladen werden. Wähle eine andere Quelle.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Dieser Torrent läuft bereits. Wähle eine andere Quelle, um die Wiedergabe nicht zu unterbrechen.",
  "to a template to switch between landscape and poster.":
    "zu einer Vorlage hinzu, um zwischen Querformat und Poster umzuschalten.",
  "Toggle off and on to retry": "Aus- und wieder einschalten, um es erneut zu versuchen",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Transkribiert kurze Sprachproben auf deinem Gerät, um schwierige Untertitel zu synchronisieren. Harbor verwendet ein installiertes Modell, das zu deiner Tonspur passt, und fragt nach, bevor es ein fehlendes herunterlädt.",
  "Transferring...": "Wird übertragen...",
  "Turn off pre-download notifications": "Benachrichtigungen zum Vorab-Download ausschalten",
  "Turn on pre-download notifications": "Benachrichtigungen zum Vorab-Download einschalten",
  "TV cards use 16:9 art when the service supports it; add":
    "TV-Karten verwenden 16:9-Artwork, wenn der Dienst es unterstützt; füge",
  "Use same release as current playback":
    "Dieselbe Veröffentlichung wie die aktuelle Wiedergabe verwenden",
  "Use title artwork in the player": "Titel-Artwork im Player verwenden",
  "Using remembered online source": "Gemerkte Online-Quelle wird verwendet",
  "Video type": "Videotyp",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Wenn die Sprachen abweichen, kann Harbor einen Untertitel derselben Veröffentlichung als Timing-Referenz nutzen. Ist die Spracherkennung aktiviert und ihr Modell installiert, können „Auto-Synchronisierung“ und „Aus der Wiedergabe synchronisieren“ außerdem Sprache und Pausen vergleichen und eine Timing-Verschiebung zur Prüfung vorschlagen.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper ist in diesem Build nicht enthalten. Installiere einen Harbor-Build für Windows mit Whisper-Unterstützung.",
  "Whisper model download progress": "Fortschritt des Whisper-Modell-Downloads",
  "Whisper Tiny speech model": "Whisper-Tiny-Sprachmodell",
  "You can add up to {count} catalogs. Remove one first.":
    "Du kannst bis zu {count} Kataloge hinzufügen. Entferne zuerst einen.",
  "Sync watch progress with AniList": "Wiedergabefortschritt mit AniList synchronisieren",
  "Sync watch progress with MyAnimeList": "Wiedergabefortschritt mit MyAnimeList synchronisieren",
  "Offset badge position": "Position des Versatz-Badges",
  "Offset badge size": "Größe des Versatz-Badges",
  "Sync badge position": "Position des Sync-Badges",
  "Your library is empty": "Deine Mediathek ist leer",
  "Titles you save show up here. What you have watched is under History.":
    "Titel, die du speicherst, erscheinen hier. Was du gesehen hast, findest du unter „Verlauf“.",
  "End of film": "Filmende",
  "The filled part of the timeline. White unless you pick a color.":
    "Der gefüllte Teil der Zeitleiste. Weiß, solange du keine Farbe wählst.",
  "Default (white)": "Standard (Weiß)",
  "Image subtitles": "Bild-Untertitel",
  "Drawn as pictures: only their position and size can be changed.":
    "Als Bilder gezeichnet: Nur Position und Größe lassen sich ändern.",
  "Picture and aspect ratio": "Bild und Seitenverhältnis",
  "Anime4K and shaders": "Anime4K und Shader",
  Chapters: "Kapitel",
  "Unknown quality": "Unbekannte Qualität",
  "Signed in as {name}.": "Angemeldet als {name}.",
  "Not signed in. You can sign in from Settings.":
    "Nicht angemeldet. Du kannst dich in den Einstellungen anmelden.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Noch keine Streaming-Quelle. Harbor fragt beim ersten Drücken auf „Abspielen“ danach.",
  "One streaming source is ready.": "Eine Streaming-Quelle ist bereit.",
  "{n} streaming sources are ready.": "{n} Streaming-Quellen sind bereit.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Untertitelsprachen, Streaming-Dienste und der TMDB-Schlüssel stehen in den Einstellungen.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Für Harbors Menüs und Beschriftungen. Du kannst sie in den Einstellungen ändern.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Nimmt deine Mediathek, „Weiterschauen“ und Add-ons mit. Du kannst das überspringen und dich später in den Einstellungen anmelden.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name} wurde hinzugefügt, findet aber keine Streams. Füge eines hinzu, das welche findet.",
  "Add a streaming source": "Streaming-Quelle hinzufügen",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor listet Filme und Serien auf, enthält aber das Video nicht. Eine Streaming-Quelle ist ein Add-on, das es findet.",
  "These are ready:": "Diese sind bereit:",
  "You need one to play {title}.": "Du brauchst eine, um {title} abzuspielen.",
  "You need one to play anything.": "Du brauchst eine, um irgendetwas abzuspielen.",
  "Looking for your addons…": "Deine Add-ons werden gesucht…",
  "Addon link": "Add-on-Link",
  "Adding…": "Wird hinzugefügt…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Dein Stremio-Konto hat noch keine Streaming-Quelle. Füge den Link von der Seite eines Add-ons ein; ein stremio://-Link funktioniert auch.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Füge den Link von der Seite eines Add-ons ein; ein stremio://-Link funktioniert auch.",
  "Customize pages": "Seiten anpassen",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Ordne die Reihen einer Seite um, blende sie aus und benenne sie um. Die Seite öffnet sich bearbeitungsbereit; wähle „Fertig“, wenn du fertig bist.",
  "Show all settings": "Alle Einstellungen anzeigen",
  "More settings": "Mehr Einstellungen",
  "Fewer settings": "Weniger Einstellungen",
  "On the wide card": "Auf der breiten Karte",
  "Show release filenames in the Condensed picker.":
    "Veröffentlichungs-Dateinamen in der kompakten Auswahl anzeigen.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Vollständige Add-on-Beschreibungen in der Stremio-Auswahl und bei Downloads anzeigen.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Das Harbor-Ranking stellt die am besten bewerteten Quellen an die Spitze. Die Add-on-Reihenfolge behält die Ergebnisse jedes Add-ons in der gelieferten Reihenfolge, wie Stremio es tut. Die Stream-Priorität unten entscheidet in beiden Modi, welches Add-on vorn liegt.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Zeigt die Ergebnisse jedes Add-ons in der gelieferten Reihenfolge, gruppiert nach deiner Add-on-Liste, wie Stremio es tut.",
  "Move focus with the arrow keys and Return.":
    "Bewege den Fokus mit den Pfeiltasten und der Eingabetaste.",
  "Keyboard navigation": "Tastaturnavigation",
  "Keyboard navigation in the player": "Tastaturnavigation im Player",
  "Turn on keyboard navigation above to use it in the player.":
    "Schalte oben die Tastaturnavigation ein, um sie im Player zu nutzen.",
  "During playback": "Während der Wiedergabe",
  "Title pages": "Titelseiten",
  "Keep unwatched episode details hidden.": "Details ungesehener Folgen verborgen halten.",
  "Card previews": "Kartenvorschauen",
  "Play previews on cards": "Vorschauen auf Karten abspielen",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Lass den Zeiger auf einer Karte ruhen, und sie öffnet sich seitlich, um den Trailer abzuspielen, mit „Abspielen“ daneben. Aus: Karten bleiben, wie sie sind.",
  "All films": "Alle Filme",
  "Choose where videos are saved, and how their folders are organized.":
    "Lege fest, wo Videos gespeichert werden und wie ihre Ordner organisiert sind.",
  "The icon in the Dock updates right away.": "Das Symbol im Dock wird sofort aktualisiert.",
  "Re-apply to the Dock now": "Jetzt erneut auf das Dock anwenden",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Füllt den Bildschirm, aber Titelleiste, Menüleiste und Dock bleiben.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "Gleiche Abdeckung, aber weiterhin ein Fenster, sodass der App-Wechsel sofort bleibt.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Deckt alles ab. Menüleiste und Dock werden ausgeblendet.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 spielt alles ab, was die Web-View des Systems unterstützt. mpv beherrscht TrueHD, DTS-HD, AV1, ungewöhnliche Container und HDR. „Auto“ wählt anhand der Quelle.",
  "Video downloads are managed on the Downloads page.":
    "Video-Downloads werden auf der Downloads-Seite verwaltet.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Wiedergabe stoppen, wenn du Harbor ins Dock minimierst.",
  "API keys": "API-Schlüssel",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Die in die Einstellungen eingegebenen Schlüssel und Token: TMDB, Debrid-Dienste, Untertitel und der Rest.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Deine gespeicherten Anmeldungen bei Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm und Medienservern sowie das Harbor-Konto.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Anmeldungen und Schlüssel werden in der Datei mit einer Passphrase versiegelt. Zum Wiederherstellen braucht man dieselbe Passphrase; bei Verlust lässt sie sich nicht wiederherstellen.",
  Passphrase: "Passphrase",
  "Passphrase again": "Passphrase wiederholen",
  "The two passphrases are not the same.": "Die beiden Passphrasen stimmen nicht überein.",
  "Use at least {n} characters.": "Verwende mindestens {n} Zeichen.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Seine Anmeldungen und Schlüssel sind mit einer Passphrase versiegelt. Gib sie ein, um sie ebenfalls wiederherzustellen, oder stelle alles andere ohne sie wieder her.",
  "That passphrase does not open this backup's sign-ins.":
    "Diese Passphrase öffnet die Anmeldungen dieses Backups nicht.",
  "Restore without sign-ins": "Ohne Anmeldungen wiederherstellen",
  "Restore with sign-ins": "Mit Anmeldungen wiederherstellen",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Einige Verläufe oder Einstellungen sind zu groß für die Synchronisierung. Was passt, wird weiterhin synchronisiert; der Rest bleibt auf diesem Computer gespeichert.",
  "Request log": "Anfrageprotokoll",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Wenn Titel, Artwork oder Folgenbilder langsam laden, zeigt dieses Protokoll, welche Anfragen langsam waren.",
  "Request timing log": "Anfrage-Zeitprotokoll",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Wie lange die letzten Anfragen gedauert haben, die langsamsten zuerst. Es bleibt auf diesem Gerät, bis du es jemandem sendest, und Adressen werden gekürzt, sodass Schlüssel und Kontodetails fehlen.",
  "Copy request log": "Anfrageprotokoll kopieren",
  "Save request log…": "Anfrageprotokoll speichern…",
  "Request log copied.": "Anfrageprotokoll kopiert.",
  "Request log saved.": "Anfrageprotokoll gespeichert.",
  "Could not copy the request log.": "Das Anfrageprotokoll konnte nicht kopiert werden.",
  Adding: "Wird hinzugefügt",
  Dark: "Dunkel",
  ONA: "ONA",
  Page: "Seite",
  Run: "Ausführen",
  Sides: "Seiten",
  Special: "Special",
  becomes: "wird zu",
  into: "in",
  like: "wie",
  Licensed: "Lizenziert",
  "{award} Winner": "Gewinner: {award}",
  "{award} Nominee": "Nominiert: {award}",
  MT: "MÜ",
  "Press Enter or Space to type": "Zum Tippen Eingabetaste oder Leertaste drücken",
  "Text mode — Esc to exit": "Textmodus — Esc zum Beenden",
  No: "Nein",
  "Saudi Pro League": "Saudi Pro League",
  "Saudi King's Cup": "Königspokal Saudi-Arabiens",
  "Arabian Gulf Cup": "Arabischer Golfpokal",
  "AFC Asian Cup": "AFC-Asienmeisterschaft",
  "AFC Champions League Elite": "AFC Champions League Elite",
  "AFC Champions League Two": "AFC Champions League Two",
  "AFC Champions League Qualifying": "AFC-Champions-League-Qualifikation",
  "CAF Champions League": "CAF Champions League",
  "CAF Confederation Cup": "CAF Confederation Cup",
  "Africa Cup of Nations": "Afrika-Cup",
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
  "World Cup Qualifying: CONMEBOL": "WM-Qualifikation: CONMEBOL",
  "World Cup Qualifying: CAF": "WM-Qualifikation: CAF",
  "World Cup Qualifying: AFC": "WM-Qualifikation: AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "AFC-Asienmeisterschaft der Frauen",
  "Women's Africa Cup of Nations": "Afrika-Cup der Frauen",
  "Africa Cup of Nations Qualifying": "Afrika-Cup-Qualifikation",
  "Brasileirão Série C": "Brasileirão Série C",
  "Brasileirão Série D": "Brasileirão Série D",
  "Brasileirão Feminino": "Brasileirão Feminino",
  "Copa do Nordeste": "Copa do Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Ägyptische Premier League",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Algerische Ligue 1",
  "Tunisian Ligue 1": "Tunesische Ligue 1",
  "UAE Pro League": "VAE Pro League",
  "Qatar Stars League": "Qatar Stars League",
  "Saudi First Division": "Saudische First Division",
  "Saudi Super Cup": "Saudischer Supercup",
  "Iraq Stars League": "Iraq Stars League",
  "Jordanian Pro League": "Jordanische Pro League",
  " through ": " bis ",
  "Bottom center": "Unten Mitte",
  "its name": "sein Name",
  "TV Short": "TV-Kurzserie",
};
export default newStrings;
