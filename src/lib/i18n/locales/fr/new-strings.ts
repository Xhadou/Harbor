const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Choisissez ce qui se passe lorsque vous appuyez sur Lecture pour un titre. « Choisir une source » vous donne un contrôle total sur la qualité et la source.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor vérifie ses versions sur GitHub pour détecter les mises à jour. Rien n’est téléchargé sans votre accord, et une mise à jour ignorée ne vous est plus jamais proposée.",
  "Checking GitHub for a newer build.": "Recherche d’une version plus récente sur GitHub.",
  "Episode information is unavailable": "Les informations sur l’épisode ne sont pas disponibles",
  "Use TMDB for Top Match in search": "Utiliser TMDB pour le meilleur résultat de la recherche",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Utilise votre clé TMDB enregistrée pour le meilleur résultat, même en mode extensions uniquement. Si elle est indisponible ou désactivée, ce sont les résultats de recherche de votre extension de métadonnées la plus prioritaire qui sont utilisés.",
  "Disable built-in metadata": "Désactiver les métadonnées intégrées",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Utilise les extensions installées et les fournisseurs que vous avez configurés. Désactive les métadonnées intégrées de Harbor, sans clé, et leurs solutions de repli. Redémarrez Harbor après avoir modifié cette option.",
  "Metadata source priority": "Priorité des sources de métadonnées",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Choisissez les extensions et les fournisseurs configurés qui alimentent chaque section. La première source qui fournit une valeur l’emporte.",
  "Configure metadata sources": "Configurer les sources de métadonnées",
  "Each section falls through in order until a source provides a value.":
    "Chaque section passe les sources en revue dans l’ordre jusqu’à ce que l’une d’elles fournisse une valeur.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Chaque section passe les sources en revue dans l’ordre jusqu’à ce que l’une d’elles fournisse une valeur. Faites glisser une source ou utilisez les flèches pour la réorganiser.",
  "fallback order": "ordre de repli",
  "No sources are available for this section.":
    "Aucune source n’est disponible pour cette section.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Seuls les fournisseurs configurés apparaissent ici. La numérotation des épisodes et des saisons provient d’une seule source à la fois.",
  "Reset section": "Réinitialiser la section",
  "Episode and Seasons": "Épisodes et saisons",
  "Search / Top Match": "Recherche / meilleur résultat",
  "Addon and TMDB order used by search results and Top Match.":
    "Ordre des extensions et de TMDB utilisé pour les résultats de recherche et le meilleur résultat.",
  "Show source labels on the detail page":
    "Afficher les étiquettes de source sur la page de détail",
  "Useful for checking which addon or provider supplied each part.":
    "Utile pour savoir quelle extension ou quel fournisseur a fourni chaque élément.",
  Key: "Clé",
  Transform: "Transformer",
  "Controlled by disabled built-in metadata":
    "Contrôlé par la désactivation des métadonnées intégrées",
  "Hide watched movies": "Masquer les films vus",
  "Checking watched movies...": "Vérification des films vus…",
  "No unwatched titles available": "Aucun titre non vu disponible",
  "No titles available": "Aucun titre disponible",
  "Season explorer": "Explorateur de saisons",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Affiche au-dessus de la liste des épisodes une étagère de saisons avec affiches, noms et synopsis. Les animes utilisent le service TVDB de Harbor sans clé. Les séries classiques utilisent votre clé TVDB si elle est définie, sinon leurs métadonnées TMDB. Désactivez cette option pour masquer l’étagère et arrêter ses requêtes de métadonnées.",
  "Previous seasons": "Saisons précédentes",
  "More seasons": "Plus de saisons",
  "No season synopsis available.": "Aucun synopsis de saison disponible.",
  "Hide watched titles in the featured hero": "Masquer les titres vus dans la vedette à l’affiche",
  "Hide watched titles": "Masquer les titres vus",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Ignore les recommandations que vous avez déjà vues. Utilise le même historique de visionnage que « Masquer les titres vus dans la vedette à l’affiche ».",
  "Hide watched titles in More like this": "Masquer les titres vus dans « Dans le même genre »",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Les films et séries vus dont vous avez déjà entamé la lecture sont ignorés dans la vedette à l’affiche et remplacés par le prochain titre non vu de la même rangée. Utilise votre historique de visionnage local, Trakt et Simkl.",
  "Rewatching on AniList": "Revisionnage sur AniList",
  "Rewatched on AniList": "Revu sur AniList",
  "Rewatching on MyAnimeList": "Revisionnage sur MyAnimeList",
  "Rewatched on MyAnimeList": "Revu sur MyAnimeList",
  "Count AniList rewatches": "Compter les revisionnages AniList",
  "Count MyAnimeList rewatches": "Compter les revisionnages MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Regarder un anime déjà terminé le marque comme « Revisionnage » et compte le revisionnage, au lieu de réinitialiser votre progression.",
  "Turn on Sync watch progress first.":
    "Activez d’abord « Synchroniser la progression de lecture ».",
  "A source couldn't be reached": "Une source est injoignable",
  "{n} sources couldn't be reached": "{n} sources sont injoignables",
  "blocked by the network policy": "bloqué par la politique réseau",
  "timed out": "délai dépassé",
  "returned an error": "a renvoyé une erreur",
  "couldn't be reached": "injoignable",
  "Added · refresh for updates": "Ajouté · actualisez pour les mises à jour",
  "Refresh subtitle": "Actualiser les sous-titres",
  "Translating… we'll add it when it's ready":
    "Traduction en cours… nous l’ajouterons dès qu’elle sera prête",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Envoie le HDR à l’écran via macOS EDR au lieu de le convertir en SDR. Nécessite que la conversion HDR vers SDR soit désactivée, que mpv soit intégré et que l’écran dispose d’une marge HDR. Prend effet à la prochaine vidéo. Expérimental : les couleurs peuvent paraître ternes, et une vidéo SDR après une vidéo HDR peut nécessiter de redimensionner la fenêtre.",
  "Hide this tab": "Masquer cet onglet",
  "Show this tab": "Afficher cet onglet",
  "Nothing hidden.": "Rien de masqué.",
  "Edit sidebar": "Modifier la barre latérale",
  "Show all tabs": "Afficher tous les onglets",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Masque des catégories dans les recommandations. Personnalisez les onglets séparément dans la barre latérale.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Masque les animes de l’accueil, de Découvrir, du Top 10 et des catalogues. L’animation occidentale reste visible. Pour masquer l’onglet Anime, modifiez la barre latérale.",
  "Could not sync your display name. Check your connection and try again.":
    "Impossible de synchroniser votre nom d’affichage. Vérifiez votre connexion et réessayez.",
  "Syncing display name…": "Synchronisation du nom d’affichage…",
  "Display name saved to your Harbor account.":
    "Nom d’affichage enregistré dans votre compte Harbor.",
  "Show ignore title button": "Afficher le bouton Ignorer le titre",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Affiche sur la carte d’avertissement de contenu un bouton pour ignorer définitivement le titre.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Il s’agit d’un manifeste d’extension Stremio. Ajoutez-le plutôt depuis la page Extensions.",
  "Skipped: {reason}": "Ignoré : {reason}",
  "Share as link": "Partager sous forme de lien",
  "Back in two weeks": "De retour dans deux semaines",
  "Never shown again": "Plus jamais affiché",
  "Directed by {name}": "Réalisé par {name}",
  "Click to choose": "Cliquez pour choisir",
  Boat: "Bateau",
  GIF: "GIF",
  Use: "Utiliser",
  "Highest rated on IMDb": "Les mieux notés sur IMDb",
  "Prefer episode still artwork": "Préférer l’image fixe de l’épisode",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Affiche sur la carte l’image fixe de l’épisode de la page de détail plutôt que votre image enregistrée. L’image enregistrée sert de solution de repli s’il n’existe pas d’image fixe.",
  "A short note about this list": "Une courte note sur cette liste",
  "Couldn't save the update channel. Free some storage and try again.":
    "Impossible d’enregistrer le canal de mise à jour. Libérez de l’espace de stockage et réessayez.",
  "Finish the current download or installation before changing channels.":
    "Terminez le téléchargement ou l’installation en cours avant de changer de canal.",
  "Everything from {name}": "Tout de {name}",
  "Filter, sort and search the full catalogue":
    "Filtrer, trier et parcourir l’ensemble du catalogue",
  Launch: "Lancement",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Démarre Harbor dans la disposition Big Picture, pensée pour le canapé, à chaque ouverture de l’app.",
  "Animate backdrop art on Big Picture screens.":
    "Animer les images d’arrière-plan sur les écrans Big Picture.",
  "Press Esc to stop.": "Appuyez sur Échap pour arrêter.",
  "Harbor and the installer": "Harbor et l’installateur",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "L’ouverture de Big Picture et le bateau qui se construit tout seul pendant l’installation de Harbor.",
  "The General": "Le Général",
  "Anime upscalers": "Upscalers d’anime",
  "Desktop notifications": "Notifications de bureau",
  "Get a system notification on this device when something you follow drops.":
    "Recevez une notification système sur cet appareil lorsqu’un titre que vous suivez sort.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Les notifications sont bloquées pour Harbor. Activez-les dans les réglages de votre système, puis réactivez cette option.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Ajoutez d’abord une destination Discord ou Telegram, ou activez les notifications de bureau. Les règles ont besoin d’un endroit où envoyer leurs alertes.",
  "Show a system notification on this device.":
    "Affiche une notification système sur cet appareil.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Activez d’abord les notifications de bureau dans l’onglet Destinations.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Message de test de Harbor ({service}). Si vous lisez ceci, tout est bien en place.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Connectez Discord ou Telegram, ou activez les notifications de bureau, et Harbor vous alerte lorsqu’un titre que vous suivez est sur le point de sortir. Cliquez d’abord sur « Envoyer un test » pour recevoir un exemple.",
  "Show cursor": "Afficher le curseur",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Lorsque cette option est désactivée, le stick droit n’affiche plus de curseur à l’écran. La navigation par le focus fonctionne toujours.",
  "Hide after idle": "Masquer après inactivité",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "Le curseur s’estompe lorsque vous cessez de bouger le stick. Bougez-le de nouveau pour le faire réapparaître.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Choisissez si l’avertissement de contenu s’affiche en couleur ou dans un ton monochrome plus sobre.",
  "Content advisory theme": "Thème de l’avertissement de contenu",
  Monochrome: "Monochrome",
  "#": "#",
  "%": "%",
  "1 minute": "1 minute",
  "1 second": "1 seconde",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. C’est la cible du bouton Regarder la bande-annonce.",
  "2 minutes": "2 minutes",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. Démarrage le plus rapide, image la moins nette.",
  "90 seconds": "90 secondes",
  "A Letterboxd list you added by address.":
    "Une liste Letterboxd que vous avez ajoutée par son adresse.",
  "A list by {owner}, {n} films.": "Une liste de {owner}, {n} films.",
  "A list by {owner}, {n} films.#one": "Une liste de {owner}, {n} film.",
  "A list by {owner}.": "Une liste de {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Un fichier de pack répertorie vos images avec leurs noms et leurs ensembles. Faites pointer les éléments vers des fichiers placés à côté du JSON, vers des liens http, ou intégrez-les sous forme d’URI de données. Survolez un ensemble importé et cliquez sur Exporter pour en générer un.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Un pack remplace les visuels de badges intégrés de Harbor, ou ajoute de tout nouveaux badges.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Une expression régulière que Harbor teste sur chaque titre de flux. Chaque flux correspondant reçoit ce badge.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Une courte liste choisie à la main, plus un champ pour coller n’importe quel lien badges.json qu’on vous a envoyé.",
  "A stream row in the play picker": "Une ligne de flux dans le sélecteur de lecture",
  "API-Sports": "API-Sports",
  Acknowledgements: "Remerciements",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Ajoutez d’abord l’URL d’un webhook Discord dans l’onglet Destinations.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Ajoutez d’abord un jeton de bot Telegram dans l’onglet Destinations.",
  "Add a rule": "Ajouter une règle",
  "Add another home server": "Ajouter un autre serveur domestique",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Ajoutez d’abord des personnes dans le gestionnaire de calendrier personnalisé, puis revenez à cette règle.",
  "Add teams": "Ajouter des équipes",
  "Add to your teams": "Ajouter à vos équipes",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Ajoute une section de commentaires aux pages de films, de séries et d’épisodes. Aucun compte Trakt n’est nécessaire pour les lire.",
  "Adds it to the top of your list, already switched on.":
    "L’ajoute en haut de votre liste, déjà activée.",
  "Advanced: use an access token": "Avancé : utiliser un jeton d’accès",
  "Aggregator addons": "Extensions d’agrégation",
  "All listed rules": "Toutes les règles listées",
  "Animated sidebar icons": "Icônes animées de la barre latérale",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "N’importe quelle adresse badges.json fonctionne : un gist brut, Pastebin ou un fichier dans un dépôt. Un JSON incorrect est réparé automatiquement.",
  "Attach a stream": "Joindre un flux",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Auto utilise mpv lorsque Harbor peut l’atteindre, sinon le lecteur intégré. Choisissez-en un vous-même si la lecture pose problème.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Packs de visuels de badges installés depuis la boutique de la communauté. Supprimez-en un pour rétablir les badges par défaut de Harbor.",
  "Badges you have changed": "Badges que vous avez modifiés",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Importez dans Harbor votre liste de suivi, votre journal, vos films aimés et vos listes Letterboxd grâce au pont Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Créez un pack avec l’un de ces outils, exportez le JSON, hébergez-le sous forme de gist, puis collez le lien brut ci-dessous.",
  "Built on": "Construit avec",
  "Built-in format chips first, then any of your rules that match.":
    "D’abord les puces de format intégrées, puis celles de vos règles qui correspondent.",
  "Buttons, states, and the things that live on a card.":
    "Boutons, états et tout ce qui vit sur une carte.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Les fichiers de flux en cache et le cache DHT sont supprimés. Le prochain flux repart de zéro.",
  "Came off": "Est sorti",
  "Came on": "Est entré",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Limite le nombre de puces de note affichées sur une affiche. Les puces en trop sont coupées à la fin. Vous en avez {n} activées.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Limite ce que Harbor demande à {name} d’envoyer. « Original » diffuse le fichier tel qu’il est stocké.",
  "Change the ratio while watching": "Changer le format d’image pendant la lecture",
  "Change the shortcut for {name}": "Modifier le raccourci de {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Vérifie le nom d’utilisateur auprès de Stremboxd et active les catalogues trouvés.",
  "Chips are off, so the row stays bare.": "Les puces sont désactivées, la ligne reste donc vide.",
  "Choose a file": "Choisir un fichier",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Choisissez si Lecture vous pose la question, privilégie cet appareil, privilégie les sources en ligne ou va directement vers l’un de vos serveurs domestiques.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Choisissez les services qui alimentent votre rangée Reprendre la lecture. Activez-en autant que vous voulez, Harbor les fusionne en gardant la progression la plus récente pour chaque titre. Ce que vous regardez est toujours scrobblé vers chaque service connecté, quel que soit votre choix ici.",
  "Clear home team": "Effacer l’équipe à domicile",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Vous pouvez toujours les effacer sans risque. Rien de ce que vous avez téléchargé volontairement n’est supprimé.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare est une origine unique : sur une connexion très rapide, le résultat peut être inférieur à celui d’un test multiserveur. Utilise jusqu’à 150 Mo, avec un délai d’attente de 90 secondes.",
  "Comments and reviews posted by other Trakt members.":
    "Commentaires et critiques publiés par d’autres membres de Trakt.",
  Compatibility: "Compatibilité",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Connectez des bibliothèques Jellyfin, Emby et Plex sur cet appareil. Les identifiants restent dans le stockage secret natif. Chaque serveur garde son propre calendrier d’actualisation, et les titres en cache restent disponibles lorsqu’un serveur est hors ligne.",
  "Connected. {n} catalogs are available.": "Connecté. {n} catalogues sont disponibles.",
  "Connected. {n} catalogs are available.#one": "Connecté. {n} catalogue est disponible.",
  "Continue Watching on Home": "Reprendre la lecture sur l’accueil",
  "Continue Watching sources": "Sources de Reprendre la lecture",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Copie vos visuels de badges et vos règles dans le presse-papiers au format JSON, prêts à être collés dans un gist et partagés.",
  "Copy JSON": "Copier le JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Copiez votre liste de suivi Harbor vers Trakt, ou importez votre liste de suivi Trakt dans Harbor.",
  "Could not reach that page.": "Impossible d’atteindre cette page.",
  "Curated packs and link import": "Packs sélectionnés et import par lien",
  "Decide whether the genres below apply to movies or to series.":
    "Choisissez si les genres ci-dessous s’appliquent aux films ou aux séries.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Les ombres profondes conservent leurs nuances, pour que les scènes sombres restent lisibles.",
  "Direct media link": "Lien média direct",
  "Directed by {names}": "Réalisé par {names}",
  Display: "Affichage",
  Donate: "Faire un don",
  "Download folder": "Dossier de téléchargement",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Téléchargé et prêt à l’emploi. Retéléchargez pour obtenir une version plus récente de l’auteur.",
  Draws: "Matchs nuls",
  Drew: "Match nul",
  Elsewhere: "Ailleurs",
  "Embedded player": "Lecteur intégré",
  "Enter a full http:// or https:// address.":
    "Saisissez une adresse complète en http:// ou https://.",
  Essentials: "Essentiel",
  Estimated: "Estimé",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Chaque modification faite sur cette page apparaît d’abord ici. Les visuels que vous choisissez ci-dessous s’affichent sur des lignes exactement comme celle-ci.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Chaque badge de format que Harbor peut afficher sur les flux. Choisissez-en un pour remplacer son visuel, le masquer ou le rétablir. Les changements s’appliquent partout où des badges apparaissent.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Toutes les images enregistrées sont supprimées. Appuyez de nouveau pour confirmer, ou patientez pour annuler.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Tout le cache est supprimé. Tout ce que vous rouvrez sera retéléchargé depuis le début.",
  "Everything else that moves": "Tout le reste qui bouge",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Tout est ramené vers le milieu, pour que rien ne vous fasse sursauter tard le soir.",
  "Export again": "Exporter à nouveau",
  "Export failed: {error}": "Échec de l’export : {error}",
  "Export log": "Journal d’export",
  "Export pack": "Exporter le pack",
  "Exporting…": "Export en cours…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Atténuez le texte s’il ressort trop sur les scènes lumineuses.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Les fichiers sont placés dans un dossier portant le nom du film ou de la série, au lieu d’être en vrac dans le dossier de téléchargement.",
  "Find a stream on a page": "Trouver un flux sur une page",
  "Find streams": "Trouver des flux",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Terminez la configuration sur la page de configuration, puis collez ici l’URL du manifeste qu’elle vous renvoie.",
  "Follow a club to pin its fixtures and results":
    "Suivez un club pour épingler ses matchs et ses résultats",
  "Frosts the still image on each unwatched episode in the list.":
    "Floute l’image fixe de chaque épisode non vu dans la liste.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "Le mode complet est actif : le journal, l’activité de vos amis et vos notes fonctionnent.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "Le mode complet se connecte avec votre mot de passe Letterboxd afin que votre journal, l’activité de vos amis et vos notes personnelles fonctionnent aussi. Le mot de passe est envoyé uniquement à Stremboxd pour obtenir un jeton, et Harbor ne le conserve jamais.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Référence complète du format de pack : docs/avatar-packs.md dans le dépôt Harbor.",
  GB: "Retard",
  GD: "Diff.",
  GP: "MJ",
  "GPU (compatibility)": "GPU (compatibilité)",
  "GPU next": "GPU next",
  Graphics: "Graphismes",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Regroupe Actualiser à côté de Retour au début de l’en-tête du sélecteur. Désactivé, il reste à l’autre extrémité, en face de Retour.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor n’héberge aucun média et n’en indexe aucun. Les sources et extensions à votre disposition sont celles que vous choisissez de configurer, et leur utilisation est soumise aux lois de votre juridiction et aux conditions des services concernés.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor est un client indépendant. Il n’est ni affilié à Stremio, ni approuvé ou parrainé par Stremio, ni par aucune société, auteur d’extension ou titulaire de marque mentionné dans cette application. Toutes les marques appartiennent à leurs propriétaires respectifs.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor est un logiciel libre et open source, publié sous licence MIT.",
  "Harbor library": "Bibliothèque Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor ouvre 4 requêtes parallèles vers speed.cloudflare.com, écarte les 1,2 premières secondes pour que le démarrage lent de TCP ne fausse pas le résultat, puis mesure jusqu’à 150 Mo ou 8 secondes de transfert stable.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor n’ouvre que l’adresse que vous collez ici et liste les médias qu’il trouve dans le code source de cette page. Il ne cherche nulle part ailleurs.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor choisit le meilleur flux trouvé et lance la lecture immédiatement.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor choisit la taille que votre connexion peut soutenir.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor place en premier les flux, pistes audio et sous-titres dans ces langues. Laissez vide pour tout accepter.",
  "Harbor reads your display and lands between the two.":
    "Harbor lit votre écran et se place entre les deux.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor adapte l’invite à la durée de l’épisode, afin qu’un épisode court ne la propose pas trop tôt. La barre montre les trois dernières minutes.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor scrobble votre lecture vers Trakt et garde votre liste de suivi synchronisée.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor affiche la liste complète des flux à chaque fois pour que vous en choisissiez un vous-même.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor essaie HTTP, HTTPS, les proxys inverses et le port par défaut du fournisseur. Les identifiants sont stockés séparément.",
  "Heads-up time": "Délai d’alerte",
  "Hide email address": "Masquer l’adresse e-mail",
  "Hide the code editors": "Masquer les éditeurs de code",
  "Hides the episode name, which often gives the twist away on its own.":
    "Masque le titre de l’épisode, qui révèle souvent à lui seul le rebondissement.",
  "Hides the synopsis text under each unwatched episode.":
    "Masque le synopsis sous chaque épisode non vu.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Maintenez Ctrl ou Cmd et faites défiler pour redimensionner l’interface de Harbor en douceur. Ce réglage ne peut pas être modifié.",
  "Home team": "Équipe à domicile",
  "How big the handle sits on the timeline while you scrub.":
    "Taille de la poignée sur la chronologie pendant le défilement.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Intensité du dégradé derrière le titre en vedette sur l’accueil. 100 % correspond à l’apparence classique.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Combien de temps avant l’heure de début Harbor vous prévient. Il analyse le guide des programmes de votre liste de lecture toutes les 30 minutes.",
  "How heavy the stroke around each letter is.": "Épaisseur du contour autour de chaque lettre.",
  "How large every poster card is drawn across Home and search.":
    "Taille de chaque carte d’affiche sur l’accueil et dans la recherche.",
  "How large subtitles are drawn on the video, at any window size.":
    "Taille des sous-titres affichés sur la vidéo, quelle que soit la taille de la fenêtre.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Temps que met une affiche à grandir et à se stabiliser lorsque le pointeur passe dessus.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Nombre d’épisodes lus automatiquement à la suite avant que Harbor ne s’arrête pour demander.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Fréquence à laquelle Harbor relit l’index de la bibliothèque de {name}. Manuel n’actualise que lorsque vous cliquez sur Synchroniser maintenant.",
  "How rounded the corners of every poster card are.":
    "Arrondi des coins de chaque carte d’affiche.",
  "How solid the panel behind the text looks over the video.":
    "Opacité du panneau derrière le texte, sur la vidéo.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Contraste de la partie mise en mémoire tampon par rapport au reste de la barre.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Correspondance des boutons dans chaque contexte. Les glyphes Xbox sont listés en premier, PlayStation en second. La disposition est fixe et ne peut pas être modifiée.",
  "How the navigation icons behave.": "Comportement des icônes de navigation.",
  "How thick the timeline sits at the bottom of the player.":
    "Épaisseur de la chronologie en bas du lecteur.",
  Hue: "Teinte",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Si un flux ou le lecteur vidéo se comporte mal, le journal en indique généralement la cause.",
  "Image address": "Adresse de l’image",
  "Import from a file": "Importer depuis un fichier",
  "Import from a link": "Importer depuis un lien",
  "Import or export a .json pack": "Importer ou exporter un pack .json",
  "Import pack (.json)": "Importer un pack (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Inclure les épisodes et saisons d’anime, même si les séries TV sont désactivées.",
  "Include film releases from every source you turned on above.":
    "Inclure les sorties de films de toutes les sources activées ci-dessus.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Inclure les premières de séries et les nouveaux épisodes. Les animes sont comptés séparément.",
  Independence: "Indépendance",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Garde les sous-titres visibles lorsque le lecteur se réduit en petite fenêtre flottante. Désactivez pour les y masquer.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd a demandé une seconde étape. Saisissez le code à six chiffres, puis reconnectez-vous.",
  "Licence texts": "Textes des licences",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Cette app inclut des logiciels GPL ; elle est donc distribuée sous la licence GNU GPL, version 3 ou ultérieure, sans garantie. Le code propre à Harbor est sous licence MIT.",
  "Source code for this version": "Code source de cette version",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Remonte les sous-titres au-dessus d’une bande noire ou d’un logo incrusté.",
  "Live TV, {scope}, {minutes} min lead": "TV en direct, {scope}, {minutes} min d’avance",
  "Loaders, boats, and the bits between screens.":
    "Indicateurs de chargement, bateaux et tout ce qui se trouve entre les écrans.",
  "Look any of them up before you give, or find a cause of your own.":
    "Renseignez-vous sur chacune avant de donner, ou trouvez une cause qui vous est propre.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Graves renforcés, pour donner du corps sur les haut-parleurs qui en manquent.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Graves atténués, plus doux pour les petits haut-parleurs et pour les voisins.",
  "Manage this rule": "Gérer cette règle",
  "Match preview": "Aperçu du match",
  "Match report": "Compte rendu du match",
  "Measure this connection": "Mesurer cette connexion",
  Meetings: "Réunions",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Médiums renforcés, pour que les dialogues passent devant la musique et les effets.",
  NR: "SR",
  NRR: "NRR",
  "Name of the badge": "Nom du badge",
  "Name or pattern": "Nom ou motif",
  "Narrow the list below by rule name or by the pattern text.":
    "Filtrez la liste ci-dessous par nom de règle ou par texte du motif.",
  "Navigation animations": "Animations de navigation",
  "Needs an API-Sports key. The free plan covers it.":
    "Nécessite une clé API-Sports. L’offre gratuite suffit.",
  "Next match": "Prochain match",
  "No fixtures on this day.": "Aucun match ce jour-là.",
  "No fixtures scheduled": "Aucun match programmé",
  "No number": "Aucun numéro",
  "No playable media was found in that page's source.":
    "Aucun média lisible n’a été trouvé dans le code source de cette page.",
  "No prompt. The episode plays out and stops.": "Aucune invite. L’épisode se termine et s’arrête.",
  "No shaping. The track plays exactly as it was mixed.":
    "Aucun traitement. La piste est lue exactement comme elle a été mixée.",
  "No subtitle addons installed yet.": "Aucune extension de sous-titres installée pour le moment.",
  "No teams available for these competitions yet.":
    "Aucune équipe disponible pour ces compétitions pour le moment.",
  "No teams match that search.": "Aucune équipe ne correspond à cette recherche.",
  "None of the images in that pack could be loaded.":
    "Aucune des images de ce pack n’a pu être chargée.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Aucune pour le moment. Cela ouvre Sources de streaming, où les extensions de sous-titres s’installent.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Pas encore vérifié sur macOS. Nécessite le moteur de rendu gpu-next, fiable sous Windows.",
  "Nothing in this title to badge.": "Rien à badger dans ce titre.",
  OTL: "DAP",
  "Off the row": "Hors de la rangée",
  "On the pad, hold {button} to stop.": "Sur la manette, maintenez {button} pour arrêter.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Seule la carte s’élargit. Le texte garde la même taille : des cartes plus grandes donnent donc de plus grands visuels, en moins grand nombre à l’écran.",
  "Opens Stremio's donation page in your browser.":
    "Ouvre la page de dons de Stremio dans votre navigateur.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Ouvre stremboxd.com, le pont communautaire qui lit Letterboxd pour le compte de Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Ouvre trois éditeurs pour le CSS, le JavaScript et une surcouche HTML. Les modifications s’appliquent à mesure que vous tapez.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Facultatif. Pointez vers un fichier png, webp ou svg pour afficher une image à la place d’un badge de texte.",
  P: "J",
  PCT: "% V",
  PD: "Diff.",
  PTS: "Pts",
  "Page metadata": "Métadonnées de la page",
  "Page source": "Source de la page",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Collez un lien vers un fichier png, webp ou svg. Harbor l’utilisera pour ce badge partout où les flux affichent des puces de format.",
  "Paste from clipboard": "Coller depuis le presse-papiers",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Collez l’adresse de n’importe quelle liste Letterboxd publique pour l’ajouter comme rangée à part.",
  "Paste the page address": "Collez l’adresse de la page",
  "Pattern to match": "Motif à rechercher",
  "Peek at a title on hover": "Aperçu d’un titre au survol",
  "Pick a badges.json that is already saved on this computer.":
    "Choisissez un fichier badges.json déjà enregistré sur cet ordinateur.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Choisissez-en autant que vous voulez. Sans sélection, tous les genres comptent.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Choisissez le plafond que votre connexion peut soutenir. Les flux qui exigent davantage sont classés plus bas, afin que Harbor cesse de vous proposer des fichiers que vous ne pouvez pas lire.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Choisissez les clubs que vous suivez : leur prochain match et leur dernier résultat restent épinglés ici.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Choisissez les pays d’origine que vous suivez. Sans sélection, tous les pays comptent.",
  "Pick the services you care about. With none picked, every service counts.":
    "Choisissez les services qui vous intéressent. Sans sélection, tous les services comptent.",
  "Pick which corner of the poster the bookmark sits in.":
    "Choisissez dans quel coin de l’affiche se trouve le marque-page.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Choisissez les langues que Harbor cherche en premier, et celles de repli.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Choisissez qui cette règle surveille. Sans sélection, toutes les personnes que vous suivez comptent.",
  Picked: "Choisi",
  "Pin this competition": "Épingler cette compétition",
  "Play opens the stream list so you pick the release yourself.":
    "Lecture ouvre la liste des flux pour que vous choisissiez vous-même la version.",
  "Play starts the best-ranked stream straight away.":
    "Lecture lance immédiatement le flux le mieux classé.",
  "Player config": "Configuration du lecteur",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Indiquez à Harbor un lien de pack hébergé, importez vos propres images ou un fichier .zip. Harbor enregistre le lien : les visuels restent donc chez leur auteur.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Envoie l’alerte sur le canal Discord configuré dans l’onglet Destinations.",
  "Prefer these sources": "Privilégier ces sources",
  "Previous match": "Match précédent",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "Le mode public lit votre compte avec votre seul nom d’utilisateur. Vous obtenez votre liste de suivi, les films aimés, les populaires de la semaine et le Top 250, sans mot de passe.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Importe dans Harbor tous les titres de votre liste de suivi Trakt. Ce qui est déjà enregistré reste intact.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Ajoute à la rangée ce que vous avez commencé sur Simkl, avec le logo Simkl. Nécessite un compte Simkl connecté.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Ajoute à la rangée ce que vous avez commencé sur Trakt, avec le logo Trakt. Nécessite un compte Trakt connecté.",
  "Puts a small bookmark on posters you have already saved.":
    "Place un petit marque-page sur les affiches que vous avez déjà enregistrées.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Affiche le décalage actuel à l’écran pendant que vous ajustez le minutage des sous-titres avec Z ou X, pour voir de combien vous les avez décalés.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Affiche la note que vous avez donnée à un film dans le coin de son affiche, partout où Letterboxd en a une pour vous.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Lisez le code source, signalez un problème, ou forkez-le et envoyez un correctif.",
  "Reading your environment details…": "Lecture des détails de votre environnement…",
  "Reading {host}...": "Lecture de {host}...",
  "Recommended: sign in with Plex": "Recommandé : se connecter avec Plex",
  Red: "Rouge",
  "Red cards": "Cartons rouges",
  "Refresh every": "Actualiser toutes les",
  "Refresh this library": "Actualiser cette bibliothèque",
  "Relay update available": "Mise à jour du relais disponible",
  "Remove from your teams": "Retirer de vos équipes",
  Renderer: "Moteur de rendu",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Affiche mpv dans Harbor pour que la lecture s’y déroule. Désactivez pour l’ouvrir dans une fenêtre séparée.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Affiche les sous-titres en gras. Désactivez pour utiliser la graisse normale de votre police.",
  "Reset size": "Réinitialiser la taille",
  "Resolved from {host}": "Résolu depuis {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Laissez le curseur sur une affiche pour voir la note, l’histoire et les actions rapides sans l’ouvrir. Désactivé par défaut.",
  Role: "Rôle",
  "Rule is active": "La règle est active",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Les jeux de règles apportent un ensemble complet de badges avec leur propre correspondance. Les remplacements de visuels ne changent que les images des badges intégrés de Harbor. Tout ce qui est partagé sous forme de lien badges.json s’importe aussi ici.",
  "Run your own relay": "Héberger votre propre relais",
  "Running version {version} of the Watch Together protocol.":
    "Version {version} du protocole Watch Together en cours d’exécution.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Version {version} en cours d’exécution. Le relais public de Harbor se met à jour tout seul, vous n’avez donc rien à faire.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Version {version} en cours d’exécution. Redéployez pour obtenir les derniers correctifs de Watch Together. La bannière de l’app disparaît dès que la nouvelle version est en ligne.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Lance un court test de téléchargement vers Cloudflare et affiche le résultat ici, pour que vous choisissiez un plafond adapté à votre vraie connexion.",
  "SUBDL API key": "Clé API SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL ne renvoie rien tant qu’une clé n’est pas enregistrée ici.",
  "Saturation and brightness": "Saturation et luminosité",
  "Save as SVG": "Enregistrer en SVG",
  "Save the rule": "Enregistrer la règle",
  "Search channels": "Rechercher des chaînes",
  "Search rules": "Rechercher des règles",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "La recherche fonctionne sans clé. En ajouter une permet à Harbor de caler seul les sous-titres sur l’audio.",
  "See which fixes are already in review before you start on one.":
    "Voyez quels correctifs sont déjà en cours de relecture avant de vous lancer dans l’un d’eux.",
  "Seek dot": "Point de recherche",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Envoie vers Trakt tous les titres de votre liste de suivi Harbor. Peut être relancé sans risque : Trakt ignore ce qu’il a déjà.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Envoie l’alerte via le bot Telegram configuré dans l’onglet Destinations.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Envoyé une seule fois à Stremboxd pour obtenir un jeton de connexion. Harbor ne le conserve jamais.",
  "Set as home team": "Définir comme équipe à domicile",
  "Shader files": "Fichiers de shaders",
  "Shadow strength": "Intensité de l’ombre",
  "Shots on target": "Tirs cadrés",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Affiche une rangée des animes de votre liste à voir sur Simkl.",
  "Show a row of the anime you are part way through.":
    "Affiche une rangée des animes que vous avez commencés.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Affiche une rangée des films de votre liste à voir sur Simkl.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Affiche une rangée des séries de votre liste à voir sur Simkl.",
  "Show a row of the shows you are part way through.":
    "Affiche une rangée des séries que vous avez commencées.",
  "Show email address": "Afficher l’adresse e-mail",
  "Show the code editors": "Afficher les éditeurs de code",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Affiche un remplissage plus clair pour la quantité mise en mémoire tampon ou téléchargée à l’avance. Il disparaît dès qu’un flux est entièrement en cache (point vert).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Les icônes de la barre latérale jouent une courte animation au survol. Désactivez cette option pour les garder statiques.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Connectez-vous pour synchroniser votre bibliothèque, vos extensions et votre historique de visionnage avec Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Connectez-vous en mode complet pour utiliser ce catalogue.",
  "Sign out of Stremio": "Se déconnecter de Stremio",
  "Signed in": "Connecté",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Connecté en tant que {email}. Votre bibliothèque, vos extensions et votre historique de visionnage sont synchronisés avec Stremio.",
  "Signed in. Enter your server address below.":
    "Connecté. Saisissez ci-dessous l’adresse de votre serveur.",
  Daily: "Quotidien",
  Minutes: "Minutes",
  Hours: "Heures",
  Days: "Jours",
  Weeks: "Semaines",
  "Refresh interval": "Intervalle d’actualisation",
  "Refresh unit": "Unité d’actualisation",
  "No collections on these servers.": "Aucune collection sur ces serveurs.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Se connecte à Letterboxd et débloque votre journal, l’activité de vos amis et vos notes.",
  "Simkl progress": "Progression Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Les rangées Simkl sont désactivées : aucune des rangées ci-dessous n’apparaît encore sur l’accueil.",
  "Simple color mode": "Mode couleur simple",
  "Space in use": "Espace utilisé",
  Starter: "Titulaire",
  "Starting soon": "Bientôt",
  "Still watching check-in": "Vérification « Toujours là ? »",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Arrête la synchronisation sur cet appareil. Votre bibliothèque reste en sécurité dans votre compte Stremio.",
  "Streaming catalogs need a TMDB key": "Les catalogues de streaming nécessitent une clé TMDB",
  "Structured data": "Données structurées",
  "Subsource API key": "Clé API Subsource",
  "Subsource returns nothing until a key is saved here.":
    "Subsource ne renvoie rien tant qu’une clé n’est pas enregistrée ici.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Remplacez la poignée par un autocollant, un chat, ce que vous voulez.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Bascule toutes les règles actuellement affichées. Avec une recherche active, seules les correspondances sont touchées.",
  "Switch relay": "Changer de relais",
  T: "N",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb et RPDB fournissent les affiches, les visuels et les notes. Ajouter vos propres clés gratuites rend le chargement des visuels plus rapide et plus complet.",
  "Test a stream title": "Tester un titre de flux",
  "That pack could not be imported.": "Ce pack n’a pas pu être importé.",
  "That page answered {status} and sent nothing back.":
    "Cette page a répondu {status} et n’a rien renvoyé.",
  "That page answered {status}, so there was nothing to read.":
    "Cette page a répondu {status} : il n’y avait rien à lire.",
  "That page sent back no readable content.": "Cette page n’a renvoyé aucun contenu lisible.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "« Le Dernier Rempart » a diffusé son dernier épisode : il disparaît donc de la rangée et revient dès qu’un nouveau paraît.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "« Le Dernier Rempart » reste dans la rangée avec un compte à rebours ambre jusqu’au prochain épisode.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "La pastille Épisode suivant apparaît {lead} avant la fin. La barre montre les trois dernières minutes.",
  "The account identifier Stremio uses for your library and addon collection.":
    "L’identifiant de compte que Stremio utilise pour votre bibliothèque et votre collection d’extensions.",
  "The address of the streaming server, including its port.":
    "L’adresse du serveur de streaming, port compris.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "La barre va jusqu’à {pct} pour cent. Tout ce qui dépasse le repère est du boost.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "L’interface dessinée par abiyyu pour le lecteur : commandes, sous-titres, shaders et le reste.",
  "The color of the panel behind the text.": "La couleur du panneau derrière le texte.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Les tons les plus sombres s’aplatissent ensemble, comme le fait réellement un écran LCD.",
  "The fill color of the subtitle letters themselves.":
    "La couleur de remplissage des lettres des sous-titres elles-mêmes.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "La partie remplie de la chronologie. Par défaut, elle suit la couleur d’accent de Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Le texte complet de chaque licence couvrant les logiciels distribués avec Harbor. Sélectionnez une entrée pour en enregistrer une copie.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "L’identifiant dans l’adresse de votre profil, letterboxd.com/votre-nom.",
  "The principal open source components Harbor is built from.":
    "Les principaux composants open source à partir desquels Harbor est construit.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "La version que Harbor surveille. Tout le reste sur cette page l’affine.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "L’ombre garantit la lisibilité du titre et des boutons. Si vous la réduisez trop, le texte entre en conflit avec le visuel.",
  "The sidebar set. Click any one to save the SVG.":
    "L’ensemble d’icônes de la barre latérale. Cliquez sur l’une d’elles pour enregistrer le SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "Le petit affichage à l’écran qui apparaît lorsque vous ajustez le minutage des sous-titres avec Z et X pendant la lecture. La synchronisation automatique se trouve dans l’onglet Synchronisation.",
  "The stroke or halo drawn behind the letters.":
    "Le contour ou le halo dessiné derrière les lettres.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Le texte que Harbor affiche sur le badge, par exemple REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Cette police n’est pas disponible pour les sous-titres stylisés (ASS). Réimportez-la en fichier TTF ou OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "La police dans laquelle les sous-titres sont affichés. Ajoutez votre propre fichier TTF, OTF ou WOFF si aucune ne convient.",
  "The volume bar stops at 100 percent. No boost is available.":
    "La barre de volume s’arrête à 100 pour cent. Aucun boost n’est disponible.",
  "Then notify": "Puis notifier",
  "These organisations provide their services to Harbor at no cost.":
    "Ces organisations fournissent gratuitement leurs services à Harbor.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Ces rangées sont activées mais masquées sur votre page d’accueil. Choisissez Afficher pour en rétablir une.",
  "This badge is hidden everywhere streams show format chips.":
    "Ce badge est masqué partout où les flux affichent des puces de format.",
  "This badge uses art you picked instead of Harbor's default.":
    "Ce badge utilise un visuel que vous avez choisi à la place de celui par défaut de Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Cette action est irréversible. Vous devriez déployer un nouveau relais.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Cela supprime ces entrées de votre bibliothèque. Les relire les rajoute.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Répétez votre propre visuel sur la chronologie au lieu d’un remplissage uni.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Titres que vous avez commencés dans vos téléchargements locaux, même hors ligne.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Progression Trakt",
  Trigger: "Déclencheur",
  "Turn on AniList comments first.": "Activez d’abord les commentaires AniList.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Désactivez cette option pour conserver la règle sans qu’elle envoie quoi que ce soit pour l’instant.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Activée, Harbor ne surveille que les chaînes de TV en direct que vous avez mises en favori. Désactivée, ce sont toutes les chaînes de vos listes de lecture.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "L’activer ajoute vos catalogues Letterboxd à la page d’accueil et un panneau Letterboxd à chaque page de film.",
  "Type any release name here to see what Harbor would badge it with.":
    "Saisissez ici un nom de version pour voir quel badge Harbor lui attribuerait.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Indisponible tant que Reprendre la lecture reste privé pour chaque profil, car la progression Simkl est partagée entre tous les profils de ce compte.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Indisponible tant que Reprendre la lecture reste privé pour chaque profil, car la progression Trakt est partagée entre tous les profils de ce compte.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Indisponible tant que Reprendre la lecture reste privé pour chaque profil.",
  "Unpin this competition": "Désépingler cette compétition",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Jusqu’à 3840 × 2160 lorsque la source le propose. Le démarrage prend un instant de plus.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Les imports restent sur cet ordinateur. Gardez le fichier sous 250 Ko.",
  "Use for this fixture": "Utiliser pour ce match",
  "Using these": "Utilisées",
  "Video element": "Élément vidéo",
  "Warming up…": "Préparation…",
  "What the sidebar icons do when you land on them.":
    "Ce que font les icônes de la barre latérale quand vous les survolez.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Le nom de cette règle dans votre liste. Laissez vide et Harbor la nommera d’après le déclencheur.",
  "Where Play looks first": "Où Lecture cherche en premier",
  "Where a subtitle line sits across the width of the video.":
    "Où se place une ligne de sous-titre sur la largeur de la vidéo.",
  "Where badges come from": "D’où viennent les badges",
  "Yellow cards": "Cartons jaunes",
  "You have not added any favourites yet": "Vous n’avez encore ajouté aucun favori",
  "Your AniList account": "Votre compte AniList",
  "Your Trakt account": "Votre compte Trakt",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "La progression de votre propre compte Harbor. La source principale pour presque tout le monde.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Vos préférences, l’état de la mise en page et de petits caches de recherche. Vider les caches réduit cette taille.",
  at: "chez",
  icons: "icônes",
  "in 4d 6h": "dans 4 j 6 h",
  "in {d}d": "dans {d} j",
  "in {d}d {h}h": "dans {d} j {h} h",
  "in {h}h": "dans {h} h",
  "in {h}h {m}m": "dans {h} h {m} min",
  "in {m}m": "dans {m} min",
  "in {n}m": "dans {n} min",
  "in {n}s": "dans {n} s",
  "nowhere yet": "nulle part pour l’instant",
  "{count} installed. Their results are merged in with everything else.":
    "{count} installées. Leurs résultats sont fusionnés avec tout le reste.",
  "{count} installed. Their results are merged in with everything else.#one":
    "{count} installée. Ses résultats sont fusionnés avec tout le reste.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} sur {n} activées",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} badges utilisent un visuel que vous avez choisi à la place de celui par défaut de Harbor.",
  "{n} badges use art you picked instead of Harbor's default.#one":
    "{n} badge utilise un visuel que vous avez choisi à la place de celui par défaut de Harbor.",
  "{n} badges, by {name}": "{n} badges, par {name}",
  "{n} badges, by {name}#one": "{n} badge, par {name}",
  "{n} films.": "{n} films.",
  "{n} films.#one": "{n} film.",
  "{n} followed": "{n} suivies",
  "{n} followed#one": "{n} suivie",
  "{n} found": "{n} trouvés",
  "{n} found#one": "{n} trouvé",
  "{n} images in that pack could not be loaded.":
    "{n} images de ce pack n’ont pas pu être chargées.",
  "{n} images in that pack could not be loaded.#one":
    "{n} image de ce pack n’a pas pu être chargée.",
  "{n} seconds": "{n} secondes",
  "{n} seconds#one": "{n} seconde",
  "{n}x card width": "{n}x la largeur de la carte",
  "{trigger}. Sends to {channels}.": "{trigger}. Envoie vers {channels}.",
  "Player controls in Big Picture": "Commandes du lecteur dans Big Picture",
  Desktop: "Ordinateur",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Télécharge tout le torrent dans le cache de flux de Harbor en arrière-plan pendant la lecture, même en pause, afin que les gros remux soient préchargés. P2P uniquement : les flux debrid et autres flux HTTPS restent en mémoire et ne sont jamais écrits sur le disque. Utilise plus d’espace disque et de bande passante ; vidé lorsque vous changez ou fermez.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Dimensionne le cache selon la mémoire de cet ordinateur : environ 1/16 de la RAM, entre 256 Mo et 1 Go, répartis à 75 % en avant et 25 % en arrière. Recommandé pour la plupart des connexions.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Mémoire maximale utilisée pour la vidéo mise en mémoire tampon, en avant et en arrière.",
  "Capped to {size} to protect memory.": "Limité à {size} pour protéger la mémoire.",
  "Sign out of Nuvio": "Se déconnecter de Nuvio",
  "Sign in to Nuvio": "Se connecter à Nuvio",
  "Sign in to Nuvio to open your profile.": "Connectez-vous à Nuvio pour ouvrir votre profil.",
  "Paused on PublicMetaDB": "En pause sur PublicMetaDB",
  "Airing soon": "Bientôt à l’antenne",
  "in {days}d {hours}h": "dans {days} j {hours} h",
  "in {hours}h {minutes}m": "dans {hours} h {minutes} min",
  "in {minutes}m": "dans {minutes} min",
  "Browse by Country": "Parcourir par pays",
  "The canon": "Le canon",
  "Layout Style": "Style de mise en page",
  "In {n} days": "Dans {n} jours",
  "In {d}d {h}h {m}m": "Dans {d} j {h} h {m} min",
  "In {h}h {m}m": "Dans {h} h {m} min",
  "In {n} min": "Dans {n} min",
  "My Groups": "Mes groupes",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Autorisez Harbor dans votre navigateur, puis revenez ici. Si Harbor ne s’ouvre pas automatiquement, utilisez Ouvrir Harbor sur la page de confirmation ou collez le code ci-dessous.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "En attente du navigateur...",
  "Sign in with Nuvio": "Se connecter avec Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Ouvre nuvio.tv/link dans votre navigateur. Saisissez le code ou approuvez en ligne.",
  "Show chapter marks on seekbar": "Afficher les repères de chapitres sur la barre de lecture",
  "Remove profile PIN": "Supprimer le code PIN du profil",
  "Confirm your current PIN to remove protection.":
    "Confirmez votre code PIN actuel pour retirer la protection.",
  "Enter PIN to delete": "Saisissez le code PIN pour supprimer",
  "Nuvio account": "Compte Nuvio",
  "Use primary addons": "Utiliser les extensions du profil principal",
  "Inherit installed addons and providers configured by the primary profile.":
    "Reprend les extensions installées et les fournisseurs configurés par le profil principal.",
  "Use separate addons": "Utiliser des extensions distinctes",
  "Install and configure independent addons and providers for this profile.":
    "Installez et configurez des extensions et des fournisseurs indépendants pour ce profil.",
  "Pick a 4-digit PIN to lock this profile.":
    "Choisissez un code PIN à 4 chiffres pour verrouiller ce profil.",
  "Enter the 4-digit PIN to edit this profile.":
    "Saisissez le code PIN à 4 chiffres pour modifier ce profil.",
  "Set up Live TV to watch these events.":
    "Configurez la TV en direct pour regarder ces événements.",
  "mpv could not start": "Impossible de démarrer mpv",
  "Playing in your mpv": "Lecture dans votre mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor garde votre progression synchronisée pendant la lecture. Fermez mpv pour revenir ici.",
  "Bringing your Nuvio library?": "Vous venez avec votre bibliothèque Nuvio ?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Connectez Nuvio pour synchroniser vos profils, votre liste de suivi et vos extensions.",
  "Open Nuvio settings": "Ouvrir les réglages de Nuvio",
  "Backdrop mosaic": "Mosaïque d’arrière-plan",
  "Backdrop zoom": "Zoom d’arrière-plan",
  "Snapshot {date}": "Instantané du {date}",
  "Inducted {year}": "Intronisé en {year}",
  Credits: "Crédits",
  "Essay by {name}": "Essai de {name}",
  "Essay from the Library": "Essai de la Library of Congress",
  "Showing {shown} of {total} from the last snapshot.":
    "Affichage de {shown} sur {total} depuis le dernier instantané.",
  "Spine {n}": "Spine {n}",
  "Film Registry": "Film Registry",
  "One other screen version": "Une autre version à l’écran",
  "{n} other screen versions": "{n} autres versions à l’écran",
  Television: "Télévision",
  Private: "Privé",
  "Remove {title} from {list} on PMDB": "Retirer {title} de {list} sur PMDB",
  "Add {title} to {list} on PMDB": "Ajouter {title} à {list} sur PMDB",
  "In PMDB": "Dans PMDB",
  "Add to PMDB": "Ajouter à PMDB",
  "No Season": "Aucune saison",
  "One episode · Apple Podcasts": "Un épisode · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} épisodes · Apple Podcasts",
  "Based on": "Basé sur",
  Soundtrack: "Bande originale",
  "Discussed on": "Évoqué sur",
  "Cinema release": "Sortie en salles",
  "Digital release": "Sortie numérique",
  "Remove from {list} on PMDB": "Retirer de {list} sur PMDB",
  "Add to {list} on PMDB": "Ajouter à {list} sur PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Numérique",
  "Shot on": "Tourné avec",
  Camera: "Caméra",
  Cameras: "Caméras",
  Lens: "Objectif",
  Lenses: "Objectifs",
  "Film stock": "Pellicule",
  Finish: "Finition",
  "Shares crew with 1 other film": "Partage son équipe avec 1 autre film",
  "Shares crew with {n} other films": "Partage son équipe avec {n} autres films",
  "Shares crew with": "Partage son équipe avec",
  "Three or more of the same crew": "Trois membres ou plus de la même équipe",
  "Same source": "Même source",
  "Shares {n} crew": "Partage {n} membres d’équipe",
  "Shares {n} crew#one": "Partage {n} membre d’équipe",
  "Synced to Nuvio Cloud": "Synchronisé avec Nuvio Cloud",
  Setting: "Décor",
  Period: "Époque",
  "The series that carried {name} beyond its own borders":
    "Les séries qui ont porté {name} au-delà de ses frontières",
  "The films that carried {name} beyond its own borders":
    "Les films qui ont porté {name} au-delà de ses frontières",
  "1 title from {name}": "1 titre de {name}",
  "{n} titles from {name}": "{n} titres de {name}",
  "The country's biggest names, ranked across their whole careers":
    "Les plus grands noms du pays, classés sur l’ensemble de leur carrière",
  "The directors from {name}, ranked across their whole careers":
    "Les réalisateurs de {name}, classés sur l’ensemble de leur carrière",
  "Top ten films of {year}": "Les dix meilleurs films de {year}",
  "Classic layout": "Disposition classique",
  "Grid layout": "Disposition en grille",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Connectez-vous à votre compte Nuvio pour synchroniser Reprendre la lecture et l’historique de visionnage.",
  "Back to My Groups": "Retour à Mes groupes",
  "Edit group": "Modifier le groupe",
  "Add to Home": "Ajouter à l’accueil",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Supprimer ce groupe ? Les listes d’origine sur MDBList et Trakt ne seront pas modifiées.",
  "Enter an MDBList or Trakt list URL.": "Saisissez l’URL d’une liste MDBList ou Trakt.",
  "This list is already in this group.": "Cette liste est déjà dans ce groupe.",
  "MDBList or Trakt list URL": "URL d’une liste MDBList ou Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Ajoutez une liste MDBList ou Trakt pour commencer à remplir ce groupe.",
  "Edit list": "Modifier la liste",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Choisissez une image PNG, JPEG ou WebP de moins de 10 Mo.",
  "Could not read this image.": "Impossible de lire cette image.",
  "This image is too large. Choose a smaller image.":
    "Cette image est trop volumineuse. Choisissez une image plus petite.",
  "New group": "Nouveau groupe",
  "Use an HTTPS image URL or upload an image.":
    "Utilisez l’URL d’une image HTTPS ou importez une image.",
  "Group name": "Nom du groupe",
  "Group artwork": "Visuel du groupe",
  "Group artwork preview": "Aperçu du visuel du groupe",
  "Leave the image empty to use the Harbor logo.":
    "Laissez l’image vide pour utiliser le logo Harbor.",
  "Could not load this list.": "Impossible de charger cette liste.",
  "Back to group": "Retour au groupe",
  "This list is empty.": "Cette liste est vide.",
  "Added 1 new title from your folders": "1 nouveau titre ajouté depuis vos dossiers",
  "Added {n} new titles from your folders": "{n} nouveaux titres ajoutés depuis vos dossiers",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Créez un groupe, choisissez son visuel et organisez-y des listes MDBList et Trakt.",
  "{n} lists": "{n} listes",
  "{n} lists#one": "{n} liste",
  "Unavailable list": "Liste indisponible",
  "PublicMetaDB list": "Liste PublicMetaDB",
  "Default list": "Liste par défaut",
  "Set as default": "Définir par défaut",
  "Refresh PublicMetaDB lists": "Actualiser les listes PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Votre liste PublicMetaDB par défaut est indisponible. Sélectionnez une liste et définissez-la par défaut.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "« Ajouter à PMDB » enregistre dans votre liste par défaut. Parcourir une autre liste ne la modifie pas.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Votre premier « Ajouter à PMDB » créera une liste de suivi privée.",
  "This PublicMetaDB list is empty.": "Cette liste PublicMetaDB est vide.",
  "{n} in your Nuvio library": "{n} dans votre bibliothèque Nuvio",
  "Release to place": "Relâchez pour déposer",
  "Born today": "Nés aujourd’hui",
  "Seen all {total} films": "Les {total} films vus",
  "Seen {n} of {total} films": "{n} films vus sur {total}",
  Editing: "Montage",
  "Production Design": "Direction artistique",
  "Costume Design": "Costumes",
  "Searching streams": "Recherche de flux",
  "Sources unavailable": "Sources indisponibles",
  "The service refused the request, so there was nothing for the plugin to return.":
    "Le service a refusé la requête : le plugin n’avait donc rien à renvoyer.",
  "No synopsis yet.": "Pas encore de synopsis.",
  "Return to playback": "Retour à la lecture",
  "You just finished": "Vous venez de terminer",
  "Closing in {n}s": "Fermeture dans {n} s",
  "Arrange the plugin tab": "Organiser l’onglet des plugins",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Cela organise la page Tous les plugins. Un plugin seul liste toujours ses propres rangées telles qu’il les signale.",
  "No plugin has any rows to arrange.": "Aucun plugin n’a de rangées à organiser.",
  "All plugins": "Tous les plugins",
  "Filter plugins...": "Filtrer les plugins...",
  "Results for {q}": "Résultats pour {q}",
  "Search the plugins for a title": "Rechercher un titre dans les plugins",
  "No plugin has anything for that title.": "Aucun plugin n’a quoi que ce soit pour ce titre.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Toutes les rangées sont masquées. Utilisez Organiser pour en rétablir une.",
  "No plugin catalogs yet": "Aucun catalogue de plugin pour le moment",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Installez un plugin qui propose ses propres rangées et elles apparaîtront ici sous forme de rangées d’affiches.",
  "Manage plugins": "Gérer les plugins",
  Anyone: "Tout le monde",
  Selected: "Sélectionné",
  "Account Provider": "Fournisseur de compte",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Choisissez le service de streaming qui alimente votre identité active, vos profils, votre progression de lecture et vos extensions.",
  "Connected as {email}": "Connecté en tant que {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Utilise le backend cloud de Stremio. Votre bibliothèque, vos extensions de streaming installées et l’historique de visionnage officiel restent synchronisés avec votre compte Stremio.",
  "Single cloud account": "Compte cloud unique",
  "Stremio Addon Protocol": "Protocole d’extensions Stremio",
  "Harbor local profiles": "Profils locaux Harbor",
  "Connect Stremio": "Connecter Stremio",
  "Select Stremio": "Sélectionner Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Utilise le backend cloud de Nuvio. Synchronisez jusqu’à 6 profils cloud, des verrous PIN côté serveur, Reprendre la lecture par profil et les extensions héritées du profil principal.",
  "6 cloud profiles": "6 profils cloud",
  "Cloud PIN protection": "Protection PIN dans le cloud",
  "Isolated continue watching": "Reprendre la lecture isolé",
  "Connect Nuvio": "Connecter Nuvio",
  "Select Nuvio": "Sélectionner Nuvio",
  "How Account Provider works:": "Fonctionnement du fournisseur de compte :",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Sélectionner un fournisseur déplace vos profils, votre historique de visionnage et vos extensions vers l’écosystème de ce fournisseur. Les deux comptes restent connectés : vous pouvez passer de l’un à l’autre à tout moment sans perdre de données.",
  "Profile name is synced directly with your Nuvio account.":
    "Le nom du profil est synchronisé directement avec votre compte Nuvio.",
  "Reset to Nuvio avatar": "Revenir à l’avatar Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Connectez-vous ou associez-vous via nuvio.tv/link pour synchroniser profils, liste de suivi et extensions.",
  "Connected to Nuvio": "Connecté à Nuvio",
  "Nuvio Account ID": "ID du compte Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Identifiant unique de votre compte cloud Nuvio.",
  "Stops syncing with your Nuvio account on this device.":
    "Arrête la synchronisation avec votre compte Nuvio sur cet appareil.",
  "Sync with Nuvio Profile": "Synchroniser avec un profil Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Associez ce profil Harbor ({name}) à un emplacement de profil cloud Nuvio précis. La progression de lecture et Reprendre la lecture restent isolées à ce profil.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio prend en charge jusqu’à 6 profils cloud avec Reprendre la lecture isolé, extensions synchronisées et verrous PIN.",
  "Connect Nuvio account": "Connecter un compte Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Choisissez un profil pour basculer. Vous pouvez modifier les informations et réglages de votre propre profil.",
  "Sync profiles now": "Synchroniser les profils maintenant",
  "Syncing...": "Synchronisation...",
  "Nuvio collection": "Collection Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Connectez d’abord votre compte Nuvio. Vos extensions installées y sont synchronisées.",
  "Pulled from your Nuvio account.": "Récupéré depuis votre compte Nuvio.",
  "Addon collection mode": "Mode de collection d’extensions",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Choisissez si Nuvio fonctionne avec ses propres extensions isolées ou fusionne avec votre bibliothèque Stremio.",
  "Maintain separate addons": "Garder des extensions séparées",
  Isolated: "Isolé",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Conserve une liste d’extensions indépendante pour Nuvio. Les extensions Stremio restent séparées et n’apparaîtront ni dans les pages Nuvio ni dans les sources de streaming de la lecture.",
  "Display combined addons": "Afficher les extensions combinées",
  "With tags": "Avec étiquettes",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Affiche ensemble les extensions Nuvio et Stremio dans votre bibliothèque, avec les étiquettes d’origine [Nuvio] et [Stremio] dans le gestionnaire d’extensions et les sources de streaming.",
  "Privileges for secondary profiles": "Privilèges des profils secondaires",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Par défaut, les profils secondaires ne peuvent personnaliser que leur propre profil et leurs préférences. Vous pouvez leur accorder l’autorisation d’effectuer les actions d’administration ci-dessous.",
  "Allow adding new profiles": "Autoriser l’ajout de nouveaux profils",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Affiche le bouton « + Ajouter un profil » dans les réglages et dans « Qui regarde ? » pour les profils secondaires.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Ce fichier se trouve dans OneDrive. Si « Fichiers à la demande » est activé, le fichier n’est qu’un espace réservé dans le cloud tant qu’il n’est pas téléchargé. Faites Ctrl-clic dessus dans le Finder et choisissez",
  "Allow configuring the profile prompt": "Autoriser la configuration de l’invite de profil",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Permet aux profils secondaires de modifier le moment où Harbor demande qui regarde et si le son du profil est joué.",
  "Allow switching account provider": "Autoriser le changement de fournisseur de compte",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Permet aux profils secondaires d’accéder à l’onglet Fournisseur de compte et de basculer entre les modes Stremio et Nuvio.",
  "Allow managing Harbor account": "Autoriser la gestion du compte Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Permet aux profils secondaires d’accéder à l’onglet Compte Harbor pour consulter l’état de la synchronisation et gérer les identifiants cloud.",
  "Allow managing Stremio & Nuvio account": "Autoriser la gestion des comptes Stremio et Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Permet aux profils secondaires d’accéder à l’onglet du compte Stremio ou Nuvio pour consulter les identifiants, la correspondance des profils, les liens d’installation et les extensions synchronisées.",
  "Allow signing out of Stremio & Nuvio from menu":
    "Autoriser la déconnexion de Stremio et Nuvio depuis le menu",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Permet aux profils secondaires de déconnecter le compte Stremio ou Nuvio principal depuis le menu déroulant du profil en haut à droite.",
  "Account provider": "Fournisseur de compte",
  "Accessible for primary profile": "Accessible au profil principal",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Les réglages du fournisseur de compte permettent de basculer entre Stremio et Nuvio. Cette action est réservée au profil principal.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "La gestion du compte cloud principal de Harbor est réservée au profil principal.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Les identifiants du compte Nuvio, la correspondance des emplacements de profil et les extensions cloud sont réservés au profil principal.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Les identifiants du compte Stremio, les liens d’installation et les extensions synchronisées sont réservés au profil principal.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Pour accéder aux réglages d’administration du compte, passez au profil principal ou demandez-lui d’activer les autorisations dans Paramètres > Profils > Privilèges des profils secondaires.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Connectez votre compte Nuvio pour synchroniser la progression de lecture, les emplacements de profil et les extensions.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor récupère les extensions configurées dans votre profil Nuvio.",
  "Smoothed frame rate": "Fréquence d’images lissée",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Le doublement est le plus propre : un film en 24 i/s devient exactement 48, chaque image est donc espacée régulièrement. Un 60 fixe divise 24 de façon inégale et est la cause habituelle des scintillements ou des mouvements déchirés.",
  "Turn on SVP above to choose the frame rate.":
    "Activez SVP ci-dessus pour choisir la fréquence d’images.",
  "48 fps": "48 i/s",
  "60 fps": "60 i/s",
  "Match display": "Adapter à l’écran",
  "Autoplay trailer resolution": "Résolution de la bande-annonce en lecture automatique",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Résolution des bandes-annonces lues automatiquement sur l’accueil et les pages de détail. Les résolutions plus élevées peuvent mettre plus de temps à démarrer.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Langue préférée pour les titres d’anime affichés sur les cartes, dans le sélecteur et dans votre présence Discord.",
  "Nuvio library": "Bibliothèque Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "La progression de votre propre compte Nuvio. La source principale pour presque tout le monde.",
  "PublicMetaDB progress": "Progression PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Ajoute à la rangée ce que vous avez commencé sur PublicMetaDB, avec le logo PublicMetaDB. Nécessite un compte PublicMetaDB connecté.",
  "Keep folders up to date": "Garder les dossiers à jour",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Vérifie à l’ouverture les dossiers déjà dans votre bibliothèque et ajoute tout ce qu’il y trouve de nouveau. Les titres que vous avez déjà sont laissés tels quels, y compris ceux corrigés avec Identifier.",
  "mpv window": "Fenêtre mpv",
  "External player": "Lecteur externe",
  "Play in my own mpv": "Lire dans mon propre mpv",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Ouvre les vidéos dans votre mpv installé, avec votre propre mpv.conf, vos scripts et vos touches. Harbor le suit pour enregistrer votre progression et marquer les épisodes comme vus.",
  "mpv location": "Emplacement de mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "Le programme mpv à ouvrir. Laissez vide pour utiliser mpv depuis votre PATH.",
  "mpv options": "Options de mpv",
  "Extra command line options passed to mpv. Optional.":
    "Options de ligne de commande supplémentaires transmises à mpv. Facultatif.",
  "Picture in picture": "Image dans l’image",
  "Picture in picture style": "Style de l’image dans l’image",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "« Redimensionner » réduit la fenêtre Harbor elle-même, l’app suit donc. « Détaché » déplace la vidéo dans sa propre fenêtre flottante et vous rend Harbor, pour continuer à naviguer pendant la lecture.",
  Resize: "Redimensionner",
  Detached: "Détaché",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor n’a pas pu démarrer l’environnement d’exécution dont les extensions Android ont besoin. Réinstallez Harbor ou installez Java 17 ou version ultérieure, puis réessayez.",
  "Plugins are disabled for this installation.":
    "Les plugins sont désactivés pour cette installation.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Cela ne ressemble pas à un dépôt de plugins. Harbor lit ses propres manifestes de plugins, manifestes de scripts de fournisseur et dépôts d’extensions Android.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Il s’agit d’un lien d’app, pas d’une adresse web. Ouvrez le dépôt dans un navigateur et collez le lien https vers son fichier JSON.",
  "This kind of extension can only be installed in the desktop app.":
    "Ce type d’extension ne peut être installé que dans l’app de bureau.",
  "Could not install: {error}": "Installation impossible : {error}",
  "Stopped after {n} failures.": "Arrêté après {n} échecs.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Les plugins cherchent des flux sur des sites que Harbor ne connaît pas. Tout ce qui figure ici a été installé par vous, depuis des dépôts que vous avez choisis.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Mettez tous les plugins en pause ou reprenez-les d’un coup, sans rien supprimer. L’interrupteur ci-dessous décide où ils sont sollicités.",
  "Use plugins outside the Plugins page": "Utiliser les plugins en dehors de la page Plugins",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Permet aux extensions Android, qui exposent leurs propres rangées, d’être aussi sollicitées depuis l’accueil, Découvrir, les catalogues, la recherche et le bouton Lecture. Un plugin sans rangées propres n’a pas d’autre endroit où être trouvé : il est donc sollicité dans tous les cas.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Permet aussi au téléchargement automatique et au préchargement de l’épisode suivant de solliciter les plugins. Désactivé, les plugins restent à l’écart des tâches en arrière-plan.",
  "Show languages on plugin posters": "Afficher les langues sur les affiches des plugins",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Certains plugins nomment une entrée d’après tout ce qu’elle contient, de sorte que les langues figurent dans le titre. Harbor les en extrait et appose un badge sur l’affiche. Affiché uniquement si le plugin les fournit.",
  "Show quality on plugin posters": "Afficher la qualité sur les affiches des plugins",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Appose un badge pour les résolutions citées par l’entrée d’un plugin, la meilleure en premier, et compte les autres. Affiché uniquement si le plugin les fournit.",
  "Refresh all": "Tout actualiser",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Sollicite chaque plugin que Harbor avait mis de côté. Celui qui répond revient ; les autres restent en pause.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Collez le lien du manifeste d’un dépôt de confiance. Harbor lit tels quels ses propres dépôts de plugins, dépôts de scripts de fournisseur et dépôts d’extensions Android, et n’installe rien tant que vous ne le décidez pas.",
  "Reopen playing broadcasts after changing this setting.":
    "Rouvrez les diffusions en cours après avoir modifié ce réglage.",
  "Please enter your PublicMetaDB API key": "Veuillez saisir votre clé API PublicMetaDB",
  "Invalid API key or unable to reach PublicMetaDB":
    "Clé API non valide ou PublicMetaDB injoignable",
  "Connection failed. Check your network or API key":
    "Échec de la connexion. Vérifiez votre réseau ou votre clé API",
  "Connection verified": "Connexion vérifiée",
  "Connection failed": "Échec de la connexion",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Suivez votre historique de visionnage et synchronisez les points de reprise avec PublicMetaDB. Générez une clé API dans les paramètres de votre profil PublicMetaDB pour vous connecter.",
  "Username (optional)": "Nom d’utilisateur (facultatif)",
  "e.g. username": "p. ex. nom d’utilisateur",
  "API Key": "Clé API",
  "Hide key": "Masquer la clé",
  "Show key": "Afficher la clé",
  "Connect PublicMetaDB": "Connecter PublicMetaDB",
  "Get an API key": "Obtenir une clé API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor scrobblera votre progression de lecture et synchronisera l’historique de visionnage avec PublicMetaDB.",
  "Tracking & Scrobble": "Suivi et scrobbling",
  "Scrobble playback progress": "Scrobbler la progression de lecture",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Enregistre automatiquement les points de reprise et marque les titres terminés dans PublicMetaDB pendant que vous regardez.",
  "Show in Continue Watching": "Afficher dans Reprendre la lecture",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Inclut les points de reprise PublicMetaDB dans la rangée Reprendre la lecture de l’accueil de Harbor.",
  "Account & Connection": "Compte et connexion",
  "PublicMetaDB username": "Nom d’utilisateur PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Profil associé à publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Définissez votre nom d’utilisateur pour lier directement votre profil public.",
  "Set username": "Définir le nom d’utilisateur",
  "Verify connection": "Vérifier la connexion",
  "Test that your stored API key is still valid and reachable.":
    "Vérifie que votre clé API enregistrée est toujours valide et joignable.",
  "Testing...": "Test en cours...",
  "Test Connection": "Tester la connexion",
  "Disconnect PublicMetaDB?": "Déconnecter PublicMetaDB ?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "Le scrobbling de la lecture et la synchronisation des points de reprise avec PublicMetaDB s’arrêteront pour ce profil.",
  "Choose trailer playback quality.": "Choisissez la qualité de lecture des bandes-annonces.",
  Seconds: "Secondes",
  sec: "s",
  "More like this at the end": "Plus comme ça à la fin",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Affiche des recommandations à la fin d’un film, d’un final de série ou d’un film d’anime. À la fin, la carte remplit l’écran ; avant la fin, le film se réduit dans un coin et continue de jouer derrière.",
  "Custom lead time": "Délai personnalisé",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Saisissez une durée exacte jusqu’à 30 minutes. Les minutes seules comptent pour 00 seconde ; les secondes seules comptent pour 0 minute.",
  Countdown: "Compte à rebours",
  "Act automatically if nothing is chosen before time runs out.":
    "Agir automatiquement si rien n’est choisi avant la fin du délai.",
  "Countdown length": "Durée du compte à rebours",
  "How long Harbor waits before acting on the countdown.":
    "Durée d’attente de Harbor avant d’agir à la fin du compte à rebours.",
  "{n}s": "{n} s",
  "When the countdown ends": "À la fin du compte à rebours",
  "Close the player, or start whichever recommendation is focused.":
    "Fermer le lecteur ou lancer la recommandation sélectionnée.",
  "Play focused": "Lire la sélection",
  "Episode and season metadata": "Métadonnées des épisodes et saisons",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Listes d’épisodes, détails de saisons et références de visuels en cache. Se reconstruit au fil de votre navigation.",
  "{n} entries": "{n} entrées",
  "{n} entries#one": "{n} entrée",
  "{n} cache hits": "{n} succès de cache",
  "{n} cache misses": "{n} échecs de cache",
  "{n} cache misses#one": "{n} échec de cache",
  "Poster thumbnails": "Miniatures d’affiches",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Miniatures d’épisodes et affiches, conservées jusqu’à 30 jours dans une limite de 2 Go. Se reconstruit au fil de votre navigation.",
  "{size} across {n} files": "{size} répartis sur {n} fichiers",
  "{size} across {n} files#one": "{size} dans {n} fichier",
  "How often Harbor re-reads this library automatically.":
    "Fréquence à laquelle Harbor relit automatiquement cette bibliothèque.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Si vous comptiez envoyer quelque chose, envoyez-le à Stremio ci-dessus, ou à l’une des associations ci-dessous. Toutes en feront meilleur usage.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Soutenez Stremio, ou donnez à l’une des associations ci-dessous, et le badge arrive sur votre profil.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.":
    "Réglages saisonniers temporaires pour Spooktober.",
  "Spooktober banner": "Bannière Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Masquez la bannière, gardez-la petite dans le coin supérieur droit de la vedette, ou affichez la bannière complète sous la vedette.",
  "Small - Top Right": "Petite – en haut à droite",
  "Below hero": "Sous la vedette",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Redimensionnez séparément les titres de rangées, les titres sous les cartes d’affiche et le titre du lecteur. Vous pouvez aussi faire commencer le titre du lecteur par le nom de la série plutôt que celui de l’épisode.",
  "Card title size": "Taille du titre des cartes",
  "Movie and TV show titles beneath poster cards.":
    "Titres de films et de séries sous les cartes d’affiche.",
  "Card title preview": "Aperçu du titre de la carte",
  "The Lord of the Rings: The Fellowship of the Ring":
    "Le Seigneur des anneaux : La Communauté de l’anneau",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Connectez-vous d’abord à Nuvio pour que Harbor sache quelle liste de suivi synchroniser.",
  "Prize pool": "Dotation",
  "Match list only; bracket structure is not available for this title.":
    "Liste des matchs uniquement ; la structure du tableau n’est pas disponible pour ce titre.",
  "Race time": "Temps de course",
  "Average speed (mph)": "Vitesse moyenne (mph)",
  Leader: "Leader",
  "Full score": "Score complet",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Supprimé sur cet appareil. La progression de lecture de certains fournisseurs n’a pas pu être effacée.",
  "Also clear provider playback progress":
    "Effacer aussi la progression de lecture chez les fournisseurs",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Lorsque vous écartez une carte Reprendre la lecture, sa position de lecture enregistrée est aussi supprimée chez chaque fournisseur connecté. L’historique de visionnage, les notes et les statuts de liste de suivi restent inchangés.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Aucune source de guide pour cette liste de lecture. Ajoutez une URL EPG pour voir les programmes.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Guide indisponible. Vérifiez la source EPG ou actualisez la liste de lecture.",
  "Move subtitles above player controls":
    "Placer les sous-titres au-dessus des commandes du lecteur",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Remonte les sous-titres tant que les commandes du lecteur sont affichées, pour qu’elles ne les couvrent jamais. Les sous-titres que vous avez déjà placés plus haut restent où ils sont.",
  "Seekr · preview thumbnails": "Seekr · miniatures d’aperçu",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Facultatif. Collez votre propre clé API Seekr gratuite pour afficher d’abord les miniatures d’aperçu de Seekr, puis revenir au trickplay FFmpeg local lorsque Seekr n’a pas de correspondance. Laissez vide pour n’utiliser que les aperçus locaux.",
  "Get a key at seekr.tv": "Obtenir une clé sur seekr.tv",
  "Seekr preview thumbnails": "Miniatures d’aperçu Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "« {title} » sera retiré de Reprendre la lecture et marqué comme abandonné sur les trackers connectés qui le prennent en charge.",
  "Allow playing unreleased episodes": "Autoriser la lecture des épisodes non sortis",
  "Also remove hardcoded styling": "Supprimer aussi la mise en forme imposée",
  "Auto pre-download next episode": "Prétélécharger automatiquement l’épisode suivant",
  "Automatic (audio track)": "Automatique (piste audio)",
  "Automatic (Silero → Moonshine)": "Automatique (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Téléchargements automatiques de l’épisode suivant désactivés",
  "Automatic next-episode downloads turned on":
    "Téléchargements automatiques de l’épisode suivant activés",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "« Automatique » utilise d’abord Silero, puis Moonshine si nécessaire. « Moonshine direct » ignore la correspondance de minutage Silero pour les tests de Synchroniser depuis la lecture.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "« Automatique » utilise la piste audio actuellement sélectionnée. Elle ne devine jamais à partir des sous-titres et ne télécharge aucun modèle sans accord. Remplacez-la si une piste audio a des métadonnées de langue incorrectes.",
  "Award badge": "Badge de récompense",
  "Award display mode": "Mode d’affichage des récompenses",
  "Award tabs": "Onglets de récompenses",
  "Cached pages": "Pages en cache",
  "Catalogs only": "Catalogues uniquement",
  "Checking Moonshine…": "Vérification de Moonshine…",
  "Checking speech model…": "Vérification du modèle vocal…",
  "Choose external subtitle for Auto sync": "Choisir des sous-titres externes pour la synchro auto",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Choisissez comment les récompenses apparaissent sur les cartes. Les onglets de récompenses TV sont toujours affichés en haut.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Choisissez comment les récompenses apparaissent sur les cartes. Vous pouvez positionner les onglets de récompenses ci-dessous.",
  "Connecting to model server…": "Connexion au serveur de modèles…",
  "Could not find a source for the next episode.":
    "Impossible de trouver une source pour l’épisode suivant.",
  "Could not prepare the next-episode download.":
    "Impossible de préparer le téléchargement de l’épisode suivant.",
  "Could not start the next-episode download.":
    "Impossible de démarrer le téléchargement de l’épisode suivant.",
  "Couldn't prepare this download. Try another source.":
    "Impossible de préparer ce téléchargement. Essayez une autre source.",
  "Couldn't start this download. Try another source.":
    "Impossible de démarrer ce téléchargement. Essayez une autre source.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Créez des sections ici, puis choisissez une section d’accueil en modifiant un groupe. Utilisez Personnaliser l’accueil pour organiser les rangées.",
  "Done selecting": "Terminer la sélection",
  "Download {language} model": "Télécharger le modèle {language}",
  "Download a Moonshine language model?": "Télécharger un modèle de langue Moonshine ?",
  "Download completed": "Téléchargement terminé",
  "Download language model": "Télécharger le modèle de langue",
  "Download model": "Télécharger le modèle",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Ne téléchargez que les langues voulues. Les modèles restent installés d’une session de lecture à l’autre ; changer de langue ne déclenche aucun téléchargement. Silero fonctionne sans modèles Moonshine.",
  "Download preparation timed out. Choose another source.":
    "Délai dépassé pour la préparation du téléchargement. Choisissez une autre source.",
  "Download queued · {pct}%": "Téléchargement en file d’attente · {pct} %",
  "Downloading model": "Téléchargement du modèle",
  "Drop show": "Abandonner la série",
  "Drop show?": "Abandonner la série ?",
  "Dropped {title}": "{title} abandonnée",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "Les sous-titres intégrés changent de taille d’un titre à l’autre, ou affichent des cases vides ? Choisissez « Utiliser mon style ». Si le texte garde sa propre police ou ses couleurs, activez « Supprimer aussi la mise en forme imposée ». Pour les cases, choisissez aussi Arabe sous Police.",
  "Estimated timing applied": "Minutage estimé appliqué",
  "Failed to transfer primary profile.": "Échec du transfert du profil principal.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Échec du transfert du profil principal. Vérifiez les identifiants et réessayez.",
  Fast: "Rapide",
  Feed: "Flux",
  "Find external subtitles for Auto sync": "Trouver des sous-titres externes pour la synchro auto",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Impose votre taille, police et couleur aux sous-titres stylisés pour que chaque fichier ait le même aspect. Idéal pour l’arabe ou les sous-titres qui affichent des cases.",
  "Hide advanced": "Masquer les options avancées",
  "Hide group title on Home": "Masquer le titre du groupe sur l’accueil",
  "Home section": "Section d’accueil",
  "Home sections": "Sections d’accueil",
  "Install Moonshine test runtime": "Installer l’environnement de test Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Installé localement. Le modèle sert pour les tentatives difficiles de synchronisation des sous-titres.",
  "Installed size": "Taille installée",
  "Keep the file's look": "Garder l’apparence du fichier",
  "Language model installed": "Modèle de langue installé",
  "Language model not installed": "Modèle de langue non installé",
  "Language model to manage": "Modèle de langue à gérer",
  "Listening to playback": "Écoute de la lecture",
  "Manage Moonshine models": "Gérer les modèles Moonshine",
  "Manually stopped for this episode": "Arrêté manuellement pour cet épisode",
  "Match my size": "Adapter à ma taille",
  "Matched embedded subtitles": "Sous-titres intégrés trouvés",
  "Matching source": "Source correspondante",
  "Moonshine direct (testing)": "Moonshine direct (test)",
  "Moonshine language": "Langue Moonshine",
  "Moonshine language selection": "Sélection de la langue Moonshine",
  "Moonshine operation failed": "Échec de l’opération Moonshine",
  "Moonshine's manual language override is set to":
    "Le remplacement manuel de la langue de Moonshine est défini sur",
  "New Home section": "Nouvelle section d’accueil",
  "Next episode downloaded": "Épisode suivant téléchargé",
  "Next episode: no matching source found":
    "Épisode suivant : aucune source correspondante trouvée",
  "No award": "Aucune récompense",
  "No downloadable next-episode source is available.":
    "Aucune source téléchargeable n’est disponible pour l’épisode suivant.",
  "No matching release found for the next episode.":
    "Aucune version correspondante trouvée pour l’épisode suivant.",
  "No matching source": "Aucune source correspondante",
  "Not available while only the font changes.": "Indisponible lorsque seule la police change.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Activé par défaut : Reprendre la lecture vous permet de lire l’épisode suivant même si sa date de sortie est encore dans le futur. Désactivez pour bloquer Lecture jusqu’à la diffusion. Le compte à rebours et l’étiquette À venir restent visibles dans les deux cas.",
  "On still-airing series": "Sur les séries en cours de diffusion",
  "On the TV": "Sur la télé",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Téléchargement unique facultatif. La reconnaissance vocale s’exécute sur votre appareil ; le modèle est conservé entre les mises à jour de l’app.",
  "Pre-download notifications": "Notifications de prétéléchargement",
  "Pre-download skipped to protect the currently playing torrent.":
    "Prétéléchargement ignoré pour protéger le torrent en cours de lecture.",
  "Pre-downloading {episode}": "Prétéléchargement de {episode}",
  "Preparing in the background": "Préparation en arrière-plan",
  "Primary profile PIN": "Code PIN du profil principal",
  "Processing Moonshine request…": "Traitement de la requête Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB marquera cette série comme abandonnée, la retirera de votre liste de suivi PMDB si elle y figure et effacera la progression de reprise enregistrée. L’historique des épisodes vus est conservé.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "Les sous-titres de référence suggèrent un décalage, mais la vérification par l’audio de la vidéo était indisponible. Confirmez le minutage avant de le conserver.",
  "Remove model": "Supprimer le modèle",
  "Remove section": "Supprimer la section",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Supprime les balises que le sous-titre impose ligne par ligne, comme sa propre police ou ses couleurs. Nécessaire quand « Utiliser mon style » ne change pas le texte. Casse les panneaux et le karaoké.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Supprimer une section replace ses groupes dans Mes groupes. Vos groupes et vos listes sont conservés.",
  "Searching in the background": "Recherche en arrière-plan",
  "Section name": "Nom de la section",
  "Select best available source automatically":
    "Sélectionner automatiquement la meilleure source disponible",
  "Select downloads for {title}": "Sélectionner les téléchargements de {title}",
  "Select multiple": "Sélectionner plusieurs",
  "Selected downloads": "Téléchargements sélectionnés",
  "Show in": "Afficher dans",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Affiche « Dans le même genre » après le dernier épisode diffusé, même si des épisodes à venir sont listés. Il n’apparaît toujours pas avant le dernier épisode diffusé.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Affiche le logo du film ou de la série à la place de son nom en haut du lecteur lorsqu’un visuel est disponible.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero peut tout de même synchroniser sans lui. Ce modèle n’est téléchargé qu’avec votre accord. Si la langue de l’audio est incorrecte, modifiez le remplacement de Moonshine dans les réglages.",
  "Speech engine": "Moteur vocal",
  "Speech engine (testing)": "Moteur vocal (test)",
  "Speech model operation failed": "Échec de l’opération du modèle vocal",
  "Sync from playback": "Synchroniser depuis la lecture",
  "Target profile PIN": "Code PIN du profil cible",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "L’environnement d’exécution expérimental nécessite Python 3. L’intégration native de l’environnement n’est pas encore disponible dans cette version.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Les badges Nouveau, Au cinéma et Rediffusion. Désactivez pour une grille plus sobre. Les puces de note sont séparées, plus bas.",
  "The next-episode source is not downloadable.":
    "La source de l’épisode suivant n’est pas téléchargeable.",
  "The selected audio track is labeled": "La piste audio sélectionnée est étiquetée",
  "The show could not be dropped.": "Impossible d’abandonner la série.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Cette estimation correspond aux sous-titres intégrés à la vidéo. Ils peuvent aussi être décalés par rapport à la parole.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Ce décalage a été mesuré à partir du dialogue intégré proche de votre scène actuelle. L’appliquer décale toute la piste de sous-titres ; d’autres scènes peuvent encore nécessiter un autre minutage.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Cette source ouvre un site web et ne peut pas être téléchargée. Choisissez une autre source.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Ce torrent est déjà en cours de lecture. Choisissez une autre source pour ne pas interrompre la lecture.",
  "to a template to switch between landscape and poster.":
    "à un modèle pour basculer entre paysage et affiche.",
  "Toggle off and on to retry": "Désactivez puis réactivez pour réessayer",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Transcrit de courts échantillons de parole sur votre appareil pour synchroniser les sous-titres difficiles. Harbor utilise un modèle installé correspondant à votre piste audio et demande avant d’en télécharger un manquant.",
  "Transferring...": "Transfert en cours...",
  "Turn off pre-download notifications": "Désactiver les notifications de prétéléchargement",
  "Turn on pre-download notifications": "Activer les notifications de prétéléchargement",
  "TV cards use 16:9 art when the service supports it; add":
    "Les cartes TV utilisent un visuel 16:9 lorsque le service le prend en charge ; ajoutez",
  "Use same release as current playback": "Utiliser la même version que la lecture en cours",
  "Use title artwork in the player": "Utiliser le visuel du titre dans le lecteur",
  "Using remembered online source": "Source en ligne mémorisée utilisée",
  "Video type": "Type de vidéo",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Lorsque les langues diffèrent, Harbor peut utiliser un sous-titre de la même version comme référence de minutage. Si la reconnaissance vocale est activée et son modèle installé, la synchro auto et Synchroniser depuis la lecture peuvent aussi comparer la parole et les pauses pour proposer un décalage de minutage à examiner.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper n’est pas inclus dans cette version. Installez une version Windows de Harbor avec prise en charge de Whisper.",
  "Whisper model download progress": "Progression du téléchargement du modèle Whisper",
  "Whisper Tiny speech model": "Modèle vocal Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Vous pouvez ajouter jusqu’à {count} catalogues. Supprimez-en un d’abord.",
  "Sync watch progress with AniList": "Synchroniser la progression de lecture avec AniList",
  "Sync watch progress with MyAnimeList": "Synchroniser la progression de lecture avec MyAnimeList",
  "Offset badge position": "Position du badge de décalage",
  "Offset badge size": "Taille du badge de décalage",
  "Sync badge position": "Position du badge de synchro",
  "Your library is empty": "Votre bibliothèque est vide",
  "Titles you save show up here. What you have watched is under History.":
    "Les titres que vous enregistrez apparaissent ici. Ce que vous avez regardé se trouve dans l’historique.",
  "End of film": "Fin du film",
  "The filled part of the timeline. White unless you pick a color.":
    "La partie remplie de la chronologie. Blanche tant que vous ne choisissez pas de couleur.",
  "Default (white)": "Par défaut (blanc)",
  "Image subtitles": "Sous-titres en image",
  "Drawn as pictures: only their position and size can be changed.":
    "Dessinés sous forme d’images : seules leur position et leur taille peuvent être modifiées.",
  "Picture and aspect ratio": "Image et format d’image",
  "Anime4K and shaders": "Anime4K et shaders",
  "Unknown quality": "Qualité inconnue",
  "Signed in as {name}.": "Connecté en tant que {name}.",
  "Not signed in. You can sign in from Settings.":
    "Non connecté. Vous pouvez vous connecter depuis les réglages.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Aucune source de streaming pour le moment. Harbor en demandera une la première fois que vous appuierez sur Lecture.",
  "One streaming source is ready.": "Une source de streaming est prête.",
  "{n} streaming sources are ready.": "{n} sources de streaming sont prêtes.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Les langues de sous-titres, les services de streaming et la clé TMDB se trouvent dans les réglages.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Pour les menus et les libellés de Harbor. Vous pouvez la modifier dans les réglages.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Apporte votre bibliothèque, Reprendre la lecture et vos extensions. Vous pouvez passer cette étape et vous connecter plus tard depuis les réglages.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name} a été ajoutée, mais ne trouve aucun flux. Ajoutez-en une qui en trouve.",
  "Add a streaming source": "Ajouter une source de streaming",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor liste les films et les séries, mais ne détient pas la vidéo. Une source de streaming est une extension qui la trouve.",
  "These are ready:": "Celles-ci sont prêtes :",
  "You need one to play {title}.": "Vous en avez besoin d’une pour lire {title}.",
  "You need one to play anything.": "Vous en avez besoin d’une pour lire quoi que ce soit.",
  "Looking for your addons…": "Recherche de vos extensions…",
  "Addon link": "Lien de l’extension",
  "Adding…": "Ajout en cours…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Votre compte Stremio n’a pas encore de source de streaming. Collez le lien de la page d’une extension ; un lien stremio:// fonctionne aussi.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Collez le lien de la page d’une extension ; un lien stremio:// fonctionne aussi.",
  "Customize pages": "Personnaliser les pages",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Réorganisez, masquez et renommez les rangées d’une page. La page s’ouvre prête à être modifiée ; choisissez Terminer la modification quand vous avez fini.",
  "Show all settings": "Afficher tous les réglages",
  "More settings": "Plus de réglages",
  "Fewer settings": "Moins de réglages",
  "On the wide card": "Sur la carte large",
  "Show release filenames in the Condensed picker.":
    "Afficher les noms de fichiers des versions dans le sélecteur condensé.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Afficher les descriptions complètes des extensions dans le sélecteur Stremio et les téléchargements.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Le classement Harbor place d’abord les sources les mieux notées. L’ordre des extensions garde les résultats de chaque extension dans l’ordre où elle les a renvoyés, comme le fait Stremio. La priorité des flux ci-dessous détermine quelle extension passe en premier, dans les deux modes.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Affiche les résultats de chaque extension dans l’ordre où elle les a renvoyés, regroupés selon votre liste d’extensions, comme le fait Stremio.",
  "Move focus with the arrow keys and Return.": "Déplacez le focus avec les flèches et Entrée.",
  "Keyboard navigation": "Navigation au clavier",
  "Keyboard navigation in the player": "Navigation au clavier dans le lecteur",
  "Turn on keyboard navigation above to use it in the player.":
    "Activez la navigation au clavier ci-dessus pour l’utiliser dans le lecteur.",
  "During playback": "Pendant la lecture",
  "Title pages": "Pages de titres",
  "Keep unwatched episode details hidden.": "Garder masqués les détails des épisodes non vus.",
  "Card previews": "Aperçus sur les cartes",
  "Play previews on cards": "Lire des aperçus sur les cartes",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Laissez le pointeur sur une carte : elle s’ouvre sur le côté pour lire la bande-annonce, avec Lecture à côté. Désactivé : les cartes restent telles quelles.",
  "All films": "Tous les films",
  "Choose where videos are saved, and how their folders are organized.":
    "Choisissez où les vidéos sont enregistrées et comment leurs dossiers sont organisés.",
  "The icon in the Dock updates right away.": "L’icône du Dock est mise à jour immédiatement.",
  "Re-apply to the Dock now": "Réappliquer au Dock maintenant",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Remplit l’écran, mais la barre de titre, la barre des menus et le Dock restent visibles.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "Même couverture, mais toujours une fenêtre, de sorte que le changement d’app reste instantané.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Couvre tout. La barre des menus et le Dock sont masqués.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 lit tout ce que la vue web du système prend en charge. mpv gère TrueHD, DTS-HD, AV1, les conteneurs inhabituels et le HDR. Auto choisit selon la source.",
  "Video downloads are managed on the Downloads page.":
    "Les téléchargements de vidéos sont gérés sur la page Téléchargements.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Arrêter la lecture lorsque vous réduisez Harbor dans le Dock.",
  "API keys": "Clés API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Les clés et jetons saisis dans les réglages : TMDB, services debrid, sous-titres et le reste.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Vos connexions enregistrées à Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm et aux serveurs de médias, ainsi que le compte Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Les connexions et les clés sont scellées dans le fichier par une phrase secrète. Les restaurer nécessite la même phrase secrète ; rien ne permet de la récupérer en cas de perte.",
  Passphrase: "Phrase secrète",
  "Passphrase again": "Répéter la phrase secrète",
  "The two passphrases are not the same.": "Les deux phrases secrètes ne sont pas identiques.",
  "Use at least {n} characters.": "Utilisez au moins {n} caractères.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Ses connexions et ses clés sont scellées par une phrase secrète. Saisissez-la pour les restaurer aussi, ou restaurez tout le reste sans elles.",
  "That passphrase does not open this backup's sign-ins.":
    "Cette phrase secrète n’ouvre pas les connexions de cette sauvegarde.",
  "Restore without sign-ins": "Restaurer sans les connexions",
  "Restore with sign-ins": "Restaurer avec les connexions",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Certains historiques ou réglages sont trop volumineux pour être synchronisés. Ce qui tient est toujours synchronisé ; le reste reste enregistré sur cet ordinateur.",
  "Request log": "Journal des requêtes",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Si les titres, les visuels ou les images d’épisodes se chargent lentement, ce journal indique quelles requêtes étaient lentes.",
  "Request timing log": "Journal de durée des requêtes",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Durée des requêtes récentes, les plus lentes en premier. Il reste sur cet appareil jusqu’à ce que vous l’envoyiez à quelqu’un, et les adresses sont raccourcies pour exclure les clés et les détails du compte.",
  "Copy request log": "Copier le journal des requêtes",
  "Save request log…": "Enregistrer le journal des requêtes…",
  "Request log copied.": "Journal des requêtes copié.",
  "Request log saved.": "Journal des requêtes enregistré.",
  "Could not copy the request log.": "Impossible de copier le journal des requêtes.",
  "{award} Winner": "Lauréat : {award}",
  "{award} Nominee": "Nommé : {award}",
  MT: "TA",
  "Press Enter or Space to type": "Appuyez sur Entrée ou Espace pour saisir",
  "Text mode — Esc to exit": "Mode texte — Échap pour quitter",
  "Saudi Pro League": "Saudi Pro League",
  "Saudi King's Cup": "Coupe du Roi d’Arabie saoudite",
  "Arabian Gulf Cup": "Coupe du Golfe arabe",
  "AFC Asian Cup": "Coupe d’Asie des nations de l’AFC",
  "AFC Champions League Elite": "Ligue des champions de l’AFC Élite",
  "AFC Champions League Two": "Ligue des champions de l’AFC 2",
  "AFC Champions League Qualifying": "Qualifications de la Ligue des champions de l’AFC",
  "CAF Champions League": "Ligue des champions de la CAF",
  "CAF Confederation Cup": "Coupe de la Confédération de la CAF",
  "Africa Cup of Nations": "Coupe d’Afrique des nations",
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
  "World Cup Qualifying: CONMEBOL": "Qualifications de la Coupe du monde : CONMEBOL",
  "World Cup Qualifying: CAF": "Qualifications de la Coupe du monde : CAF",
  "World Cup Qualifying: AFC": "Qualifications de la Coupe du monde : AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "Coupe d’Asie féminine de l’AFC",
  "Women's Africa Cup of Nations": "Coupe d’Afrique des nations féminine",
  "Africa Cup of Nations Qualifying": "Qualifications de la Coupe d’Afrique des nations",
  "Brasileirão Série C": "Brasileirão Série C",
  "Brasileirão Série D": "Brasileirão Série D",
  "Brasileirão Feminino": "Brasileirão Feminino",
  "Copa do Nordeste": "Copa do Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Première ligue égyptienne",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Ligue 1 algérienne",
  "Tunisian Ligue 1": "Ligue 1 tunisienne",
  "UAE Pro League": "Pro League des Émirats arabes unis",
  "Qatar Stars League": "Qatar Stars League",
  "Saudi First Division": "Première division saoudienne",
  "Saudi Super Cup": "Supercoupe d’Arabie saoudite",
  "Iraq Stars League": "Iraq Stars League",
  "Jordanian Pro League": "Pro League jordanienne",
  "Bottom center": "Bas centre",
  "its name": "son nom",
  "TV Short": "Court métrage TV",
};
export default newStrings;
