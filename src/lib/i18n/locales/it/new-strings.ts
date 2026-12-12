const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Scegli cosa succede quando premi Riproduci su un titolo. Scegli una fonte ti dà pieno controllo su qualità e fonte.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor controlla le sue release su GitHub per trovare nuove versioni. Non scarica nulla finché non lo decidi tu, e un aggiornamento ignorato non ti disturba più.",
  "Checking GitHub for a newer build.": "Controllo di GitHub per una build più recente.",
  "Episode information is unavailable": "Le informazioni sull’episodio non sono disponibili",
  "Use TMDB for Top Match in search": "Usa TMDB per la Migliore corrispondenza nella ricerca",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Usa la tua chiave TMDB salvata per la Migliore corrispondenza, anche in modalità solo add-on. Se non è disponibile o è disattivata, usa i risultati di ricerca dell’add-on di metadati con la priorità più alta.",
  "Disable built-in metadata": "Disattiva i metadati integrati",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Usa gli add-on installati e i fornitori che hai configurato. Disattiva i metadati integrati senza chiave di Harbor e i relativi fallback. Riavvia Harbor dopo aver cambiato questa opzione.",
  "Metadata source priority": "Priorità delle fonti di metadati",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Scegli quali add-on e fornitori configurati forniscono ogni sezione. Vince la prima fonte che ha un valore.",
  "Configure metadata sources": "Configura le fonti di metadati",
  "Each section falls through in order until a source provides a value.":
    "Ogni sezione passa alla fonte successiva in ordine finché una non fornisce un valore.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Ogni sezione passa alla fonte successiva in ordine finché una non fornisce un valore. Trascina una fonte o usa le frecce per riordinare.",
  "fallback order": "ordine di fallback",
  "No sources are available for this section.": "Nessuna fonte disponibile per questa sezione.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Qui compaiono solo i fornitori configurati. La numerazione di episodi e stagioni viene mantenuta da una sola fonte alla volta.",
  "Reset section": "Reimposta sezione",
  "Episode and Seasons": "Episodi e stagioni",
  "Search / Top Match": "Ricerca / Migliore corrispondenza",
  "Addon and TMDB order used by search results and Top Match.":
    "Ordine degli add-on e di TMDB usato dai risultati di ricerca e dalla Migliore corrispondenza.",
  "Show source labels on the detail page":
    "Mostra le etichette delle fonti nella pagina di dettaglio",
  "Useful for checking which addon or provider supplied each part.":
    "Utile per verificare quale add-on o fornitore ha fornito ogni parte.",
  Key: "Chiave",
  Transform: "Trasforma",
  "Controlled by disabled built-in metadata": "Controllato dai metadati integrati disattivati",
  "Hide watched movies": "Nascondi i film visti",
  "Checking watched movies...": "Controllo dei film visti...",
  "No unwatched titles available": "Nessun titolo da guardare disponibile",
  "No titles available": "Nessun titolo disponibile",
  "Season explorer": "Esplora stagioni",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Mostra un ripiano di stagioni con poster, nomi e sinossi sopra l’elenco degli episodi. Gli anime usano il servizio TVDB di Harbor senza chiave. Le serie normali usano la tua chiave TVDB se impostata, altrimenti i metadati TMDB. Disattiva per nascondere il ripiano e interrompere le sue richieste di metadati.",
  "Previous seasons": "Stagioni precedenti",
  "More seasons": "Altre stagioni",
  "No season synopsis available.": "Nessuna sinossi della stagione disponibile.",
  "Hide watched titles in the featured hero": "Nascondi i titoli visti nell’area in evidenza",
  "Hide watched titles": "Nascondi i titoli visti",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Salta i consigli che hai già visto. Usa la stessa cronologia di visione di Nascondi i titoli visti nell’area in evidenza.",
  "Hide watched titles in More like this": "Nascondi i titoli visti in Titoli simili",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "I film e le serie visti o già avviati vengono saltati nell’area in evidenza e sostituiti dal prossimo titolo da guardare della stessa riga. Usa la cronologia di visione locale, Trakt e Simkl.",
  "Rewatching on AniList": "Stai riguardando su AniList",
  "Rewatched on AniList": "Rivisto su AniList",
  "Rewatching on MyAnimeList": "Stai riguardando su MyAnimeList",
  "Rewatched on MyAnimeList": "Rivisto su MyAnimeList",
  "Count AniList rewatches": "Conta le nuove visioni su AniList",
  "Count MyAnimeList rewatches": "Conta le nuove visioni su MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Guardare di nuovo un anime già finito lo segna come “Stai riguardando” e conta la nuova visione, invece di azzerare i tuoi progressi.",
  "Turn on Sync watch progress first.": "Attiva prima Sincronizza i progressi di visione.",
  "A source couldn't be reached": "Una fonte non è raggiungibile",
  "{n} sources couldn't be reached": "{n} fonti non sono raggiungibili",
  "blocked by the network policy": "bloccato dalla policy di rete",
  "timed out": "scaduto",
  "returned an error": "ha restituito un errore",
  "couldn't be reached": "non raggiungibile",
  "Added · refresh for updates": "Aggiunto · aggiorna per gli aggiornamenti",
  "Refresh subtitle": "Aggiorna sottotitolo",
  "Translating… we'll add it when it's ready":
    "Traduzione in corso… lo aggiungeremo quando sarà pronto",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Invia l’HDR al display tramite macOS EDR invece di convertirlo in SDR. Richiede il tone mapping da HDR a SDR disattivato, mpv integrato e un display con margine HDR. Ha effetto dal video successivo. Sperimentale: i colori possono sembrare piatti e un video SDR dopo uno HDR potrebbe richiedere di ridimensionare la finestra.",
  "Hide this tab": "Nascondi questa scheda",
  "Show this tab": "Mostra questa scheda",
  "Nothing hidden.": "Niente di nascosto.",
  "Edit sidebar": "Modifica barra laterale",
  "Show all tabs": "Mostra tutte le schede",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Nascondi le categorie dai consigli. Personalizza le schede separatamente nella barra laterale.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Nasconde i titoli anime da Home, Scopri, Top 10 e cataloghi. L’animazione occidentale resta visibile. Per nascondere la scheda Anime, modifica la barra laterale.",
  "Could not sync your display name. Check your connection and try again.":
    "Impossibile sincronizzare il tuo nome visualizzato. Controlla la connessione e riprova.",
  "Syncing display name…": "Sincronizzazione del nome visualizzato…",
  "Display name saved to your Harbor account.": "Nome visualizzato salvato nel tuo account Harbor.",
  "Show ignore title button": "Mostra il pulsante per ignorare il titolo",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Mostra un pulsante nella scheda degli avvisi sui contenuti per ignorare il titolo in modo permanente.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Questo è un manifest di add-on Stremio. Aggiungilo dalla pagina Add-on.",
  "Skipped: {reason}": "Saltato: {reason}",
  "Share as link": "Condividi come link",
  "Back in two weeks": "Torna tra due settimane",
  "Never shown again": "Non verrà più mostrato",
  "Directed by {name}": "Regia di {name}",
  "Click to choose": "Clicca per scegliere",
  Boat: "Barca",
  GIF: "GIF",
  Use: "Usa",
  "Highest rated on IMDb": "Più votato su IMDb",
  "Prefer episode still artwork": "Preferisci l’immagine fissa dell’episodio",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Mostra sulla scheda l’immagine fissa dell’episodio della pagina di dettaglio invece del tuo fotogramma salvato. Il fotogramma salvato resta come fallback quando non esiste un’immagine fissa.",
  "A short note about this list": "Una breve nota su questa lista",
  "Couldn't save the update channel. Free some storage and try again.":
    "Impossibile salvare il canale di aggiornamento. Libera dello spazio e riprova.",
  "Finish the current download or installation before changing channels.":
    "Termina il download o l’installazione in corso prima di cambiare canale.",
  "Everything from {name}": "Tutto da {name}",
  "Filter, sort and search the full catalogue": "Filtra, ordina e cerca nell’intero catalogo",
  Launch: "Avvia",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Avvia Harbor nel layout Big Picture, pensato per il divano, ogni volta che si apre l’app.",
  "Animate backdrop art on Big Picture screens.":
    "Anima le immagini di sfondo nelle schermate Big Picture.",
  "Press Esc to stop.": "Premi Esc per fermare.",
  "Harbor and the installer": "Harbor e il programma di installazione",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "L’apertura di Big Picture e la barca che si costruisce da sola mentre Harbor si installa.",
  "The General": "Il Generale",
  "Anime upscalers": "Upscaler per anime",
  "Desktop notifications": "Notifiche desktop",
  "Get a system notification on this device when something you follow drops.":
    "Ricevi una notifica di sistema su questo dispositivo quando qualcosa che segui sta per uscire.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Le notifiche sono bloccate per Harbor. Attivale nelle impostazioni di sistema, poi riattiva questa opzione.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Aggiungi prima una destinazione Discord o Telegram, oppure attiva le notifiche desktop. Le regole hanno bisogno di un posto dove inviare i loro avvisi.",
  "Show a system notification on this device.":
    "Mostra una notifica di sistema su questo dispositivo.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Attiva prima le notifiche desktop nella scheda Destinazioni.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Messaggio di prova di Harbor ({service}). Se leggi questo, tutto funziona.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Collega Discord o Telegram, oppure attiva le notifiche desktop, e Harbor ti avvisa quando qualcosa che segui sta per uscire. Premi Invia prova per inviarti prima un esempio.",
  "Show cursor": "Mostra cursore",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Quando è disattivato, la levetta destra non mostra più un cursore sullo schermo. La navigazione con il focus continua a funzionare.",
  "Hide after idle": "Nascondi dopo inattività",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "Il cursore sfuma quando smetti di muovere la levetta. Muovila di nuovo per farlo riapparire.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Scegli se l’avviso sui contenuti appare a colori pieni o in un tono monocromatico sobrio.",
  "Content advisory theme": "Tema dell’avviso sui contenuti",
  Monochrome: "Monocromatico",
  "#": "#",
  "%": "%",
  "1 minute": "1 minuto",
  "1 second": "1 secondo",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. È ciò che usa il pulsante Guarda il trailer.",
  "2 minutes": "2 minuti",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. Avvio più rapido, immagine più morbida.",
  "90 seconds": "90 secondi",
  "A Letterboxd list you added by address.":
    "Una lista Letterboxd che hai aggiunto tramite indirizzo.",
  "A list by {owner}, {n} films.": "Una lista di {owner}, {n} film.",
  "A list by {owner}.": "Una lista di {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Un file pacchetto elenca le tue immagini con nomi e set. Indica gli elementi come file accanto al JSON, come link http, oppure incorporali come data URI. Passa sopra un set importato e premi Esporta per scriverne uno.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Un pacchetto sostituisce la grafica dei badge integrati di Harbor, oppure aggiunge badge completamente nuovi.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Un’espressione regolare che Harbor verifica su ogni titolo di stream. Ogni stream che corrisponde riceve questo badge.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Una breve lista scelta a mano, più un campo per incollare qualsiasi link badges.json che ti hanno inviato.",
  "A stream row in the play picker": "Una riga di stream nel selettore di riproduzione",
  "API-Sports": "API-Sports",
  Acknowledgements: "Ringraziamenti",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Aggiungi prima un URL webhook Discord nella scheda Destinazioni.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Aggiungi prima un token bot Telegram nella scheda Destinazioni.",
  "Add a rule": "Aggiungi una regola",
  "Add another home server": "Aggiungi un altro server domestico",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Aggiungi prima delle persone nel gestore del calendario personalizzato, poi torna a questa regola.",
  "Add teams": "Aggiungi squadre",
  "Add to your teams": "Aggiungi alle tue squadre",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Aggiunge una sezione commenti alle pagine di film, serie ed episodi. Non serve un account Trakt per leggerli.",
  "Adds it to the top of your list, already switched on.":
    "Lo aggiunge in cima alla tua lista, già attivato.",
  "Advanced: use an access token": "Avanzato: usa un token di accesso",
  "Aggregator addons": "Add-on aggregatori",
  "All listed rules": "Tutte le regole elencate",
  "Animated sidebar icons": "Icone animate della barra laterale",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Funziona qualsiasi indirizzo badges.json: un gist grezzo, Pastebin o un file in un repository. Il JSON non valido viene riparato automaticamente.",
  "Attach a stream": "Allega uno stream",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Auto usa mpv quando Harbor può raggiungerlo e passa al lettore integrato. Scegline uno tu se la riproduzione dà problemi.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Pacchetti di grafica dei badge installati dallo store della community. Rimuovine uno per ripristinare i suoi badge a quelli predefiniti di Harbor.",
  "Badges you have changed": "Badge che hai modificato",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Porta la tua watchlist, il diario, i film che ti piacciono e le liste di Letterboxd in Harbor tramite il bridge Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Crea un pacchetto con uno di questi strumenti, esporta il JSON, ospitalo come gist, poi incolla qui sotto il link raw.",
  "Built on": "Basato su",
  "Built-in format chips first, then any of your rules that match.":
    "Prima i chip dei formati integrati, poi le tue regole che corrispondono.",
  "Buttons, states, and the things that live on a card.":
    "Pulsanti, stati e tutto ciò che vive su una scheda.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "I file di stream nella cache e la cache DHT vengono eliminati. Il prossimo stream riparte da zero.",
  "Came off": "Uscito",
  "Came on": "Entrato",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Limita quanti chip di punteggio mostra un poster. Quelli in più vengono tagliati in fondo. Ne hai {n} attivi.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Limita ciò che Harbor chiede a {name} di inviare. Originale trasmette il file esattamente com’è archiviato.",
  "Change the ratio while watching": "Cambia il rapporto d’aspetto durante la visione",
  "Change the shortcut for {name}": "Cambia la scorciatoia per {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Controlla il nome utente su Stremboxd e attiva i cataloghi che trova.",
  "Chips are off, so the row stays bare.": "I chip sono disattivati, quindi la riga resta vuota.",
  "Choose a file": "Scegli un file",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Scegli se Riproduci ti chiede cosa fare, preferisce questo dispositivo, preferisce le fonti online o passa direttamente a uno dei tuoi server domestici.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Scegli quali servizi alimentano la riga Continua a guardare. Attivane quanti vuoi e Harbor li unisce, mantenendo il progresso più recente per ogni titolo. Ciò che guardi viene comunque registrato su ogni servizio collegato, indipendentemente da quello che scegli qui.",
  "Clear home team": "Rimuovi squadra di casa",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Eliminarli è sempre sicuro. Nulla di ciò che hai scaricato volontariamente viene rimosso.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare è un’unica origine, quindi su una linea molto veloce il valore può risultare inferiore a quello di un test multi-server. Usa fino a 150 MB, con un’attesa di 90 secondi.",
  "Comments and reviews posted by other Trakt members.":
    "Commenti e recensioni pubblicati da altri membri di Trakt.",
  Compatibility: "Compatibilità",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Collega le librerie Jellyfin, Emby e Plex su questo dispositivo. Le credenziali restano nell’archivio segreto nativo. Ogni server mantiene la propria pianificazione di aggiornamento e i titoli in cache restano disponibili mentre un server è offline.",
  "Connected. {n} catalogs are available.": "Connesso. {n} cataloghi disponibili.",
  "Continue Watching on Home": "Continua a guardare nella Home",
  "Continue Watching sources": "Fonti di Continua a guardare",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Copia negli appunti la grafica dei badge e le regole come JSON, pronti da incollare in un gist e condividere.",
  "Copy JSON": "Copia JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Copia la tua watchlist di Harbor su Trakt, oppure importa la tua watchlist di Trakt in Harbor.",
  "Could not reach that page.": "Impossibile raggiungere quella pagina.",
  "Curated packs and link import": "Pacchetti selezionati e importazione da link",
  "Decide whether the genres below apply to movies or to series.":
    "Decidi se i generi qui sotto valgono per i film o per le serie.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Le ombre profonde mantengono le loro sfumature, così le scene scure restano leggibili.",
  "Direct media link": "Link multimediale diretto",
  "Directed by {names}": "Regia di {names}",
  Display: "Schermo",
  Donate: "Dona",
  "Download folder": "Cartella dei download",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Scaricato e pronto all’uso. Scarica di nuovo per ottenere una versione più recente dall’autore.",
  Draws: "Pareggi",
  Drew: "Pareggiato",
  Elsewhere: "Altrove",
  "Embedded player": "Lettore integrato",
  "Enter a full http:// or https:// address.":
    "Inserisci un indirizzo completo http:// o https://.",
  Essentials: "Essenziali",
  Estimated: "Stimato",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Ogni modifica in questa pagina compare prima qui. La grafica che scegli sotto appare su righe esattamente come questa.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Ogni badge di formato che Harbor può mostrare sugli stream. Scegline uno per cambiarne la grafica, nasconderlo o ripristinarlo. Le modifiche valgono ovunque compaiano i badge.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Ogni fotogramma salvato verrà eliminato. Premi di nuovo per confermare, oppure attendi per annullare.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Tutto ciò che è nella cache viene rimosso. Ciò che riapri verrà scaricato di nuovo da zero.",
  "Everything else that moves": "Tutto il resto che si muove",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Tutto spinto verso il centro, così niente ti sobbalza a tarda notte.",
  "Export again": "Esporta di nuovo",
  "Export failed: {error}": "Esportazione non riuscita: {error}",
  "Export log": "Esporta log",
  "Export pack": "Esporta pacchetto",
  "Exporting…": "Esportazione…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Attenua il testo se è troppo invadente sulle scene luminose.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "I file finiscono in una cartella con il nome del film o della serie invece di restare sparsi nella cartella dei download.",
  "Find a stream on a page": "Trova uno stream in una pagina",
  "Find streams": "Trova stream",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Completa la configurazione nella pagina di configurazione, poi incolla qui l’URL del manifest che ti restituisce.",
  "Follow a club to pin its fixtures and results": "Segui un club per fissare partite e risultati",
  "Frosts the still image on each unwatched episode in the list.":
    "Sfoca l’immagine fissa di ogni episodio non ancora visto nell’elenco.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "La modalità completa è attiva, quindi diario, attività degli amici e le tue valutazioni funzionano tutti.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "La modalità completa accede con la tua password Letterboxd, così funzionano anche diario, attività degli amici e valutazioni personali. La password va solo a Stremboxd per ottenere un token e Harbor non la memorizza mai.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Riferimento completo del formato dei pacchetti: docs/avatar-packs.md nel repository di Harbor.",
  GB: "GB",
  GD: "DR",
  GP: "PG",
  "GPU (compatibility)": "GPU (compatibilità)",
  "GPU next": "GPU next",
  Graphics: "Grafica",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Raggruppa Aggiorna accanto a Indietro all’inizio dell’intestazione del selettore. Se disattivato, resta all’estremità opposta, di fronte a Indietro.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor non ospita né indicizza alcun contenuto multimediale. Le fonti e gli add-on a tua disposizione sono quelli che scegli di configurare e il loro uso è soggetto alle leggi della tua giurisdizione e ai termini dei servizi interessati.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor è un client indipendente. Non è affiliato, approvato né sponsorizzato da Stremio, né da alcuna azienda, autore di add-on o titolare di marchio citato in questa applicazione. Tutti i marchi sono di proprietà dei rispettivi titolari.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor è un software libero e open source, rilasciato con licenza MIT.",
  "Harbor library": "Libreria di Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor apre 4 richieste parallele a speed.cloudflare.com, scarta i primi 1,2 secondi in modo che lo slow-start di TCP non falsi il risultato, poi misura finché non raggiunge 150 MB o 8 secondi di trasferimento stabile.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor apre solo l’indirizzo che incolli qui ed elenca i contenuti multimediali trovati nel sorgente di quella pagina. Non cerca altrove.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor sceglie il miglior stream che trova e avvia subito la riproduzione.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor sceglie la dimensione che la tua connessione riesce a sostenere.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor mette per primi stream, tracce audio e sottotitoli in queste lingue. Lascia vuoto per accettare qualsiasi lingua.",
  "Harbor reads your display and lands between the two.":
    "Harbor legge il tuo schermo e si colloca a metà strada tra i due.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor adatta il messaggio alla durata dell’episodio, quindi un episodio breve non lo chiede così presto. La barra mostra gli ultimi tre minuti.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor registra la tua riproduzione su Trakt e mantiene sincronizzata la tua watchlist.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor mostra ogni volta l’elenco completo degli stream, così scegli tu.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor prova HTTP, HTTPS, reverse proxy e la porta predefinita del fornitore. Le credenziali sono archiviate separatamente.",
  "Heads-up time": "Anticipo dell’avviso",
  "Hide email address": "Nascondi indirizzo email",
  "Hide the code editors": "Nascondi gli editor di codice",
  "Hides the episode name, which often gives the twist away on its own.":
    "Nasconde il nome dell’episodio, che spesso da solo rivela il colpo di scena.",
  "Hides the synopsis text under each unwatched episode.":
    "Nasconde il testo della sinossi sotto ogni episodio non ancora visto.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Tieni premuto Ctrl o Cmd e scorri per ridimensionare l’interfaccia di Harbor in modo fluido. Questa opzione non si può cambiare.",
  "Home team": "Squadra di casa",
  "How big the handle sits on the timeline while you scrub.":
    "Quanto è grande la maniglia sulla timeline mentre scorri.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Quanto è scuro il gradiente dietro il titolo in evidenza nella Home. 100% è l’aspetto classico.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Con quanto anticipo rispetto all’orario di inizio Harbor ti avvisa. Analizza la EPG della tua playlist ogni 30 minuti.",
  "How heavy the stroke around each letter is.": "Quanto è spesso il contorno di ogni lettera.",
  "How large every poster card is drawn across Home and search.":
    "Quanto è grande ogni scheda poster nella Home e nella ricerca.",
  "How large subtitles are drawn on the video, at any window size.":
    "Quanto sono grandi i sottotitoli sul video, a qualsiasi dimensione della finestra.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Quanto tempo impiega un poster a ingrandirsi e assestarsi al passaggio del puntatore.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Quanti episodi vengono riprodotti di fila automaticamente prima che Harbor si fermi a chiedere.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Ogni quanto Harbor rilegge l’indice della libreria da {name}. Manuale aggiorna solo quando premi Sincronizza ora.",
  "How rounded the corners of every poster card are.":
    "Quanto sono arrotondati gli angoli di ogni scheda poster.",
  "How solid the panel behind the text looks over the video.":
    "Quanto appare solido il pannello dietro il testo sopra il video.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Quanto la parte in buffer risalta rispetto al resto della barra.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Come sono assegnati i pulsanti in ogni contesto. Prima i simboli Xbox, poi PlayStation. Il layout è fisso e non può essere cambiato.",
  "How the navigation icons behave.": "Come si comportano le icone di navigazione.",
  "How thick the timeline sits at the bottom of the player.":
    "Quanto è spessa la timeline in fondo al lettore.",
  Hue: "Tonalità",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Se uno stream o il lettore video non funziona, il log di solito indica la causa.",
  "Image address": "Indirizzo immagine",
  "Import from a file": "Importa da file",
  "Import from a link": "Importa da link",
  "Import or export a .json pack": "Importa o esporta un pacchetto .json",
  "Import pack (.json)": "Importa pacchetto (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Includi episodi e stagioni di anime, anche quando la TV è disattivata.",
  "Include film releases from every source you turned on above.":
    "Includi le uscite cinematografiche di ogni fonte che hai attivato sopra.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Includi le première delle serie e i nuovi episodi. Gli anime sono contati separatamente.",
  Independence: "Indipendenza",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Mantiene visibili i sottotitoli quando il lettore si riduce nella piccola finestra flottante. Disattiva per nasconderli lì.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd ha richiesto un secondo passaggio. Inserisci il codice di sei cifre, poi collegati di nuovo.",
  "Licence texts": "Testi delle licenze",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Questa app include software GPL, quindi è distribuita sotto GNU GPL, versione 3 o successiva, senza alcuna garanzia. Il codice di Harbor è sotto licenza MIT.",
  "Source code for this version": "Codice sorgente di questa versione",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Solleva i sottotitoli oltre una barra letterbox o un logo impresso nel video.",
  "Live TV, {scope}, {minutes} min lead": "TV in diretta, {scope}, anticipo di {minutes} min",
  "Loaders, boats, and the bits between screens.":
    "Caricamenti, barche e quello che sta tra una schermata e l’altra.",
  "Look any of them up before you give, or find a cause of your own.":
    "Cercali tutti prima di donare, oppure trova una causa tutta tua.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Bassi accentuati, per dare corpo su altoparlanti che non ne hanno.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Bassi ridotti, più gentili con gli altoparlanti piccoli e con i vicini.",
  "Manage this rule": "Gestisci questa regola",
  "Match preview": "Anteprima della corrispondenza",
  "Match report": "Resoconto della partita",
  "Measure this connection": "Misura questa connessione",
  Meetings: "Scontri diretti",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Medi accentuati, così i dialoghi stanno davanti a musica ed effetti.",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "Nome del badge",
  "Name or pattern": "Nome o pattern",
  "Narrow the list below by rule name or by the pattern text.":
    "Restringi l’elenco qui sotto per nome della regola o testo del pattern.",
  "Navigation animations": "Animazioni di navigazione",
  "Needs an API-Sports key. The free plan covers it.":
    "Richiede una chiave API-Sports. Il piano gratuito basta.",
  "Next match": "Prossima partita",
  "No fixtures on this day.": "Nessuna partita in questo giorno.",
  "No fixtures scheduled": "Nessuna partita in programma",
  "No number": "Nessun numero",
  "No playable media was found in that page's source.":
    "Nessun contenuto riproducibile trovato nel sorgente di quella pagina.",
  "No prompt. The episode plays out and stops.":
    "Nessun messaggio. L’episodio si riproduce e si ferma.",
  "No shaping. The track plays exactly as it was mixed.":
    "Nessuna modifica. La traccia viene riprodotta esattamente come è stata mixata.",
  "No subtitle addons installed yet.": "Nessun add-on per sottotitoli installato.",
  "No teams available for these competitions yet.":
    "Nessuna squadra ancora disponibile per queste competizioni.",
  "No teams match that search.": "Nessuna squadra corrisponde a questa ricerca.",
  "None of the images in that pack could be loaded.":
    "Non è stato possibile caricare nessuna delle immagini di quel pacchetto.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Ancora nessuno. Si apre Fonti di streaming, dove si installano gli add-on per sottotitoli.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Non ancora verificato su macOS. Richiede il renderer gpu-next, affidabile su Windows.",
  "Nothing in this title to badge.": "Niente in questo titolo da contrassegnare con un badge.",
  OTL: "OTL",
  "Off the row": "Fuori dalla riga",
  "On the pad, hold {button} to stop.": "Sul pad, tieni premuto {button} per fermare.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Si allarga solo la scheda. Il testo mantiene la stessa dimensione, quindi schede più grandi significano immagini più grandi e meno schede sullo schermo.",
  "Opens Stremio's donation page in your browser.":
    "Apre nel browser la pagina delle donazioni di Stremio.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Apre stremboxd.com, il bridge della community che legge Letterboxd per conto di Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Apre tre editor per CSS, JavaScript e una sovrimpressione HTML. Le modifiche si applicano mentre scrivi.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Facoltativo. Indica un png, webp o svg per mostrare un’immagine al posto di un badge di testo.",
  P: "G",
  PCT: "%V",
  PD: "DP",
  PTS: "Pt",
  "Page metadata": "Metadati della pagina",
  "Page source": "Sorgente della pagina",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Incolla un link a un png, webp o svg. Harbor lo userà per questo badge ovunque gli stream mostrino i chip di formato.",
  "Paste from clipboard": "Incolla dagli appunti",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Incolla l’indirizzo di una qualsiasi lista Letterboxd pubblica per aggiungerla come riga a sé.",
  "Paste the page address": "Incolla l’indirizzo della pagina",
  "Pattern to match": "Pattern da cercare",
  "Peek at a title on hover": "Anteprima di un titolo al passaggio del mouse",
  "Pick a badges.json that is already saved on this computer.":
    "Scegli un file badges.json già salvato su questo computer.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Scegline quanti vuoi. Se non ne scegli nessuno, contano tutti i generi.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Scegli il limite che la tua connessione riesce a sostenere. Gli stream che richiedono di più si classificano più in basso, così Harbor smette di proporti file che non puoi davvero riprodurre.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Scegli i club che segui e la loro prossima partita e l’ultimo risultato restano fissati qui.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Scegli i paesi di origine che segui. Se non ne scegli nessuno, contano tutti i paesi.",
  "Pick the services you care about. With none picked, every service counts.":
    "Scegli i servizi che ti interessano. Se non ne scegli nessuno, contano tutti i servizi.",
  "Pick which corner of the poster the bookmark sits in.":
    "Scegli in quale angolo del poster si trova il segnalibro.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Scegli quali lingue Harbor cerca per prime e quali usa come alternativa.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Scegli chi controlla questa regola. Se non scegli nessuno, contano tutte le persone che segui.",
  Picked: "Scelto",
  "Pin this competition": "Fissa questa competizione",
  "Play opens the stream list so you pick the release yourself.":
    "Riproduci apre l’elenco degli stream così scegli tu la release.",
  "Play starts the best-ranked stream straight away.":
    "Riproduci avvia subito lo stream meglio classificato.",
  "Player config": "Configurazione del lettore",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Indirizza Harbor a un link di pacchetto ospitato, carica le tue immagini o importa un .zip. Harbor memorizza il link, quindi la grafica resta a chi l’ha creata.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Pubblica l’avviso nel canale Discord configurato nella scheda Destinazioni.",
  "Prefer these sources": "Preferisci queste fonti",
  "Previous match": "Partita precedente",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "La modalità pubblica legge il tuo account usando solo il nome utente. Ottieni la watchlist, i film che ti sono piaciuti, i più popolari della settimana e la Top 250, senza bisogno di password.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Importa in Harbor ogni titolo della tua watchlist di Trakt. Tutto ciò che è già salvato resta invariato.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Porta nella riga ciò che hai guardato in parte su Simkl, contrassegnato dal logo Simkl. Richiede un account Simkl collegato.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Porta nella riga ciò che hai guardato in parte su Trakt, contrassegnato dal logo Trakt. Richiede un account Trakt collegato.",
  "Puts a small bookmark on posters you have already saved.":
    "Mette un piccolo segnalibro sui poster che hai già salvato.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Mostra a schermo l’offset attuale mentre regoli la sincronizzazione dei sottotitoli con Z o X, così vedi di quanto li hai spostati.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Mette il voto che hai dato a un film nell’angolo del suo poster, ovunque Letterboxd ne abbia uno per te.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Leggi il codice sorgente, segnala un problema o fanne un fork e invia una patch.",
  "Reading your environment details…": "Lettura dei dettagli del tuo ambiente…",
  "Reading {host}...": "Lettura di {host}...",
  "Recommended: sign in with Plex": "Consigliato: accedi con Plex",
  Red: "Rosso",
  "Red cards": "Cartellini rossi",
  "Refresh every": "Aggiorna ogni",
  "Refresh this library": "Aggiorna questa libreria",
  "Relay update available": "Aggiornamento del relay disponibile",
  "Remove from your teams": "Rimuovi dalle tue squadre",
  Renderer: "Motore di rendering",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Esegue il rendering di mpv all’interno dell’app, così la riproduzione resta in Harbor. Disattiva per aprirlo in una finestra separata.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Mostra i sottotitoli con un peso maggiore. Disattiva per usare il peso normale del tuo font.",
  "Reset size": "Reimposta dimensione",
  "Resolved from {host}": "Risolto da {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Fermati con il cursore su un poster per vedere valutazione, trama e azioni rapide senza aprirlo. Disattivato per impostazione predefinita.",
  Role: "Ruolo",
  "Rule is active": "La regola è attiva",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "I set di regole portano un intero set di badge con i propri criteri di corrispondenza. Le sostituzioni grafiche cambiano solo le immagini dei badge integrati di Harbor. Anche tutto ciò che viene condiviso come link badges.json si importa qui.",
  "Run your own relay": "Gestisci il tuo relay",
  "Running version {version} of the Watch Together protocol.":
    "Versione {version} del protocollo Guarda insieme in esecuzione.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Versione {version} in esecuzione. Il relay pubblico di Harbor si aggiorna da solo, quindi non devi fare nulla.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Versione {version} in esecuzione. Ridistribuisci per ottenere le ultime correzioni di Guarda insieme. Il banner nell’app scompare quando la nuova versione è attiva.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Esegue un breve test di download su Cloudflare e mostra qui il risultato, così puoi scegliere un limite adatto alla tua linea reale.",
  "SUBDL API key": "Chiave API SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL non restituisce nulla finché qui non viene salvata una chiave.",
  "Saturation and brightness": "Saturazione e luminosità",
  "Save as SVG": "Salva come SVG",
  "Save the rule": "Salva la regola",
  "Search channels": "Cerca canali",
  "Search rules": "Cerca regole",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "La ricerca funziona senza chiave. Aggiungerne una permette a Harbor di allineare da solo i sottotitoli all’audio.",
  "See which fixes are already in review before you start on one.":
    "Guarda quali correzioni sono già in revisione prima di iniziare a lavorare su una.",
  "Seek dot": "Punto di ricerca",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Invia a Trakt ogni titolo della tua watchlist di Harbor. Puoi eseguirlo di nuovo senza rischi, Trakt ignora ciò che ha già.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Invia l’avviso tramite il bot Telegram configurato nella scheda Destinazioni.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Inviato una sola volta a Stremboxd per ottenere un token di accesso. Harbor non lo conserva.",
  "Set as home team": "Imposta come squadra di casa",
  "Shader files": "File shader",
  "Shadow strength": "Intensità dell’ombra",
  "Shots on target": "Tiri in porta",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Mostra una riga con gli anime della tua lista da guardare su Simkl.",
  "Show a row of the anime you are part way through.":
    "Mostra una riga con gli anime che stai guardando.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Mostra una riga con i film della tua lista da guardare su Simkl.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Mostra una riga con le serie della tua lista da guardare su Simkl.",
  "Show a row of the shows you are part way through.":
    "Mostra una riga con le serie che stai guardando.",
  "Show email address": "Mostra indirizzo email",
  "Show the code editors": "Mostra gli editor di codice",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Mostra un riempimento più chiaro per la quantità di contenuto in buffer o scaricata in anticipo. Si nasconde quando lo stream è interamente in cache (punto verde).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Le icone della barra laterale mostrano una breve animazione al passaggio del mouse. Disattiva per mantenerle come semplici icone statiche.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Accedi per sincronizzare libreria, add-on e cronologia di visione con Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Accedi con la modalità completa per usare questo catalogo.",
  "Sign out of Stremio": "Esci da Stremio",
  "Signed in": "Accesso effettuato",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Accesso effettuato come {email}. Libreria, add-on e cronologia di visione si sincronizzano con Stremio.",
  "Signed in. Enter your server address below.":
    "Accesso effettuato. Inserisci qui sotto l’indirizzo del tuo server.",
  Daily: "Ogni giorno",
  Minutes: "Minuti",
  Hours: "Ore",
  Days: "Giorni",
  Weeks: "Settimane",
  "Refresh interval": "Intervallo di aggiornamento",
  "Refresh unit": "Unità di aggiornamento",
  "No collections on these servers.": "Nessuna raccolta su questi server.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Accede a Letterboxd e sblocca diario, attività degli amici e valutazioni.",
  "Simkl progress": "Progresso su Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Le righe di Simkl sono disattivate, quindi nessuna delle righe qui sotto compare ancora nella Home.",
  "Simple color mode": "Modalità colore semplice",
  "Space in use": "Spazio in uso",
  Starter: "Iniziale",
  "Starting soon": "Inizia a breve",
  "Still watching check-in": "Controllo “stai ancora guardando?”",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Interrompe la sincronizzazione su questo dispositivo. La tua libreria resta al sicuro nel tuo account Stremio.",
  "Streaming catalogs need a TMDB key": "I cataloghi di streaming richiedono una chiave TMDB",
  "Structured data": "Dati strutturati",
  "Subsource API key": "Chiave API Subsource",
  "Subsource returns nothing until a key is saved here.":
    "Subsource non restituisce nulla finché qui non viene salvata una chiave.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Sostituisci la maniglia con uno sticker, un gatto, qualsiasi cosa tu voglia.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Cambia ogni regola attualmente mostrata nell’elenco. Con una ricerca attiva riguarda solo le corrispondenze.",
  "Switch relay": "Cambia relay",
  T: "D",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb e RPDB forniscono poster, grafica e valutazioni. Aggiungere le tue chiavi gratuite fa caricare la grafica più in fretta e in modo più completo.",
  "Test a stream title": "Prova un titolo di stream",
  "That pack could not be imported.": "Impossibile importare quel pacchetto.",
  "That page answered {status} and sent nothing back.":
    "Quella pagina ha risposto {status} e non ha restituito nulla.",
  "That page answered {status}, so there was nothing to read.":
    "Quella pagina ha risposto {status}, quindi non c’era nulla da leggere.",
  "That page sent back no readable content.":
    "Quella pagina non ha restituito contenuti leggibili.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "The Last Stand ha trasmesso il suo ultimo episodio, quindi esce dalla riga e ritorna quando ne arriva uno nuovo.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "The Last Stand resta nella riga con un conto alla rovescia ambra fino al prossimo episodio.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "Il pulsante A seguire compare {lead} prima della fine. La barra mostra gli ultimi tre minuti.",
  "The account identifier Stremio uses for your library and addon collection.":
    "L’identificatore dell’account che Stremio usa per la tua libreria e la raccolta di add-on.",
  "The address of the streaming server, including its port.":
    "L’indirizzo del server di streaming, inclusa la porta.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "La barra arriva al {pct} percento. Tutto ciò che supera il segno è potenziamento.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "L’interfaccia che abiyyu ha disegnato per il lettore: controlli di riproduzione, sottotitoli, shader e il resto.",
  "The color of the panel behind the text.": "Il colore del pannello dietro il testo.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "I passaggi più scuri si appiattiscono insieme, proprio come si comporta davvero un LCD.",
  "The fill color of the subtitle letters themselves.":
    "Il colore di riempimento delle lettere dei sottotitoli.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "La parte riempita della timeline. Per impostazione predefinita segue il colore d’accento di Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Il testo completo di ogni licenza relativa al software distribuito con Harbor. Seleziona una voce per salvarne una copia.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "Il nome nel tuo indirizzo del profilo, letterboxd.com/tuo-nome.",
  "The principal open source components Harbor is built from.":
    "I principali componenti open source con cui è costruito Harbor.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "La release che Harbor tiene d’occhio. Tutto il resto in questa pagina la restringe.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "L’ombra è ciò che mantiene leggibili titolo e pulsanti. Se la abbassi troppo, il testo inizia a scontrarsi con l’immagine.",
  "The sidebar set. Click any one to save the SVG.":
    "Il set della barra laterale. Clicca su uno qualsiasi per salvare l’SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "Il piccolo indicatore a schermo che appare mentre regoli la sincronizzazione dei sottotitoli con Z e X durante la riproduzione. La sincronizzazione automatica si trova nella scheda Sincronizza.",
  "The stroke or halo drawn behind the letters.":
    "Il contorno o l’alone disegnato dietro le lettere.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Il testo che Harbor stampa sul badge, ad esempio REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Questo font non è disponibile per i sottotitoli con stile (ASS). Importalo di nuovo come file TTF o OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "Il carattere in cui sono disegnati i sottotitoli. Aggiungi un tuo file TTF, OTF o WOFF se nessuno di questi va bene.",
  "The volume bar stops at 100 percent. No boost is available.":
    "La barra del volume si ferma al 100 percento. Non è disponibile alcun potenziamento.",
  "Then notify": "Poi notifica",
  "These organisations provide their services to Harbor at no cost.":
    "Queste organizzazioni forniscono i loro servizi a Harbor senza alcun costo.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Queste righe sono attive ma nascoste dalla tua home page. Scegli Mostra per ripristinarne una.",
  "This badge is hidden everywhere streams show format chips.":
    "Questo badge è nascosto ovunque gli stream mostrino i chip di formato.",
  "This badge uses art you picked instead of Harbor's default.":
    "Questo badge usa la grafica che hai scelto al posto di quella predefinita di Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Questa azione non può essere annullata. Dovresti distribuire un nuovo relay.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Questo elimina quelle voci dalla tua libreria. Riproducendole di nuovo vengono aggiunte di nuovo.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Ripeti la tua grafica lungo la timeline invece di un semplice riempimento.",
  "Titles you are part-way through in your local downloads, even offline.":
    "I titoli che stai guardando nei tuoi download locali, anche offline.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Progresso su Trakt",
  Trigger: "Attivatore",
  "Turn on AniList comments first.": "Attiva prima i commenti di AniList.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Disattiva per mantenere la regola ma non inviare nulla per ora.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Attivalo e Harbor controlla solo i canali Live TV che hai contrassegnato con la stella. Disattivato significa ogni canale delle tue playlist.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Attivandolo aggiungi i tuoi cataloghi Letterboxd alla home page e un pannello Letterboxd a ogni pagina di film.",
  "Type any release name here to see what Harbor would badge it with.":
    "Scrivi qui il nome di una release per vedere con quale badge Harbor la contrassegnerebbe.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Non disponibile finché Continua a guardare resta privato per ogni profilo, perché il progresso di Simkl è condiviso tra tutti i profili di questo account.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Non disponibile finché Continua a guardare resta privato per ogni profilo, perché il progresso di Trakt è condiviso tra tutti i profili di questo account.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Non disponibile finché Continua a guardare resta privato per ogni profilo.",
  "Unpin this competition": "Non fissare più questa competizione",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Fino a 3840 × 2160 quando la fonte lo offre. L’avvio richiede un po’ più di tempo.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "I caricamenti restano su questo computer. Mantieni il file sotto i 250 KB.",
  "Use for this fixture": "Usa per questa partita",
  "Using these": "In uso",
  "Video element": "Elemento video",
  "Warming up…": "Riscaldamento…",
  "What the sidebar icons do when you land on them.":
    "Cosa fanno le icone della barra laterale quando ci passi sopra.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Come si chiama questa regola nel tuo elenco. Lascia vuoto e Harbor la chiama come l’attivatore.",
  "Where Play looks first": "Dove Riproduci cerca per prima cosa",
  "Where a subtitle line sits across the width of the video.":
    "Dove si colloca una riga di sottotitoli lungo la larghezza del video.",
  "Where badges come from": "Da dove provengono i badge",
  "Yellow cards": "Cartellini gialli",
  "You have not added any favourites yet": "Non hai ancora aggiunto nessun preferito",
  "Your AniList account": "Il tuo account AniList",
  "Your Trakt account": "Il tuo account Trakt",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "Il progresso del tuo account Harbor. La fonte principale per quasi tutti.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Le tue preferenze, lo stato del layout e piccole cache di ricerca. Svuotare le cache riduce questo valore.",
  at: "alle",
  icons: "icone",
  "in 4d 6h": "tra 4 g 6 h",
  "in {d}d": "tra {d} g",
  "in {d}d {h}h": "tra {d} g {h} h",
  "in {h}h": "tra {h} h",
  "in {h}h {m}m": "tra {h} h {m} min",
  "in {m}m": "tra {m} min",
  "in {n}m": "tra {n} min",
  "in {n}s": "tra {n} s",
  "nowhere yet": "ancora da nessuna parte",
  "{count} installed. Their results are merged in with everything else.":
    "{count} installati. I loro risultati vengono uniti a tutto il resto.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} di {n} attive",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} badge usano la grafica che hai scelto al posto di quella predefinita di Harbor.",
  "{n} badges, by {name}": "{n} badge, di {name}",
  "{n} films.": "{n} film.",
  "{n} followed": "{n} seguiti",
  "{n} found": "{n} trovati",
  "{n} images in that pack could not be loaded.":
    "{n} immagini di quel pacchetto non hanno potuto essere caricate.",
  "{n} seconds": "{n} secondi",
  "{n}x card width": "{n}x la larghezza della scheda",
  "{trigger}. Sends to {channels}.": "{trigger}. Invia a {channels}.",
  "Player controls in Big Picture": "Controlli del lettore in Big Picture",
  Desktop: "Desktop",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Scarica in background l’intero torrent nella cache degli stream di Harbor mentre guardi, anche in pausa, così i remux grandi vengono precaricati. Solo P2P: debrid e altri stream HTTPS restano in memoria e non vengono mai scritti su disco. Usa più disco e banda; viene svuotato quando cambi o chiudi.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Dimensiona la cache in base alla memoria di questo computer: circa 1/16 della RAM, tra 256 MB e 1 GB, divisa 75% in avanti e 25% indietro. Consigliato per la maggior parte delle connessioni.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Memoria massima usata per il video in buffer, in avanti e indietro.",
  "Capped to {size} to protect memory.": "Limitato a {size} per proteggere la memoria.",
  "Sign out of Nuvio": "Esci da Nuvio",
  "Sign in to Nuvio": "Accedi a Nuvio",
  "Sign in to Nuvio to open your profile.": "Accedi a Nuvio per aprire il tuo profilo.",
  "Paused on PublicMetaDB": "In pausa su PublicMetaDB",
  "Airing soon": "In arrivo a breve",
  "in {days}d {hours}h": "tra {days} g {hours} h",
  "in {hours}h {minutes}m": "tra {hours} h {minutes} min",
  "in {minutes}m": "tra {minutes} min",
  "Browse by Country": "Sfoglia per paese",
  "The canon": "Il canone",
  "Layout Style": "Stile del layout",
  "In {n} days": "Tra {n} giorni",
  "In {d}d {h}h {m}m": "Tra {d} g {h} h {m} min",
  "In {h}h {m}m": "Tra {h} h {m} min",
  "In {n} min": "Tra {n} min",
  "My Groups": "I miei gruppi",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Approva Harbor nel browser, poi torna qui. Se Harbor non si apre automaticamente, usa Apri Harbor nella pagina di conferma oppure incolla qui sotto il codice.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "In attesa nel browser...",
  "Sign in with Nuvio": "Accedi con Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Apre nuvio.tv/link nel browser. Inserisci il codice o approva online.",
  "Show chapter marks on seekbar": "Mostra i capitoli sulla barra di avanzamento",
  "Remove profile PIN": "Rimuovi il PIN del profilo",
  "Confirm your current PIN to remove protection.":
    "Conferma il PIN attuale per rimuovere la protezione.",
  "Enter PIN to delete": "Inserisci il PIN per eliminare",
  "Nuvio account": "Account Nuvio",
  "Use primary addons": "Usa gli add-on del profilo principale",
  "Inherit installed addons and providers configured by the primary profile.":
    "Eredita gli add-on e i fornitori installati configurati dal profilo principale.",
  "Use separate addons": "Usa add-on separati",
  "Install and configure independent addons and providers for this profile.":
    "Installa e configura add-on e fornitori indipendenti per questo profilo.",
  "Pick a 4-digit PIN to lock this profile.":
    "Scegli un PIN di 4 cifre per bloccare questo profilo.",
  "Enter the 4-digit PIN to edit this profile.":
    "Inserisci il PIN di 4 cifre per modificare questo profilo.",
  "Set up Live TV to watch these events.": "Configura Live TV per guardare questi eventi.",
  "mpv could not start": "mpv non è riuscito ad avviarsi",
  "Playing in your mpv": "In riproduzione nel tuo mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor mantiene sincronizzato il tuo progresso durante la riproduzione. Chiudi mpv per tornare qui.",
  "Bringing your Nuvio library?": "Porti la tua libreria Nuvio?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Collega Nuvio per sincronizzare profili, watchlist e add-on.",
  "Open Nuvio settings": "Apri le impostazioni di Nuvio",
  "Backdrop mosaic": "Mosaico dello sfondo",
  "Backdrop zoom": "Zoom dello sfondo",
  "Snapshot {date}": "Istantanea del {date}",
  "Inducted {year}": "Inserito nel {year}",
  Credits: "Crediti",
  "Essay by {name}": "Saggio di {name}",
  "Essay from the Library": "Saggio dalla Biblioteca",
  "Showing {shown} of {total} from the last snapshot.":
    "Mostrati {shown} di {total} dall’ultima istantanea.",
  "Spine {n}": "Dorso {n}",
  "Film Registry": "Registro dei film",
  "One other screen version": "Un’altra versione per lo schermo",
  "{n} other screen versions": "{n} altre versioni per lo schermo",
  Television: "Televisione",
  Private: "Privato",
  "Remove {title} from {list} on PMDB": "Rimuovi {title} da {list} su PMDB",
  "Add {title} to {list} on PMDB": "Aggiungi {title} a {list} su PMDB",
  "In PMDB": "Su PMDB",
  "Add to PMDB": "Aggiungi a PMDB",
  "No Season": "Nessuna stagione",
  "One episode · Apple Podcasts": "Un episodio · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} episodi · Apple Podcasts",
  "Based on": "Basato su",
  Soundtrack: "Colonna sonora",
  "Discussed on": "Discusso su",
  "Cinema release": "Uscita al cinema",
  "Digital release": "Uscita digitale",
  "Remove from {list} on PMDB": "Rimuovi da {list} su PMDB",
  "Add to {list} on PMDB": "Aggiungi a {list} su PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Digitale",
  "Shot on": "Girato con",
  Camera: "Fotocamera",
  Cameras: "Fotocamere",
  Lens: "Obiettivo",
  Lenses: "Obiettivi",
  "Film stock": "Pellicola",
  Finish: "Finitura",
  "Shares crew with 1 other film": "Condivide la troupe con 1 altro film",
  "Shares crew with {n} other films": "Condivide la troupe con {n} altri film",
  "Shares crew with": "Condivide la troupe con",
  "Three or more of the same crew": "Tre o più della stessa troupe",
  "Same source": "Stessa fonte",
  "Shares {n} crew": "Condivide {n} membri della troupe",
  "Synced to Nuvio Cloud": "Sincronizzato con Nuvio Cloud",
  Setting: "Ambientazione",
  Period: "Periodo",
  "The series that carried {name} beyond its own borders":
    "Le serie che hanno portato {name} oltre i propri confini",
  "The films that carried {name} beyond its own borders":
    "I film che hanno portato {name} oltre i propri confini",
  "1 title from {name}": "1 titolo da {name}",
  "{n} titles from {name}": "{n} titoli da {name}",
  "The country's biggest names, ranked across their whole careers":
    "I nomi più importanti del paese, classificati sull’intera carriera",
  "The directors from {name}, ranked across their whole careers":
    "I registi di {name}, classificati sull’intera carriera",
  "Top ten films of {year}": "I dieci migliori film del {year}",
  "Classic layout": "Layout classico",
  "Grid layout": "Layout a griglia",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Accedi al tuo account Nuvio per sincronizzare Continua a guardare e la cronologia di visione.",
  "Back to My Groups": "Torna a I miei gruppi",
  "Edit group": "Modifica gruppo",
  "Add to Home": "Aggiungi alla Home",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Eliminare questo gruppo? Le liste originali su MDBList e Trakt non verranno modificate.",
  "Enter an MDBList or Trakt list URL.": "Inserisci l’URL di una lista MDBList o Trakt.",
  "This list is already in this group.": "Questa lista è già in questo gruppo.",
  "MDBList or Trakt list URL": "URL della lista MDBList o Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Aggiungi una lista MDBList o Trakt per iniziare a riempire questo gruppo.",
  "Edit list": "Modifica lista",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Scegli un’immagine PNG, JPEG o WebP inferiore a 10 MB.",
  "Could not read this image.": "Impossibile leggere questa immagine.",
  "This image is too large. Choose a smaller image.":
    "Questa immagine è troppo grande. Scegline una più piccola.",
  "New group": "Nuovo gruppo",
  "Use an HTTPS image URL or upload an image.":
    "Usa l’URL HTTPS di un’immagine oppure carica un’immagine.",
  "Group name": "Nome del gruppo",
  "Group artwork": "Grafica del gruppo",
  "Group artwork preview": "Anteprima della grafica del gruppo",
  "Leave the image empty to use the Harbor logo.":
    "Lascia vuota l’immagine per usare il logo di Harbor.",
  "Could not load this list.": "Impossibile caricare questa lista.",
  "Back to group": "Torna al gruppo",
  "This list is empty.": "Questa lista è vuota.",
  "Added 1 new title from your folders": "Aggiunto 1 nuovo titolo dalle tue cartelle",
  "Added {n} new titles from your folders": "Aggiunti {n} nuovi titoli dalle tue cartelle",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Crea un gruppo, scegli la sua grafica e organizza al suo interno le liste MDBList e Trakt.",
  "{n} lists": "{n} liste",
  "Unavailable list": "Lista non disponibile",
  "PublicMetaDB list": "Lista PublicMetaDB",
  "Default list": "Lista predefinita",
  "Set as default": "Imposta come predefinita",
  "Refresh PublicMetaDB lists": "Aggiorna le liste PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "La tua lista PublicMetaDB predefinita non è disponibile. Seleziona una lista e impostala come predefinita.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "“Aggiungi a PMDB” salva nella tua lista predefinita. Sfogliare un’altra lista non la cambia.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Il tuo primo “Aggiungi a PMDB” creerà una watchlist privata.",
  "This PublicMetaDB list is empty.": "Questa lista PublicMetaDB è vuota.",
  "{n} in your Nuvio library": "{n} nella tua libreria Nuvio",
  "Release to place": "Rilascia per posizionare",
  "Born today": "Nato oggi",
  "Seen all {total} films": "Visti tutti i {total} film",
  "Seen {n} of {total} films": "Visti {n} film su {total}",
  Editing: "Montaggio",
  "Production Design": "Scenografia",
  "Costume Design": "Costumi",
  "Searching streams": "Ricerca degli stream",
  "Sources unavailable": "Fonti non disponibili",
  "The service refused the request, so there was nothing for the plugin to return.":
    "Il servizio ha rifiutato la richiesta, quindi non c’era nulla da restituire per il plugin.",
  "No synopsis yet.": "Ancora nessuna sinossi.",
  "Return to playback": "Torna alla riproduzione",
  "You just finished": "Hai appena finito",
  "Closing in {n}s": "Chiusura tra {n} s",
  "Arrange the plugin tab": "Organizza la scheda dei plugin",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Questo organizza la pagina Tutti i plugin. Un singolo plugin elenca comunque le proprie righe come le segnala.",
  "No plugin has any rows to arrange.": "Nessun plugin ha righe da organizzare.",
  "All plugins": "Tutti i plugin",
  "Filter plugins...": "Filtra i plugin...",
  "Results for {q}": "Risultati per {q}",
  "Search the plugins for a title": "Cerca un titolo nei plugin",
  "No plugin has anything for that title.": "Nessun plugin ha nulla per quel titolo.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Tutte le righe sono nascoste. Usa Organizza per ripristinarne una.",
  "No plugin catalogs yet": "Ancora nessun catalogo dei plugin",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Installa un plugin che offre righe proprie e compariranno qui come scaffali di poster.",
  "Manage plugins": "Gestisci i plugin",
  Anyone: "Chiunque",
  Selected: "Selezionato",
  "Account Provider": "Fornitore dell’account",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Scegli quale servizio di streaming gestisce la tua identità attiva, i profili, i progressi di visione e gli add-on.",
  "Connected as {email}": "Connesso come {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Usa il backend cloud di Stremio. La tua libreria, gli add-on di streaming installati e la cronologia di visione ufficiale restano sincronizzati con il tuo account Stremio.",
  "Single cloud account": "Account cloud unico",
  "Stremio Addon Protocol": "Protocollo add-on di Stremio",
  "Harbor local profiles": "Profili locali di Harbor",
  "Connect Stremio": "Collega Stremio",
  "Select Stremio": "Seleziona Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Usa il backend cloud di Nuvio. Sincronizza fino a 6 profili cloud, blocchi PIN lato server, Continua a guardare per profilo e add-on principali ereditati.",
  "6 cloud profiles": "6 profili cloud",
  "Cloud PIN protection": "Protezione PIN nel cloud",
  "Isolated continue watching": "Continua a guardare isolato",
  "Connect Nuvio": "Collega Nuvio",
  "Select Nuvio": "Seleziona Nuvio",
  "How Account Provider works:": "Come funziona il Fornitore dell’account:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Selezionare un fornitore sposta profili, cronologia di visione e add-on nell’ecosistema di quel fornitore. Entrambi gli account restano autenticati, così puoi passare dall’uno all’altro in qualsiasi momento senza perdere dati.",
  "Profile name is synced directly with your Nuvio account.":
    "Il nome del profilo è sincronizzato direttamente con il tuo account Nuvio.",
  "Reset to Nuvio avatar": "Ripristina l’avatar di Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Accedi o collegati tramite nuvio.tv/link per sincronizzare profili, watchlist e add-on.",
  "Connected to Nuvio": "Connesso a Nuvio",
  "Nuvio Account ID": "ID account Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Identificativo univoco del tuo account cloud Nuvio.",
  "Stops syncing with your Nuvio account on this device.":
    "Interrompe la sincronizzazione con il tuo account Nuvio su questo dispositivo.",
  "Sync with Nuvio Profile": "Sincronizza con il profilo Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Collega questo profilo Harbor ({name}) a uno specifico slot di profilo cloud Nuvio. I progressi di visione e Continua a guardare resteranno isolati a questo profilo.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio supporta fino a 6 profili cloud con Continua a guardare isolato, add-on sincronizzati e blocchi PIN.",
  "Connect Nuvio account": "Collega l’account Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Scegli un profilo a cui passare. Puoi modificare i dettagli e le impostazioni del tuo profilo.",
  "Sync profiles now": "Sincronizza i profili ora",
  "Syncing...": "Sincronizzazione...",
  "Nuvio collection": "Raccolta Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Collega prima il tuo account Nuvio. Gli add-on installati vengono sincronizzati da lì.",
  "Pulled from your Nuvio account.": "Recuperato dal tuo account Nuvio.",
  "Addon collection mode": "Modalità raccolta add-on",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Scegli se Nuvio funziona con i propri add-on isolati o si unisce alla tua libreria Stremio.",
  "Maintain separate addons": "Mantieni add-on separati",
  Isolated: "Isolati",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Mantieni un elenco di add-on indipendente per Nuvio. Gli add-on di Stremio restano separati e non finiscono nelle pagine di Nuvio né nelle fonti di streaming della riproduzione.",
  "Display combined addons": "Mostra gli add-on combinati",
  "With tags": "Con tag",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Mostra insieme gli add-on di Nuvio e Stremio nella tua libreria, con i tag di origine [Nuvio] e [Stremio] nella gestione degli Add-on e nelle fonti di streaming.",
  "Privileges for secondary profiles": "Privilegi per i profili secondari",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Per impostazione predefinita, i profili secondari possono personalizzare solo il proprio profilo e le proprie preferenze. Puoi concedere ai profili secondari il permesso di eseguire le azioni amministrative qui sotto.",
  "Allow adding new profiles": "Consenti di aggiungere nuovi profili",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Mostra il pulsante “+ Aggiungi profilo” nelle Impostazioni e in “Chi guarda?” per i profili secondari.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Questo file è in OneDrive. Se “File su richiesta” è attivo, il file è un segnaposto nel cloud finché non viene scaricato. Fai clic con il tasto Ctrl su di esso nel Finder e scegli",
  "Allow configuring the profile prompt": "Consenti di configurare la richiesta del profilo",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Permette ai profili secondari di cambiare quando Harbor chiede chi sta guardando e se il suono del profilo viene riprodotto.",
  "Allow switching account provider": "Consenti di cambiare il fornitore dell’account",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Permette ai profili secondari di accedere alla scheda Fornitore dell’account e passare tra le modalità Stremio e Nuvio.",
  "Allow managing Harbor account": "Consenti di gestire l’account Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Permette ai profili secondari di accedere alla scheda dell’account Harbor per vedere lo stato di sincronizzazione e gestire le credenziali cloud.",
  "Allow managing Stremio & Nuvio account": "Consenti di gestire l’account Stremio e Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Permette ai profili secondari di accedere alla scheda dell’account Stremio o Nuvio per vedere credenziali, mappatura dei profili, link di installazione e add-on sincronizzati.",
  "Allow signing out of Stremio & Nuvio from menu":
    "Consenti di uscire da Stremio e Nuvio dal menu",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Permette ai profili secondari di scollegarsi o uscire dall’account Stremio o Nuvio principale dal menu del profilo in alto a destra.",
  "Account provider": "Fornitore dell’account",
  "Accessible for primary profile": "Accessibile al profilo principale",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Le impostazioni del fornitore dell’account permettono di passare da Stremio a Nuvio. Questa azione è riservata al profilo principale.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "La gestione dell’account cloud principale di Harbor è riservata al profilo principale.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Le credenziali dell’account Nuvio, la mappatura degli slot di profilo e gli add-on cloud sono riservati al profilo principale.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Le credenziali dell’account Stremio, i link di installazione e gli add-on sincronizzati sono riservati al profilo principale.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Per accedere alle impostazioni amministrative dell’account, passa al profilo principale oppure fai abilitare i permessi dal profilo principale in Impostazioni > Profili > Privilegi per i profili secondari.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Collega il tuo account Nuvio per sincronizzare progressi di visione, slot di profilo e add-on.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor recupera gli add-on configurati nel tuo profilo Nuvio.",
  "Smoothed frame rate": "Frequenza fotogrammi fluida",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Il raddoppio è il più pulito: un film a 24 fps diventa esattamente 48, così ogni fotogramma è distanziato in modo uniforme. 60 fissi dividono 24 in modo irregolare e sono la causa abituale di scintillii o movimenti a scatti.",
  "Turn on SVP above to choose the frame rate.":
    "Attiva SVP sopra per scegliere la frequenza fotogrammi.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "Adatta al display",
  "Autoplay trailer resolution": "Risoluzione dei trailer in riproduzione automatica",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Risoluzione dei trailer che si avviano automaticamente nella Home e nelle pagine di dettaglio. Risoluzioni più alte possono richiedere più tempo per avviarsi.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Lingua preferita per i titoli degli anime mostrati sulle schede, nel selettore e nella tua presenza su Discord.",
  "Nuvio library": "Libreria Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "Il progresso del tuo account Nuvio. La fonte principale per quasi tutti.",
  "PublicMetaDB progress": "Progresso su PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Porta nella riga ciò che hai guardato in parte su PublicMetaDB, contrassegnato dal logo PublicMetaDB. Richiede un account PublicMetaDB collegato.",
  "Keep folders up to date": "Mantieni aggiornate le cartelle",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Controlla le cartelle già presenti nella tua libreria quando la apri e aggiunge ciò che trova di nuovo. I titoli che hai già restano invariati, compresi quelli corretti con Identifica.",
  "mpv window": "Finestra mpv",
  "External player": "Lettore esterno",
  "Play in my own mpv": "Riproduci nel mio mpv",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Apre i video nel tuo mpv installato con il tuo mpv.conf, gli script e i tasti. Harbor lo segue per salvare i progressi e segnare gli episodi come visti.",
  "mpv location": "Posizione di mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "Il programma mpv da aprire. Lascia vuoto per usare mpv dal tuo PATH.",
  "mpv options": "Opzioni di mpv",
  "Extra command line options passed to mpv. Optional.":
    "Opzioni extra della riga di comando passate a mpv. Facoltativo.",
  "Picture in picture": "Picture in picture",
  "Picture in picture style": "Stile del picture in picture",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "Ridimensiona rimpicciolisce la finestra di Harbor stessa, quindi l’app la segue. Staccato sposta il video in una finestra flottante tutta sua e ti restituisce Harbor, così puoi continuare a sfogliare mentre riproduce.",
  Resize: "Ridimensiona",
  Detached: "Staccato",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor non è riuscito ad avviare il runtime richiesto dalle estensioni Android. Reinstalla Harbor oppure installa Java 17 o successivo, poi riprova.",
  "Plugins are disabled for this installation.":
    "I plugin sono disattivati per questa installazione.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Questo non sembra un repository di plugin. Harbor legge i propri manifest di plugin, i manifest degli script dei fornitori e i repository di estensioni Android.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Questo è un link dell’app, non un indirizzo web. Apri il repository in un browser e incolla il link https del suo file JSON.",
  "This kind of extension can only be installed in the desktop app.":
    "Questo tipo di estensione può essere installato solo nell’app desktop.",
  "Could not install: {error}": "Impossibile installare: {error}",
  "Stopped after {n} failures.": "Interrotto dopo {n} errori.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "I plugin cercano stream su siti che Harbor non conosce. Tutto ciò che c’è qui è stato installato da te, da repository che hai scelto.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Metti in pausa o riprendi tutti i plugin in una volta, senza rimuovere nulla. L’interruttore qui sotto decide dove vengono interpellati.",
  "Use plugins outside the Plugins page": "Usa i plugin fuori dalla pagina Plugin",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Permetti che le estensioni Android, che creano righe proprie, vengano interpellate anche da Home, Scopri, Cataloghi, ricerca e dal pulsante Riproduci. Un plugin senza righe proprie non ha altro posto in cui essere trovato, quindi viene interpellato in ogni caso.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Permetti che anche il download automatico e il precaricamento dell’episodio successivo interpellino i plugin. Disattivato tiene i plugin fuori dalle attività in background.",
  "Show languages on plugin posters": "Mostra le lingue sui poster dei plugin",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Alcuni plugin chiamano un elenco con tutto ciò che contiene, quindi le lingue sono nel titolo. Harbor le rilegge e contrassegna il poster con un badge. Mostrato solo quando il plugin le fornisce.",
  "Show quality on plugin posters": "Mostra la qualità sui poster dei plugin",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Contrassegna con un badge le risoluzioni citate dall’elenco di un plugin, dalla migliore, e conta le altre. Mostrato solo quando il plugin le fornisce.",
  "Refresh all": "Aggiorna tutto",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Esegue ogni plugin che Harbor ha messo da parte. Quelli che rispondono tornano attivi; gli altri restano in pausa.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Incolla il link del manifest di un repository di cui ti fidi. Harbor legge così come sono i propri repository di plugin, i repository di script dei fornitori e i repository di estensioni Android, e non installa nulla finché non lo decidi tu.",
  "Reopen playing broadcasts after changing this setting.":
    "Riapri le trasmissioni in corso dopo aver cambiato questa impostazione.",
  "Please enter your PublicMetaDB API key": "Inserisci la tua chiave API PublicMetaDB",
  "Invalid API key or unable to reach PublicMetaDB":
    "Chiave API non valida o PublicMetaDB non raggiungibile",
  "Connection failed. Check your network or API key":
    "Connessione non riuscita. Controlla la rete o la chiave API",
  "Connection verified": "Connessione verificata",
  "Connection failed": "Connessione non riuscita",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Tieni traccia della cronologia di visione e sincronizza i punti di ripresa con PublicMetaDB. Genera una chiave API dalle impostazioni del profilo PublicMetaDB per collegarti.",
  "Username (optional)": "Nome utente (facoltativo)",
  "e.g. username": "es. nomeutente",
  "API Key": "Chiave API",
  "Hide key": "Nascondi chiave",
  "Show key": "Mostra chiave",
  "Connect PublicMetaDB": "Collega PublicMetaDB",
  "Get an API key": "Ottieni una chiave API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor registrerà i progressi di riproduzione e sincronizzerà la cronologia di visione con PublicMetaDB.",
  "Tracking & Scrobble": "Monitoraggio e scrobble",
  "Scrobble playback progress": "Registra i progressi di riproduzione",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Salva automaticamente i punti di ripresa e segna come completati gli elementi in PublicMetaDB mentre guardi.",
  "Show in Continue Watching": "Mostra in Continua a guardare",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Includi i punti di ripresa di PublicMetaDB nella riga Continua a guardare della Home di Harbor.",
  "Account & Connection": "Account e connessione",
  "PublicMetaDB username": "Nome utente PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Profilo collegato a publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Imposta il tuo nome utente per collegarti direttamente al tuo profilo pubblico.",
  "Set username": "Imposta nome utente",
  "Verify connection": "Verifica connessione",
  "Test that your stored API key is still valid and reachable.":
    "Verifica che la tua chiave API salvata sia ancora valida e raggiungibile.",
  "Testing...": "Test in corso...",
  "Test Connection": "Prova la connessione",
  "Disconnect PublicMetaDB?": "Scollegare PublicMetaDB?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "Per questo profilo si interromperanno lo scrobbling della riproduzione e la sincronizzazione dei punti di ripresa con PublicMetaDB.",
  "Choose trailer playback quality.": "Scegli la qualità di riproduzione dei trailer.",
  Seconds: "Secondi",
  sec: "s",
  "More like this at the end": "Titoli simili alla fine",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Mostra i consigli quando finisce un film, il finale di una serie o un film anime. Alla fine la scheda riempie lo schermo; prima della fine il film si riduce in un angolo e continua a riprodursi dietro di essa.",
  "Custom lead time": "Anticipo personalizzato",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Digita un tempo esatto fino a 30 minuti. I soli minuti contano come 00 secondi; i soli secondi contano come 0 minuti.",
  Countdown: "Conto alla rovescia",
  "Act automatically if nothing is chosen before time runs out.":
    "Agisci automaticamente se non viene scelto nulla prima che il tempo scada.",
  "Countdown length": "Durata del conto alla rovescia",
  "How long Harbor waits before acting on the countdown.":
    "Quanto aspetta Harbor prima di agire alla fine del conto alla rovescia.",
  "{n}s": "{n} s",
  "When the countdown ends": "Quando finisce il conto alla rovescia",
  "Close the player, or start whichever recommendation is focused.":
    "Chiudi il lettore oppure avvia il consiglio attualmente in primo piano.",
  "Play focused": "Riproduci quello selezionato",
  "Episode and season metadata": "Metadati di episodi e stagioni",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Elenchi degli episodi, dettagli delle stagioni e riferimenti alla grafica memorizzati nella cache. Si ricostruisce mentre sfogli.",
  "{n} entries": "{n} voci",
  "{n} cache hits": "{n} riscontri nella cache",
  "{n} cache misses": "{n} mancati nella cache",
  "Poster thumbnails": "Miniature dei poster",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Miniature degli episodi e poster, conservati fino a 30 giorni entro un limite di 2 GB. Si ricostruisce mentre sfogli.",
  "{size} across {n} files": "{size} in {n} file",
  "How often Harbor re-reads this library automatically.":
    "Ogni quanto Harbor rilegge automaticamente questa libreria.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Se vuoi inviare qualcosa, invialo a Stremio qui sopra o a una delle organizzazioni benefiche qui sotto. Fanno tutte più bene con il tuo contributo.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Sostieni Stremio o dona a una qualsiasi delle organizzazioni benefiche qui sotto e il badge arriva sul tuo profilo.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.":
    "Impostazioni stagionali temporanee per Spooktober.",
  "Spooktober banner": "Banner Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Nascondi il banner, tienilo piccolo nell’angolo in alto a destra dell’hero oppure mostra il banner completo sotto l’hero.",
  "Small - Top Right": "Piccolo - in alto a destra",
  "Below hero": "Sotto l’hero",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Ridimensiona in modo indipendente i titoli delle righe, i titoli sotto le schede poster e il titolo del lettore. Puoi anche far iniziare il titolo del lettore con il nome della serie invece che con l’episodio.",
  "Card title size": "Dimensione del titolo delle schede",
  "Movie and TV show titles beneath poster cards.":
    "Titoli di film e serie TV sotto le schede poster.",
  "Card title preview": "Anteprima del titolo delle schede",
  "The Lord of the Rings: The Fellowship of the Ring":
    "Il Signore degli Anelli: La Compagnia dell’Anello",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Accedi prima a Nuvio così Harbor sa quale watchlist sincronizzare.",
  "Prize pool": "Montepremi",
  "Match list only; bracket structure is not available for this title.":
    "Solo elenco delle partite; la struttura del tabellone non è disponibile per questo titolo.",
  "Race time": "Tempo di gara",
  "Average speed (mph)": "Velocità media (mph)",
  Leader: "Leader",
  "Full score": "Punteggio completo",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Rimosso su questo dispositivo. Non è stato possibile cancellare alcuni progressi di riproduzione dei fornitori.",
  "Also clear provider playback progress":
    "Cancella anche i progressi di riproduzione dei fornitori",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Quando ignori una scheda di Continua a guardare, elimina anche la posizione di riproduzione salvata da ogni fornitore collegato. Cronologia di visione, valutazioni e stati della watchlist non cambiano.",
  "Search audio language": "Cerca la lingua audio",
  "No audio track in that language.": "Nessuna traccia audio in quella lingua.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Nessuna fonte della guida per questa playlist. Aggiungi un URL EPG per vedere i palinsesti.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Guida non disponibile. Controlla la fonte EPG o aggiorna la playlist.",
  "Move subtitles above player controls": "Sposta i sottotitoli sopra i controlli del lettore",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Solleva i sottotitoli mentre i controlli del lettore sono visibili, così non li coprono mai. I sottotitoli che hai già posizionato più in alto restano dove sono.",
  "Seekr · preview thumbnails": "Seekr · miniature di anteprima",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Facoltativo. Incolla la tua chiave API Seekr gratuita per mostrare prima le miniature di anteprima di Seekr e usare il trickplay FFmpeg locale quando Seekr non trova corrispondenze. Lascia vuoto per usare solo le anteprime locali.",
  "Get a key at seekr.tv": "Ottieni una chiave su seekr.tv",
  "Seekr preview thumbnails": "Miniature di anteprima Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "“{title}” verrà rimosso da Continua a guardare e contrassegnato come Abbandonato sui tracker collegati che lo supportano.",
  "Allow playing unreleased episodes": "Consenti la riproduzione di episodi non ancora usciti",
  "Also remove hardcoded styling": "Rimuovi anche lo stile incorporato",
  "Auto pre-download next episode": "Pre-download automatico dell’episodio successivo",
  "Automatic (audio track)": "Automatico (traccia audio)",
  "Automatic (Silero → Moonshine)": "Automatico (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Download automatici dell’episodio successivo disattivati",
  "Automatic next-episode downloads turned on":
    "Download automatici dell’episodio successivo attivati",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "Automatico usa prima Silero, poi Moonshine quando serve. Moonshine diretto salta la corrispondenza temporale di Silero per i test di Sincronizza dalla riproduzione.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "Automatico usa la traccia audio attualmente selezionata. Non deduce mai dai sottotitoli né scarica un modello senza approvazione. Cambialo se una traccia audio ha metadati della lingua errati.",
  "Award badge": "Badge dei premi",
  "Award display mode": "Modalità di visualizzazione dei premi",
  "Award tabs": "Schede dei premi",
  "Cached pages": "Pagine in cache",
  "Catalogs only": "Solo cataloghi",
  "Checking Moonshine…": "Controllo di Moonshine…",
  "Checking speech model…": "Controllo del modello vocale…",
  "Choose external subtitle for Auto sync":
    "Scegli i sottotitoli esterni per la sincronizzazione automatica",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Scegli come compaiono le vittorie dei premi sulle schede. Le schede dei premi della TV sono sempre mostrate in alto.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Scegli come compaiono le vittorie dei premi sulle schede. Puoi posizionare le schede dei premi qui sotto.",
  "Connecting to model server…": "Connessione al server del modello…",
  "Could not find a source for the next episode.":
    "Impossibile trovare una fonte per l’episodio successivo.",
  "Could not prepare the next-episode download.":
    "Impossibile preparare il download dell’episodio successivo.",
  "Could not start the next-episode download.":
    "Impossibile avviare il download dell’episodio successivo.",
  "Couldn't prepare this download. Try another source.":
    "Impossibile preparare questo download. Prova un’altra fonte.",
  "Couldn't start this download. Try another source.":
    "Impossibile avviare questo download. Prova un’altra fonte.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Crea qui le sezioni, poi scegli una sezione della Home quando modifichi un gruppo. Usa Personalizza Home per organizzare le righe.",
  "Done selecting": "Selezione completata",
  "Download {language} model": "Scarica il modello {language}",
  "Download a Moonshine language model?": "Scaricare un modello linguistico Moonshine?",
  "Download completed": "Download completato",
  "Download language model": "Scarica modello linguistico",
  "Download model": "Scarica modello",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Scarica solo le lingue che vuoi. I modelli restano installati tra una sessione di riproduzione e l’altra; cambiare lingua non avvia un download. Silero funziona senza i modelli Moonshine.",
  "Download preparation timed out. Choose another source.":
    "La preparazione del download è scaduta. Scegli un’altra fonte.",
  "Download queued · {pct}%": "Download in coda · {pct}%",
  "Downloading model": "Download del modello",
  "Drop show": "Abbandona la serie",
  "Drop show?": "Abbandonare la serie?",
  "Dropped {title}": "{title} abbandonato",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "I sottotitoli incorporati cambiano dimensione da un titolo all’altro o mostrano riquadri vuoti? Scegli Usa il mio stile. Se il testo mantiene comunque il suo font o i suoi colori, attiva Rimuovi anche lo stile incorporato. Per i riquadri, scegli anche Arabo in Font.",
  "Estimated timing applied": "Sincronizzazione stimata applicata",
  "Failed to transfer primary profile.": "Impossibile trasferire il profilo principale.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Impossibile trasferire il profilo principale. Controlla le credenziali e riprova.",
  Fast: "Veloce",
  Feed: "Feed",
  "Find external subtitles for Auto sync":
    "Trova sottotitoli esterni per la sincronizzazione automatica",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Applica la tua dimensione, il tuo font e il tuo colore ai sottotitoli con stile, così ogni file appare uniforme. Ideale per l’arabo o per sottotitoli che mostrano riquadri.",
  "Hide advanced": "Nascondi opzioni avanzate",
  "Hide group title on Home": "Nascondi il titolo del gruppo nella Home",
  "Home section": "Sezione della Home",
  "Home sections": "Sezioni della Home",
  "Install Moonshine test runtime": "Installa il runtime di test Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Installato in locale. Il modello viene usato per i tentativi di sincronizzazione dei sottotitoli più difficili.",
  "Installed size": "Dimensione installata",
  "Keep the file's look": "Mantieni l’aspetto del file",
  "Language model installed": "Modello linguistico installato",
  "Language model not installed": "Modello linguistico non installato",
  "Language model to manage": "Modello linguistico da gestire",
  "Listening to playback": "In ascolto della riproduzione",
  "Manage Moonshine models": "Gestisci i modelli Moonshine",
  "Manually stopped for this episode": "Interrotto manualmente per questo episodio",
  "Match my size": "Adatta alla mia dimensione",
  "Matched embedded subtitles": "Sottotitoli incorporati trovati",
  "Matching source": "Fonte corrispondente",
  "Moonshine direct (testing)": "Moonshine diretto (test)",
  "Moonshine language": "Lingua di Moonshine",
  "Moonshine language selection": "Selezione della lingua di Moonshine",
  "Moonshine operation failed": "Operazione Moonshine non riuscita",
  "Moonshine's manual language override is set to":
    "La lingua manuale forzata di Moonshine è impostata su",
  "New Home section": "Nuova sezione della Home",
  "Next episode downloaded": "Episodio successivo scaricato",
  "Next episode: no matching source found":
    "Episodio successivo: nessuna fonte corrispondente trovata",
  "No award": "Nessun premio",
  "No downloadable next-episode source is available.":
    "Nessuna fonte scaricabile per l’episodio successivo disponibile.",
  "No matching release found for the next episode.":
    "Nessuna release corrispondente trovata per l’episodio successivo.",
  "No matching source": "Nessuna fonte corrispondente",
  "Not available while only the font changes.": "Non disponibile quando cambia solo il font.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Attivo per impostazione predefinita: Continua a guardare permette di riprodurre l’episodio successivo anche quando la data di uscita è ancora nel futuro. Disattiva per bloccare Riproduci finché non va in onda. Il conto alla rovescia e l’etichetta In arrivo restano visibili in ogni caso.",
  "On still-airing series": "Sulle serie ancora in onda",
  "On the TV": "Sulla TV",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Download facoltativo una tantum. Il riconoscimento vocale viene eseguito sul tuo dispositivo; il modello viene conservato tra un aggiornamento dell’app e l’altro.",
  "Pre-download notifications": "Notifiche di pre-download",
  "Pre-download skipped to protect the currently playing torrent.":
    "Pre-download saltato per proteggere il torrent attualmente in riproduzione.",
  "Pre-downloading {episode}": "Pre-download di {episode}",
  "Preparing in the background": "Preparazione in background",
  "Primary profile PIN": "PIN del profilo principale",
  "Processing Moonshine request…": "Elaborazione della richiesta Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB segnerà questa serie come Abbandonata, la rimuoverà dalla tua watchlist PMDB se presente e cancellerà i progressi di ripresa salvati. La cronologia degli episodi visti viene mantenuta.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "I sottotitoli di riferimento suggeriscono uno spostamento, ma la verifica con l’audio del video non è disponibile. Conferma la sincronizzazione prima di mantenerla.",
  "Remove model": "Rimuovi modello",
  "Remove section": "Rimuovi sezione",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Rimuove i tag che il sottotitolo imposta per ogni riga, come il proprio font o i propri colori. Serve quando Usa il mio stile non cambia il testo. Rovina cartelli e karaoke.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Rimuovendo una sezione, i suoi gruppi tornano in I miei gruppi. Gruppi e liste vengono mantenuti.",
  "Searching in the background": "Ricerca in background",
  "Section name": "Nome della sezione",
  "Select best available source automatically":
    "Seleziona automaticamente la migliore fonte disponibile",
  "Select downloads for {title}": "Seleziona i download per {title}",
  "Select multiple": "Selezione multipla",
  "Selected downloads": "Download selezionati",
  "Show in": "Mostra in",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Mostra Titoli simili dopo l’ultimo episodio andato in onda, anche quando sono elencati episodi futuri. Non comparirà comunque prima dell’ultimo episodio andato in onda.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Mostra il logo del film o della serie al posto del nome in alto nel lettore quando la grafica è disponibile.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero può comunque sincronizzare senza. Questo modello viene scaricato solo se lo approvi. Se la lingua dell’audio è sbagliata, cambia la lingua forzata di Moonshine nelle Impostazioni.",
  "Speech engine": "Motore vocale",
  "Speech engine (testing)": "Motore vocale (test)",
  "Speech model operation failed": "Operazione del modello vocale non riuscita",
  "Sync from playback": "Sincronizza dalla riproduzione",
  "Target profile PIN": "PIN del profilo di destinazione",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "Il runtime sperimentale richiede Python 3. L’inclusione del runtime nativo non è ancora disponibile in questa build.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Le etichette Nuovo, Al cinema, Replica. Disattiva per una griglia più pulita. I chip dei punteggi sono separati, qui sotto.",
  "The next-episode source is not downloadable.":
    "La fonte dell’episodio successivo non è scaricabile.",
  "The selected audio track is labeled": "La traccia audio selezionata è indicata come",
  "The show could not be dropped.": "Impossibile abbandonare la serie.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Questa stima corrisponde ai sottotitoli incorporati nel video. Anche questi potrebbero essere fuori sincrono rispetto al parlato.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Questo scostamento è stato misurato sul dialogo incorporato vicino alla scena attuale. Applicarlo sposta l’intera traccia dei sottotitoli; altre scene potrebbero richiedere una sincronizzazione diversa.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Questa fonte apre un sito web e non può essere scaricata. Scegli un’altra fonte.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Questo torrent è già in riproduzione. Scegli un’altra fonte per non interrompere la riproduzione.",
  "to a template to switch between landscape and poster.":
    "a un modello per passare tra orizzontale e poster.",
  "Toggle off and on to retry": "Disattiva e riattiva per riprovare",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Trascrive brevi campioni vocali sul tuo dispositivo per sincronizzare i sottotitoli difficili. Harbor usa un modello installato che corrisponde alla tua traccia audio e chiede prima di scaricarne uno mancante.",
  "Transferring...": "Trasferimento...",
  "Turn off pre-download notifications": "Disattiva le notifiche di pre-download",
  "Turn on pre-download notifications": "Attiva le notifiche di pre-download",
  "TV cards use 16:9 art when the service supports it; add":
    "Le schede TV usano grafica 16:9 quando il servizio la supporta; aggiungi",
  "Use same release as current playback": "Usa la stessa release della riproduzione attuale",
  "Use title artwork in the player": "Usa la grafica del titolo nel lettore",
  "Using remembered online source": "Uso della fonte online ricordata",
  "Video type": "Tipo di video",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Quando le lingue differiscono, Harbor può usare un sottotitolo della stessa release come riferimento temporale. Con il riconoscimento vocale attivo e il relativo modello installato, Sincronizzazione automatica e Sincronizza dalla riproduzione possono anche confrontare parlato e pause per suggerire uno spostamento da rivedere.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper non è incluso in questa build. Installa una build di Harbor per Windows con supporto Whisper.",
  "Whisper model download progress": "Avanzamento del download del modello Whisper",
  "Whisper Tiny speech model": "Modello vocale Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Puoi aggiungere fino a {count} cataloghi. Rimuovine prima uno.",
  "Sync watch progress with AniList": "Sincronizza i progressi di visione con AniList",
  "Sync watch progress with MyAnimeList": "Sincronizza i progressi di visione con MyAnimeList",
  "Offset badge position": "Posizione del badge di scostamento",
  "Offset badge size": "Dimensione del badge di scostamento",
  "Sync badge position": "Posizione del badge di sincronizzazione",
  "Your library is empty": "La tua libreria è vuota",
  "Titles you save show up here. What you have watched is under History.":
    "I titoli che salvi compaiono qui. Ciò che hai guardato è in Storia.",
  "End of film": "Fine del film",
  "The filled part of the timeline. White unless you pick a color.":
    "La parte riempita della timeline. Bianco a meno che tu non scelga un colore.",
  "Default (white)": "Predefinito (bianco)",
  "Image subtitles": "Sottotitoli a immagine",
  "Drawn as pictures: only their position and size can be changed.":
    "Disegnati come immagini: si possono cambiare solo posizione e dimensione.",
  "Picture and aspect ratio": "Immagine e rapporto d’aspetto",
  "Anime4K and shaders": "Anime4K e shader",
  "Unknown quality": "Qualità sconosciuta",
  "Signed in as {name}.": "Accesso effettuato come {name}.",
  "Not signed in. You can sign in from Settings.":
    "Non hai effettuato l’accesso. Puoi accedere dalle Impostazioni.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Ancora nessuna fonte di streaming. Harbor te ne chiederà una la prima volta che premi Riproduci.",
  "One streaming source is ready.": "Una fonte di streaming è pronta.",
  "{n} streaming sources are ready.": "{n} fonti di streaming sono pronte.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Le lingue dei sottotitoli, i servizi di streaming e la chiave TMDB sono nelle Impostazioni.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Per i menu e le etichette di Harbor. Puoi cambiarla nelle Impostazioni.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Porta con te libreria, Continua a guardare e add-on. Puoi saltare questo passaggio e accedere più tardi dalle Impostazioni.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name} è stato aggiunto, ma non trova stream. Aggiungine uno che li trova.",
  "Add a streaming source": "Aggiungi una fonte di streaming",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor elenca film e serie, ma non contiene il video. Una fonte di streaming è un add-on che lo trova.",
  "These are ready:": "Questi sono pronti:",
  "You need one to play {title}.": "Te ne serve una per riprodurre {title}.",
  "You need one to play anything.": "Te ne serve una per riprodurre qualsiasi cosa.",
  "Looking for your addons…": "Ricerca dei tuoi add-on…",
  "Addon link": "Link dell’add-on",
  "Adding…": "Aggiunta…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Il tuo account Stremio non ha ancora una fonte di streaming. Incolla il link dalla pagina di un add-on; funziona anche un link stremio://.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Incolla il link dalla pagina di un add-on; funziona anche un link stremio://.",
  "Customize pages": "Personalizza le pagine",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Riordina, nascondi e rinomina le righe di una pagina. La pagina si apre pronta per la modifica; scegli Termina modifica quando hai finito.",
  "Show all settings": "Mostra tutte le impostazioni",
  "More settings": "Altre impostazioni",
  "Fewer settings": "Meno impostazioni",
  "On the wide card": "Sulla scheda larga",
  "Show release filenames in the Condensed picker.":
    "Mostra i nomi dei file delle release nel selettore compatto.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Mostra le descrizioni complete degli add-on nel selettore Stremio e nei download.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "La classifica di Harbor mette per prime le fonti con il punteggio migliore. L’ordine degli add-on mantiene i risultati di ciascun add-on nell’ordine in cui li ha restituiti, come fa Stremio. La priorità degli stream qui sotto decide quale add-on viene per primo, in entrambe le modalità.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Mostra i risultati di ciascun add-on nell’ordine in cui li ha restituiti, raggruppati secondo il tuo elenco di add-on, come fa Stremio.",
  "Move focus with the arrow keys and Return.": "Sposta il focus con i tasti freccia e Invio.",
  "Keyboard navigation": "Navigazione da tastiera",
  "Keyboard navigation in the player": "Navigazione da tastiera nel lettore",
  "Turn on keyboard navigation above to use it in the player.":
    "Attiva sopra la navigazione da tastiera per usarla nel lettore.",
  "During playback": "Durante la riproduzione",
  "Title pages": "Pagine dei titoli",
  "Keep unwatched episode details hidden.":
    "Mantieni nascosti i dettagli degli episodi non ancora visti.",
  "Card previews": "Anteprime sulle schede",
  "Play previews on cards": "Riproduci le anteprime sulle schede",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Ferma il puntatore su una scheda e si apre di lato per riprodurre il trailer, con Riproduci accanto. Disattivato: le schede restano come sono.",
  "All films": "Tutti i film",
  "Choose where videos are saved, and how their folders are organized.":
    "Scegli dove salvare i video e come organizzare le loro cartelle.",
  "The icon in the Dock updates right away.": "L’icona nel Dock si aggiorna subito.",
  "Re-apply to the Dock now": "Riapplica al Dock ora",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Riempie lo schermo, ma restano la barra del titolo, la barra dei menu e il Dock.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "Stessa copertura, ma resta una finestra, così il cambio di app rimane istantaneo.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Copre tutto. La barra dei menu e il Dock sono nascosti.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 riproduce tutto ciò che la web view del sistema supporta. mpv gestisce TrueHD, DTS-HD, AV1, container particolari e HDR. Auto sceglie in base alla fonte.",
  "Video downloads are managed on the Downloads page.":
    "I download dei video si gestiscono nella pagina Download.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Interrompi la riproduzione quando riduci Harbor nel Dock.",
  "API keys": "Chiavi API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Le chiavi e i token inseriti nelle Impostazioni: TMDB, servizi debrid, sottotitoli e il resto.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "I tuoi accessi salvati a Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm e ai server multimediali, più l’account Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Accessi e chiavi sono sigillati nel file con una passphrase. Per ripristinarli serve la stessa passphrase; se la perdi, nulla può recuperarla.",
  Passphrase: "Passphrase",
  "Passphrase again": "Ripeti la passphrase",
  "The two passphrases are not the same.": "Le due passphrase non coincidono.",
  "Use at least {n} characters.": "Usa almeno {n} caratteri.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "I suoi accessi e le sue chiavi sono sigillati con una passphrase. Inseriscila per ripristinarli, oppure ripristina tutto il resto senza di essi.",
  "That passphrase does not open this backup's sign-ins.":
    "Quella passphrase non apre gli accessi di questo backup.",
  "Restore without sign-ins": "Ripristina senza accessi",
  "Restore with sign-ins": "Ripristina con gli accessi",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Alcuni dati della cronologia o delle impostazioni sono troppo grandi per la sincronizzazione. Ciò che ci sta continua a sincronizzarsi; il resto resta salvato su questo computer.",
  "Request log": "Registro delle richieste",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Se titoli, grafica o immagini degli episodi si caricano lentamente, questo registro mostra quali richieste sono state lente.",
  "Request timing log": "Registro dei tempi delle richieste",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Quanto hanno impiegato le richieste recenti, dalle più lente. Resta su questo dispositivo finché non lo invii a qualcuno, e gli indirizzi sono abbreviati per escludere chiavi e dettagli dell’account.",
  "Copy request log": "Copia registro delle richieste",
  "Save request log…": "Salva registro delle richieste…",
  "Request log copied.": "Registro delle richieste copiato.",
  "Request log saved.": "Registro delle richieste salvato.",
  "Could not copy the request log.": "Impossibile copiare il registro delle richieste.",
  "nav.sports": "Sport",
  "{award} Winner": "Vincitore: {award}",
  "{award} Nominee": "Candidato: {award}",
  MT: "TA",
  "Press Enter or Space to type": "Premi Invio o Spazio per scrivere",
  "Text mode — Esc to exit": "Modalità testo — Esc per uscire",
  "Saudi Pro League": "Saudi Pro League",
  "Saudi King's Cup": "Coppa del Re saudita",
  "Arabian Gulf Cup": "Coppa del Golfo Arabico",
  "AFC Asian Cup": "Coppa d’Asia AFC",
  "AFC Champions League Elite": "AFC Champions League Elite",
  "AFC Champions League Two": "AFC Champions League Two",
  "AFC Champions League Qualifying": "Qualificazioni AFC Champions League",
  "CAF Champions League": "CAF Champions League",
  "CAF Confederation Cup": "Coppa della Confederazione CAF",
  "Africa Cup of Nations": "Coppa d’Africa",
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
  "World Cup Qualifying: CONMEBOL": "Qualificazioni ai Mondiali: CONMEBOL",
  "World Cup Qualifying: CAF": "Qualificazioni ai Mondiali: CAF",
  "World Cup Qualifying: AFC": "Qualificazioni ai Mondiali: AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "Coppa d’Asia femminile AFC",
  "Women's Africa Cup of Nations": "Coppa d’Africa femminile",
  "Africa Cup of Nations Qualifying": "Qualificazioni alla Coppa d’Africa",
  "Brasileirão Série C": "Brasileirão Série C",
  "Brasileirão Série D": "Brasileirão Série D",
  "Brasileirão Feminino": "Brasileirão Feminino",
  "Copa do Nordeste": "Copa do Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Premier League egiziana",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Ligue 1 algerina",
  "Tunisian Ligue 1": "Ligue 1 tunisina",
  "UAE Pro League": "UAE Pro League",
  "Qatar Stars League": "Qatar Stars League",
  "Saudi First Division": "Prima divisione saudita",
  "Saudi Super Cup": "Supercoppa saudita",
  "Iraq Stars League": "Iraq Stars League",
  "Jordanian Pro League": "Pro League giordana",
  "{n} sources couldn't be reached#one": "{n} fonte non è raggiungibile",
  "Connected. {n} catalogs are available.#one": "Connesso. {n} catalogo è disponibile.",
  "{count} installed. Their results are merged in with everything else.#one":
    "{count} installato. I suoi risultati vengono uniti a tutto il resto.",
  "{n} badges use art you picked instead of Harbor's default.#one":
    "{n} badge usa la grafica che hai scelto al posto di quella predefinita di Harbor.",
  "{n} followed#one": "{n} seguito",
  "{n} found#one": "{n} trovato",
  "{n} images in that pack could not be loaded.#one":
    "{n} immagine di quel pacchetto non ha potuto essere caricata.",
  "{n} seconds#one": "{n} secondo",
  "{n} other screen versions#one": "{n} altra versione per lo schermo",
  "Shares crew with {n} other films#one": "Condivide la troupe con {n} altro film",
  "Shares {n} crew#one": "Condivide {n} membro della troupe",
  "{n} titles from {name}#one": "{n} titolo da {name}",
  "Added {n} new titles from your folders#one": "Aggiunto {n} nuovo titolo dalle tue cartelle",
  "{n} lists#one": "{n} lista",
  "{n} episodes · Apple Podcasts#one": "{n} episodio · Apple Podcasts",
  "{n} entries#one": "{n} voce",
  "{n} cache hits#one": "{n} riscontro nella cache",
  "{n} cache misses#one": "{n} mancato nella cache",
  "You can add up to {count} catalogs. Remove one first.#one":
    "Puoi aggiungere fino a {count} catalogo. Rimuovilo prima.",
  "{n} streaming sources are ready.#one": "{n} fonte di streaming è pronta.",
  "Use at least {n} characters.#one": "Usa almeno {n} carattere.",
};
export default newStrings;
