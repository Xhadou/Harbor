const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "Escolha o que acontece ao pressionar Reproduzir em um título. «Escolher uma fonte» dá controle total sobre a qualidade e a fonte.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "O Harbor verifica novas versões nos seus lançamentos no GitHub. Nada é baixado até você decidir, e uma atualização dispensada não volta a incomodar.",
  "Checking GitHub for a newer build.": "Procurando uma versão mais recente no GitHub.",
  "Episode information is unavailable": "As informações do episódio não estão disponíveis",
  "Use TMDB for Top Match in search": "Usar o TMDB para o melhor resultado na busca",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Usa sua chave do TMDB salva para o melhor resultado, mesmo no modo somente addons. Se não estiver disponível ou estiver desativada, usa os resultados de busca do addon de metadados de maior prioridade.",
  "Disable built-in metadata": "Desativar metadados integrados",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Usa os addons instalados e os provedores que você configurou. Desativa os metadados integrados do Harbor que não exigem chave e seus substitutos. Reinicie o Harbor depois de alterar esta opção.",
  "Metadata source priority": "Prioridade das fontes de metadados",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Escolha quais addons e provedores configurados fornecem cada seção. A primeira fonte com um valor vence.",
  "Configure metadata sources": "Configurar fontes de metadados",
  "Each section falls through in order until a source provides a value.":
    "Cada seção percorre as fontes em ordem até que uma forneça um valor.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Cada seção percorre as fontes em ordem até que uma forneça um valor. Arraste uma fonte ou use as setas para reordenar.",
  "fallback order": "ordem de fallback",
  "No sources are available for this section.": "Não há fontes disponíveis para esta seção.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Somente os provedores configurados aparecem aqui. A numeração de episódios e temporadas é mantida de uma única fonte por vez.",
  "Reset section": "Redefinir seção",
  "Episode and Seasons": "Episódios e temporadas",
  "Search / Top Match": "Busca / Melhor resultado",
  "Addon and TMDB order used by search results and Top Match.":
    "Ordem dos addons e do TMDB usada pelos resultados de busca e pelo melhor resultado.",
  "Show source labels on the detail page": "Mostrar os rótulos de fonte na página de detalhes",
  "Useful for checking which addon or provider supplied each part.":
    "Útil para conferir qual addon ou provedor forneceu cada parte.",
  Key: "Chave",
  Transform: "Transformar",
  "Controlled by disabled built-in metadata":
    "Controlado pela desativação dos metadados integrados",
  "Hide watched movies": "Ocultar filmes assistidos",
  "Checking watched movies...": "Verificando os filmes assistidos...",
  "No unwatched titles available": "Nenhum título não assistido disponível",
  "No titles available": "Nenhum título disponível",
  "Season explorer": "Explorador de temporadas",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Mostra uma fileira de temporadas com pôsteres, nomes e sinopses acima da lista de episódios. Animes usam o serviço TVDB do Harbor sem chave. Séries comuns usam sua chave do TVDB, se definida, ou então os metadados do TMDB. Desative para ocultar a fileira e interromper suas requisições de metadados.",
  "Previous seasons": "Temporadas anteriores",
  "More seasons": "Mais temporadas",
  "No season synopsis available.": "Nenhuma sinopse da temporada disponível.",
  "Hide watched titles in the featured hero": "Ocultar títulos assistidos no destaque principal",
  "Hide watched titles": "Ocultar títulos assistidos",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Ignora as recomendações que você já assistiu. Usa o mesmo histórico de reprodução que Ocultar títulos assistidos no destaque principal.",
  "Hide watched titles in More like this": "Ocultar títulos assistidos em Mais como este",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Filmes e séries assistidos ou com progresso são ignorados no destaque principal e substituídos pela próxima sugestão não assistida da mesma fileira. Usa seu histórico de reprodução local, o Trakt e o Simkl.",
  "Rewatching on AniList": "Revendo no AniList",
  "Rewatched on AniList": "Revisto no AniList",
  "Rewatching on MyAnimeList": "Revendo no MyAnimeList",
  "Rewatched on MyAnimeList": "Revisto no MyAnimeList",
  "Count AniList rewatches": "Contar as revisões no AniList",
  "Count MyAnimeList rewatches": "Contar as revisões no MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Assistir a um anime que você já terminou o marca como «Revendo» e conta a revisão, em vez de reiniciar seu progresso.",
  "Turn on Sync watch progress first.": "Ative primeiro Sincronizar o progresso de reprodução.",
  "A source couldn't be reached": "Não foi possível acessar uma fonte",
  "{n} sources couldn't be reached": "Não foi possível acessar {n} fontes",
  "{n} sources couldn't be reached#one": "Não foi possível acessar {n} fonte",
  "blocked by the network policy": "bloqueado pela política de rede",
  "timed out": "tempo esgotado",
  "returned an error": "retornou um erro",
  "couldn't be reached": "não foi possível acessar",
  "Added · refresh for updates": "Adicionado · atualize para ver as mudanças",
  "Refresh subtitle": "Atualizar legenda",
  "Translating… we'll add it when it's ready": "Traduzindo… vamos adicionar quando estiver pronto",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Envia o HDR para a tela por meio do EDR do macOS em vez de convertê-lo para SDR. Exige o tonemapping de HDR para SDR desativado, o mpv incorporado e uma tela com margem de HDR. Vale a partir do próximo vídeo. Experimental: a cor pode parecer apagada, e um vídeo SDR depois de um HDR pode exigir redimensionar a janela.",
  "Hide this tab": "Ocultar esta aba",
  "Show this tab": "Mostrar esta aba",
  "Nothing hidden.": "Nada oculto.",
  "Edit sidebar": "Editar barra lateral",
  "Show all tabs": "Mostrar todas as abas",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Oculta categorias das recomendações. Personalize as abas separadamente na barra lateral.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Oculta títulos de anime em Início, Descobrir, Top 10 e catálogos. A animação ocidental continua visível. Para ocultar a aba Anime, edite a barra lateral.",
  "Could not sync your display name. Check your connection and try again.":
    "Não foi possível sincronizar seu nome de exibição. Verifique sua conexão e tente novamente.",
  "Syncing display name…": "Sincronizando o nome de exibição…",
  "Display name saved to your Harbor account.": "Nome de exibição salvo na sua conta do Harbor.",
  "Show ignore title button": "Mostrar o botão para ignorar o título",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Exibe um botão no cartão de aviso de conteúdo para ignorar o título permanentemente.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Este é um manifesto de addon do Stremio. Adicione-o pela página Addons.",
  "Skipped: {reason}": "Ignorado: {reason}",
  "Share as link": "Compartilhar como link",
  "Back in two weeks": "Volta em duas semanas",
  "Never shown again": "Não será mostrado novamente",
  "Directed by {name}": "Dirigido por {name}",
  "Click to choose": "Clique para escolher",
  Boat: "Barco",
  GIF: "GIF",
  Use: "Usar",
  "Highest rated on IMDb": "Mais bem avaliado no IMDb",
  "Prefer episode still artwork": "Preferir a imagem do episódio",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Mostra no cartão a imagem do episódio da página de detalhes em vez do seu quadro salvo. O quadro salvo é mantido como reserva quando não existe imagem do episódio.",
  "A short note about this list": "Uma nota curta sobre esta lista",
  "Everything from {name}": "Tudo de {name}",
  "Filter, sort and search the full catalogue": "Filtre, ordene e pesquise em todo o catálogo",
  Launch: "Iniciar",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Inicia o Harbor no layout Big Picture, pensado para o sofá, sempre que o app for aberto.",
  "Animate backdrop art on Big Picture screens.":
    "Anima a imagem de fundo nas telas do Big Picture.",
  "Press Esc to stop.": "Pressione Esc para parar.",
  "Harbor and the installer": "Harbor e o instalador",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "A abertura do Big Picture e o barco que se monta sozinho enquanto o Harbor é instalado.",
  "The General": "O geral",
  "Anime upscalers": "Ampliadores de anime",
  "Desktop notifications": "Notificações da área de trabalho",
  "Get a system notification on this device when something you follow drops.":
    "Receba uma notificação do sistema neste dispositivo quando algo que você acompanha for lançado.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "As notificações estão bloqueadas para o Harbor. Ative-as nas configurações do sistema e depois ligue isto novamente.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Adicione primeiro um destino do Discord ou Telegram, ou ative as notificações da área de trabalho. As regras precisam de um lugar para enviar seus alertas.",
  "Show a system notification on this device.":
    "Mostra uma notificação do sistema neste dispositivo.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Ative primeiro as notificações da área de trabalho na aba Destinos.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Mensagem de teste do Harbor ({service}). Se você consegue ler isto, está tudo conectado.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Conecte o Discord ou o Telegram, ou ative as notificações da área de trabalho, e o Harbor avisa quando algo que você acompanha estiver prestes a ser lançado. Toque em Enviar teste para receber antes uma amostra.",
  "Show cursor": "Mostrar cursor",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Quando desativado, o analógico direito deixa de mostrar um cursor na tela. A navegação por foco continua funcionando.",
  "Hide after idle": "Ocultar após inatividade",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "O cursor desaparece quando você para de mover o analógico. Mova-o de novo para trazê-lo de volta.",
  "{n} s": "{n} s",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Escolha se o aviso de conteúdo aparece em cores completas ou em um tom monocromático discreto.",
  "Content advisory theme": "Tema do aviso de conteúdo",
  Monochrome: "Monocromático",
  "#": "#",
  "%": "%",
  "1 minute": "1 minuto",
  "1 second": "1 segundo",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. É o que o botão Assistir ao trailer usa.",
  "2 minutes": "2 minutos",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. O mais rápido para iniciar, com a imagem mais suave.",
  "90 seconds": "90 segundos",
  "A Letterboxd list you added by address.":
    "Uma lista do Letterboxd que você adicionou pelo endereço.",
  "A list by {owner}, {n} films.": "Uma lista de {owner}, {n} filmes.",
  "A list by {owner}, {n} films.#one": "Uma lista de {owner}, {n} filme.",
  "A list by {owner}.": "Uma lista de {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Um arquivo de pacote lista suas imagens com nomes e conjuntos. Aponte os itens para arquivos ao lado do JSON, para links http ou inclua-os como URIs de dados. Passe o cursor sobre um conjunto importado e toque em Exportar para gravá-lo.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Um pacote substitui a arte dos selos integrados do Harbor ou adiciona selos novos próprios.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Uma expressão regular que o Harbor testa em cada título de stream. Todo stream que corresponder recebe este selo.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Uma lista curta escolhida a dedo e um campo para colar qualquer link badges.json que você recebeu.",
  "A stream row in the play picker": "Uma linha de stream no seletor de reprodução",
  "API-Sports": "API-Sports",
  Acknowledgements: "Agradecimentos",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Adicione primeiro uma URL de webhook do Discord na aba Destinos.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Adicione primeiro um token de bot do Telegram na aba Destinos.",
  "Add a rule": "Adicionar uma regra",
  "Add another home server": "Adicionar outro servidor doméstico",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Adicione primeiro pessoas no gerenciador de calendário personalizado e depois volte a esta regra.",
  "Add teams": "Adicionar times",
  "Add to your teams": "Adicionar aos seus times",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Adiciona uma seção de comentários às páginas de filmes, séries e episódios. Não é preciso ter uma conta do Trakt para lê-los.",
  "Adds it to the top of your list, already switched on.":
    "Adiciona ao topo da sua lista, já ativado.",
  "Advanced: use an access token": "Avançado: usar um token de acesso",
  "Aggregator addons": "Addons agregadores",
  "All listed rules": "Todas as regras listadas",
  "Animated sidebar icons": "Ícones animados na barra lateral",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Qualquer endereço de badges.json funciona: um gist bruto, Pastebin ou um arquivo em um repositório. JSON quebrado é corrigido automaticamente.",
  "Attach a stream": "Anexar um stream",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Automático usa o mpv quando o Harbor consegue acessá-lo e recorre ao player integrado caso contrário. Escolha um você mesmo se a reprodução falhar.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Pacotes de arte de selos que você instalou da loja da comunidade. Remova um para devolver seus selos ao padrão do Harbor.",
  "Badges you have changed": "Selos que você alterou",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Traga sua watchlist, diário, filmes curtidos e listas do Letterboxd para o Harbor pela ponte do Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Crie um pacote em uma destas ferramentas, exporte o JSON, hospede-o como gist e cole o link bruto abaixo.",
  "Built on": "Feito com",
  "Built-in format chips first, then any of your rules that match.":
    "Primeiro os selos de formato integrados e depois as suas regras que corresponderem.",
  "Buttons, states, and the things that live on a card.":
    "Botões, estados e o que vive em um cartão.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Os arquivos de stream em cache e o cache do DHT são excluídos. O próximo stream começa do zero.",
  "Came off": "Saiu",
  "Came on": "Entrou",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Limita quantos chips de nota um pôster mostra. Os extras são descartados no final. Você tem {n} ativados.",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.#one":
    "Limita quantos chips de nota um pôster mostra. Os extras são descartados no final. Você tem {n} ativado.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Limita o que o Harbor pede para {name} enviar. Original transmite o arquivo exatamente como está armazenado.",
  "Change the ratio while watching": "Alterar a proporção durante a reprodução",
  "Change the shortcut for {name}": "Alterar o atalho de {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Verifica o nome de usuário no Stremboxd e ativa os catálogos que encontrar.",
  "Chips are off, so the row stays bare.":
    "Os chips estão desativados, então a linha fica sem eles.",
  "Choose a file": "Escolher um arquivo",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Escolha se Reproduzir pergunta, prefere este dispositivo, prefere fontes online ou vai direto a um dos seus servidores domésticos.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Escolha quais serviços alimentam sua fileira Continuar Assistindo. Ative quantos quiser e o Harbor os combina, mantendo o progresso mais recente de cada título. O que você assiste continua sendo registrado em todos os serviços conectados, independentemente do que escolher aqui.",
  "Clear home team": "Remover time da casa",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Limpar isto é sempre seguro. Nada que você baixou de propósito é removido.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "O Cloudflare é uma origem única, então em uma conexão muito rápida isto pode indicar menos que um teste com vários servidores. Usa até 150 MB, com 90 segundos de espera.",
  "Comments and reviews posted by other Trakt members.":
    "Comentários e avaliações publicados por outros membros do Trakt.",
  Compatibility: "Compatibilidade",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Conecte bibliotecas do Jellyfin, Emby e Plex neste dispositivo. As credenciais ficam no armazenamento seguro nativo. Cada servidor mantém seu próprio ciclo de atualização, e os títulos em cache continuam disponíveis enquanto um servidor está offline.",
  "Connected. {n} catalogs are available.": "Conectado. {n} catálogos disponíveis.",
  "Connected. {n} catalogs are available.#one": "Conectado. {n} catálogo disponível.",
  "Continue Watching on Home": "Continuar Assistindo em Início",
  "Continue Watching sources": "Fontes de Continuar Assistindo",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Copia a arte dos seus selos e regras para a área de transferência como JSON, pronto para colar em um gist e compartilhar.",
  "Copy JSON": "Copiar JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Copie sua watchlist do Harbor para o Trakt ou traga sua watchlist do Trakt para o Harbor.",
  "Could not reach that page.": "Não foi possível acessar essa página.",
  "Curated packs and link import": "Pacotes selecionados e importação por link",
  "Decide whether the genres below apply to movies or to series.":
    "Decida se os gêneros abaixo se aplicam a filmes ou a séries.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "As sombras profundas mantêm seus degraus, então cenas escuras continuam legíveis.",
  "Direct media link": "Link direto da mídia",
  "Directed by {names}": "Dirigido por {names}",
  Display: "Exibição",
  Donate: "Doar",
  "Download folder": "Pasta de downloads",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Baixado e pronto para usar. Baixe de novo para obter uma versão mais recente do autor.",
  Draws: "Empates",
  Drew: "Empatou",
  Elsewhere: "Em outros lugares",
  "Embedded player": "Player integrado",
  "Enter a full http:// or https:// address.":
    "Insira um endereço completo com http:// ou https://.",
  Essentials: "Essencial",
  Estimated: "Estimado",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Cada alteração desta página aparece primeiro aqui. A arte que você escolher abaixo aparece em linhas exatamente como esta.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Todos os selos de formato que o Harbor pode mostrar nos streams. Escolha um para trocar a arte, ocultá-lo ou restaurá-lo. As alterações valem em todos os lugares onde selos aparecem.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Todos os quadros salvos são apagados. Toque de novo para confirmar ou espere para cancelar.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Tudo o que está em cache é removido. O que você reabrir será baixado de novo do zero.",
  "Everything else that moves": "Todo o resto que se move",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Tudo é puxado para o meio, para que nada te assuste tarde da noite.",
  "Export again": "Exportar novamente",
  "Export failed: {error}": "Falha ao exportar: {error}",
  "Export log": "Exportar log",
  "Export pack": "Exportar pacote",
  "Exporting…": "Exportando…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Suaviza o texto se ele ficar forte demais sobre cenas claras.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Os arquivos ficam em uma pasta com o nome do filme ou da série, em vez de soltos na pasta de downloads.",
  "Find a stream on a page": "Encontrar um stream em uma página",
  "Find streams": "Encontrar streams",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Conclua a configuração na página de configuração e cole aqui a URL do manifesto que ela fornecer.",
  "Follow a club to pin its fixtures and results":
    "Siga um clube para fixar seus jogos e resultados",
  "Frosts the still image on each unwatched episode in the list.":
    "Aplica um efeito de vidro fosco à imagem de cada episódio não assistido na lista.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "O modo completo está ativo, então o diário, a atividade dos amigos e suas avaliações funcionam.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "O modo completo entra com sua senha do Letterboxd para que seu diário, a atividade dos amigos e suas avaliações pessoais também funcionem. A senha vai somente para o Stremboxd para obter um token e o Harbor nunca a guarda.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Referência completa do formato de pacotes: docs/avatar-packs.md no repositório do Harbor.",
  GB: "JA",
  GD: "SG",
  GP: "J",
  "GPU (compatibility)": "GPU (compatibilidade)",
  "GPU next": "GPU next",
  Graphics: "Gráficos",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Agrupa Atualizar ao lado de Voltar no início do cabeçalho do seletor. Desativado, fica na outra ponta, em frente a Voltar.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "O Harbor não hospeda nem indexa mídia. As fontes e os addons à sua disposição são os que você decide configurar, e o uso deles está sujeito às leis da sua jurisdição e aos termos dos serviços envolvidos.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "O Harbor é um cliente independente. Não é afiliado, endossado nem patrocinado pelo Stremio, nem por qualquer empresa, autor de addon ou titular de marca mencionados neste aplicativo. Todas as marcas pertencem a seus respectivos proprietários.",
  "Harbor is free and open source software, released under the MIT License.":
    "O Harbor é software livre e de código aberto, lançado sob a licença MIT.",
  "Harbor library": "Biblioteca do Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "O Harbor abre 4 requisições paralelas para speed.cloudflare.com, descarta os primeiros 1,2 segundo para que o slow-start do TCP não estrague o resultado e mede até obter 150 MB ou 8 segundos de transferência estável.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "O Harbor abre somente o endereço que você colar aqui e lista a mídia que encontrar no código-fonte dessa página. Ele não pesquisa em nenhum outro lugar.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "O Harbor escolhe o melhor stream que encontrar e começa a reproduzir imediatamente.",
  "Harbor picks the size your connection can keep up with.":
    "O Harbor escolhe o tamanho que sua conexão consegue acompanhar.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "O Harbor coloca streams, faixas de áudio e legendas nestes idiomas primeiro. Deixe vazio para aceitar qualquer um.",
  "Harbor reads your display and lands between the two.":
    "O Harbor lê sua tela e fica em um ponto entre os dois.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "O Harbor ajusta o aviso à duração do episódio, então um episódio curto não pergunta tão cedo. A barra mostra os últimos três minutos.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "O Harbor registra sua reprodução no Trakt e mantém sua watchlist sincronizada.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "O Harbor mostra sempre a lista completa de streams para você escolher.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "O Harbor tenta HTTP, HTTPS, proxies reversos e a porta padrão do provedor. As credenciais são armazenadas separadamente.",
  "Heads-up time": "Antecedência do aviso",
  "Hide email address": "Ocultar endereço de e-mail",
  "Hide the code editors": "Ocultar os editores de código",
  "Hides the episode name, which often gives the twist away on its own.":
    "Oculta o nome do episódio, que muitas vezes entrega a reviravolta sozinho.",
  "Hides the synopsis text under each unwatched episode.":
    "Oculta o texto da sinopse sob cada episódio não assistido.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Segure Ctrl ou Cmd e role para redimensionar a interface do Harbor com suavidade. Isto não pode ser alterado.",
  "Home team": "Time da casa",
  "How big the handle sits on the timeline while you scrub.":
    "Qual o tamanho do marcador na linha do tempo enquanto você arrasta.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Quão escuro é o degradê atrás do título em destaque no Início. 100% é o visual clássico.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Com quanta antecedência do início o Harbor avisa você. Ele verifica o EPG da sua playlist a cada 30 minutos.",
  "How heavy the stroke around each letter is.": "Quão grossa é a borda ao redor de cada letra.",
  "How large every poster card is drawn across Home and search.":
    "Qual o tamanho de cada cartão de pôster no Início e na busca.",
  "How large subtitles are drawn on the video, at any window size.":
    "Qual o tamanho das legendas sobre o vídeo, em qualquer tamanho de janela.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Quanto tempo um pôster leva para crescer e assentar quando o ponteiro passa por ele.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Quantos episódios tocam em sequência antes de o Harbor pausar para perguntar.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Com que frequência o Harbor relê o índice da biblioteca de {name}. No modo manual, só atualiza quando você toca em Sincronizar agora.",
  "How rounded the corners of every poster card are.":
    "Quão arredondados são os cantos de cada cartão de pôster.",
  "How solid the panel behind the text looks over the video.":
    "Quão sólido parece o painel atrás do texto sobre o vídeo.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "O quanto a parte em buffer se destaca no restante da barra.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Como os botões são mapeados em cada contexto. Os glifos do Xbox aparecem primeiro e os do PlayStation depois. O layout é fixo e não pode ser alterado.",
  "How the navigation icons behave.": "Como os ícones de navegação se comportam.",
  "How thick the timeline sits at the bottom of the player.":
    "Qual a espessura da linha do tempo na parte inferior do player.",
  Hue: "Matiz",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Se um stream ou o player de vídeo der problema, o log costuma apontar a causa.",
  "Image address": "Endereço da imagem",
  "Import from a file": "Importar de um arquivo",
  "Import from a link": "Importar de um link",
  "Import or export a .json pack": "Importar ou exportar um pacote .json",
  "Import pack (.json)": "Importar pacote (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Inclui episódios e temporadas de anime, mesmo com séries desativadas.",
  "Include film releases from every source you turned on above.":
    "Inclui lançamentos de filmes de todas as fontes que você ativou acima.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Inclui estreias de séries e novos episódios. Anime é contado separadamente.",
  Independence: "Independência",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Mantém as legendas visíveis quando o player encolhe para a janela flutuante pequena. Desative para ocultá-las ali.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "O Letterboxd pediu uma segunda etapa. Digite o código de seis dígitos e conecte novamente.",
  "Licence texts": "Textos de licença",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Este aplicativo inclui software GPL, por isso é distribuído sob a GNU GPL, versão 3 ou posterior, sem garantia. O código próprio do Harbor está sob a licença MIT.",
  "Source code for this version": "Código-fonte desta versão",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Eleva as legendas para livrá-las de uma tarja preta ou de um logotipo gravado na imagem.",
  "Live TV, {scope}, {minutes} min lead": "TV ao vivo, {scope}, antecedência de {minutes} min",
  "Loaders, boats, and the bits between screens.":
    "Carregadores, barcos e o que há entre as telas.",
  "Look any of them up before you give, or find a cause of your own.":
    "Pesquise qualquer um deles antes de doar, ou encontre uma causa por conta própria.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Graves reforçados, para dar peso em alto-falantes que não têm.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Graves reduzidos, mais gentis com alto-falantes pequenos e com os vizinhos.",
  "Manage this rule": "Gerenciar esta regra",
  "Match preview": "Prévia da partida",
  "Match report": "Relatório da partida",
  "Measure this connection": "Medir esta conexão",
  Meetings: "Reuniões",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Médios reforçados, para que os diálogos fiquem à frente da música e dos efeitos.",
  NR: "SR",
  NRR: "NRR",
  "Name of the badge": "Nome do selo",
  "Name or pattern": "Nome ou padrão",
  "Narrow the list below by rule name or by the pattern text.":
    "Filtre a lista abaixo pelo nome da regra ou pelo texto do padrão.",
  "Navigation animations": "Animações de navegação",
  "Needs an API-Sports key. The free plan covers it.":
    "Requer uma chave do API-Sports. O plano gratuito cobre isso.",
  "Next match": "Próxima partida",
  "No fixtures on this day.": "Nenhum jogo neste dia.",
  "No fixtures scheduled": "Nenhum jogo agendado",
  "No number": "Sem número",
  "No playable media was found in that page's source.":
    "Nenhuma mídia reproduzível foi encontrada no código-fonte dessa página.",
  "No prompt. The episode plays out and stops.": "Sem aviso. O episódio toca até o fim e para.",
  "No shaping. The track plays exactly as it was mixed.":
    "Sem modelagem. A faixa toca exatamente como foi mixada.",
  "No subtitle addons installed yet.": "Nenhum addon de legendas instalado ainda.",
  "No teams available for these competitions yet.":
    "Ainda não há times disponíveis para estas competições.",
  "No teams match that search.": "Nenhum time corresponde a essa busca.",
  "None of the images in that pack could be loaded.":
    "Nenhuma das imagens desse pacote pôde ser carregada.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Nenhum ainda. Isto abre Fontes de streaming, onde os addons de legendas são instalados.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Ainda não verificado no macOS. Precisa do renderizador gpu-next, que é confiável no Windows.",
  "Nothing in this title to badge.": "Nada neste título para receber selos.",
  OTL: "DP",
  "Off the row": "Fora da fileira",
  "On the pad, hold {button} to stop.": "No controle, segure {button} para parar.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Só o cartão fica mais largo. O texto mantém o mesmo tamanho, então cartões maiores significam arte maior e menos cartões na tela.",
  "Opens Stremio's donation page in your browser.":
    "Abre a página de doações do Stremio no seu navegador.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Abre stremboxd.com, a ponte da comunidade que lê o Letterboxd em nome do Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Abre três editores para CSS, JavaScript e uma sobreposição HTML. As alterações são aplicadas enquanto você digita.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Opcional. Aponte para um png, webp ou svg para mostrar uma imagem em vez de um selo de texto.",
  P: "J",
  PCT: "PCT",
  PD: "SP",
  PTS: "PTS",
  "Page metadata": "Metadados da página",
  "Page source": "Código-fonte da página",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Cole um link para um png, webp ou svg. O Harbor o usará para este selo em todos os lugares onde os streams mostram chips de formato.",
  "Paste from clipboard": "Colar da área de transferência",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Cole o endereço de qualquer lista pública do Letterboxd para adicioná-la como uma fileira própria.",
  "Paste the page address": "Cole o endereço da página",
  "Pattern to match": "Padrão a corresponder",
  "Peek at a title on hover": "Espiar um título ao passar o cursor",
  "Pick a badges.json that is already saved on this computer.":
    "Escolha um badges.json que já esteja salvo neste computador.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Escolha quantos quiser. Sem nenhum escolhido, todos os gêneros contam.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Escolha o limite que sua conexão consegue sustentar. Streams que exigem mais que isso ficam mais abaixo, para que o Harbor pare de oferecer arquivos que você não consegue reproduzir de fato.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Escolha os clubes que você segue e o próximo jogo e o último resultado de cada um ficam fixados aqui.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Escolha os países de origem que você segue. Sem nenhum escolhido, todos os países contam.",
  "Pick the services you care about. With none picked, every service counts.":
    "Escolha os serviços que lhe interessam. Sem nenhum escolhido, todos os serviços contam.",
  "Pick which corner of the poster the bookmark sits in.":
    "Escolha em qual canto do pôster o marcador fica.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Escolha em quais idiomas o Harbor procura primeiro e quais usa como reserva.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Escolha quem esta regra observa. Sem ninguém escolhido, todos que você acompanha contam.",
  Picked: "Escolhido",
  "Pin this competition": "Fixar esta competição",
  "Play opens the stream list so you pick the release yourself.":
    "Reproduzir abre a lista de streams para você escolher a versão.",
  "Play starts the best-ranked stream straight away.":
    "Reproduzir inicia imediatamente o stream mais bem classificado.",
  "Player config": "Configuração do player",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Aponte o Harbor para um link de pacote hospedado, envie suas próprias imagens ou importe um .zip. O Harbor guarda o link, então a arte continua com quem a criou.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Publica o alerta no canal do Discord configurado na aba Destinos.",
  "Prefer these sources": "Preferir estas fontes",
  "Previous match": "Partida anterior",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "O modo público lê sua conta apenas com seu nome de usuário. Você vê sua watchlist, filmes curtidos, populares da semana e o Top 250, sem precisar de senha.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Traz para o Harbor todos os títulos da sua watchlist do Trakt. O que já estiver salvo não é alterado.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Traz para a fileira o que você começou a assistir no Simkl, marcado com o logotipo do Simkl. Requer uma conta do Simkl conectada.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Traz para a fileira o que você começou a assistir no Trakt, marcado com o logotipo do Trakt. Requer uma conta do Trakt conectada.",
  "Puts a small bookmark on posters you have already saved.":
    "Coloca um pequeno marcador nos pôsteres que você já salvou.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Mostra na tela o deslocamento atual enquanto você ajusta a sincronia das legendas com Z ou X, para ver quanto você as moveu.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Mostra no canto do pôster a nota que você deu a um filme, sempre que o Letterboxd tiver uma sua.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Leia o código-fonte, abra uma issue ou faça um fork e envie um patch.",
  "Reading your environment details…": "Lendo os detalhes do seu ambiente…",
  "Reading {host}...": "Lendo {host}...",
  "Recommended: sign in with Plex": "Recomendado: entre com o Plex",
  Red: "Vermelho",
  "Red cards": "Cartões vermelhos",
  "Refresh every": "Atualizar a cada",
  "Refresh this library": "Atualizar esta biblioteca",
  "Relay update available": "Atualização do Relay disponível",
  "Remove from your teams": "Remover dos seus times",
  Renderer: "Renderizador",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Renderiza o mpv incorporado para que a reprodução aconteça dentro do próprio Harbor. Desative para abri-lo em uma janela separada.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Desenha as legendas com um peso maior. Desative para usar o peso normal da sua fonte.",
  "Reset size": "Redefinir tamanho",
  "Resolved from {host}": "Resolvido a partir de {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Deixe o cursor sobre um pôster para ver a nota, a história e as ações rápidas sem abri-lo. Desativado por padrão.",
  Role: "Função",
  "Rule is active": "A regra está ativa",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Os conjuntos de regras trazem um conjunto completo de selos com sua própria correspondência. Os remapeamentos de arte só trocam as imagens dos selos integrados do Harbor. Qualquer link badges.json compartilhado também é importado aqui.",
  "Run your own relay": "Execute seu próprio relay",
  "Running version {version} of the Watch Together protocol.":
    "Executando a versão {version} do protocolo Watch Together.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Executando a versão {version}. O relay público do Harbor se atualiza sozinho, então você não precisa fazer nada.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Executando a versão {version}. Faça um novo deploy para obter as correções mais recentes do Watch Together. O aviso no app some quando a nova versão estiver no ar.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Executa um teste de download rápido no Cloudflare e mostra o resultado aqui, para você escolher um limite que combine com sua conexão real.",
  "SUBDL API key": "Chave de API do SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "O SUBDL não retorna nada até que uma chave seja salva aqui.",
  "Saturation and brightness": "Saturação e brilho",
  "Save as SVG": "Salvar como SVG",
  "Save the rule": "Salvar a regra",
  "Search channels": "Pesquisar canais",
  "Search rules": "Pesquisar regras",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "A busca funciona sem chave. Adicionar uma permite ao Harbor alinhar as legendas com o áudio por conta própria.",
  "See which fixes are already in review before you start on one.":
    "Veja quais correções já estão em revisão antes de começar uma.",
  "Seek dot": "Ponto de busca",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Envia ao Trakt todos os títulos da sua watchlist do Harbor. Pode rodar de novo sem risco: o Trakt ignora o que já tem.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Envia o alerta pelo bot do Telegram configurado na aba Destinos.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Enviada uma única vez ao Stremboxd para obter um token de login. O Harbor nunca a guarda.",
  "Set as home team": "Definir como time da casa",
  "Shader files": "Arquivos de shader",
  "Shadow strength": "Intensidade da sombra",
  "Shots on target": "Chutes ao gol",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Mostra uma fileira com os animes da sua lista para assistir no Simkl.",
  "Show a row of the anime you are part way through.":
    "Mostra uma fileira com os animes que você começou a assistir.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Mostra uma fileira com os filmes da sua lista para assistir no Simkl.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Mostra uma fileira com as séries da sua lista para assistir no Simkl.",
  "Show a row of the shows you are part way through.":
    "Mostra uma fileira com as séries que você começou a assistir.",
  "Show email address": "Mostrar endereço de e-mail",
  "Show the code editors": "Mostrar os editores de código",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Mostra um preenchimento mais claro para o quanto está em buffer ou baixado adiante. Ele se oculta quando o stream está totalmente em cache (ponto verde).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Os ícones da barra lateral exibem uma breve animação ao passar o cursor. Desative para mantê-los como ícones estáticos simples.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Entre para sincronizar sua biblioteca, addons e histórico de reprodução com o Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Entre com o modo completo para usar este catálogo.",
  "Sign out of Stremio": "Sair do Stremio",
  "Signed in": "Conectado",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Conectado como {email}. Sua biblioteca, addons e histórico de reprodução são sincronizados com o Stremio.",
  "Signed in. Enter your server address below.":
    "Conectado. Digite o endereço do seu servidor abaixo.",
  Daily: "Diário",
  Minutes: "Minutos",
  Hours: "Horas",
  Days: "Dias",
  Weeks: "Semanas",
  "Refresh interval": "Intervalo de atualização",
  "Refresh unit": "Unidade de atualização",
  "No collections on these servers.": "Nenhuma coleção nestes servidores.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Entra no Letterboxd e libera seu diário, a atividade dos amigos e suas avaliações.",
  "Simkl progress": "Progresso do Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "As fileiras do Simkl estão desativadas, então nenhuma das fileiras abaixo aparece ainda no Início.",
  "Simple color mode": "Modo de cor simples",
  "Space in use": "Espaço em uso",
  Starter: "Titular",
  "Starting soon": "Começa em breve",
  "Still watching check-in": "Verificação de «Ainda está assistindo?»",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Para de sincronizar neste dispositivo. Sua biblioteca continua segura na sua conta do Stremio.",
  "Streaming catalogs need a TMDB key": "Os catálogos de streaming precisam de uma chave do TMDB",
  "Structured data": "Dados estruturados",
  "Subsource API key": "Chave de API do Subsource",
  "Subsource returns nothing until a key is saved here.":
    "O Subsource não retorna nada até que uma chave seja salva aqui.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Troque o marcador por um adesivo, um gato, o que quiser.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Liga ou desliga todas as regras que a lista mostra no momento. Com uma busca ativa, só afeta as correspondências.",
  "Switch relay": "Trocar de relay",
  T: "E",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb e RPDB fornecem pôsteres, arte e notas. Adicionar suas próprias chaves gratuitas faz a arte carregar mais rápido e de forma mais completa.",
  "Test a stream title": "Testar um título de stream",
  "That pack could not be imported.": "Não foi possível importar esse pacote.",
  "That page answered {status} and sent nothing back.":
    "Essa página respondeu {status} e não devolveu nada.",
  "That page answered {status}, so there was nothing to read.":
    "Essa página respondeu {status}, então não havia nada para ler.",
  "That page sent back no readable content.": "Essa página não devolveu conteúdo legível.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "The Last Stand já exibiu seu último episódio, então sai da fileira e volta quando chegar um novo.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "The Last Stand permanece na fileira com uma contagem regressiva âmbar até o próximo episódio.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "A etiqueta A seguir aparece {lead} antes do fim. A barra mostra os últimos três minutos.",
  "The account identifier Stremio uses for your library and addon collection.":
    "O identificador de conta que o Stremio usa para sua biblioteca e sua coleção de addons.",
  "The address of the streaming server, including its port.":
    "O endereço do servidor de streaming, incluindo a porta.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "A barra vai até {pct} por cento. Tudo além da marca é amplificação.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "A interface que abiyyu desenhou para o player: controles de reprodução, legendas, shaders e o resto.",
  "The color of the panel behind the text.": "A cor do painel atrás do texto.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Os tons mais escuros se achatam juntos, que é como um LCD realmente se comporta.",
  "The fill color of the subtitle letters themselves.":
    "A cor de preenchimento das próprias letras das legendas.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "A parte preenchida da linha do tempo. Por padrão segue a cor de destaque do Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "O texto completo de cada licença do software distribuído com o Harbor. Selecione qualquer item para salvar uma cópia.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "O nome no endereço do seu perfil, letterboxd.com/seu-nome.",
  "The principal open source components Harbor is built from.":
    "Os principais componentes de código aberto com os quais o Harbor é construído.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "A versão que o Harbor monitora. Todo o resto desta página a vai restringindo.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "A sombra é o que mantém o título e os botões legíveis. Se você reduzir demais, o texto começa a brigar com a arte.",
  "The sidebar set. Click any one to save the SVG.":
    "O conjunto da barra lateral. Clique em qualquer um para salvar o SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "O pequeno indicador na tela que aparece enquanto você ajusta a sincronia das legendas com Z e X durante a reprodução. A sincronização automática fica na aba Sincronização.",
  "The stroke or halo drawn behind the letters.": "O contorno ou halo desenhado atrás das letras.",
  "The text Harbor prints on the badge, for example REMUX.":
    "O texto que o Harbor imprime no selo, por exemplo REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Esta fonte não está disponível para legendas estilizadas (ASS). Importe-a de novo como arquivo TTF ou OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "A fonte com que as legendas são desenhadas. Adicione seu próprio arquivo TTF, OTF ou WOFF se nenhuma destas servir.",
  "The volume bar stops at 100 percent. No boost is available.":
    "A barra de volume para em 100 por cento. Não há amplificação disponível.",
  "Then notify": "Depois notificar",
  "These organisations provide their services to Harbor at no cost.":
    "Estas organizações prestam seus serviços ao Harbor sem custo.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Estas fileiras estão ativadas, mas ocultas na sua página inicial. Escolha Mostrar para trazer uma de volta.",
  "This badge is hidden everywhere streams show format chips.":
    "Este selo está oculto em todos os lugares onde os streams mostram chips de formato.",
  "This badge uses art you picked instead of Harbor's default.":
    "Este selo usa uma arte que você escolheu em vez da padrão do Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Isto não pode ser desfeito. Você precisaria fazer o deploy de um novo relay.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Isto exclui essas entradas da sua biblioteca. Reproduzi-las de novo as adiciona outra vez.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Repete sua própria arte ao longo da linha do tempo em vez de um preenchimento liso.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Títulos que você começou a assistir nos downloads locais, mesmo offline.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Progresso do Trakt",
  Trigger: "Gatilho",
  "Turn on AniList comments first.": "Ative primeiro os comentários do AniList.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Desative para manter a regra, mas sem enviar nada por enquanto.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Se ativar, o Harbor monitora apenas os canais de TV ao vivo que você marcou com estrela. Desativado significa todos os canais das suas playlists.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Ao ativar, seus catálogos do Letterboxd são adicionados à página inicial e um painel do Letterboxd a cada página de filme.",
  "Type any release name here to see what Harbor would badge it with.":
    "Digite aqui o nome de qualquer release para ver com quais selos o Harbor o marcaria.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Indisponível enquanto Continuar Assistindo é privado para cada perfil, porque o progresso do Simkl é compartilhado entre todos os perfis desta conta.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Indisponível enquanto Continuar Assistindo é privado para cada perfil, porque o progresso do Trakt é compartilhado entre todos os perfis desta conta.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Indisponível enquanto Continuar Assistindo é privado para cada perfil.",
  "Unpin this competition": "Desafixar esta competição",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Até 3840 × 2160 quando a fonte oferece. Demora um pouco mais para iniciar.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Os envios ficam neste computador. Mantenha o arquivo abaixo de 250 KB.",
  "Use for this fixture": "Usar para esta partida",
  "Using these": "Em uso",
  "Video element": "Elemento de vídeo",
  "Warming up…": "Aquecendo…",
  "What the sidebar icons do when you land on them.":
    "O que os ícones da barra lateral fazem quando você para sobre eles.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Como esta regra se chama na sua lista. Deixe vazio e o Harbor a nomeia a partir do gatilho.",
  "Where Play looks first": "Onde Reproduzir procura primeiro",
  "Where a subtitle line sits across the width of the video.":
    "Onde uma linha de legenda fica na largura do vídeo.",
  "Where badges come from": "De onde vêm os selos",
  "Yellow cards": "Cartões amarelos",
  "You have not added any favourites yet": "Você ainda não adicionou nenhum favorito",
  "Your AniList account": "Sua conta do AniList",
  "Your Trakt account": "Sua conta do Trakt",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "O progresso da sua própria conta do Harbor. A fonte principal para quase todo mundo.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Suas preferências, o estado do layout e pequenos caches de consulta. Limpar os caches reduz isto.",
  at: "em",
  icons: "ícones",
  "in 4d 6h": "em 4d 6h",
  "in {d}d": "em {d}d",
  "in {d}d {h}h": "em {d}d {h}h",
  "in {h}h": "em {h}h",
  "in {h}h {m}m": "em {h}h {m}min",
  "in {m}m": "em {m}min",
  "in {n}m": "em {n}min",
  "in {n}s": "em {n}s",
  "nowhere yet": "ainda em lugar nenhum",
  "{count} installed. Their results are merged in with everything else.":
    "{count} instalados. Os resultados deles são combinados com todo o resto.",
  "{count} installed. Their results are merged in with everything else.#one":
    "{count} instalado. Os resultados dele são combinados com todo o resto.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} de {n} ativados",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} selos usam arte que você escolheu em vez da padrão do Harbor.",
  "{n} badges use art you picked instead of Harbor's default.#one":
    "{n} selo usa arte que você escolheu em vez da padrão do Harbor.",
  "{n} badges, by {name}": "{n} selos, de {name}",
  "{n} badges, by {name}#one": "{n} selo, de {name}",
  "{n} films.": "{n} filmes.",
  "{n} films.#one": "{n} filme.",
  "{n} followed": "{n} seguidos",
  "{n} followed#one": "{n} seguido",
  "{n} found": "{n} encontrados",
  "{n} found#one": "{n} encontrado",
  "{n} images in that pack could not be loaded.":
    "Não foi possível carregar {n} imagens desse pacote.",
  "{n} images in that pack could not be loaded.#one":
    "Não foi possível carregar {n} imagem desse pacote.",
  "{n} seconds": "{n} segundos",
  "{n} seconds#one": "{n} segundo",
  "{n}x card width": "{n}x a largura do cartão",
  "{trigger}. Sends to {channels}.": "{trigger}. Enviado para {channels}.",
  "Player controls in Big Picture": "Controles do player no Big Picture",
  Desktop: "Desktop",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Baixa o torrent inteiro em segundo plano para o cache de streams do Harbor enquanto você assiste, mesmo em pausa, para que remuxes grandes sejam pré-carregados. Somente P2P: streams de debrid e outros HTTPS ficam na memória e nunca são gravados no disco. Usa mais disco e banda; é limpo ao trocar ou fechar.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Dimensiona o cache pela memória deste computador: cerca de 1/16 da RAM, entre 256 MB e 1 GB, dividido em 75% à frente e 25% atrás. Recomendado para a maioria das conexões.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Memória máxima usada para o vídeo em buffer, à frente e atrás.",
  "Capped to {size} to protect memory.": "Limitado a {size} para proteger a memória.",
  "Sign out of Nuvio": "Sair do Nuvio",
  "Sign in to Nuvio": "Entrar no Nuvio",
  "Sign in to Nuvio to open your profile.": "Entre no Nuvio para abrir seu perfil.",
  "Paused on PublicMetaDB": "Pausado no PublicMetaDB",
  "Airing soon": "No ar em breve",
  "in {days}d {hours}h": "em {days}d {hours}h",
  "in {hours}h {minutes}m": "em {hours}h {minutes}min",
  "in {minutes}m": "em {minutes}min",
  "Browse by Country": "Explorar por país",
  "The canon": "O cânone",
  "Layout Style": "Estilo de layout",
  "In {n} days": "Em {n} dias",
  "In {n} days#one": "Em {n} dia",
  "In {d}d {h}h {m}m": "Em {d}d {h}h {m}min",
  "In {h}h {m}m": "Em {h}h {m}min",
  "In {n} min": "Em {n} min",
  "My Groups": "Meus grupos",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Aprove o Harbor no seu navegador e volte aqui. Se o Harbor não abrir automaticamente, use Abrir Harbor na página de confirmação ou cole o código abaixo.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "Aguardando no navegador...",
  "Sign in with Nuvio": "Entrar com o Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Abre nuvio.tv/link no seu navegador. Digite o código ou aprove online.",
  "Show chapter marks on seekbar": "Mostrar marcas de capítulo na barra de progresso",
  "Remove profile PIN": "Remover o PIN do perfil",
  "Confirm your current PIN to remove protection.":
    "Confirme seu PIN atual para remover a proteção.",
  "Enter PIN to delete": "Digite o PIN para excluir",
  "Nuvio account": "Conta do Nuvio",
  "Use primary addons": "Usar os addons do perfil principal",
  "Inherit installed addons and providers configured by the primary profile.":
    "Herda os addons e provedores instalados e configurados pelo perfil principal.",
  "Use separate addons": "Usar addons próprios",
  "Install and configure independent addons and providers for this profile.":
    "Instale e configure addons e provedores independentes para este perfil.",
  "Pick a 4-digit PIN to lock this profile.":
    "Escolha um PIN de 4 dígitos para bloquear este perfil.",
  "Enter the 4-digit PIN to edit this profile.":
    "Digite o PIN de 4 dígitos para editar este perfil.",
  "Set up Live TV to watch these events.": "Configure a TV ao vivo para assistir a estes eventos.",
  "mpv could not start": "Não foi possível iniciar o mpv",
  "Playing in your mpv": "Reproduzindo no seu mpv",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "O Harbor mantém seu progresso sincronizado durante a reprodução. Feche o mpv para voltar aqui.",
  "Bringing your Nuvio library?": "Trazendo sua biblioteca do Nuvio?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Conecte o Nuvio para sincronizar seus perfis, watchlist e addons.",
  "Open Nuvio settings": "Abrir configurações do Nuvio",
  "Backdrop mosaic": "Mosaico de fundo",
  "Backdrop zoom": "Zoom do fundo",
  "Snapshot {date}": "Instantâneo de {date}",
  "Inducted {year}": "Incluído em {year}",
  Credits: "Créditos",
  "Essay by {name}": "Ensaio de {name}",
  "Essay from the Library": "Ensaio da Biblioteca",
  "Showing {shown} of {total} from the last snapshot.":
    "Mostrando {shown} de {total} do último instantâneo.",
  "Spine {n}": "Lombada n.º {n}",
  "Film Registry": "Registro de Filmes",
  "One other screen version": "Outra versão em tela",
  "{n} other screen versions": "{n} outras versões em tela",
  "{n} other screen versions#one": "{n} outra versão em tela",
  Television: "Televisão",
  Private: "Privado",
  "Remove {title} from {list} on PMDB": "Remover {title} de {list} no PMDB",
  "Add {title} to {list} on PMDB": "Adicionar {title} a {list} no PMDB",
  "In PMDB": "No PMDB",
  "Add to PMDB": "Adicionar ao PMDB",
  "No Season": "Sem temporada",
  "One episode · Apple Podcasts": "Um episódio · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} episódios · Apple Podcasts",
  "{n} episodes · Apple Podcasts#one": "{n} episódio · Apple Podcasts",
  "Based on": "Baseado em",
  Soundtrack: "Trilha sonora",
  "Discussed on": "Discutido em",
  "Cinema release": "Lançamento nos cinemas",
  "Digital release": "Lançamento digital",
  "Remove from {list} on PMDB": "Remover de {list} no PMDB",
  "Add to {list} on PMDB": "Adicionar a {list} no PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Digital",
  "Shot on": "Filmado com",
  Camera: "Câmera",
  Cameras: "Câmeras",
  Lens: "Lente",
  Lenses: "Lentes",
  "Film stock": "Tipo de filme",
  Finish: "Finalização",
  "Shares crew with 1 other film": "Divide a equipe com outro filme",
  "Shares crew with {n} other films": "Divide a equipe com outros {n} filmes",
  "Shares crew with {n} other films#one": "Divide a equipe com {n} outro filme",
  "Shares crew with": "Divide a equipe com",
  "Three or more of the same crew": "Três ou mais da mesma equipe",
  "Same source": "Mesma fonte",
  "Shares {n} crew": "Divide {n} membros da equipe",
  "Shares {n} crew#one": "Divide {n} membro da equipe",
  "Synced to Nuvio Cloud": "Sincronizado com o Nuvio Cloud",
  Setting: "Cenário",
  Period: "Período",
  "The series that carried {name} beyond its own borders":
    "A série que levou {name} além de suas fronteiras",
  "The films that carried {name} beyond its own borders":
    "Os filmes que levaram {name} além de suas fronteiras",
  "1 title from {name}": "1 título de {name}",
  "{n} titles from {name}": "{n} títulos de {name}",
  "{n} titles from {name}#one": "{n} título de {name}",
  "The country's biggest names, ranked across their whole careers":
    "Os maiores nomes do país, classificados ao longo de toda a carreira",
  "The directors from {name}, ranked across their whole careers":
    "Os diretores de {name}, classificados ao longo de toda a carreira",
  "Top ten films of {year}": "Os dez melhores filmes de {year}",
  "Classic layout": "Layout clássico",
  "Grid layout": "Layout em grade",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Entre na sua conta do Nuvio para sincronizar Continuar Assistindo e o histórico de reprodução.",
  "Back to My Groups": "Voltar para Meus grupos",
  "Edit group": "Editar grupo",
  "Add to Home": "Adicionar ao Início",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Excluir este grupo? As listas originais no MDBList e no Trakt não serão alteradas.",
  "Enter an MDBList or Trakt list URL.": "Digite uma URL de lista do MDBList ou do Trakt.",
  "This list is already in this group.": "Esta lista já está neste grupo.",
  "MDBList or Trakt list URL": "URL de lista do MDBList ou do Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Adicione uma lista do MDBList ou do Trakt para começar a preencher este grupo.",
  "Edit list": "Editar lista",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "Escolha uma imagem PNG, JPEG ou WebP com menos de 10 MB.",
  "Could not read this image.": "Não foi possível ler esta imagem.",
  "This image is too large. Choose a smaller image.":
    "Esta imagem é grande demais. Escolha uma menor.",
  "New group": "Novo grupo",
  "Use an HTTPS image URL or upload an image.": "Use uma URL de imagem HTTPS ou envie uma imagem.",
  "Group name": "Nome do grupo",
  "Group artwork": "Arte do grupo",
  "Group artwork preview": "Prévia da arte do grupo",
  "Leave the image empty to use the Harbor logo.":
    "Deixe a imagem vazia para usar o logotipo do Harbor.",
  "Could not load this list.": "Não foi possível carregar esta lista.",
  "Back to group": "Voltar ao grupo",
  "This list is empty.": "Esta lista está vazia.",
  "Added 1 new title from your folders": "1 novo título adicionado das suas pastas",
  "Added {n} new titles from your folders": "{n} novos títulos adicionados das suas pastas",
  "Added {n} new titles from your folders#one": "{n} novo título adicionado das suas pastas",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Crie um grupo, escolha sua arte e organize listas do MDBList e do Trakt dentro dele.",
  "{n} lists": "{n} listas",
  "{n} lists#one": "{n} lista",
  "Unavailable list": "Lista indisponível",
  "PublicMetaDB list": "Lista do PublicMetaDB",
  "Default list": "Lista padrão",
  "Set as default": "Definir como padrão",
  "Refresh PublicMetaDB lists": "Atualizar as listas do PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Sua lista padrão do PublicMetaDB está indisponível. Selecione uma lista e defina-a como padrão.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "«Adicionar ao PMDB» salva na sua lista padrão. Navegar por outra lista não a altera.",
  'Your first "Add to PMDB" will create a private watchlist.':
    "Seu primeiro «Adicionar ao PMDB» criará uma watchlist privada.",
  "This PublicMetaDB list is empty.": "Esta lista do PublicMetaDB está vazia.",
  "{n} in your Nuvio library": "{n} na sua biblioteca do Nuvio",
  "Release to place": "Solte para posicionar",
  "Born today": "Nascidos hoje",
  "Seen all {total} films": "Você assistiu a todos os {total} filmes",
  "Seen {n} of {total} films": "Você assistiu a {n} de {total} filmes",
  Editing: "Edição",
  "Production Design": "Design de produção",
  "Costume Design": "Figurino",
  "Searching streams": "Procurando streams",
  "Sources unavailable": "Fontes indisponíveis",
  "The service refused the request, so there was nothing for the plugin to return.":
    "O serviço recusou a requisição, então não havia nada para o plugin retornar.",
  "No synopsis yet.": "Ainda não há sinopse.",
  "Return to playback": "Voltar à reprodução",
  "You just finished": "Você acabou de terminar",
  "Closing in {n}s": "Fechando em {n}s",
  "Arrange the plugin tab": "Organizar a aba de plugins",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Isto organiza a página Todos os plugins. Um plugin individual continua listando suas próprias fileiras como as informa.",
  "No plugin has any rows to arrange.": "Nenhum plugin tem fileiras para organizar.",
  "All plugins": "Todos os plugins",
  "Filter plugins...": "Filtrar plugins...",
  "Results for {q}": "Resultados para {q}",
  "Search the plugins for a title": "Procurar um título nos plugins",
  "No plugin has anything for that title.": "Nenhum plugin tem algo para esse título.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Todas as fileiras estão ocultas. Use Organizar para trazer uma de volta.",
  "No plugin catalogs yet": "Ainda não há catálogos de plugins",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Instale um plugin que ofereça fileiras próprias e elas aparecerão aqui como fileiras de pôsteres.",
  "Manage plugins": "Gerenciar plugins",
  Anyone: "Qualquer um",
  Selected: "Selecionado",
  "Account Provider": "Provedor de conta",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Escolha qual serviço de streaming controla sua identidade ativa, perfis, progresso de reprodução e addons.",
  "Connected as {email}": "Conectado como {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Usa o backend na nuvem do Stremio. Sua biblioteca, os addons de streaming instalados e o histórico oficial continuam sincronizados com sua conta do Stremio.",
  "Single cloud account": "Conta única na nuvem",
  "Stremio Addon Protocol": "Stremio Addon Protocol",
  "Harbor local profiles": "Perfis locais do Harbor",
  "Connect Stremio": "Conectar o Stremio",
  "Select Stremio": "Selecionar o Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Usa o backend na nuvem do Nuvio. Sincronize até 6 perfis na nuvem, bloqueios por PIN no servidor, Continuar Assistindo por perfil e addons herdados do perfil principal.",
  "6 cloud profiles": "6 perfis na nuvem",
  "Cloud PIN protection": "Proteção por PIN na nuvem",
  "Isolated continue watching": "Continuar Assistindo isolado",
  "Connect Nuvio": "Conectar o Nuvio",
  "Select Nuvio": "Selecionar o Nuvio",
  "How Account Provider works:": "Como o provedor de conta funciona:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Ao selecionar um provedor, seus perfis, histórico de reprodução e addons passam para o ecossistema desse provedor. As duas contas continuam autenticadas, então você pode alternar entre elas a qualquer momento sem perder dados.",
  "Profile name is synced directly with your Nuvio account.":
    "O nome do perfil é sincronizado diretamente com sua conta do Nuvio.",
  "Reset to Nuvio avatar": "Redefinir para o avatar do Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Entre ou vincule em nuvio.tv/link para sincronizar perfis, watchlist e addons.",
  "Connected to Nuvio": "Conectado ao Nuvio",
  "Nuvio Account ID": "ID da conta do Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Identificador único da sua conta do Nuvio na nuvem.",
  "Stops syncing with your Nuvio account on this device.":
    "Para de sincronizar com sua conta do Nuvio neste dispositivo.",
  "Sync with Nuvio Profile": "Sincronizar com o perfil do Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Vincule este perfil do Harbor ({name}) a um espaço específico de perfil do Nuvio na nuvem. O progresso de reprodução e Continuar Assistindo continuarão isolados neste perfil.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "O Nuvio oferece até 6 perfis na nuvem com Continuar Assistindo isolado, addons sincronizados e bloqueios por PIN.",
  "Connect Nuvio account": "Conectar conta do Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Escolha um perfil para alternar. Você pode editar os detalhes e as configurações do seu próprio perfil.",
  "Sync profiles now": "Sincronizar perfis agora",
  "Syncing...": "Sincronizando...",
  "Nuvio collection": "Coleção do Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Conecte primeiro sua conta do Nuvio. Seus addons instalados são sincronizados de lá.",
  "Pulled from your Nuvio account.": "Obtido da sua conta do Nuvio.",
  "Addon collection mode": "Modo de coleção de addons",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Escolha se o Nuvio opera com seus próprios addons isolados ou se combina com sua biblioteca do Stremio.",
  "Maintain separate addons": "Manter addons separados",
  Isolated: "Isolado",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Mantém uma lista de addons independente para o Nuvio. Os addons do Stremio ficam separados e não vazam para as páginas do Nuvio nem para as fontes de stream da reprodução.",
  "Display combined addons": "Exibir addons combinados",
  "With tags": "Com tags",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Mostra juntos os addons do Nuvio e do Stremio na sua biblioteca, com tags de origem [Nuvio] e [Stremio] no gerenciador de addons e nas fontes de streaming.",
  "Privileges for secondary profiles": "Privilégios dos perfis secundários",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Por padrão, os perfis secundários só podem personalizar o próprio perfil e as próprias preferências. Você pode conceder aos perfis secundários permissão para realizar as ações administrativas abaixo.",
  "Allow adding new profiles": "Permitir adicionar novos perfis",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Exibe o botão «+ Adicionar perfil» em Configurações e em «Quem está assistindo?» para os perfis secundários.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "Este arquivo está no OneDrive. Se «Arquivos Sob Demanda» estiver ativado, o arquivo é um marcador na nuvem até ser baixado. Clique nele com a tecla Control no Finder e escolha",
  "Allow configuring the profile prompt": "Permitir configurar a pergunta de perfil",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Permite que os perfis secundários alterem quando o Harbor pergunta quem está assistindo e se o som do perfil toca.",
  "Allow switching account provider": "Permitir trocar o provedor de conta",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Permite que os perfis secundários acessem a aba Provedor de conta e alternem entre os modos Stremio e Nuvio.",
  "Allow managing Harbor account": "Permitir gerenciar a conta do Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Permite que os perfis secundários acessem a aba da conta do Harbor para ver o status de sincronização e gerenciar as credenciais na nuvem.",
  "Allow managing Stremio & Nuvio account": "Permitir gerenciar a conta do Stremio e do Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Permite que os perfis secundários acessem a aba da conta do Stremio ou do Nuvio para ver credenciais, mapeamento de perfis, links de instalação e addons sincronizados.",
  "Allow signing out of Stremio & Nuvio from menu": "Permitir sair do Stremio e do Nuvio pelo menu",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Permite que os perfis secundários desconectem ou saiam da conta raiz do Stremio ou do Nuvio pelo menu de perfil no canto superior direito.",
  "Account provider": "Provedor de conta",
  "Accessible for primary profile": "Acessível ao perfil principal",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "As configurações do provedor de conta permitem alternar entre Stremio e Nuvio. Esta ação é restrita ao perfil principal.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "O gerenciamento da conta mestra do Harbor na nuvem é restrito ao perfil principal.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "As credenciais da conta do Nuvio, o mapeamento de espaços de perfil e os addons na nuvem são restritos ao perfil principal.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "As credenciais da conta do Stremio, os links de instalação e os addons sincronizados são restritos ao perfil principal.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Para acessar as configurações administrativas da conta, alterne para o perfil principal ou peça que o perfil principal habilite as permissões em Configurações > Perfis > Privilégios dos perfis secundários.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Conecte sua conta do Nuvio para sincronizar o progresso de reprodução, os espaços de perfil e os addons.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "O Harbor obtém os addons configurados no seu perfil do Nuvio.",
  "Smoothed frame rate": "Taxa de quadros suavizada",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Dobrar é o mais limpo: um filme de 24 fps vira exatamente 48, então todos os quadros ficam espaçados igualmente. Os 60 fixos não dividem 24 de forma exata e são a causa habitual de cintilação ou movimento rasgado.",
  "Turn on SVP above to choose the frame rate.":
    "Ative o SVP acima para escolher a taxa de quadros.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "Igualar à tela",
  "Autoplay trailer resolution": "Resolução do trailer automático",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Resolução dos trailers que tocam automaticamente no Início e nas páginas de detalhes. Resoluções mais altas podem demorar mais para iniciar.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Idioma preferido para os títulos de anime exibidos nos cartões, no seletor e na sua presença no Discord.",
  "Nuvio library": "Biblioteca do Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "O progresso da sua própria conta do Nuvio. A fonte principal para quase todo mundo.",
  "PublicMetaDB progress": "Progresso do PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Traz para a fileira o que você começou a assistir no PublicMetaDB, marcado com o logotipo do PublicMetaDB. Requer uma conta do PublicMetaDB conectada.",
  "Keep folders up to date": "Manter as pastas atualizadas",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Verifica as pastas que já estão na sua biblioteca quando você a abre e adiciona o que houver de novo. Os títulos que você já tem não são alterados, inclusive os que você corrigiu com Identificar.",
  "mpv window": "Janela do mpv",
  "External player": "Player externo",
  "Play in my own mpv": "Reproduzir no meu próprio mpv",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Abre os vídeos no seu mpv instalado, com seu próprio mpv.conf, scripts e teclas. O Harbor o acompanha para salvar seu progresso e marcar episódios como assistidos.",
  "mpv location": "Local do mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "O programa mpv a abrir. Deixe vazio para usar o mpv do seu PATH.",
  "mpv options": "Opções do mpv",
  "Extra command line options passed to mpv. Optional.":
    "Opções extras de linha de comando passadas ao mpv. Opcional.",
  "Picture in picture": "Picture-in-picture",
  "Picture in picture style": "Estilo do picture-in-picture",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "Redimensionar encolhe a própria janela do Harbor, então o app encolhe junto. Destacado move o vídeo para uma janela flutuante própria e devolve o Harbor a você, para continuar navegando enquanto reproduz.",
  Resize: "Redimensionar",
  Detached: "Destacado",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "O Harbor não conseguiu iniciar o ambiente de execução de que as extensões do Android precisam. Reinstale o Harbor ou instale o Java 17 ou mais recente e tente novamente.",
  "Plugins are disabled for this installation.": "Os plugins estão desativados nesta instalação.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Isto não parece um repositório de plugins. O Harbor lê seus próprios manifestos de plugins, manifestos de scripts de provedor e repositórios de extensões do Android.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Isso é um link de app, não um endereço da web. Abra o repositório em um navegador e cole o link https do arquivo JSON dele.",
  "This kind of extension can only be installed in the desktop app.":
    "Este tipo de extensão só pode ser instalado no aplicativo para desktop.",
  "Could not install: {error}": "Não foi possível instalar: {error}",
  "Stopped after {n} failures.": "Interrompido após {n} falhas.",
  "Stopped after {n} failures.#one": "Interrompido após {n} falha.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Os plugins procuram streams em sites que o Harbor não conhece. Tudo aqui foi instalado por você, a partir de repositórios que você escolheu.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Pausa ou retoma todos os plugins de uma vez, sem remover nada. A chave abaixo decide onde eles são consultados.",
  "Use plugins outside the Plugins page": "Usar plugins fora da página Plugins",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Permite que as extensões do Android, que montam fileiras próprias, também sejam consultadas a partir de Início, Descobrir, Catálogos, busca e do botão Reproduzir. Um plugin sem fileiras próprias não tem outro lugar onde ser encontrado, então é consultado de qualquer forma.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Permite que o download automático e a pré-busca do próximo episódio também consultem os plugins. Desativado, mantém os plugins fora do trabalho em segundo plano.",
  "Show languages on plugin posters": "Mostrar idiomas nos pôsteres de plugins",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Alguns plugins nomeiam uma listagem com tudo o que ela contém, então os idiomas estão no título. O Harbor os extrai e coloca selos no pôster. Só é exibido quando o plugin fornece.",
  "Show quality on plugin posters": "Mostrar qualidade nos pôsteres de plugins",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Coloca selos nas resoluções que a listagem de um plugin nomeia, da melhor para a pior, e conta as demais. Só é exibido quando o plugin fornece.",
  "Refresh all": "Atualizar tudo",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Executa todos os plugins que o Harbor tinha deixado de usar. O que responder volta; os demais continuam pausados.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Cole o link do manifesto de um repositório em que você confia. O Harbor lê como estão seus próprios repositórios de plugins, de scripts de provedor e de extensões do Android, e não instala nada até você decidir.",
  "Reopen playing broadcasts after changing this setting.":
    "Reabra as transmissões em reprodução depois de alterar esta configuração.",
  "Please enter your PublicMetaDB API key": "Digite sua chave de API do PublicMetaDB",
  "Invalid API key or unable to reach PublicMetaDB":
    "Chave de API inválida ou não foi possível acessar o PublicMetaDB",
  "Connection failed. Check your network or API key":
    "A conexão falhou. Verifique sua rede ou a chave de API",
  "Connection verified": "Conexão verificada",
  "Connection failed": "Falha na conexão",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Acompanhe seu histórico de reprodução e sincronize os pontos de retomada com o PublicMetaDB. Gere uma chave de API nas configurações do seu perfil do PublicMetaDB para conectar.",
  "Username (optional)": "Nome de usuário (opcional)",
  "e.g. username": "ex.: usuario",
  "API Key": "Chave de API",
  "Hide key": "Ocultar chave",
  "Show key": "Mostrar chave",
  "Connect PublicMetaDB": "Conectar o PublicMetaDB",
  "Get an API key": "Obter uma chave de API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "O Harbor registrará seu progresso de reprodução e sincronizará o histórico com o PublicMetaDB.",
  "Tracking & Scrobble": "Acompanhamento e scrobble",
  "Scrobble playback progress": "Registrar o progresso de reprodução",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Salva automaticamente os pontos de retomada e marca itens como concluídos no PublicMetaDB enquanto você assiste.",
  "Show in Continue Watching": "Mostrar em Continuar Assistindo",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Inclui os pontos de retomada do PublicMetaDB na fileira Continuar Assistindo do Início do Harbor.",
  "Account & Connection": "Conta e conexão",
  "PublicMetaDB username": "Nome de usuário do PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Perfil vinculado a publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Defina seu nome de usuário para vincular diretamente ao seu perfil público.",
  "Set username": "Definir nome de usuário",
  "Verify connection": "Verificar conexão",
  "Test that your stored API key is still valid and reachable.":
    "Verifique se a chave de API salva ainda é válida e está acessível.",
  "Testing...": "Testando...",
  "Test Connection": "Testar conexão",
  "Disconnect PublicMetaDB?": "Desconectar o PublicMetaDB?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "O registro de reprodução e a sincronização de pontos de retomada com o PublicMetaDB serão interrompidos para este perfil.",
  "Choose trailer playback quality.": "Escolha a qualidade de reprodução do trailer.",
  Seconds: "Segundos",
  sec: "s",
  "More like this at the end": "Mais como este, no final",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Mostra recomendações quando um filme, final de série ou filme de anime termina. No final, o cartão preenche a tela; antes do final, o filme encolhe para um canto e continua tocando por trás.",
  "Custom lead time": "Antecedência personalizada",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Digite um tempo exato de até 30 minutos. Só minutos conta como 00 segundos; só segundos conta como 0 minuto.",
  Countdown: "Contagem regressiva",
  "Act automatically if nothing is chosen before time runs out.":
    "Age automaticamente se nada for escolhido antes de o tempo acabar.",
  "Countdown length": "Duração da contagem regressiva",
  "How long Harbor waits before acting on the countdown.":
    "Quanto tempo o Harbor espera antes de agir na contagem regressiva.",
  "{n}s": "{n}s",
  "When the countdown ends": "Quando a contagem regressiva termina",
  "Close the player, or start whichever recommendation is focused.":
    "Fecha o player ou inicia a recomendação em foco.",
  "Play focused": "Reproduzir a em foco",
  "Episode and season metadata": "Metadados de episódios e temporadas",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Listas de episódios em cache, detalhes de temporadas e referências de arte. Reconstruído enquanto você navega.",
  "{n} entries": "{n} entradas",
  "{n} entries#one": "{n} entrada",
  "{n} cache hits": "{n} acertos de cache",
  "{n} cache hits#one": "{n} acerto de cache",
  "{n} cache misses": "{n} falhas de cache",
  "{n} cache misses#one": "{n} falha de cache",
  "Poster thumbnails": "Miniaturas de pôsteres",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Miniaturas de episódios e pôsteres, mantidas por até 30 dias com limite de 2 GB. Reconstruídas enquanto você navega.",
  "{size} across {n} files": "{size} em {n} arquivos",
  "{size} across {n} files#one": "{size} em {n} arquivo",
  "How often Harbor re-reads this library automatically.":
    "Com que frequência o Harbor relê esta biblioteca automaticamente.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Se você ia enviar algo, envie ao Stremio acima ou a uma das instituições de caridade abaixo. Todas fazem mais bem com isso.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Apoie o Stremio ou doe a qualquer instituição de caridade abaixo e o selo aparece no seu perfil.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.":
    "Configurações sazonais temporárias para o Spooktober.",
  "Spooktober banner": "Banner do Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Oculte o banner, mantenha-o pequeno no canto superior direito do destaque ou mostre o banner completo abaixo do destaque.",
  "Small - Top Right": "Pequeno - canto superior direito",
  "Below hero": "Abaixo do destaque",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Redimensione separadamente os títulos das fileiras, os títulos sob os cartões de pôster e o título do player. Você também pode iniciar o título do player com o nome da série em vez do episódio.",
  "Card title size": "Tamanho do título do cartão",
  "Movie and TV show titles beneath poster cards.":
    "Títulos de filmes e séries sob os cartões de pôster.",
  "Card title preview": "Prévia do título do cartão",
  "The Lord of the Rings: The Fellowship of the Ring": "O Senhor dos Anéis: A Sociedade do Anel",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Entre primeiro no Nuvio para que o Harbor saiba qual watchlist sincronizar.",
  "Prize pool": "Premiação",
  "Match list only; bracket structure is not available for this title.":
    "Somente lista de partidas; a estrutura da chave não está disponível para este título.",
  "Race time": "Tempo de corrida",
  "Average speed (mph)": "Velocidade média (mph)",
  Leader: "Líder",
  "Full score": "Placar final",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Removido neste dispositivo. Parte do progresso de reprodução dos provedores não pôde ser limpa.",
  "Also clear provider playback progress": "Limpar também o progresso de reprodução dos provedores",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Ao dispensar um cartão de Continuar Assistindo, apaga também a posição de reprodução salva em todos os provedores conectados. O histórico, as avaliações e os status da watchlist não mudam.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Sem fonte de guia para esta playlist. Adicione uma URL de EPG para ver a programação.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Guia indisponível. Verifique a fonte do EPG ou atualize a playlist.",
  "Move subtitles above player controls": "Mover as legendas acima dos controles do player",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Eleva as legendas enquanto os controles do player aparecem para que eles nunca as cubram. Legendas que você já posicionou mais acima permanecem onde estão.",
  "Seekr · preview thumbnails": "Seekr · miniaturas de prévia",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Opcional. Cole sua própria chave de API gratuita do Seekr para mostrar primeiro as miniaturas de prévia do Seekr e recorrer ao trickplay local do FFmpeg quando o Seekr não tiver correspondência. Deixe em branco para usar somente prévias locais.",
  "Get a key at seekr.tv": "Obtenha uma chave em seekr.tv",
  "Seekr preview thumbnails": "Miniaturas de prévia do Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "«{title}» será removido de Continuar Assistindo e marcado como abandonado nos rastreadores conectados que oferecem suporte.",
  "Allow playing unreleased episodes": "Permitir reproduzir episódios não lançados",
  "Also remove hardcoded styling": "Remover também o estilo embutido",
  "Auto pre-download next episode": "Pré-download automático do próximo episódio",
  "Automatic (audio track)": "Automático (faixa de áudio)",
  "Automatic (Silero → Moonshine)": "Automático (Silero → Moonshine)",
  "Automatic next-episode downloads turned off":
    "Downloads automáticos do próximo episódio desativados",
  "Automatic next-episode downloads turned on":
    "Downloads automáticos do próximo episódio ativados",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "Automático usa primeiro o Silero e depois o Moonshine quando necessário. O Moonshine direto ignora a correspondência de tempo do Silero nos testes de Sincronizar a partir da reprodução.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "Automático usa a faixa de áudio atualmente selecionada. Nunca deduz a partir das legendas nem baixa um modelo sem aprovação. Substitua isto se uma faixa de áudio tiver metadados de idioma incorretos.",
  "Award badge": "Selo de prêmio",
  "Award display mode": "Modo de exibição de prêmios",
  "Award tabs": "Abas de prêmios",
  "Cached pages": "Páginas em cache",
  "Catalogs only": "Somente catálogos",
  "Checking Moonshine…": "Verificando o Moonshine…",
  "Checking speech model…": "Verificando o modelo de fala…",
  "Choose external subtitle for Auto sync":
    "Escolher uma legenda externa para a sincronia automática",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Escolha como as vitórias em prêmios aparecem nos cartões. As abas de prêmios da TV sempre ficam no topo.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Escolha como as vitórias em prêmios aparecem nos cartões. Você pode posicionar as abas de prêmios abaixo.",
  "Connecting to model server…": "Conectando ao servidor de modelos…",
  "Could not find a source for the next episode.":
    "Não foi possível encontrar uma fonte para o próximo episódio.",
  "Could not prepare the next-episode download.":
    "Não foi possível preparar o download do próximo episódio.",
  "Could not start the next-episode download.":
    "Não foi possível iniciar o download do próximo episódio.",
  "Couldn't prepare this download. Try another source.":
    "Não foi possível preparar este download. Tente outra fonte.",
  "Couldn't start this download. Try another source.":
    "Não foi possível iniciar este download. Tente outra fonte.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Crie seções aqui e escolha uma seção do Início ao editar um grupo. Use Personalizar Início para organizar as fileiras.",
  "Done selecting": "Seleção concluída",
  "Download {language} model": "Baixar o modelo de {language}",
  "Download a Moonshine language model?": "Baixar um modelo de idioma do Moonshine?",
  "Download completed": "Download concluído",
  "Download language model": "Baixar modelo de idioma",
  "Download model": "Baixar modelo",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Baixe apenas os idiomas que quiser. Os modelos continuam instalados entre as sessões de reprodução; trocar de idioma não inicia um download. O Silero funciona sem os modelos do Moonshine.",
  "Download preparation timed out. Choose another source.":
    "A preparação do download esgotou o tempo. Escolha outra fonte.",
  "Download queued · {pct}%": "Download na fila · {pct}%",
  "Downloading model": "Baixando modelo",
  "Drop show": "Abandonar série",
  "Drop show?": "Abandonar a série?",
  "Dropped {title}": "Abandonado: {title}",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "Legendas embutidas mudando de tamanho entre títulos ou mostrando caixas vazias? Escolha Usar meu estilo. Se o texto ainda mantiver a própria fonte ou cores, ative Remover também o estilo embutido. Para as caixas, escolha também árabe em Fonte.",
  "Estimated timing applied": "Ajuste de tempo estimado aplicado",
  "Failed to transfer primary profile.": "Falha ao transferir o perfil principal.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Falha ao transferir o perfil principal. Verifique as credenciais e tente novamente.",
  Fast: "Rápido",
  Feed: "Novidades",
  "Find external subtitles for Auto sync": "Procurar legendas externas para a sincronia automática",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Impõe seu tamanho, fonte e cor às legendas estilizadas para que todos os arquivos tenham o mesmo visual. Ideal para árabe ou legendas que mostram caixas.",
  "Hide advanced": "Ocultar avançado",
  "Hide group title on Home": "Ocultar o título do grupo no Início",
  "Home section": "Seção do Início",
  "Home sections": "Seções do Início",
  "Install Moonshine test runtime": "Instalar o ambiente de testes do Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Instalado localmente. O modelo é usado nas tentativas difíceis de sincronizar legendas.",
  "Installed size": "Tamanho instalado",
  "Keep the file's look": "Manter o visual do arquivo",
  "Language model installed": "Modelo de idioma instalado",
  "Language model not installed": "Modelo de idioma não instalado",
  "Language model to manage": "Modelo de idioma a gerenciar",
  "Listening to playback": "Ouvindo a reprodução",
  "Manage Moonshine models": "Gerenciar modelos do Moonshine",
  "Manually stopped for this episode": "Interrompido manualmente para este episódio",
  "Match my size": "Igualar ao meu tamanho",
  "Matched embedded subtitles": "Legendas embutidas correspondentes",
  "Matching source": "Fonte correspondente",
  "Moonshine direct (testing)": "Moonshine direto (testes)",
  "Moonshine language": "Idioma do Moonshine",
  "Moonshine language selection": "Seleção de idioma do Moonshine",
  "Moonshine operation failed": "A operação do Moonshine falhou",
  "Moonshine's manual language override is set to":
    "A substituição manual de idioma do Moonshine está definida como",
  "New Home section": "Nova seção do Início",
  "Next episode downloaded": "Próximo episódio baixado",
  "Next episode: no matching source found":
    "Próximo episódio: nenhuma fonte correspondente encontrada",
  "No award": "Sem prêmio",
  "No downloadable next-episode source is available.":
    "Nenhuma fonte baixável do próximo episódio está disponível.",
  "No matching release found for the next episode.":
    "Nenhum release correspondente encontrado para o próximo episódio.",
  "No matching source": "Nenhuma fonte correspondente",
  "Not available while only the font changes.": "Indisponível quando só a fonte muda.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Ativado por padrão: Continuar Assistindo permite reproduzir o próximo episódio mesmo quando a data de lançamento ainda está no futuro. Desative para bloquear Reproduzir até ele ir ao ar. A contagem regressiva e o rótulo Em breve continuam visíveis nos dois casos.",
  "On still-airing series": "Em séries ainda no ar",
  "On the TV": "Na TV",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Download único opcional. O reconhecimento de fala roda no seu dispositivo; o modelo é mantido entre as atualizações do app.",
  "Pre-download notifications": "Notificações de pré-download",
  "Pre-download skipped to protect the currently playing torrent.":
    "Pré-download ignorado para proteger o torrent em reprodução.",
  "Pre-downloading {episode}": "Pré-baixando {episode}",
  "Preparing in the background": "Preparando em segundo plano",
  "Primary profile PIN": "PIN do perfil principal",
  "Processing Moonshine request…": "Processando a requisição do Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "O PublicMetaDB marcará esta série como abandonada, a removerá da sua watchlist do PMDB, se estiver lá, e apagará o progresso de retomada salvo. O histórico de episódios assistidos é mantido.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "As legendas de referência sugerem um ajuste, mas a verificação com o áudio do vídeo não estava disponível. Confirme o tempo antes de mantê-lo.",
  "Remove model": "Remover modelo",
  "Remove section": "Remover seção",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Remove as tags que a legenda fixa em cada linha, como a própria fonte ou cores. Necessário quando Usar meu estilo não muda o texto. Quebra letreiros e karaokê.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Ao remover uma seção, seus grupos voltam para Meus grupos. Seus grupos e listas são mantidos.",
  "Searching in the background": "Procurando em segundo plano",
  "Section name": "Nome da seção",
  "Select best available source automatically":
    "Selecionar automaticamente a melhor fonte disponível",
  "Select downloads for {title}": "Selecionar downloads de {title}",
  "Select multiple": "Selecionar vários",
  "Selected downloads": "Downloads selecionados",
  "Show in": "Mostrar em",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Mostra Mais como este depois do último episódio exibido, mesmo quando episódios futuros estão listados. Ainda assim não aparece antes do último episódio exibido.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Mostra o logotipo do filme ou da série em vez do nome no topo do player quando há arte disponível.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "O Silero ainda consegue sincronizar sem ele. Este modelo só é baixado se você aprovar. Se o idioma do áudio estiver errado, altere a substituição do Moonshine em Configurações.",
  "Speech engine": "Mecanismo de fala",
  "Speech engine (testing)": "Mecanismo de fala (testes)",
  "Speech model operation failed": "A operação do modelo de fala falhou",
  "Sync from playback": "Sincronizar a partir da reprodução",
  "Target profile PIN": "PIN do perfil de destino",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "O ambiente experimental precisa do Python 3. O empacotamento nativo do ambiente ainda não está disponível nesta versão.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Novo, Nos Cinemas, Reexibição. Desative para uma grade mais limpa. Os chips de nota ficam separados, abaixo.",
  "The next-episode source is not downloadable.":
    "A fonte do próximo episódio não pode ser baixada.",
  "The selected audio track is labeled": "A faixa de áudio selecionada está rotulada como",
  "The show could not be dropped.": "Não foi possível abandonar a série.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Esta estimativa corresponde às legendas embutidas no vídeo. Elas também podem estar fora de sincronia com a fala.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Este ajuste foi medido com o diálogo embutido perto da cena atual. Aplicá-lo desloca toda a faixa de legendas; outras cenas ainda podem precisar de um tempo diferente.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Esta fonte abre um site e não pode ser baixada. Escolha outra fonte.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Este torrent já está em reprodução. Escolha outra fonte para não interromper a reprodução.",
  "to a template to switch between landscape and poster.":
    "a um modelo para alternar entre paisagem e pôster.",
  "Toggle off and on to retry": "Desligue e ligue de novo para tentar outra vez",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Transcreve breves amostras de fala no seu dispositivo para sincronizar legendas difíceis. O Harbor usa um modelo instalado que corresponda à sua faixa de áudio e pergunta antes de baixar um que esteja faltando.",
  "Transferring...": "Transferindo...",
  "Turn off pre-download notifications": "Desativar as notificações de pré-download",
  "Turn on pre-download notifications": "Ativar as notificações de pré-download",
  "TV cards use 16:9 art when the service supports it; add":
    "Os cartões de TV usam arte 16:9 quando o serviço oferece suporte; adicione",
  "Use same release as current playback": "Usar o mesmo release da reprodução atual",
  "Use title artwork in the player": "Usar a arte do título no player",
  "Using remembered online source": "Usando a fonte online lembrada",
  "Video type": "Tipo de vídeo",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Quando os idiomas diferem, o Harbor pode usar uma legenda do mesmo release como referência de tempo. Com o reconhecimento de fala ativado e seu modelo instalado, a sincronia automática e Sincronizar a partir da reprodução também podem comparar fala e pausas para sugerir um ajuste de tempo para você revisar.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "O Whisper não está incluído nesta versão. Instale uma versão do Harbor para Windows com suporte ao Whisper.",
  "Whisper model download progress": "Progresso do download do modelo do Whisper",
  "Whisper Tiny speech model": "Modelo de fala Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Você pode adicionar até {count} catálogos. Remova um primeiro.",
  "You can add up to {count} catalogs. Remove one first.#one":
    "Você pode adicionar até {count} catálogo. Remova um primeiro.",
  "Sync watch progress with AniList": "Sincronizar o progresso de reprodução com o AniList",
  "Sync watch progress with MyAnimeList": "Sincronizar o progresso de reprodução com o MyAnimeList",
  "Offset badge position": "Posição do selo de ajuste",
  "Offset badge size": "Tamanho do selo de ajuste",
  "Sync badge position": "Posição do selo de sincronização",
  "Your library is empty": "Sua biblioteca está vazia",
  "Titles you save show up here. What you have watched is under History.":
    "Os títulos que você salvar aparecem aqui. O que você assistiu está em Histórico.",
  "End of film": "Fim do filme",
  "The filled part of the timeline. White unless you pick a color.":
    "A parte preenchida da linha do tempo. Branca, a menos que você escolha uma cor.",
  "Default (white)": "Padrão (branco)",
  "Image subtitles": "Legendas em imagem",
  "Drawn as pictures: only their position and size can be changed.":
    "Desenhadas como imagens: só é possível alterar a posição e o tamanho.",
  "Picture and aspect ratio": "Imagem e proporção",
  "Anime4K and shaders": "Anime4K e shaders",
  "Unknown quality": "Qualidade desconhecida",
  "Signed in as {name}.": "Conectado como {name}.",
  "Not signed in. You can sign in from Settings.":
    "Você não está conectado. Pode entrar em Configurações.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Ainda não há uma fonte de streaming. O Harbor vai pedir uma na primeira vez que você tocar em Reproduzir.",
  "One streaming source is ready.": "Há uma fonte de streaming pronta.",
  "{n} streaming sources are ready.": "Há {n} fontes de streaming prontas.",
  "{n} streaming sources are ready.#one": "Há {n} fonte de streaming pronta.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Os idiomas de legendas, os serviços de streaming e a chave do TMDB estão em Configurações.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Para os menus e rótulos do Harbor. Você pode alterar em Configurações.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Traz sua biblioteca, Continuar Assistindo e addons com você. Você pode pular isto e entrar depois em Configurações.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name} foi adicionado, mas não encontra streams. Adicione um que encontre.",
  "Add a streaming source": "Adicionar uma fonte de streaming",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "O Harbor lista filmes e séries, mas não guarda o vídeo. Uma fonte de streaming é um addon que o encontra.",
  "These are ready:": "Estes estão prontos:",
  "You need one to play {title}.": "Você precisa de uma para reproduzir {title}.",
  "You need one to play anything.": "Você precisa de uma para reproduzir qualquer coisa.",
  "Looking for your addons…": "Procurando seus addons…",
  "Addon link": "Link do addon",
  "Adding…": "Adicionando…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Sua conta do Stremio ainda não tem uma fonte de streaming. Cole o link da página de um addon; um link stremio:// também funciona.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Cole o link da página de um addon; um link stremio:// também funciona.",
  "Customize pages": "Personalizar páginas",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Reordene, oculte e renomeie as fileiras de uma página. A página abre pronta para edição; escolha Edição concluída quando terminar.",
  "Show all settings": "Mostrar todas as configurações",
  "More settings": "Mais configurações",
  "Fewer settings": "Menos configurações",
  "On the wide card": "No cartão largo",
  "Show release filenames in the Condensed picker.":
    "Mostra os nomes de arquivo dos releases no seletor condensado.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Mostra as descrições completas dos addons no seletor do Stremio e nos downloads.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "O ranking do Harbor coloca primeiro as fontes com melhor pontuação. A ordem dos addons mantém os resultados de cada addon na ordem em que foram retornados, como o Stremio faz. A prioridade de streams abaixo decide qual addon lidera, nos dois modos.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Mostra os resultados de cada addon na ordem em que foram retornados, agrupados pela sua lista de addons, como o Stremio faz.",
  "Move focus with the arrow keys and Return.": "Mova o foco com as teclas de seta e Enter.",
  "Keyboard navigation": "Navegação por teclado",
  "Keyboard navigation in the player": "Navegação por teclado no player",
  "Turn on keyboard navigation above to use it in the player.":
    "Ative acima a navegação por teclado para usá-la no player.",
  "During playback": "Durante a reprodução",
  "Title pages": "Páginas de títulos",
  "Keep unwatched episode details hidden.":
    "Mantém ocultos os detalhes dos episódios não assistidos.",
  "Card previews": "Prévias nos cartões",
  "Play previews on cards": "Reproduzir prévias nos cartões",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Pare o ponteiro sobre um cartão e ele se abre para o lado para tocar o trailer, com Reproduzir ao lado. Desativado: os cartões ficam como estão.",
  "All films": "Todos os filmes",
  "Choose where videos are saved, and how their folders are organized.":
    "Escolha onde os vídeos são salvos e como as pastas deles são organizadas.",
  "The icon in the Dock updates right away.": "O ícone no Dock é atualizado imediatamente.",
  "Re-apply to the Dock now": "Reaplicar ao Dock agora",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Preenche a tela, mas a barra de título, a barra de menus e o Dock permanecem.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "A mesma cobertura, mas ainda é uma janela, então alternar entre apps continua instantâneo.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Cobre tudo. A barra de menus e o Dock ficam ocultos.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "O HTML5 reproduz tudo o que a web view do sistema suporta. O mpv cuida de TrueHD, DTS-HD, AV1, contêineres incomuns e HDR. Automático escolhe conforme a fonte.",
  "Video downloads are managed on the Downloads page.":
    "Os downloads de vídeo são gerenciados na página Downloads.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Interrompe a reprodução ao minimizar o Harbor para o Dock.",
  "API keys": "Chaves de API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "As chaves e tokens digitados em Configurações: TMDB, serviços debrid, legendas e o resto.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Seus logins salvos do Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm e servidores de mídia, e a conta do Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Os logins e as chaves são selados no arquivo com uma frase secreta. Restaurá-los exige a mesma frase; nada pode recuperá-la se ela for perdida.",
  Passphrase: "Frase secreta",
  "Passphrase again": "Frase secreta novamente",
  "The two passphrases are not the same.": "As duas frases secretas não são iguais.",
  "Use at least {n} characters.": "Use pelo menos {n} caracteres.",
  "Use at least {n} characters.#one": "Use pelo menos {n} caractere.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Os logins e as chaves dele estão selados com uma frase secreta. Digite-a para restaurá-los também, ou restaure todo o resto sem eles.",
  "That passphrase does not open this backup's sign-ins.":
    "Essa frase secreta não abre os logins deste backup.",
  "Restore without sign-ins": "Restaurar sem logins",
  "Restore with sign-ins": "Restaurar com logins",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Parte do histórico ou das configurações é grande demais para sincronizar. O que cabe continua sincronizando; o resto fica salvo neste computador.",
  "Request log": "Log de requisições",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Se títulos, arte ou imagens de episódios carregam devagar, este log mostra quais requisições foram lentas.",
  "Request timing log": "Log de tempos de requisições",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Quanto tempo as requisições recentes levaram, da mais lenta para a mais rápida. Fica neste dispositivo até você enviá-lo a alguém, e os endereços são encurtados para deixar de fora chaves e dados de conta.",
  "Copy request log": "Copiar o log de requisições",
  "Save request log…": "Salvar o log de requisições…",
  "Request log copied.": "Log de requisições copiado.",
  "Request log saved.": "Log de requisições salvo.",
  "Could not copy the request log.": "Não foi possível copiar o log de requisições.",
  "{award} Winner": "Vencedor de {award}",
  "{award} Nominee": "Indicado a {award}",
  "Press Enter or Space to type": "Pressione Enter ou Espaço para digitar",
  "Text mode — Esc to exit": "Modo de texto — Esc para sair",
  " through ": " até ",
  "Bottom center": "Parte inferior central",
  "its name": "seu nome",
  "TV Short": "Série curta de TV",
};
export default newStrings;
