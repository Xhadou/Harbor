const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Elige qué ocurre al pulsar Reproducir en un título. «Elegir una fuente» te da control total sobre la calidad y la fuente.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor busca versiones nuevas en sus lanzamientos de GitHub. No se descarga nada hasta que tú lo decidas, y una actualización descartada no vuelve a molestarte.",
  "Checking GitHub for a newer build.": "Buscando una versión más reciente en GitHub.",
  "Episode information is unavailable": "La información del episodio no está disponible",
  "Use TMDB for Top Match in search": "Usar TMDB para la mejor coincidencia en la búsqueda",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Usa tu clave de TMDB guardada para la mejor coincidencia, incluso en el modo solo con complementos. Si no está disponible o está desactivada, se usan los resultados de búsqueda del complemento de metadatos de mayor prioridad.",
  "Disable built-in metadata": "Desactivar metadatos integrados",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Usa los complementos instalados y los proveedores que configuraste. Desactiva los metadatos integrados de Harbor que no requieren clave y sus alternativas. Reinicia Harbor después de cambiar esta opción.",
  "Metadata source priority": "Prioridad de fuentes de metadatos",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Elige qué complementos y proveedores configurados aportan cada sección. Gana la primera fuente que tenga un valor.",
  "Configure metadata sources": "Configurar fuentes de metadatos",
  "Each section falls through in order until a source provides a value.":
    "Cada sección pasa por las fuentes en orden hasta que una aporte un valor.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Cada sección pasa por las fuentes en orden hasta que una aporte un valor. Arrastra una fuente o usa las flechas para reordenar.",
  "fallback order": "orden de respaldo",
  "No sources are available for this section.": "No hay fuentes disponibles para esta sección.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Aquí solo aparecen los proveedores configurados. La numeración de episodios y temporadas se toma de una sola fuente a la vez.",
  "Reset section": "Restablecer sección",
  "Episode and Seasons": "Episodios y temporadas",
  "Search / Top Match": "Búsqueda / Mejor coincidencia",
  "Addon and TMDB order used by search results and Top Match.":
    "Orden de complementos y TMDB que usan los resultados de búsqueda y la mejor coincidencia.",
  "Show source labels on the detail page":
    "Mostrar las etiquetas de fuente en la página de detalles",
  "Useful for checking which addon or provider supplied each part.":
    "Sirve para comprobar qué complemento o proveedor aportó cada parte.",
  Key: "Clave",
  Transform: "Transformar",
  "Controlled by disabled built-in metadata":
    "Controlado por la desactivación de los metadatos integrados",
  "Hide watched movies": "Ocultar películas vistas",
  "Checking watched movies...": "Comprobando las películas vistas...",
  "No unwatched titles available": "No hay títulos sin ver disponibles",
  "No titles available": "No hay títulos disponibles",
  "Season explorer": "Explorador de temporadas",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Muestra una fila de temporadas con pósteres, nombres y sinopsis sobre la lista de episodios. El anime usa el servicio TVDB de Harbor sin clave. Las series normales usan tu clave de TVDB si la tienes y, si no, sus metadatos de TMDB. Desactívalo para ocultar la fila y detener sus solicitudes de metadatos.",
  "Previous seasons": "Temporadas anteriores",
  "More seasons": "Más temporadas",
  "No season synopsis available.": "No hay sinopsis de la temporada.",
  "Hide watched titles in the featured hero": "Ocultar títulos vistos en el destacado principal",
  "Hide watched titles": "Ocultar títulos vistos",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Omite las recomendaciones que ya viste. Usa el mismo historial de reproducción que Ocultar títulos vistos en el destacado principal.",
  "Hide watched titles in More like this": "Ocultar títulos vistos en Más como esto",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Las películas y series vistas o en las que ya avanzaste se omiten en el destacado principal y se sustituyen por el siguiente título sin ver de la misma fila. Usa tu historial de reproducción local, Trakt y Simkl.",
  "Rewatching on AniList": "Volviendo a ver en AniList",
  "Rewatched on AniList": "Vuelto a ver en AniList",
  "Rewatching on MyAnimeList": "Volviendo a ver en MyAnimeList",
  "Rewatched on MyAnimeList": "Vuelto a ver en MyAnimeList",
  "Count AniList rewatches": "Contar las repeticiones en AniList",
  "Count MyAnimeList rewatches": "Contar las repeticiones en MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Si ves un anime que ya terminaste, se marca como «Volviendo a ver» y se cuenta la repetición, en lugar de reiniciar tu progreso.",
  "Turn on Sync watch progress first.": "Activa primero Sincronizar el progreso de reproducción.",
  "A source couldn't be reached": "No se pudo acceder a una fuente",
  "{n} sources couldn't be reached": "No se pudo acceder a {n} fuentes",
  "{n} sources couldn't be reached#one": "No se pudo acceder a {n} fuente",
  "blocked by the network policy": "bloqueado por la política de red",
  "timed out": "tiempo de espera agotado",
  "returned an error": "devolvió un error",
  "couldn't be reached": "no se pudo acceder",
  "Added · refresh for updates": "Añadido · actualiza para ver los cambios",
  "Refresh subtitle": "Actualizar subtítulo",
  "Translating… we'll add it when it's ready": "Traduciendo… lo añadiremos cuando esté listo",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Envía el HDR a la pantalla mediante el EDR de macOS en lugar de convertirlo a SDR. Requiere desactivar el mapeo de tonos de HDR a SDR, tener mpv integrado y una pantalla con margen HDR. Se aplica en el siguiente vídeo. Experimental: el color puede verse apagado, y un vídeo SDR después de uno HDR puede requerir cambiar el tamaño de la ventana.",
  "Hide this tab": "Ocultar esta pestaña",
  "Show this tab": "Mostrar esta pestaña",
  "Nothing hidden.": "No hay nada oculto.",
  "Edit sidebar": "Editar barra lateral",
  "Show all tabs": "Mostrar todas las pestañas",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Oculta categorías de las recomendaciones. Personaliza las pestañas por separado en la barra lateral.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Oculta los títulos de anime en Inicio, Descubrir, Top 10 y los catálogos. La animación occidental sigue visible. Para ocultar la pestaña Anime, edita la barra lateral.",
  "Could not sync your display name. Check your connection and try again.":
    "No se pudo sincronizar tu nombre visible. Comprueba tu conexión e inténtalo de nuevo.",
  "Syncing display name…": "Sincronizando el nombre visible…",
  "Display name saved to your Harbor account.": "Nombre visible guardado en tu cuenta de Harbor.",
  "Show ignore title button": "Mostrar el botón para ignorar el título",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Muestra en la tarjeta de advertencia de contenido un botón para ignorar el título de forma permanente.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Este es un manifiesto de complemento de Stremio. Añádelo desde la página Complementos.",
  "Skipped: {reason}": "Omitido: {reason}",
  "Share as link": "Compartir como enlace",
  "Back in two weeks": "Vuelve en dos semanas",
  "Never shown again": "No se volverá a mostrar",
  "Directed by {name}": "Dirigida por {name}",
  "Click to choose": "Haz clic para elegir",
  Boat: "Barco",
  GIF: "GIF",
  Use: "Usar",
  "Highest rated on IMDb": "Mejor valorado en IMDb",
  "Prefer episode still artwork": "Preferir la imagen del episodio",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Muestra en la tarjeta la imagen del episodio de la página de detalles en lugar de tu fotograma guardado. El fotograma guardado se conserva como alternativa si no existe imagen del episodio.",
  "A short note about this list": "Una nota breve sobre esta lista",
  "Couldn't save the update channel. Free some storage and try again.":
    "No se pudo guardar el canal de actualización. Libera espacio de almacenamiento e inténtalo de nuevo.",
  "Finish the current download or installation before changing channels.":
    "Termina la descarga o instalación en curso antes de cambiar de canal.",
  "Everything from {name}": "Todo de {name}",
  "Filter, sort and search the full catalogue": "Filtra, ordena y busca en todo el catálogo",
  Launch: "Iniciar",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Inicia Harbor en el diseño Big Picture para el sofá cada vez que se abra la aplicación.",
  "Animate backdrop art on Big Picture screens.":
    "Anima la imagen de fondo en las pantallas de Big Picture.",
  "Press Esc to stop.": "Pulsa Esc para detener.",
  "Harbor and the installer": "Harbor y el instalador",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "La apertura de Big Picture y el barco que se construye solo mientras se instala Harbor.",
  "The General": "Lo general",
  "Anime upscalers": "Reescaladores de anime",
  "Desktop notifications": "Notificaciones de escritorio",
  "Get a system notification on this device when something you follow drops.":
    "Recibe una notificación del sistema en este dispositivo cuando salga algo que sigues.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Las notificaciones están bloqueadas para Harbor. Actívalas en los ajustes del sistema y vuelve a activar esto.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Añade primero un destino de Discord o Telegram, o activa las notificaciones de escritorio. Las reglas necesitan un lugar adonde enviar sus alertas.",
  "Show a system notification on this device.":
    "Muestra una notificación del sistema en este dispositivo.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Activa primero las notificaciones de escritorio en la pestaña Destinos.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Mensaje de prueba de Harbor ({service}). Si puedes leerlo, todo está bien conectado.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Conecta Discord o Telegram, o activa las notificaciones de escritorio, y Harbor te avisará cuando algo que sigues esté a punto de salir. Pulsa Enviar prueba para enviarte primero una muestra.",
  "Show cursor": "Mostrar cursor",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Si está desactivado, el stick derecho ya no muestra un cursor en pantalla. La navegación por foco sigue funcionando.",
  "Hide after idle": "Ocultar tras inactividad",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "El cursor se desvanece cuando dejas de mover el stick. Muévelo de nuevo para recuperarlo.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Elige si la advertencia de contenido aparece a todo color o en un tono monocromo sobrio.",
  "Content advisory theme": "Tema de la advertencia de contenido",
  Monochrome: "Monocromo",
  "#": "#",
  "%": "%",
  "1 minute": "1 minuto",
  "1 second": "1 segundo",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. Es el objetivo del botón Ver tráiler.",
  "2 minutes": "2 minutos",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. El más rápido en arrancar, con la imagen más suave.",
  "90 seconds": "90 segundos",
  "A Letterboxd list you added by address.": "Una lista de Letterboxd que añadiste por dirección.",
  "A list by {owner}, {n} films.": "Una lista de {owner}, {n} películas.",
  "A list by {owner}, {n} films.#one": "Una lista de {owner}, {n} película.",
  "A list by {owner}.": "Una lista de {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Un archivo de paquete enumera tus imágenes con nombres y conjuntos. Apunta los elementos a archivos junto al JSON, a enlaces http o inclúyelos como URI de datos. Pasa el cursor sobre un conjunto importado y pulsa Exportar para guardarlo.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Un paquete reemplaza las imágenes de insignias integradas de Harbor o añade insignias nuevas propias.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Una expresión regular que Harbor prueba con el título de cada stream. Todo stream que coincida recibe esta insignia.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Una lista corta seleccionada a mano y un campo para pegar cualquier enlace badges.json que te hayan enviado.",
  "A stream row in the play picker": "Una fila de stream en el selector de reproducción",
  "API-Sports": "API-Sports",
  Acknowledgements: "Agradecimientos",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Añade primero una URL de webhook de Discord en la pestaña Destinos.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Añade primero un token de bot de Telegram en la pestaña Destinos.",
  "Add a rule": "Añadir una regla",
  "Add another home server": "Añadir otro servidor doméstico",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Añade primero personas en el gestor de calendario personalizado y vuelve a esta regla.",
  "Add teams": "Añadir equipos",
  "Add to your teams": "Añadir a tus equipos",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Añade una sección de comentarios a las páginas de películas, series y episodios. No necesitas una cuenta de Trakt para leerlos.",
  "Adds it to the top of your list, already switched on.":
    "Lo añade al principio de tu lista, ya activado.",
  "Advanced: use an access token": "Avanzado: usar un token de acceso",
  "Aggregator addons": "Complementos agregadores",
  "All listed rules": "Todas las reglas de la lista",
  "Animated sidebar icons": "Iconos animados en la barra lateral",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Sirve cualquier dirección de badges.json: un gist sin formato, Pastebin o un archivo de un repositorio. El JSON roto se repara automáticamente.",
  "Attach a stream": "Adjuntar un stream",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Automático usa mpv cuando Harbor puede acceder a él y recurre al reproductor integrado si no. Elige uno tú mismo si la reproducción falla.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Paquetes de imágenes de insignias que instalaste desde la tienda de la comunidad. Elimina uno para devolver sus insignias a las predeterminadas de Harbor.",
  "Badges you have changed": "Insignias que has cambiado",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Trae tu lista de pendientes, diario, películas favoritas y listas de Letterboxd a Harbor mediante el puente de Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Crea un paquete con una de estas herramientas, exporta el JSON, alójalo como gist y pega abajo el enlace sin formato.",
  "Built on": "Creado con",
  "Built-in format chips first, then any of your rules that match.":
    "Primero las insignias de formato integradas y después tus reglas que coincidan.",
  "Buttons, states, and the things that live on a card.":
    "Botones, estados y los elementos que viven en una tarjeta.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Se eliminan los archivos de stream en caché y la caché de DHT. El siguiente stream empieza desde cero.",
  "Came off": "Salió",
  "Came on": "Entró",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Limita cuántas etiquetas de puntuación muestra un póster. Las sobrantes se descartan por el final. Tienes {n} activadas.",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.#one":
    "Limita cuántas etiquetas de puntuación muestra un póster. Las sobrantes se descartan por el final. Tienes {n} activada.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Limita lo que Harbor le pide a {name} que envíe. Original transmite el archivo tal como está almacenado.",
  "Change the ratio while watching": "Cambiar la relación de aspecto mientras ves",
  "Change the shortcut for {name}": "Cambiar el atajo de {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Comprueba el nombre de usuario en Stremboxd y activa los catálogos que encuentra.",
  "Chips are off, so the row stays bare.":
    "Las etiquetas están desactivadas, así que la fila queda sin ellas.",
  "Choose a file": "Elegir un archivo",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Elige si Reproducir te pregunta, prefiere este dispositivo, prefiere las fuentes en línea o va directo a uno de tus servidores domésticos.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Elige qué servicios alimentan tu fila Seguir viendo. Activa los que quieras y Harbor los combina, conservando el progreso más reciente de cada título. Lo que ves se sigue registrando en todos los servicios conectados, sin importar lo que elijas aquí.",
  "Clear home team": "Quitar equipo local",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Borrar esto es siempre seguro. No se elimina nada que hayas descargado a propósito.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare es un único origen, así que en una línea muy rápida puede marcar menos que una prueba con varios servidores. Usa hasta 150 MB, con una espera de 90 segundos.",
  "Comments and reviews posted by other Trakt members.":
    "Comentarios y reseñas publicados por otros miembros de Trakt.",
  Compatibility: "Compatibilidad",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Conecta bibliotecas de Jellyfin, Emby y Plex en este dispositivo. Las credenciales se guardan en el almacén seguro nativo. Cada servidor mantiene su propio calendario de actualización, y los títulos en caché siguen disponibles mientras un servidor está sin conexión.",
  "Connected. {n} catalogs are available.": "Conectado. Hay {n} catálogos disponibles.",
  "Connected. {n} catalogs are available.#one": "Conectado. Hay {n} catálogo disponible.",
  "Continue Watching on Home": "Seguir viendo en Inicio",
  "Continue Watching sources": "Fuentes de Seguir viendo",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Copia tus imágenes de insignias y reglas al portapapeles como JSON, listo para pegarlo en un gist y compartirlo.",
  "Copy JSON": "Copiar JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Copia tu lista de pendientes de Harbor a Trakt, o trae tu lista de Trakt a Harbor.",
  "Could not reach that page.": "No se pudo acceder a esa página.",
  "Curated packs and link import": "Paquetes seleccionados e importación por enlace",
  "Decide whether the genres below apply to movies or to series.":
    "Decide si los géneros de abajo se aplican a películas o a series.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Las sombras profundas conservan sus matices, así que las escenas oscuras se siguen viendo bien.",
  "Direct media link": "Enlace directo al contenido",
  "Directed by {names}": "Dirigida por {names}",
  Display: "Pantalla",
  Donate: "Donar",
  "Download folder": "Carpeta de descargas",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Descargado y listo para usar. Vuelve a descargarlo para obtener una versión más reciente del autor.",
  Draws: "Empates",
  Drew: "Empató",
  Elsewhere: "En otros lugares",
  "Embedded player": "Reproductor integrado",
  "Enter a full http:// or https:// address.":
    "Introduce una dirección completa con http:// o https://.",
  Essentials: "Lo esencial",
  Estimated: "Estimado",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Cada cambio de esta página aparece primero aquí. Las imágenes que elijas abajo se muestran en filas exactamente como esta.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Todas las insignias de formato que Harbor puede mostrar en los streams. Elige una para cambiar su imagen, ocultarla o restaurarla. Los cambios se aplican en todos los lugares donde aparecen insignias.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Se borran todos los fotogramas guardados. Pulsa de nuevo para confirmar o espera para cancelar.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Se elimina todo lo que está en caché. Lo que vuelvas a abrir se descargará de nuevo desde cero.",
  "Everything else that moves": "Todo lo demás que se mueve",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Todo se acerca al centro, para que nada te sobresalte a altas horas de la noche.",
  "Export again": "Exportar de nuevo",
  "Export failed: {error}": "Error al exportar: {error}",
  "Export log": "Exportar registro",
  "Export pack": "Exportar paquete",
  "Exporting…": "Exportando…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Atenúa el texto si queda demasiado marcado sobre escenas brillantes.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Los archivos se guardan en una carpeta con el nombre de la película o serie en lugar de quedar sueltos en la carpeta de descargas.",
  "Find a stream on a page": "Buscar un stream en una página",
  "Find streams": "Buscar streams",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Termina la configuración en la página de configuración y pega aquí la URL del manifiesto que te devuelva.",
  "Follow a club to pin its fixtures and results":
    "Sigue a un club para fijar sus partidos y resultados",
  "Frosts the still image on each unwatched episode in the list.":
    "Aplica un efecto escarchado a la imagen fija de cada episodio sin ver de la lista.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "El modo completo está activo, así que el diario, la actividad de tus amigos y tus valoraciones funcionan.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "El modo completo inicia sesión con tu contraseña de Letterboxd para que también funcionen tu diario, la actividad de tus amigos y tus valoraciones personales. La contraseña solo se envía a Stremboxd para obtener un token y Harbor nunca la guarda.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Referencia completa del formato de paquetes: docs/avatar-packs.md en el repositorio de Harbor.",
  GB: "JD",
  GD: "DG",
  GP: "PJ",
  "GPU (compatibility)": "GPU (compatibilidad)",
  "GPU next": "GPU next",
  Graphics: "Gráficos",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Agrupa Actualizar junto a Atrás al inicio del encabezado del selector. Desactivado, queda en el extremo opuesto a Atrás.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor no aloja ni indexa contenido multimedia. Las fuentes y los complementos a tu disposición son los que decides configurar, y su uso está sujeto a las leyes de tu jurisdicción y a los términos de los servicios en cuestión.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor es un cliente independiente. No está afiliado, respaldado ni patrocinado por Stremio, ni por ninguna empresa, autor de complementos o titular de marcas mencionados en esta aplicación. Todas las marcas pertenecen a sus respectivos propietarios.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor es software libre y de código abierto, publicado bajo la licencia MIT.",
  "Harbor library": "Biblioteca de Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor abre 4 solicitudes en paralelo a speed.cloudflare.com, descarta los primeros 1,2 segundos para que el arranque lento de TCP no arruine el resultado y mide hasta tener 150 MB u 8 segundos de transferencia estable.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor abre solo la dirección que pegues aquí y enumera los medios que encuentre en el código fuente de esa página. No busca en ningún otro sitio.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor elige el mejor stream que encuentra y empieza a reproducirlo de inmediato.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor elige el tamaño que tu conexión puede mantener.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor prioriza los streams, pistas de audio y subtítulos en estos idiomas. Déjalo vacío para aceptar cualquiera.",
  "Harbor reads your display and lands between the two.":
    "Harbor lee tu pantalla y se queda en un punto intermedio entre los dos.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor ajusta el aviso a la duración del episodio, así que un episodio corto no lo pregunta tan pronto. La barra muestra los últimos tres minutos.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor registra tu reproducción en Trakt y mantiene sincronizada tu lista de pendientes.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor muestra siempre la lista completa de streams para que elijas tú.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor prueba HTTP, HTTPS, proxies inversos y el puerto predeterminado del proveedor. Las credenciales se guardan por separado.",
  "Heads-up time": "Antelación del aviso",
  "Hide email address": "Ocultar dirección de correo",
  "Hide the code editors": "Ocultar los editores de código",
  "Hides the episode name, which often gives the twist away on its own.":
    "Oculta el nombre del episodio, que a menudo delata el giro por sí solo.",
  "Hides the synopsis text under each unwatched episode.":
    "Oculta el texto de la sinopsis bajo cada episodio sin ver.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Mantén pulsado Ctrl o Cmd y desplázate para cambiar el tamaño de la interfaz de Harbor con suavidad. Esto no se puede cambiar.",
  "Home team": "Equipo local",
  "How big the handle sits on the timeline while you scrub.":
    "Qué tan grande es el control en la línea de tiempo mientras te desplazas por ella.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Qué tan oscuro es el degradado detrás del título destacado en Inicio. 100 % es el aspecto clásico.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Con cuánta antelación al inicio te avisa Harbor. Revisa la guía EPG de tu lista cada 30 minutos.",
  "How heavy the stroke around each letter is.":
    "Qué tan grueso es el trazo alrededor de cada letra.",
  "How large every poster card is drawn across Home and search.":
    "Qué tan grande se dibuja cada tarjeta de póster en Inicio y en la búsqueda.",
  "How large subtitles are drawn on the video, at any window size.":
    "Qué tan grandes se dibujan los subtítulos sobre el vídeo, con cualquier tamaño de ventana.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Cuánto tarda un póster en crecer y asentarse cuando el puntero pasa por encima.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Cuántos episodios se reproducen seguidos antes de que Harbor haga una pausa para preguntar.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Cada cuánto vuelve Harbor a leer el índice de la biblioteca de {name}. En manual solo se actualiza cuando pulsas Sincronizar ahora.",
  "How rounded the corners of every poster card are.":
    "Qué tan redondeadas son las esquinas de cada tarjeta de póster.",
  "How solid the panel behind the text looks over the video.":
    "Qué tan opaco se ve el panel detrás del texto sobre el vídeo.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Cuánto destaca la parte almacenada en búfer frente al resto de la barra.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Cómo se asignan los botones en cada contexto. Primero se indican los glifos de Xbox y después los de PlayStation. La disposición es fija y no se puede cambiar.",
  "How the navigation icons behave.": "Cómo se comportan los iconos de navegación.",
  "How thick the timeline sits at the bottom of the player.":
    "Qué grosor tiene la línea de tiempo en la parte inferior del reproductor.",
  Hue: "Tono",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Si un stream o el reproductor de vídeo falla, el registro suele indicar la causa.",
  "Image address": "Dirección de la imagen",
  "Import from a file": "Importar desde un archivo",
  "Import from a link": "Importar desde un enlace",
  "Import or export a .json pack": "Importar o exportar un paquete .json",
  "Import pack (.json)": "Importar paquete (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Incluye episodios y temporadas de anime, aunque las series estén desactivadas.",
  "Include film releases from every source you turned on above.":
    "Incluye los estrenos de películas de todas las fuentes que activaste arriba.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Incluye estrenos de series y episodios nuevos. El anime se cuenta aparte.",
  Independence: "Independencia",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Mantiene visibles los subtítulos cuando el reproductor se reduce a la ventana flotante pequeña. Desactívalo para ocultarlos ahí.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd pidió un segundo paso. Introduce el código de seis dígitos y vuelve a conectarte.",
  "Licence texts": "Textos de licencia",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Esta aplicación incluye software GPL, por lo que se distribuye bajo la GNU GPL, versión 3 o posterior, sin garantía. El código propio de Harbor está bajo la licencia MIT.",
  "Source code for this version": "Código fuente de esta versión",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Sube los subtítulos para despejarlos de una banda negra o de un logotipo incrustado.",
  "Live TV, {scope}, {minutes} min lead":
    "TV en vivo, {scope}, aviso con {minutes} min de antelación",
  "Loaders, boats, and the bits between screens.":
    "Cargadores, barcos y lo que hay entre pantallas.",
  "Look any of them up before you give, or find a cause of your own.":
    "Consulta cualquiera de ellos antes de donar, o busca una causa por tu cuenta.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Graves reforzados, para dar cuerpo en altavoces que no lo tienen.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Graves reducidos, más amables con los altavoces pequeños y con los vecinos.",
  "Manage this rule": "Gestionar esta regla",
  "Match preview": "Previa del partido",
  "Match report": "Crónica del partido",
  "Measure this connection": "Medir esta conexión",
  Meetings: "Reuniones",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Medios reforzados, para que los diálogos queden por delante de la música y los efectos.",
  NR: "SR",
  NRR: "NRR",
  "Name of the badge": "Nombre de la insignia",
  "Name or pattern": "Nombre o patrón",
  "Narrow the list below by rule name or by the pattern text.":
    "Filtra la lista de abajo por nombre de regla o por texto del patrón.",
  "Navigation animations": "Animaciones de navegación",
  "Needs an API-Sports key. The free plan covers it.":
    "Requiere una clave de API-Sports. El plan gratuito lo cubre.",
  "Next match": "Próximo partido",
  "No fixtures on this day.": "No hay partidos este día.",
  "No fixtures scheduled": "No hay partidos programados",
  "No number": "Sin número",
  "No playable media was found in that page's source.":
    "No se encontró ningún contenido reproducible en el código fuente de esa página.",
  "No prompt. The episode plays out and stops.":
    "Sin aviso. El episodio se reproduce hasta el final y se detiene.",
  "No shaping. The track plays exactly as it was mixed.":
    "Sin modelado. La pista se reproduce exactamente como se mezcló.",
  "No subtitle addons installed yet.": "Aún no hay complementos de subtítulos instalados.",
  "No teams available for these competitions yet.":
    "Aún no hay equipos disponibles para estas competiciones.",
  "No teams match that search.": "Ningún equipo coincide con esa búsqueda.",
  "None of the images in that pack could be loaded.":
    "No se pudo cargar ninguna de las imágenes de ese paquete.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Aún ninguno. Esto abre Fuentes de streaming, donde se instalan los complementos de subtítulos.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Aún no verificado en macOS. Necesita el renderizador gpu-next, que es fiable en Windows.",
  "Nothing in this title to badge.": "No hay nada que marcar con insignias en este título.",
  OTL: "DP",
  "Off the row": "Fuera de la fila",
  "On the pad, hold {button} to stop.": "En el mando, mantén pulsado {button} para detener.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Solo la tarjeta se ensancha. El texto mantiene su tamaño, así que tarjetas más grandes significan imágenes más grandes y menos en pantalla.",
  "Opens Stremio's donation page in your browser.":
    "Abre la página de donaciones de Stremio en tu navegador.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Abre stremboxd.com, el puente de la comunidad que lee Letterboxd en nombre de Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Abre tres editores para CSS, JavaScript y una superposición HTML. Los cambios se aplican mientras escribes.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Opcional. Apunta a un png, webp o svg para mostrar una imagen en lugar de una insignia de texto.",
  P: "PJ",
  PCT: "PCT",
  PD: "DIF",
  PTS: "PTS",
  "Page metadata": "Metadatos de la página",
  "Page source": "Código fuente de la página",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Pega un enlace a un png, webp o svg. Harbor lo usará para esta insignia en todos los lugares donde los streams muestran etiquetas de formato.",
  "Paste from clipboard": "Pegar del portapapeles",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Pega la dirección de cualquier lista pública de Letterboxd para añadirla como su propia fila.",
  "Paste the page address": "Pega la dirección de la página",
  "Pattern to match": "Patrón que debe coincidir",
  "Peek at a title on hover": "Ver un título al pasar el cursor",
  "Pick a badges.json that is already saved on this computer.":
    "Elige un badges.json que ya esté guardado en este equipo.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Elige todos los que quieras. Si no eliges ninguno, cuentan todos los géneros.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Elige el límite que tu conexión puede sostener. Los streams que necesiten más que esto quedan más abajo, para que Harbor deje de ofrecerte archivos que en realidad no puedes reproducir.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Elige los clubes que sigues y aquí quedarán fijados su próximo partido y su último resultado.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Elige los países de origen que sigues. Si no eliges ninguno, cuentan todos los países.",
  "Pick the services you care about. With none picked, every service counts.":
    "Elige los servicios que te interesan. Si no eliges ninguno, cuentan todos los servicios.",
  "Pick which corner of the poster the bookmark sits in.":
    "Elige en qué esquina del póster se coloca el marcador.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Elige en qué idiomas busca Harbor primero y cuáles usa como alternativa.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Elige a quién vigila esta regla. Si no eliges a nadie, cuentan todas las personas que sigues.",
  Picked: "Elegido",
  "Pin this competition": "Fijar esta competición",
  "Play opens the stream list so you pick the release yourself.":
    "Reproducir abre la lista de streams para que elijas tú la versión.",
  "Play starts the best-ranked stream straight away.":
    "Reproducir inicia de inmediato el stream mejor clasificado.",
  "Player config": "Configuración del reproductor",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Apunta Harbor a un enlace de paquete alojado, sube tus propias imágenes o importa un .zip. Harbor guarda el enlace, así que las imágenes siguen en manos de quien las creó.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Publica la alerta en el canal de Discord configurado en la pestaña Destinos.",
  "Prefer these sources": "Preferir estas fuentes",
  "Previous match": "Partido anterior",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "El modo público lee tu cuenta solo con tu nombre de usuario. Obtienes tu lista de pendientes, las películas que te gustaron, lo popular de esta semana y el Top 250, sin necesidad de contraseña.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Trae a Harbor todos los títulos de tu lista de pendientes de Trakt. Lo que ya esté guardado no se toca.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Trae a la fila lo que has visto a medias en Simkl, marcado con el logotipo de Simkl. Requiere una cuenta de Simkl conectada.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Trae a la fila lo que has visto a medias en Trakt, marcado con el logotipo de Trakt. Requiere una cuenta de Trakt conectada.",
  "Puts a small bookmark on posters you have already saved.":
    "Coloca un pequeño marcador en los pósteres que ya guardaste.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Muestra en pantalla el desfase actual mientras ajustas la sincronización de los subtítulos con Z o X, para que veas cuánto los has movido.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Muestra en la esquina del póster la puntuación que le diste a una película, siempre que Letterboxd tenga una tuya.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Lee el código fuente, abre una incidencia o haz un fork y envía un parche.",
  "Reading your environment details…": "Leyendo los detalles de tu entorno…",
  "Reading {host}...": "Leyendo {host}...",
  "Recommended: sign in with Plex": "Recomendado: inicia sesión con Plex",
  Red: "Rojo",
  "Red cards": "Tarjetas rojas",
  "Refresh every": "Actualizar cada",
  "Refresh this library": "Actualizar esta biblioteca",
  "Relay update available": "Hay una actualización de Relay disponible",
  "Remove from your teams": "Quitar de tus equipos",
  Renderer: "Renderizador",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Renderiza mpv integrado para que la reproducción ocurra dentro de Harbor. Desactívalo para abrirlo en una ventana aparte.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Dibuja los subtítulos con un peso mayor. Desactívalo para usar el peso normal de tu fuente.",
  "Reset size": "Restablecer tamaño",
  "Resolved from {host}": "Resuelto desde {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Deja el cursor sobre un póster para ver la puntuación, la sinopsis y las acciones rápidas sin abrirlo. Desactivado de forma predeterminada.",
  Role: "Rol",
  "Rule is active": "La regla está activa",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Los conjuntos de reglas traen un conjunto completo de insignias con su propia lógica de coincidencia. Las sustituciones de imágenes solo cambian las imágenes de las insignias integradas de Harbor. Cualquier enlace badges.json compartido también se importa aquí.",
  "Run your own relay": "Ejecuta tu propio relay",
  "Running version {version} of the Watch Together protocol.":
    "Ejecutando la versión {version} del protocolo Watch Together.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Ejecutando la versión {version}. El relay público de Harbor se actualiza solo, así que no tienes que hacer nada.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Ejecutando la versión {version}. Vuelve a desplegar para obtener las últimas correcciones de Watch Together. El aviso de la aplicación desaparece cuando la nueva versión esté activa.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Ejecuta una breve prueba de descarga contra Cloudflare y muestra aquí el resultado, para que elijas un límite acorde con tu línea real.",
  "SUBDL API key": "Clave de API de SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL no devuelve nada hasta que se guarde aquí una clave.",
  "Saturation and brightness": "Saturación y brillo",
  "Save as SVG": "Guardar como SVG",
  "Save the rule": "Guardar la regla",
  "Search channels": "Buscar canales",
  "Search rules": "Buscar reglas",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "Buscar funciona sin clave. Añadir una permite a Harbor alinear los subtítulos con el audio por sí solo.",
  "See which fixes are already in review before you start on one.":
    "Mira qué correcciones ya están en revisión antes de empezar con una.",
  "Seek dot": "Punto de desplazamiento",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Envía a Trakt todos los títulos de tu lista de pendientes de Harbor. Se puede repetir sin riesgo: Trakt omite lo que ya tiene.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Envía la alerta mediante el bot de Telegram configurado en la pestaña Destinos.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Se envía una sola vez a Stremboxd para obtener un token de inicio de sesión. Harbor nunca lo guarda.",
  "Set as home team": "Establecer como equipo local",
  "Shader files": "Archivos de shaders",
  "Shadow strength": "Intensidad de la sombra",
  "Shots on target": "Tiros a puerta",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Muestra una fila con los animes de tu lista de pendientes de Simkl.",
  "Show a row of the anime you are part way through.":
    "Muestra una fila con los animes que tienes a medias.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Muestra una fila con las películas de tu lista de pendientes de Simkl.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Muestra una fila con las series de tu lista de pendientes de Simkl.",
  "Show a row of the shows you are part way through.":
    "Muestra una fila con las series que tienes a medias.",
  "Show email address": "Mostrar dirección de correo",
  "Show the code editors": "Mostrar los editores de código",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Muestra un relleno más claro para lo que está en búfer o descargado por adelantado. Se oculta cuando el stream está totalmente en caché (punto verde).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Los iconos de la barra lateral reproducen una breve animación al pasar el cursor. Desactívalo para dejarlos como iconos estáticos.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Inicia sesión para sincronizar tu biblioteca, complementos e historial de reproducción con Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Inicia sesión con el modo completo para usar este catálogo.",
  "Sign out of Stremio": "Cerrar sesión en Stremio",
  "Signed in": "Sesión iniciada",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Sesión iniciada como {email}. Tu biblioteca, complementos e historial de reproducción se sincronizan con Stremio.",
  "Signed in. Enter your server address below.":
    "Sesión iniciada. Introduce abajo la dirección de tu servidor.",
  Daily: "Diario",
  Minutes: "Minutos",
  Hours: "Horas",
  Days: "Días",
  Weeks: "Semanas",
  "Refresh interval": "Intervalo de actualización",
  "Refresh unit": "Unidad de actualización",
  "No collections on these servers.": "No hay colecciones en estos servidores.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Inicia sesión en Letterboxd y desbloquea tu diario, la actividad de tus amigos y tus valoraciones.",
  "Simkl progress": "Progreso de Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Las filas de Simkl están desactivadas, así que ninguna de las filas de abajo aparece todavía en Inicio.",
  "Simple color mode": "Modo de color simple",
  "Space in use": "Espacio en uso",
  Starter: "Titular",
  "Starting soon": "Empieza pronto",
  "Still watching check-in": "Comprobación de «¿Sigues viendo?»",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Deja de sincronizar en este dispositivo. Tu biblioteca sigue a salvo en tu cuenta de Stremio.",
  "Streaming catalogs need a TMDB key": "Los catálogos de streaming necesitan una clave de TMDB",
  "Structured data": "Datos estructurados",
  "Subsource API key": "Clave de API de Subsource",
  "Subsource returns nothing until a key is saved here.":
    "Subsource no devuelve nada hasta que se guarde aquí una clave.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Cambia el control por una pegatina, un gato o lo que quieras.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Activa o desactiva todas las reglas que muestra la lista. Con una búsqueda activa, solo afecta a las coincidencias.",
  "Switch relay": "Cambiar de relay",
  T: "E",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb y RPDB aportan pósteres, imágenes y valoraciones. Añadir tus propias claves gratuitas hace que las imágenes carguen más rápido y de forma más completa.",
  "Test a stream title": "Probar un título de stream",
  "That pack could not be imported.": "No se pudo importar ese paquete.",
  "That page answered {status} and sent nothing back.":
    "Esa página respondió {status} y no devolvió nada.",
  "That page answered {status}, so there was nothing to read.":
    "Esa página respondió {status}, así que no había nada que leer.",
  "That page sent back no readable content.": "Esa página no devolvió contenido legible.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "La última batalla ya emitió su último episodio, así que sale de la fila y vuelve cuando llegue uno nuevo.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "La última batalla se queda en la fila con una cuenta atrás en ámbar hasta el siguiente episodio.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "La etiqueta A continuación aparece {lead} antes del final. La barra muestra los últimos tres minutos.",
  "The account identifier Stremio uses for your library and addon collection.":
    "El identificador de cuenta que Stremio usa para tu biblioteca y tu colección de complementos.",
  "The address of the streaming server, including its port.":
    "La dirección del servidor de streaming, con su puerto.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "La barra llega hasta el {pct} por ciento. Todo lo que pasa de la marca es amplificación.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "La interfaz que dibujó abiyyu para el reproductor: controles de reproducción, subtítulos, shaders y el resto.",
  "The color of the panel behind the text.": "El color del panel detrás del texto.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Los tonos más oscuros se aplanan juntos, que es como se comporta realmente un LCD.",
  "The fill color of the subtitle letters themselves.":
    "El color de relleno de las propias letras de los subtítulos.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "La parte rellena de la línea de tiempo. Por defecto sigue el color de acento de Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "El texto completo de cada licencia del software que se distribuye con Harbor. Selecciona cualquier entrada para guardar una copia.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "El nombre de tu dirección de perfil, letterboxd.com/tu-nombre.",
  "The principal open source components Harbor is built from.":
    "Los principales componentes de código abierto con los que está construido Harbor.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "La versión que Harbor vigila. Todo lo demás de esta página la va acotando.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "La sombra es lo que mantiene legibles el título y los botones. Si la bajas demasiado, el texto empieza a competir con la imagen.",
  "The sidebar set. Click any one to save the SVG.":
    "El conjunto de la barra lateral. Haz clic en cualquiera para guardar el SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "El pequeño indicador en pantalla que aparece mientras ajustas la sincronización de los subtítulos con Z y X durante la reproducción. La sincronización automática está en la pestaña Sincronización.",
  "The stroke or halo drawn behind the letters.":
    "El contorno o halo dibujado detrás de las letras.",
  "The text Harbor prints on the badge, for example REMUX.":
    "El texto que Harbor imprime en la insignia, por ejemplo REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Esta fuente no está disponible para los subtítulos con estilo (ASS). Vuelve a importarla como archivo TTF u OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "La tipografía con la que se dibujan los subtítulos. Añade tu propio archivo TTF, OTF o WOFF si ninguna de estas te convence.",
  "The volume bar stops at 100 percent. No boost is available.":
    "La barra de volumen se detiene en el 100 por ciento. No hay amplificación disponible.",
  "Then notify": "Luego avisar",
  "These organisations provide their services to Harbor at no cost.":
    "Estas organizaciones prestan sus servicios a Harbor sin coste.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Estas filas están activadas pero ocultas en tu página de inicio. Elige Mostrar para recuperar una.",
  "This badge is hidden everywhere streams show format chips.":
    "Esta insignia está oculta en todos los lugares donde los streams muestran etiquetas de formato.",
  "This badge uses art you picked instead of Harbor's default.":
    "Esta insignia usa una imagen que elegiste en lugar de la predeterminada de Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Esto no se puede deshacer. Tendrías que desplegar un relay nuevo.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Esto elimina esas entradas de tu biblioteca. Si las reproduces de nuevo, se vuelven a añadir.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Repite tu propia imagen a lo largo de la línea de tiempo en lugar de un relleno liso.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Títulos que tienes a medias en tus descargas locales, incluso sin conexión.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Progreso de Trakt",
  Trigger: "Desencadenante",
  "Turn on AniList comments first.": "Activa primero los comentarios de AniList.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Desactívalo para conservar la regla pero que deje de enviar nada por ahora.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Si lo activas, Harbor vigila solo los canales de TV en vivo que marcaste con estrella. Desactivado significa todos los canales de tus listas.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Al activarlo, tus catálogos de Letterboxd se añaden a la página de inicio y un panel de Letterboxd a cada página de película.",
  "Type any release name here to see what Harbor would badge it with.":
    "Escribe aquí el nombre de cualquier versión para ver con qué insignias la marcaría Harbor.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "No disponible mientras Seguir viendo es privado para cada perfil, porque el progreso de Simkl se comparte entre todos los perfiles de esta cuenta.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "No disponible mientras Seguir viendo es privado para cada perfil, porque el progreso de Trakt se comparte entre todos los perfiles de esta cuenta.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "No disponible mientras Seguir viendo es privado para cada perfil.",
  "Unpin this competition": "Dejar de fijar esta competición",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Hasta 3840 × 2160 cuando la fuente lo ofrece. Tarda un poco más en empezar.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Las subidas se quedan en este equipo. Mantén el archivo por debajo de 250 KB.",
  "Use for this fixture": "Usar para este partido",
  "Using these": "En uso",
  "Video element": "Elemento de vídeo",
  "Warming up…": "Calentando…",
  "What the sidebar icons do when you land on them.":
    "Lo que hacen los iconos de la barra lateral cuando te posas sobre ellos.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Cómo se llama esta regla en tu lista. Si lo dejas vacío, Harbor la nombra según el desencadenante.",
  "Where Play looks first": "Dónde busca primero Reproducir",
  "Where a subtitle line sits across the width of the video.":
    "Dónde se sitúa una línea de subtítulo a lo ancho del vídeo.",
  "Where badges come from": "De dónde vienen las insignias",
  "Yellow cards": "Tarjetas amarillas",
  "You have not added any favourites yet": "Aún no has añadido ningún favorito",
  "Your AniList account": "Tu cuenta de AniList",
  "Your Trakt account": "Tu cuenta de Trakt",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "El progreso de tu propia cuenta de Harbor. La fuente principal para casi todo el mundo.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Tus preferencias, el estado del diseño y pequeñas cachés de consulta. Vaciar las cachés reduce esto.",
  at: "en",
  icons: "iconos",
  "in 4d 6h": "en 4 d 6 h",
  "in {d}d": "en {d} d",
  "in {d}d {h}h": "en {d} d {h} h",
  "in {h}h": "en {h} h",
  "in {h}h {m}m": "en {h} h {m} min",
  "in {m}m": "en {m} min",
  "in {n}m": "en {n} min",
  "in {n}s": "en {n} s",
  "nowhere yet": "todavía en ningún sitio",
  "{count} installed. Their results are merged in with everything else.":
    "{count} instalados. Sus resultados se combinan con todo lo demás.",
  "{count} installed. Their results are merged in with everything else.#one":
    "{count} instalado. Sus resultados se combinan con todo lo demás.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} de {n} activados",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} insignias usan imágenes que elegiste en lugar de las predeterminadas de Harbor.",
  "{n} badges use art you picked instead of Harbor's default.#one":
    "{n} insignia usa una imagen que elegiste en lugar de la predeterminada de Harbor.",
  "{n} badges, by {name}": "{n} insignias, de {name}",
  "{n} badges, by {name}#one": "{n} insignia, de {name}",
  "{n} films.": "{n} películas.",
  "{n} films.#one": "{n} película.",
  "{n} followed": "{n} seguidos",
  "{n} followed#one": "{n} seguido",
  "{n} found": "{n} encontrados",
  "{n} found#one": "{n} encontrado",
  "{n} images in that pack could not be loaded.":
    "No se pudieron cargar {n} imágenes de ese paquete.",
  "{n} images in that pack could not be loaded.#one":
    "No se pudo cargar {n} imagen de ese paquete.",
  "{n} seconds": "{n} segundos",
  "{n} seconds#one": "{n} segundo",
  "{n}x card width": "{n}x el ancho de la tarjeta",
  "{trigger}. Sends to {channels}.": "{trigger}. Se envía a {channels}.",
  "Player controls in Big Picture": "Controles del reproductor en Big Picture",
  Desktop: "Escritorio",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Descarga el torrent completo en segundo plano a la caché de streams de Harbor mientras ves, incluso en pausa, para que los remuxes grandes se precarguen. Solo P2P: los streams de debrid y otros HTTPS se quedan en memoria y nunca se escriben en disco. Usa más disco y ancho de banda; se borra al cambiar o cerrar.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Calcula la caché según la memoria de este equipo: alrededor de 1/16 de la RAM, entre 256 MB y 1 GB, repartida 75 % por delante y 25 % por detrás. Recomendado para la mayoría de las conexiones.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Memoria máxima usada para el vídeo en búfer, por delante y por detrás.",
  "Capped to {size} to protect memory.": "Limitado a {size} para proteger la memoria.",
  "Sign out of Nuvio": "Cerrar sesión en Nuvio",
  "Sign in to Nuvio": "Iniciar sesión en Nuvio",
  "Sign in to Nuvio to open your profile.": "Inicia sesión en Nuvio para abrir tu perfil.",
  "Paused on PublicMetaDB": "En pausa en PublicMetaDB",
  "Airing soon": "Se emite pronto",
  "in {days}d {hours}h": "en {days} d {hours} h",
  "in {hours}h {minutes}m": "en {hours} h {minutes} min",
  "in {minutes}m": "en {minutes} min",
  "Browse by Country": "Explorar por país",
  "The canon": "El canon",
  "Layout Style": "Estilo de diseño",
  "In {n} days": "En {n} días",
  "In {n} days#one": "En {n} día",
  "In {d}d {h}h {m}m": "En {d} d {h} h {m} min",
  "In {h}h {m}m": "En {h} h {m} min",
  "In {n} min": "En {n} min",
  "My Groups": "Mis grupos",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Aprueba Harbor en tu navegador y vuelve aquí. Si Harbor no se abre automáticamente, usa Abrir Harbor en la página de confirmación o pega el código de abajo.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "Esperando en el navegador...",
  "Sign in with Nuvio": "Iniciar sesión con Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Abre nuvio.tv/link en tu navegador. Introduce el código o aprueba en línea.",
  "Show chapter marks on seekbar": "Mostrar marcas de capítulo en la barra de reproducción",
  "Remove profile PIN": "Quitar el PIN del perfil",
  "Confirm your current PIN to remove protection.":
    "Confirma tu PIN actual para quitar la protección.",
  "Enter PIN to delete": "Introduce el PIN para eliminar",
  "Nuvio account": "Cuenta de Nuvio",
  "Use primary addons": "Usar los complementos del perfil principal",
  "Inherit installed addons and providers configured by the primary profile.":
    "Hereda los complementos y proveedores instalados y configurados por el perfil principal.",
  "Use separate addons": "Usar complementos propios",
  "Install and configure independent addons and providers for this profile.":
    "Instala y configura complementos y proveedores independientes para este perfil.",
  "Pick a 4-digit PIN to lock this profile.":
    "Elige un PIN de 4 dígitos para bloquear este perfil.",
  "Enter the 4-digit PIN to edit this profile.":
    "Introduce el PIN de 4 dígitos para editar este perfil.",
  "Set up Live TV to watch these events.": "Configura la TV en vivo para ver estos eventos.",
  "mpv could not start": "mpv no se pudo iniciar",
  "Playing in your mpv": "Reproduciendo en tu mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor mantiene tu progreso sincronizado mientras se reproduce. Cierra mpv para volver aquí.",
  "Bringing your Nuvio library?": "¿Traes tu biblioteca de Nuvio?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Conecta Nuvio para sincronizar tus perfiles, lista de pendientes y complementos.",
  "Open Nuvio settings": "Abrir ajustes de Nuvio",
  "Backdrop mosaic": "Mosaico de fondo",
  "Backdrop zoom": "Zoom del fondo",
  "Snapshot {date}": "Instantánea del {date}",
  "Inducted {year}": "Incorporada en {year}",
  Credits: "Créditos",
  "Essay by {name}": "Ensayo de {name}",
  "Essay from the Library": "Ensayo de la Biblioteca",
  "Showing {shown} of {total} from the last snapshot.":
    "Mostrando {shown} de {total} de la última instantánea.",
  "Spine {n}": "Lomo n.º {n}",
  "Film Registry": "Registro de Cine",
  "One other screen version": "Otra versión en pantalla",
  "{n} other screen versions": "{n} versiones más en pantalla",
  "{n} other screen versions#one": "{n} versión más en pantalla",
  Television: "Televisión",
  Private: "Privado",
  "Remove {title} from {list} on PMDB": "Quitar {title} de {list} en PMDB",
  "Add {title} to {list} on PMDB": "Añadir {title} a {list} en PMDB",
  "In PMDB": "En PMDB",
  "Add to PMDB": "Añadir a PMDB",
  "No Season": "Sin temporada",
  "One episode · Apple Podcasts": "Un episodio · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} episodios · Apple Podcasts",
  "{n} episodes · Apple Podcasts#one": "{n} episodio · Apple Podcasts",
  "Based on": "Basada en",
  Soundtrack: "Banda sonora",
  "Discussed on": "Comentada en",
  "Cinema release": "Estreno en cines",
  "Digital release": "Estreno digital",
  "Remove from {list} on PMDB": "Quitar de {list} en PMDB",
  "Add to {list} on PMDB": "Añadir a {list} en PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Digital",
  "Shot on": "Rodada con",
  Camera: "Cámara",
  Cameras: "Cámaras",
  Lens: "Objetivo",
  Lenses: "Objetivos",
  "Film stock": "Tipo de película",
  Finish: "Acabado",
  "Shares crew with 1 other film": "Comparte equipo con otra película",
  "Shares crew with {n} other films": "Comparte equipo con {n} películas más",
  "Shares crew with {n} other films#one": "Comparte equipo con {n} película más",
  "Shares crew with": "Comparte equipo con",
  "Three or more of the same crew": "Tres o más del mismo equipo",
  "Same source": "Misma fuente",
  "Shares {n} crew": "Comparte {n} miembros del equipo",
  "Shares {n} crew#one": "Comparte {n} miembro del equipo",
  "Synced to Nuvio Cloud": "Sincronizado con Nuvio Cloud",
  Setting: "Ambientación",
  Period: "Época",
  "The series that carried {name} beyond its own borders":
    "La serie que llevó a {name} más allá de sus fronteras",
  "The films that carried {name} beyond its own borders":
    "Las películas que llevaron a {name} más allá de sus fronteras",
  "1 title from {name}": "1 título de {name}",
  "{n} titles from {name}": "{n} títulos de {name}",
  "{n} titles from {name}#one": "{n} título de {name}",
  "The country's biggest names, ranked across their whole careers":
    "Los mayores nombres del país, clasificados a lo largo de toda su carrera",
  "The directors from {name}, ranked across their whole careers":
    "Los directores de {name}, clasificados a lo largo de toda su carrera",
  "Top ten films of {year}": "Las diez mejores películas de {year}",
  "Classic layout": "Diseño clásico",
  "Grid layout": "Diseño en cuadrícula",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Inicia sesión en tu cuenta de Nuvio para sincronizar Seguir viendo y el historial de reproducción.",
  "Back to My Groups": "Volver a Mis grupos",
  "Edit group": "Editar grupo",
  "Add to Home": "Añadir a Inicio",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "¿Eliminar este grupo? Las listas originales de MDBList y Trakt no se modificarán.",
  "Enter an MDBList or Trakt list URL.": "Introduce una URL de lista de MDBList o Trakt.",
  "This list is already in this group.": "Esta lista ya está en este grupo.",
  "MDBList or Trakt list URL": "URL de lista de MDBList o Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Añade una lista de MDBList o Trakt para empezar a llenar este grupo.",
  "Edit list": "Editar lista",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Elige una imagen PNG, JPEG o WebP de menos de 10 MB.",
  "Could not read this image.": "No se pudo leer esta imagen.",
  "This image is too large. Choose a smaller image.":
    "Esta imagen es demasiado grande. Elige una más pequeña.",
  "New group": "Nuevo grupo",
  "Use an HTTPS image URL or upload an image.": "Usa una URL de imagen HTTPS o sube una imagen.",
  "Group name": "Nombre del grupo",
  "Group artwork": "Imagen del grupo",
  "Group artwork preview": "Vista previa de la imagen del grupo",
  "Leave the image empty to use the Harbor logo.":
    "Deja la imagen vacía para usar el logotipo de Harbor.",
  "Could not load this list.": "No se pudo cargar esta lista.",
  "Back to group": "Volver al grupo",
  "This list is empty.": "Esta lista está vacía.",
  "Added 1 new title from your folders": "Se añadió 1 título nuevo de tus carpetas",
  "Added {n} new titles from your folders": "Se añadieron {n} títulos nuevos de tus carpetas",
  "Added {n} new titles from your folders#one": "Se añadió {n} título nuevo de tus carpetas",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Crea un grupo, elige su imagen y organiza dentro listas de MDBList y Trakt.",
  "{n} lists": "{n} listas",
  "{n} lists#one": "{n} lista",
  "Unavailable list": "Lista no disponible",
  "PublicMetaDB list": "Lista de PublicMetaDB",
  "Default list": "Lista predeterminada",
  "Set as default": "Establecer como predeterminada",
  "Refresh PublicMetaDB lists": "Actualizar las listas de PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Tu lista predeterminada de PublicMetaDB no está disponible. Selecciona una lista y establécela como predeterminada.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "«Añadir a PMDB» guarda en tu lista predeterminada. Explorar otra lista no la cambia.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Tu primer «Añadir a PMDB» creará una lista de pendientes privada.",
  "This PublicMetaDB list is empty.": "Esta lista de PublicMetaDB está vacía.",
  "{n} in your Nuvio library": "{n} en tu biblioteca de Nuvio",
  "Release to place": "Suelta para colocar",
  "Born today": "Nacidos hoy",
  "Seen all {total} films": "Has visto las {total} películas",
  "Seen {n} of {total} films": "Has visto {n} de {total} películas",
  Editing: "Montaje",
  "Production Design": "Diseño de producción",
  "Costume Design": "Diseño de vestuario",
  "Searching streams": "Buscando streams",
  "Sources unavailable": "Fuentes no disponibles",
  "The service refused the request, so there was nothing for the plugin to return.":
    "El servicio rechazó la solicitud, así que el plugin no tenía nada que devolver.",
  "No synopsis yet.": "Aún no hay sinopsis.",
  "Return to playback": "Volver a la reproducción",
  "You just finished": "Acabas de terminar",
  "Closing in {n}s": "Se cierra en {n} s",
  "Arrange the plugin tab": "Organizar la pestaña de plugins",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Esto organiza la página Todos los plugins. Un plugin individual sigue mostrando sus propias filas tal como las informa.",
  "No plugin has any rows to arrange.": "Ningún plugin tiene filas que organizar.",
  "All plugins": "Todos los plugins",
  "Filter plugins...": "Filtrar plugins...",
  "Results for {q}": "Resultados para {q}",
  "Search the plugins for a title": "Buscar un título en los plugins",
  "No plugin has anything for that title.": "Ningún plugin tiene nada para ese título.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Todas las filas están ocultas. Usa Organizar para recuperar una.",
  "No plugin catalogs yet": "Aún no hay catálogos de plugins",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Instala un plugin que ofrezca filas propias y aparecerán aquí como filas de pósteres.",
  "Manage plugins": "Gestionar plugins",
  Anyone: "Cualquiera",
  Selected: "Seleccionado",
  "Account Provider": "Proveedor de cuenta",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Elige qué servicio de streaming gestiona tu identidad activa, perfiles, progreso de reproducción y complementos.",
  "Connected as {email}": "Conectado como {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Usa el backend en la nube de Stremio. Tu biblioteca, los complementos de streaming instalados y el historial oficial se mantienen sincronizados con tu cuenta de Stremio.",
  "Single cloud account": "Cuenta única en la nube",
  "Stremio Addon Protocol": "Stremio Addon Protocol",
  "Harbor local profiles": "Perfiles locales de Harbor",
  "Connect Stremio": "Conectar Stremio",
  "Select Stremio": "Seleccionar Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Usa el backend en la nube de Nuvio. Sincroniza hasta 6 perfiles en la nube, bloqueos con PIN en el servidor, Seguir viendo por perfil y complementos heredados del perfil principal.",
  "6 cloud profiles": "6 perfiles en la nube",
  "Cloud PIN protection": "Protección con PIN en la nube",
  "Isolated continue watching": "Seguir viendo aislado",
  "Connect Nuvio": "Conectar Nuvio",
  "Select Nuvio": "Seleccionar Nuvio",
  "How Account Provider works:": "Cómo funciona el proveedor de cuenta:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Al seleccionar un proveedor, tus perfiles, historial de reproducción y complementos pasan al ecosistema de ese proveedor. Ambas cuentas siguen autenticadas, así que puedes cambiar entre ellas cuando quieras sin perder datos.",
  "Profile name is synced directly with your Nuvio account.":
    "El nombre del perfil se sincroniza directamente con tu cuenta de Nuvio.",
  "Reset to Nuvio avatar": "Restablecer al avatar de Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Inicia sesión o vincula en nuvio.tv/link para sincronizar perfiles, lista de pendientes y complementos.",
  "Connected to Nuvio": "Conectado a Nuvio",
  "Nuvio Account ID": "ID de cuenta de Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Identificador único de tu cuenta de Nuvio en la nube.",
  "Stops syncing with your Nuvio account on this device.":
    "Deja de sincronizar con tu cuenta de Nuvio en este dispositivo.",
  "Sync with Nuvio Profile": "Sincronizar con el perfil de Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Vincula este perfil de Harbor ({name}) a una ranura concreta de perfil de Nuvio en la nube. El progreso de reproducción y Seguir viendo seguirán aislados en este perfil.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio admite hasta 6 perfiles en la nube con Seguir viendo aislado, complementos sincronizados y bloqueos con PIN.",
  "Connect Nuvio account": "Conectar cuenta de Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Elige un perfil para cambiar. Puedes editar los detalles y ajustes de tu propio perfil.",
  "Sync profiles now": "Sincronizar perfiles ahora",
  "Syncing...": "Sincronizando...",
  "Nuvio collection": "Colección de Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Conecta primero tu cuenta de Nuvio. Tus complementos instalados se sincronizan desde allí.",
  "Pulled from your Nuvio account.": "Obtenido de tu cuenta de Nuvio.",
  "Addon collection mode": "Modo de colección de complementos",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Elige si Nuvio funciona con sus propios complementos aislados o se combina con tu biblioteca de Stremio.",
  "Maintain separate addons": "Mantener complementos separados",
  Isolated: "Aislado",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Mantiene una lista de complementos independiente para Nuvio. Los complementos de Stremio se mantienen aparte y no se filtrarán a las páginas de Nuvio ni a las fuentes de streaming de la reproducción.",
  "Display combined addons": "Mostrar los complementos combinados",
  "With tags": "Con etiquetas",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Muestra juntos los complementos de Nuvio y de Stremio en tu biblioteca, con etiquetas de origen [Nuvio] y [Stremio] en el gestor de complementos y en las fuentes de streaming.",
  "Privileges for secondary profiles": "Privilegios de los perfiles secundarios",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "De forma predeterminada, los perfiles secundarios solo pueden personalizar su propio perfil y sus preferencias. Puedes darles permiso para realizar las acciones administrativas de abajo.",
  "Allow adding new profiles": "Permitir añadir perfiles nuevos",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Muestra el botón «+ Añadir perfil» en Ajustes y en «¿Quién está viendo?» para los perfiles secundarios.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Este archivo está en OneDrive. Si «Archivos a petición» está activado, el archivo es un marcador de posición en la nube hasta que se descargue. Haz clic en él con la tecla Control en Finder y elige",
  "Allow configuring the profile prompt": "Permitir configurar la pregunta de perfil",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Permite que los perfiles secundarios cambien cuándo Harbor pregunta quién está viendo y si suena el sonido del perfil.",
  "Allow switching account provider": "Permitir cambiar el proveedor de cuenta",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Permite que los perfiles secundarios accedan a la pestaña Proveedor de cuenta y cambien entre los modos Stremio y Nuvio.",
  "Allow managing Harbor account": "Permitir gestionar la cuenta de Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Permite que los perfiles secundarios accedan a la pestaña de la cuenta de Harbor para ver el estado de sincronización y gestionar las credenciales en la nube.",
  "Allow managing Stremio & Nuvio account": "Permitir gestionar la cuenta de Stremio y Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Permite que los perfiles secundarios accedan a la pestaña de la cuenta de Stremio o Nuvio para ver credenciales, asignación de perfiles, enlaces de instalación y complementos sincronizados.",
  "Allow signing out of Stremio & Nuvio from menu":
    "Permitir cerrar sesión en Stremio y Nuvio desde el menú",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Permite que los perfiles secundarios desconecten o cierren la sesión de la cuenta raíz de Stremio o Nuvio desde el menú de perfil de la esquina superior derecha.",
  "Account provider": "Proveedor de cuenta",
  "Accessible for primary profile": "Accesible para el perfil principal",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Los ajustes del proveedor de cuenta permiten cambiar entre Stremio y Nuvio. Esta acción está restringida al perfil principal.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "La gestión de la cuenta maestra de Harbor en la nube está restringida al perfil principal.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Las credenciales de la cuenta de Nuvio, la asignación de ranuras de perfil y los complementos en la nube están restringidos al perfil principal.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Las credenciales de la cuenta de Stremio, los enlaces de instalación y los complementos sincronizados están restringidos al perfil principal.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Para acceder a los ajustes administrativos de la cuenta, cambia al perfil principal o pide que el perfil principal habilite los permisos en Ajustes > Perfiles > Privilegios de los perfiles secundarios.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Conecta tu cuenta de Nuvio para sincronizar el progreso de reproducción, las ranuras de perfil y los complementos.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor obtiene los complementos configurados en tu perfil de Nuvio.",
  "Smoothed frame rate": "Frecuencia de imagen suavizada",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Duplicar es lo más limpio: una película de 24 fps pasa a exactamente 48, así que todos los fotogramas quedan espaciados por igual. Los 60 fijos no dividen bien 24 y son la causa habitual de parpadeos o movimiento entrecortado.",
  "Turn on SVP above to choose the frame rate.":
    "Activa SVP arriba para elegir la frecuencia de imagen.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "Igualar a la pantalla",
  "Autoplay trailer resolution": "Resolución del tráiler automático",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Resolución de los tráileres que se reproducen automáticamente en Inicio y en las páginas de detalles. Las resoluciones más altas pueden tardar más en empezar.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Idioma preferido para los títulos de anime que se muestran en tarjetas, en el selector y en tu presencia de Discord.",
  "Nuvio library": "Biblioteca de Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "El progreso de tu propia cuenta de Nuvio. La fuente principal para casi todo el mundo.",
  "PublicMetaDB progress": "Progreso de PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Trae a la fila lo que has visto a medias en PublicMetaDB, marcado con el logotipo de PublicMetaDB. Requiere una cuenta de PublicMetaDB conectada.",
  "Keep folders up to date": "Mantener las carpetas al día",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Revisa las carpetas que ya están en tu biblioteca cuando la abres y añade lo nuevo que encuentre. Los títulos que ya tienes no se tocan, incluidos los que corregiste con Identificar.",
  "mpv window": "Ventana de mpv",
  "External player": "Reproductor externo",
  "Play in my own mpv": "Reproducir en mi propio mpv",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Abre los vídeos en tu mpv instalado, con tu propio mpv.conf, scripts y teclas. Harbor lo sigue para guardar tu progreso y marcar los episodios como vistos.",
  "mpv location": "Ubicación de mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "El programa mpv que se abrirá. Déjalo vacío para usar el mpv de tu PATH.",
  "mpv options": "Opciones de mpv",
  "Extra command line options passed to mpv. Optional.":
    "Opciones adicionales de línea de comandos que se pasan a mpv. Opcional.",
  "Picture in picture": "Imagen en imagen",
  "Picture in picture style": "Estilo de imagen en imagen",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "Cambiar tamaño reduce la propia ventana de Harbor, así que la aplicación se reduce con ella. Independiente mueve el vídeo a su propia ventana flotante y te devuelve Harbor, para que sigas navegando mientras se reproduce.",
  Resize: "Cambiar tamaño",
  Detached: "Independiente",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor no pudo iniciar el entorno de ejecución que necesitan las extensiones de Android. Reinstala Harbor o instala Java 17 o posterior e inténtalo de nuevo.",
  "Plugins are disabled for this installation.":
    "Los plugins están desactivados en esta instalación.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Esto no parece un repositorio de plugins. Harbor lee sus propios manifiestos de plugins, manifiestos de scripts de proveedor y repositorios de extensiones de Android.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Eso es un enlace de aplicación, no una dirección web. Abre el repositorio en un navegador y pega el enlace https de su archivo JSON.",
  "This kind of extension can only be installed in the desktop app.":
    "Este tipo de extensión solo se puede instalar en la aplicación de escritorio.",
  "Could not install: {error}": "No se pudo instalar: {error}",
  "Stopped after {n} failures.": "Se detuvo tras {n} fallos.",
  "Stopped after {n} failures.#one": "Se detuvo tras {n} fallo.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Los plugins buscan streams en sitios que Harbor no conoce. Todo lo que hay aquí lo instalaste tú, desde repositorios que elegiste.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Pausa o reanuda todos los plugins a la vez, sin quitar nada. El interruptor de abajo decide dónde se les consulta.",
  "Use plugins outside the Plugins page": "Usar plugins fuera de la página Plugins",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Permite consultar también desde Inicio, Descubrir, Catálogos, la búsqueda y el botón Reproducir a las extensiones de Android, que montan filas propias. Un plugin sin filas propias no tiene otro lugar donde encontrarse, así que se le consulta de todos modos.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Permite que la descarga automática y la precarga del siguiente episodio también consulten los plugins. Desactivado, los plugins quedan fuera del trabajo en segundo plano.",
  "Show languages on plugin posters": "Mostrar idiomas en los pósteres de plugins",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Algunos plugins ponen en el título de una entrada todo lo que incluye, así que los idiomas aparecen en el título. Harbor los extrae y marca el póster con ellos. Solo se muestra cuando el plugin lo proporciona.",
  "Show quality on plugin posters": "Mostrar calidad en los pósteres de plugins",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Marca las resoluciones que nombra la entrada de un plugin, de mejor a peor, y cuenta el resto. Solo se muestra cuando el plugin lo proporciona.",
  "Refresh all": "Actualizar todo",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Ejecuta todos los plugins que Harbor había dejado de usar. El que responda vuelve; los demás siguen en pausa.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Pega el enlace del manifiesto de un repositorio de confianza. Harbor lee tal cual sus propios repositorios de plugins, de scripts de proveedor y de extensiones de Android, y no instala nada hasta que lo decidas.",
  "Reopen playing broadcasts after changing this setting.":
    "Vuelve a abrir las emisiones en reproducción después de cambiar este ajuste.",
  "Please enter your PublicMetaDB API key": "Introduce tu clave de API de PublicMetaDB",
  "Invalid API key or unable to reach PublicMetaDB":
    "Clave de API no válida o no se puede acceder a PublicMetaDB",
  "Connection failed. Check your network or API key":
    "Falló la conexión. Comprueba tu red o la clave de API",
  "Connection verified": "Conexión verificada",
  "Connection failed": "Falló la conexión",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Sigue tu historial de reproducción y sincroniza los puntos de reanudación con PublicMetaDB. Genera una clave de API en los ajustes de tu perfil de PublicMetaDB para conectar.",
  "Username (optional)": "Nombre de usuario (opcional)",
  "e.g. username": "p. ej., usuario",
  "API Key": "Clave de API",
  "Hide key": "Ocultar clave",
  "Show key": "Mostrar clave",
  "Connect PublicMetaDB": "Conectar PublicMetaDB",
  "Get an API key": "Obtener una clave de API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor registrará tu progreso de reproducción y sincronizará el historial con PublicMetaDB.",
  "Tracking & Scrobble": "Seguimiento y registro",
  "Scrobble playback progress": "Registrar el progreso de reproducción",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Guarda automáticamente los puntos de reanudación y marca como completados los elementos en PublicMetaDB mientras ves.",
  "Show in Continue Watching": "Mostrar en Seguir viendo",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Incluye los puntos de reanudación de PublicMetaDB en la fila Seguir viendo de Inicio de Harbor.",
  "Account & Connection": "Cuenta y conexión",
  "PublicMetaDB username": "Nombre de usuario de PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Perfil vinculado a publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Define tu nombre de usuario para enlazar directamente a tu perfil público.",
  "Set username": "Establecer nombre de usuario",
  "Verify connection": "Verificar conexión",
  "Test that your stored API key is still valid and reachable.":
    "Comprueba que tu clave de API guardada sigue siendo válida y accesible.",
  "Testing...": "Probando...",
  "Test Connection": "Probar conexión",
  "Disconnect PublicMetaDB?": "¿Desconectar PublicMetaDB?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "El registro de reproducción y la sincronización de puntos de reanudación con PublicMetaDB se detendrán para este perfil.",
  "Choose trailer playback quality.": "Elige la calidad de reproducción del tráiler.",
  Seconds: "Segundos",
  sec: "s",
  "More like this at the end": "Más como esto, al final",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Muestra recomendaciones cuando termina una película, el final de una serie o una película de anime. Al final, la tarjeta ocupa toda la pantalla; antes del final, la película se reduce a una esquina y sigue reproduciéndose detrás.",
  "Custom lead time": "Antelación personalizada",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Escribe un tiempo exacto de hasta 30 minutos. Solo minutos cuenta como 00 segundos; solo segundos cuenta como 0 minutos.",
  Countdown: "Cuenta atrás",
  "Act automatically if nothing is chosen before time runs out.":
    "Actúa automáticamente si no se elige nada antes de que se agote el tiempo.",
  "Countdown length": "Duración de la cuenta atrás",
  "How long Harbor waits before acting on the countdown.":
    "Cuánto espera Harbor antes de actuar al terminar la cuenta atrás.",
  "{n}s": "{n} s",
  "When the countdown ends": "Cuando termina la cuenta atrás",
  "Close the player, or start whichever recommendation is focused.":
    "Cierra el reproductor o inicia la recomendación que tenga el foco.",
  "Play focused": "Reproducir la que tiene el foco",
  "Episode and season metadata": "Metadatos de episodios y temporadas",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Listas de episodios en caché, detalles de temporadas y referencias de imágenes. Se reconstruye mientras navegas.",
  "{n} entries": "{n} entradas",
  "{n} entries#one": "{n} entrada",
  "{n} cache hits": "{n} aciertos de caché",
  "{n} cache hits#one": "{n} acierto de caché",
  "{n} cache misses": "{n} fallos de caché",
  "{n} cache misses#one": "{n} fallo de caché",
  "Poster thumbnails": "Miniaturas de pósteres",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Miniaturas de episodios y pósteres, conservadas hasta 30 días con un límite de 2 GB. Se reconstruyen mientras navegas.",
  "{size} across {n} files": "{size} en {n} archivos",
  "{size} across {n} files#one": "{size} en {n} archivo",
  "How often Harbor re-reads this library automatically.":
    "Cada cuánto vuelve Harbor a leer esta biblioteca automáticamente.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Si ibas a enviar algo, envíalo a Stremio arriba o a una de las organizaciones benéficas de abajo. Todas hacen más bien con ello.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Apoya a Stremio o dona a cualquiera de las organizaciones benéficas de abajo y la insignia aparecerá en tu perfil.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.": "Ajustes temporales de temporada para Spooktober.",
  "Spooktober banner": "Banner de Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Oculta el banner, déjalo pequeño en la esquina superior derecha del destacado o muestra el banner completo debajo del destacado.",
  "Small - Top Right": "Pequeño - arriba a la derecha",
  "Below hero": "Debajo del destacado",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Cambia por separado el tamaño de los encabezados de fila, los títulos bajo las tarjetas de póster y el título del reproductor. También puedes encabezar el título del reproductor con el nombre de la serie en lugar del episodio.",
  "Card title size": "Tamaño del título de la tarjeta",
  "Movie and TV show titles beneath poster cards.":
    "Títulos de películas y series bajo las tarjetas de póster.",
  "Card title preview": "Vista previa del título de la tarjeta",
  "The Lord of the Rings: The Fellowship of the Ring":
    "El Señor de los Anillos: La Comunidad del Anillo",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Inicia sesión primero en Nuvio para que Harbor sepa qué lista de pendientes sincronizar.",
  "Prize pool": "Bolsa de premios",
  "Match list only; bracket structure is not available for this title.":
    "Solo lista de partidos; la estructura del cuadro no está disponible para este título.",
  "Race time": "Tiempo de carrera",
  "Average speed (mph)": "Velocidad media (mph)",
  Leader: "Líder",
  "Full score": "Marcador final",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Eliminado en este dispositivo. No se pudo borrar parte del progreso de reproducción de los proveedores.",
  "Also clear provider playback progress":
    "Borrar también el progreso de reproducción de los proveedores",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Al descartar una tarjeta de Seguir viendo, borra también su posición de reproducción guardada en todos los proveedores conectados. El historial, las valoraciones y los estados de la lista de pendientes no cambian.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "No hay fuente de guía para esta lista. Añade una URL de EPG para ver la programación.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Guía no disponible. Comprueba la fuente de EPG o actualiza la lista.",
  "Move subtitles above player controls":
    "Subir los subtítulos sobre los controles del reproductor",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Eleva los subtítulos mientras se muestran los controles del reproductor para que estos nunca los tapen. Los subtítulos que ya colocaste más arriba se quedan donde están.",
  "Seekr · preview thumbnails": "Seekr · miniaturas de vista previa",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Opcional. Pega tu propia clave de API gratuita de Seekr para mostrar primero las miniaturas de vista previa de Seekr y recurrir al trickplay local de FFmpeg cuando Seekr no encuentre coincidencia. Déjalo en blanco para usar solo vistas previas locales.",
  "Get a key at seekr.tv": "Obtén una clave en seekr.tv",
  "Seekr preview thumbnails": "Miniaturas de vista previa de Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "«{title}» se quitará de Seguir viendo y se marcará como abandonado en los servicios de seguimiento conectados que lo admitan.",
  "Allow playing unreleased episodes": "Permitir reproducir episodios no estrenados",
  "Also remove hardcoded styling": "Quitar también el estilo fijo",
  "Auto pre-download next episode": "Predescarga automática del siguiente episodio",
  "Automatic (audio track)": "Automático (pista de audio)",
  "Automatic (Silero → Moonshine)": "Automático (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Descargas automáticas del siguiente episodio desactivadas",
  "Automatic next-episode downloads turned on":
    "Descargas automáticas del siguiente episodio activadas",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "Automático usa primero Silero y luego Moonshine cuando hace falta. Moonshine directo omite la coincidencia de tiempos de Silero en las pruebas de Sincronizar desde la reproducción.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "Automático usa la pista de audio seleccionada. Nunca deduce a partir de los subtítulos ni descarga un modelo sin aprobación. Cámbialo si una pista de audio tiene metadatos de idioma incorrectos.",
  "Award badge": "Insignia de premio",
  "Award display mode": "Modo de visualización de premios",
  "Award tabs": "Pestañas de premios",
  "Cached pages": "Páginas en caché",
  "Catalogs only": "Solo catálogos",
  "Checking Moonshine…": "Comprobando Moonshine…",
  "Checking speech model…": "Comprobando el modelo de voz…",
  "Choose external subtitle for Auto sync":
    "Elegir un subtítulo externo para la sincronización automática",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Elige cómo aparecen en las tarjetas los premios ganados. Las pestañas de premios de la TV siempre se muestran arriba.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Elige cómo aparecen en las tarjetas los premios ganados. Puedes colocar las pestañas de premios abajo.",
  "Connecting to model server…": "Conectando con el servidor de modelos…",
  "Could not find a source for the next episode.":
    "No se encontró una fuente para el siguiente episodio.",
  "Could not prepare the next-episode download.":
    "No se pudo preparar la descarga del siguiente episodio.",
  "Could not start the next-episode download.":
    "No se pudo iniciar la descarga del siguiente episodio.",
  "Couldn't prepare this download. Try another source.":
    "No se pudo preparar esta descarga. Prueba con otra fuente.",
  "Couldn't start this download. Try another source.":
    "No se pudo iniciar esta descarga. Prueba con otra fuente.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Crea secciones aquí y elige una sección de Inicio al editar un grupo. Usa Personalizar Inicio para ordenar las filas.",
  "Done selecting": "Selección terminada",
  "Download {language} model": "Descargar el modelo de {language}",
  "Download a Moonshine language model?": "¿Descargar un modelo de idioma de Moonshine?",
  "Download completed": "Descarga completada",
  "Download language model": "Descargar modelo de idioma",
  "Download model": "Descargar modelo",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Descarga solo los idiomas que quieras. Los modelos permanecen instalados entre sesiones de reproducción; cambiar de idioma no inicia ninguna descarga. Silero funciona sin los modelos de Moonshine.",
  "Download preparation timed out. Choose another source.":
    "La preparación de la descarga agotó el tiempo de espera. Elige otra fuente.",
  "Download queued · {pct}%": "Descarga en cola · {pct} %",
  "Downloading model": "Descargando modelo",
  "Drop show": "Abandonar serie",
  "Drop show?": "¿Abandonar la serie?",
  "Dropped {title}": "Abandonada: {title}",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "¿Los subtítulos incrustados cambian de tamaño entre títulos o muestran recuadros vacíos? Elige Usar mi estilo. Si el texto sigue conservando su propia fuente o colores, activa Quitar también el estilo fijo. Para los recuadros, elige además árabe en Fuente.",
  "Estimated timing applied": "Desfase estimado aplicado",
  "Failed to transfer primary profile.": "No se pudo transferir el perfil principal.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "No se pudo transferir el perfil principal. Comprueba las credenciales e inténtalo de nuevo.",
  Fast: "Rápido",
  Feed: "Novedades",
  "Find external subtitles for Auto sync":
    "Buscar subtítulos externos para la sincronización automática",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Impone tu tamaño, fuente y color a los subtítulos con estilo para que todos los archivos se vean igual. Lo mejor para el árabe o para subtítulos que muestran recuadros.",
  "Hide advanced": "Ocultar opciones avanzadas",
  "Hide group title on Home": "Ocultar el título del grupo en Inicio",
  "Home section": "Sección de Inicio",
  "Home sections": "Secciones de Inicio",
  "Install Moonshine test runtime": "Instalar el entorno de pruebas de Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Instalado en local. El modelo se usa para los intentos difíciles de sincronizar subtítulos.",
  "Installed size": "Tamaño instalado",
  "Keep the file's look": "Conservar el aspecto del archivo",
  "Language model installed": "Modelo de idioma instalado",
  "Language model not installed": "Modelo de idioma no instalado",
  "Language model to manage": "Modelo de idioma que gestionar",
  "Listening to playback": "Escuchando la reproducción",
  "Manage Moonshine models": "Gestionar modelos de Moonshine",
  "Manually stopped for this episode": "Detenido manualmente para este episodio",
  "Match my size": "Ajustar a mi tamaño",
  "Matched embedded subtitles": "Subtítulos incrustados coincidentes",
  "Matching source": "Fuente coincidente",
  "Moonshine direct (testing)": "Moonshine directo (pruebas)",
  "Moonshine language": "Idioma de Moonshine",
  "Moonshine language selection": "Selección de idioma de Moonshine",
  "Moonshine operation failed": "Falló la operación de Moonshine",
  "Moonshine's manual language override is set to": "El idioma forzado manualmente en Moonshine es",
  "New Home section": "Nueva sección de Inicio",
  "Next episode downloaded": "Siguiente episodio descargado",
  "Next episode: no matching source found":
    "Siguiente episodio: no se encontró ninguna fuente coincidente",
  "No award": "Sin premio",
  "No downloadable next-episode source is available.":
    "No hay ninguna fuente descargable para el siguiente episodio.",
  "No matching release found for the next episode.":
    "No se encontró ninguna versión coincidente para el siguiente episodio.",
  "No matching source": "Ninguna fuente coincidente",
  "Not available while only the font changes.": "No disponible cuando solo cambia la fuente.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Activado de forma predeterminada: Seguir viendo te deja reproducir el siguiente episodio aunque su fecha de estreno aún esté en el futuro. Desactívalo para bloquear Reproducir hasta que se emita. La cuenta atrás y la etiqueta Próximamente siguen visibles en ambos casos.",
  "On still-airing series": "En series que aún se emiten",
  "On the TV": "En la TV",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Descarga única opcional. El reconocimiento de voz se ejecuta en tu dispositivo; el modelo se conserva entre actualizaciones de la aplicación.",
  "Pre-download notifications": "Notificaciones de predescarga",
  "Pre-download skipped to protect the currently playing torrent.":
    "Predescarga omitida para proteger el torrent que se está reproduciendo.",
  "Pre-downloading {episode}": "Predescargando {episode}",
  "Preparing in the background": "Preparando en segundo plano",
  "Primary profile PIN": "PIN del perfil principal",
  "Processing Moonshine request…": "Procesando la solicitud de Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB marcará esta serie como abandonada, la quitará de tu lista de pendientes de PMDB si está y borrará el progreso de reanudación guardado. Se conserva el historial de episodios vistos.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "Los subtítulos de referencia sugieren un desfase, pero no se pudo verificar con el audio del vídeo. Confirma la sincronización antes de conservarlo.",
  "Remove model": "Quitar modelo",
  "Remove section": "Quitar sección",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Quita las etiquetas que el subtítulo fija en cada línea, como su propia fuente o colores. Necesario cuando Usar mi estilo no cambia el texto. Rompe los carteles y el karaoke.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Al quitar una sección, sus grupos vuelven a Mis grupos. Tus grupos y listas se conservan.",
  "Searching in the background": "Buscando en segundo plano",
  "Section name": "Nombre de la sección",
  "Select best available source automatically":
    "Seleccionar automáticamente la mejor fuente disponible",
  "Select downloads for {title}": "Seleccionar descargas de {title}",
  "Select multiple": "Seleccionar varios",
  "Selected downloads": "Descargas seleccionadas",
  "Show in": "Mostrar en",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Muestra Más como esto después del último episodio emitido, aunque haya episodios futuros en la lista. Sigue sin aparecer antes del último episodio emitido.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Muestra el logotipo de la película o serie en lugar de su nombre en la parte superior del reproductor cuando hay imágenes disponibles.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero puede sincronizar igualmente sin él. Este modelo solo se descarga si lo apruebas. Si el idioma del audio es incorrecto, cambia el idioma forzado de Moonshine en Ajustes.",
  "Speech engine": "Motor de voz",
  "Speech engine (testing)": "Motor de voz (pruebas)",
  "Speech model operation failed": "Falló la operación del modelo de voz",
  "Sync from playback": "Sincronizar desde la reproducción",
  "Target profile PIN": "PIN del perfil de destino",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "El entorno experimental necesita Python 3. El empaquetado nativo del entorno aún no está disponible en esta versión.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Nuevo, En cines, Reposición. Desactívalo para una cuadrícula más limpia. Las etiquetas de puntuación van aparte, abajo.",
  "The next-episode source is not downloadable.":
    "La fuente del siguiente episodio no se puede descargar.",
  "The selected audio track is labeled": "La pista de audio seleccionada está etiquetada como",
  "The show could not be dropped.": "No se pudo abandonar la serie.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Esta estimación coincide con los subtítulos incrustados en el vídeo. También pueden estar desfasados respecto a la voz.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Este desfase se midió con los diálogos incrustados cercanos a tu escena actual. Aplicarlo desplaza toda la pista de subtítulos; otras escenas pueden necesitar un ajuste distinto.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Esta fuente abre un sitio web y no se puede descargar. Elige otra fuente.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Este torrent ya se está reproduciendo. Elige otra fuente para no interrumpir la reproducción.",
  "to a template to switch between landscape and poster.":
    "a una plantilla para alternar entre horizontal y póster.",
  "Toggle off and on to retry": "Desactiva y vuelve a activar para reintentar",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Transcribe breves muestras de voz en tu dispositivo para sincronizar subtítulos difíciles. Harbor usa un modelo instalado que coincida con tu pista de audio y pregunta antes de descargar uno que falte.",
  "Transferring...": "Transfiriendo...",
  "Turn off pre-download notifications": "Desactivar las notificaciones de predescarga",
  "Turn on pre-download notifications": "Activar las notificaciones de predescarga",
  "TV cards use 16:9 art when the service supports it; add":
    "Las tarjetas de TV usan imágenes 16:9 cuando el servicio lo admite; añade",
  "Use same release as current playback": "Usar la misma versión que la reproducción actual",
  "Use title artwork in the player": "Usar la imagen del título en el reproductor",
  "Using remembered online source": "Usando la fuente en línea recordada",
  "Video type": "Tipo de vídeo",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Cuando los idiomas difieren, Harbor puede usar un subtítulo de la misma versión como referencia de sincronización. Con el reconocimiento de voz activado y su modelo instalado, la sincronización automática y Sincronizar desde la reproducción también pueden comparar voz y pausas para sugerirte un desfase que revisar.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper no está incluido en esta versión. Instala una versión de Harbor para Windows con compatibilidad con Whisper.",
  "Whisper model download progress": "Progreso de la descarga del modelo de Whisper",
  "Whisper Tiny speech model": "Modelo de voz Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Puedes añadir hasta {count} catálogos. Quita uno primero.",
  "You can add up to {count} catalogs. Remove one first.#one":
    "Puedes añadir hasta {count} catálogo. Quita uno primero.",
  "Sync watch progress with AniList": "Sincronizar el progreso de reproducción con AniList",
  "Sync watch progress with MyAnimeList": "Sincronizar el progreso de reproducción con MyAnimeList",
  "Offset badge position": "Posición de la insignia de desfase",
  "Offset badge size": "Tamaño de la insignia de desfase",
  "Sync badge position": "Posición de la insignia de sincronización",
  "Your library is empty": "Tu biblioteca está vacía",
  "Titles you save show up here. What you have watched is under History.":
    "Los títulos que guardes aparecerán aquí. Lo que has visto está en Historial.",
  "End of film": "Final de la película",
  "The filled part of the timeline. White unless you pick a color.":
    "La parte rellena de la línea de tiempo. Blanca a menos que elijas un color.",
  "Default (white)": "Predeterminado (blanco)",
  "Image subtitles": "Subtítulos de imagen",
  "Drawn as pictures: only their position and size can be changed.":
    "Se dibujan como imágenes: solo se pueden cambiar su posición y tamaño.",
  "Picture and aspect ratio": "Imagen y relación de aspecto",
  "Anime4K and shaders": "Anime4K y shaders",
  "Unknown quality": "Calidad desconocida",
  "Signed in as {name}.": "Sesión iniciada como {name}.",
  "Not signed in. You can sign in from Settings.":
    "No has iniciado sesión. Puedes hacerlo desde Ajustes.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Aún no hay una fuente de streaming. Harbor te pedirá una la primera vez que pulses Reproducir.",
  "One streaming source is ready.": "Hay una fuente de streaming lista.",
  "{n} streaming sources are ready.": "Hay {n} fuentes de streaming listas.",
  "{n} streaming sources are ready.#one": "Hay {n} fuente de streaming lista.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Los idiomas de subtítulos, los servicios de streaming y la clave de TMDB están en Ajustes.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Para los menús y etiquetas de Harbor. Puedes cambiarlo en Ajustes.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Trae contigo tu biblioteca, Seguir viendo y complementos. Puedes omitir esto e iniciar sesión más tarde desde Ajustes.",
  "{name} was added, but it does not find streams. Add one that does.":
    "Se añadió {name}, pero no encuentra streams. Añade uno que sí los encuentre.",
  "Add a streaming source": "Añadir una fuente de streaming",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor muestra películas y series, pero no guarda el vídeo. Una fuente de streaming es un complemento que lo encuentra.",
  "These are ready:": "Estos están listos:",
  "You need one to play {title}.": "Necesitas una para reproducir {title}.",
  "You need one to play anything.": "Necesitas una para reproducir cualquier cosa.",
  "Looking for your addons…": "Buscando tus complementos…",
  "Addon link": "Enlace del complemento",
  "Adding…": "Añadiendo…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Tu cuenta de Stremio aún no tiene una fuente de streaming. Pega el enlace de la página de un complemento; también sirve un enlace stremio://.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Pega el enlace de la página de un complemento; también sirve un enlace stremio://.",
  "Customize pages": "Personalizar páginas",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Reordena, oculta y renombra las filas de una página. La página se abre lista para editar; elige Edición terminada cuando acabes.",
  "Show all settings": "Mostrar todos los ajustes",
  "More settings": "Más ajustes",
  "Fewer settings": "Menos ajustes",
  "On the wide card": "En la tarjeta ancha",
  "Show release filenames in the Condensed picker.":
    "Muestra los nombres de archivo de las versiones en el selector compacto.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Muestra las descripciones completas de los complementos en el selector de Stremio y en las descargas.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "La clasificación de Harbor pone primero las fuentes con mejor puntuación. El orden de complementos conserva los resultados de cada complemento en el orden en que los devolvió, como hace Stremio. La prioridad de streams de abajo decide qué complemento va primero, en ambos modos.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Muestra los resultados de cada complemento en el orden en que los devolvió, agrupados según tu lista de complementos, como hace Stremio.",
  "Move focus with the arrow keys and Return.": "Mueve el foco con las teclas de flecha y Intro.",
  "Keyboard navigation": "Navegación con teclado",
  "Keyboard navigation in the player": "Navegación con teclado en el reproductor",
  "Turn on keyboard navigation above to use it in the player.":
    "Activa arriba la navegación con teclado para usarla en el reproductor.",
  "During playback": "Durante la reproducción",
  "Title pages": "Páginas de títulos",
  "Keep unwatched episode details hidden.":
    "Mantiene ocultos los detalles de los episodios sin ver.",
  "Card previews": "Vistas previas en tarjetas",
  "Play previews on cards": "Reproducir vistas previas en las tarjetas",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Deja el puntero sobre una tarjeta y se abre hacia el lado para reproducir el tráiler, con Reproducir junto a él. Desactivado: las tarjetas se quedan como están.",
  "All films": "Todas las películas",
  "Choose where videos are saved, and how their folders are organized.":
    "Elige dónde se guardan los vídeos y cómo se organizan sus carpetas.",
  "The icon in the Dock updates right away.": "El icono del Dock se actualiza al instante.",
  "Re-apply to the Dock now": "Volver a aplicar al Dock ahora",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Ocupa toda la pantalla, pero la barra de título, la barra de menús y el Dock siguen visibles.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "La misma cobertura, pero sigue siendo una ventana, así que cambiar de aplicación es instantáneo.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Lo cubre todo. La barra de menús y el Dock se ocultan.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 reproduce todo lo que admite la vista web del sistema. mpv gestiona TrueHD, DTS-HD, AV1, contenedores raros y HDR. Automático elige según la fuente.",
  "Video downloads are managed on the Downloads page.":
    "Las descargas de vídeo se gestionan en la página Descargas.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Detiene la reproducción al minimizar Harbor al Dock.",
  "API keys": "Claves de API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Las claves y tokens que escribes en Ajustes: TMDB, servicios debrid, subtítulos y el resto.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Tus inicios de sesión guardados de Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm y servidores multimedia, y la cuenta de Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Los inicios de sesión y las claves se sellan en el archivo con una frase de contraseña. Restaurarlos requiere la misma frase; nada puede recuperarla si se pierde.",
  Passphrase: "Frase de contraseña",
  "Passphrase again": "Repite la frase de contraseña",
  "The two passphrases are not the same.": "Las dos frases de contraseña no coinciden.",
  "Use at least {n} characters.": "Usa al menos {n} caracteres.",
  "Use at least {n} characters.#one": "Usa al menos {n} carácter.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Sus inicios de sesión y claves están sellados con una frase de contraseña. Introdúcela para restaurarlos también, o restaura todo lo demás sin ellos.",
  "That passphrase does not open this backup's sign-ins.":
    "Esa frase de contraseña no abre los inicios de sesión de esta copia de seguridad.",
  "Restore without sign-ins": "Restaurar sin inicios de sesión",
  "Restore with sign-ins": "Restaurar con inicios de sesión",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Parte del historial o de los ajustes es demasiado grande para sincronizarse. Lo que cabe se sigue sincronizando; el resto queda guardado en este equipo.",
  "Request log": "Registro de solicitudes",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Si los títulos, las imágenes o las imágenes de episodios cargan despacio, este registro muestra qué solicitudes fueron lentas.",
  "Request timing log": "Registro de tiempos de solicitudes",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Cuánto tardaron las solicitudes recientes, de la más lenta a la más rápida. Se queda en este dispositivo hasta que se lo envíes a alguien, y las direcciones se acortan para dejar fuera claves y datos de cuenta.",
  "Copy request log": "Copiar el registro de solicitudes",
  "Save request log…": "Guardar el registro de solicitudes…",
  "Request log copied.": "Registro de solicitudes copiado.",
  "Request log saved.": "Registro de solicitudes guardado.",
  "Could not copy the request log.": "No se pudo copiar el registro de solicitudes.",
  "{award} Winner": "Ganador de {award}",
  "{award} Nominee": "Nominado a {award}",
  MT: "TA",
  "Press Enter or Space to type": "Pulsa Intro o Espacio para escribir",
  "Text mode — Esc to exit": "Modo de texto — Esc para salir",
  "Saudi Pro League": "Liga Profesional Saudí",
  "Saudi King's Cup": "Copa del Rey de Arabia Saudí",
  "Arabian Gulf Cup": "Copa del Golfo Arábigo",
  "AFC Asian Cup": "Copa Asiática de la AFC",
  "AFC Champions League Elite": "Liga de Campeones de la AFC Elite",
  "AFC Champions League Two": "Liga de Campeones de la AFC 2",
  "AFC Champions League Qualifying": "Clasificación de la Liga de Campeones de la AFC",
  "CAF Champions League": "Liga de Campeones de la CAF",
  "CAF Confederation Cup": "Copa Confederación de la CAF",
  "Africa Cup of Nations": "Copa Africana de Naciones",
  "Brasileirao Serie A": "Brasileirão Serie A",
  "Brasileirao Serie B": "Brasileirão Serie B",
  "Copa do Brasil": "Copa de Brasil",
  "Campeonato Paulista": "Campeonato Paulista",
  "Campeonato Carioca": "Campeonato Carioca",
  "Campeonato Mineiro": "Campeonato Mineiro",
  "Campeonato Gaucho": "Campeonato Gaúcho",
  "Copa Libertadores": "Copa Libertadores",
  "Copa Sudamericana": "Copa Sudamericana",
  "Copa America": "Copa América",
  "World Cup Qualifying: CONMEBOL": "Clasificación mundialista: CONMEBOL",
  "World Cup Qualifying: CAF": "Clasificación mundialista: CAF",
  "World Cup Qualifying: AFC": "Clasificación mundialista: AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "Copa Asiática Femenina de la AFC",
  "Women's Africa Cup of Nations": "Copa Africana de Naciones Femenina",
  "Africa Cup of Nations Qualifying": "Clasificación para la Copa Africana de Naciones",
  "Brasileirão Série C": "Brasileirão Serie C",
  "Brasileirão Série D": "Brasileirão Serie D",
  "Brasileirão Feminino": "Brasileirão Femenino",
  "Copa do Nordeste": "Copa del Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Liga Premier de Egipto",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Ligue 1 de Argelia",
  "Tunisian Ligue 1": "Ligue 1 de Túnez",
  "UAE Pro League": "Liga Profesional de los EAU",
  "Qatar Stars League": "Liga de las Estrellas de Catar",
  "Saudi First Division": "Primera División de Arabia Saudí",
  "Saudi Super Cup": "Supercopa de Arabia Saudí",
  "Iraq Stars League": "Liga de las Estrellas de Irak",
  "Jordanian Pro League": "Liga Profesional de Jordania",
  " through ": " hasta ",
  "Bottom center": "Abajo al centro",
  "its name": "su nombre",
  "TV Short": "Serie corta de TV",
};
export default newStrings;
