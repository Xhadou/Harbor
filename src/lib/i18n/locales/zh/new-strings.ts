const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "选择在标题上点按“播放”时的行为。“选择来源”让你完全掌控画质和来源。",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor 会在 GitHub 上检查新版本。在你确认之前不会下载任何内容，已忽略的更新也不会再次打扰你。",
  "Checking GitHub for a newer build.": "正在 GitHub 上检查更新的版本。",
  "Episode information is unavailable": "暂无剧集信息",
  "Use TMDB for Top Match in search": "搜索时使用 TMDB 获取最佳匹配",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "即使在仅插件模式下，也使用已保存的 TMDB 密钥获取最佳匹配。如果不可用或已关闭，则使用优先级最高的元数据插件的搜索结果。",
  "Disable built-in metadata": "停用内置元数据",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "使用已安装的插件和你配置的提供商。停用 Harbor 无需密钥的内置元数据及备用来源。更改此选项后请重启 Harbor。",
  "Metadata source priority": "元数据来源优先级",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "选择由哪些插件和已配置的提供商为各部分提供数据。第一个有值的来源优先。",
  "Configure metadata sources": "配置元数据来源",
  "Each section falls through in order until a source provides a value.":
    "各部分会按顺序依次尝试，直到有来源提供值。",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "各部分会按顺序依次尝试，直到有来源提供值。拖动来源或使用箭头调整顺序。",
  "fallback order": "备用顺序",
  "No sources are available for this section.": "此部分没有可用来源。",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "此处仅显示已配置的提供商。剧集和季的编号每次只沿用一个来源。",
  "Reset section": "重置此部分",
  "Episode and Seasons": "剧集和季",
  "Search / Top Match": "搜索 / 最佳匹配",
  "Addon and TMDB order used by search results and Top Match.":
    "搜索结果和最佳匹配所用的插件与 TMDB 顺序。",
  "Show source labels on the detail page": "在详情页显示来源标签",
  "Useful for checking which addon or provider supplied each part.":
    "便于查看每部分内容由哪个插件或提供商提供。",
  Key: "键",
  Transform: "转换",
  "Controlled by disabled built-in metadata": "由“停用内置元数据”控制",
  "Hide watched movies": "隐藏已看过的电影",
  "Checking watched movies...": "正在检查已看过的电影…",
  "No unwatched titles available": "没有未看过的内容",
  "No titles available": "没有可用内容",
  "Season explorer": "季浏览",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "在剧集列表上方显示季栏，包含海报、名称和简介。动漫使用 Harbor 的 TVDB 服务，无需密钥。普通剧集在设置了 TVDB 密钥时使用该密钥，否则使用其 TMDB 元数据。关闭后将隐藏季栏并停止其元数据请求。",
  "Previous seasons": "上一季",
  "More seasons": "更多季",
  "No season synopsis available.": "暂无本季简介。",
  "Hide watched titles in the featured hero": "在焦点推荐中隐藏已看过的内容",
  "Hide watched titles": "隐藏已看过的内容",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "跳过你已看过的推荐。与“在焦点推荐中隐藏已看过的内容”使用相同的观看记录。",
  "Hide watched titles in More like this": "在“更多类似内容”中隐藏已看过的内容",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "你看过的电影和已有观看进度的剧集会在焦点推荐中被跳过，并由同一行中下一个未看过的内容替代。使用本地观看记录、Trakt 和 Simkl。",
  "Rewatching on AniList": "在 AniList 上重看中",
  "Rewatched on AniList": "已在 AniList 上重看",
  "Rewatching on MyAnimeList": "在 MyAnimeList 上重看中",
  "Rewatched on MyAnimeList": "已在 MyAnimeList 上重看",
  "Count AniList rewatches": "统计 AniList 重看次数",
  "Count MyAnimeList rewatches": "统计 MyAnimeList 重看次数",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "观看已看完的动漫时会标记为“重看中”并计入重看次数，而不是重置你的进度。",
  "Turn on Sync watch progress first.": "请先开启“同步观看进度”。",
  "A source couldn't be reached": "有一个来源无法连接",
  "{n} sources couldn't be reached": "有 {n} 个来源无法连接",
  "blocked by the network policy": "被网络策略拦截",
  "timed out": "已超时",
  "returned an error": "返回了错误",
  "couldn't be reached": "无法连接",
  "Added · refresh for updates": "已添加 · 刷新以获取更新",
  "Refresh subtitle": "刷新字幕",
  "Translating… we'll add it when it's ready": "正在翻译…准备好后会为你添加",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "通过 macOS EDR 将 HDR 输出到显示器，而不是降级映射为 SDR。需要关闭 HDR 转 SDR 色调映射、启用内嵌 mpv，并且显示器具备 HDR 余量。下一个视频起生效。实验性：色彩可能显得偏平，HDR 视频之后播放 SDR 视频可能需要调整窗口大小。",
  "Hide this tab": "隐藏此标签页",
  "Show this tab": "显示此标签页",
  "Nothing hidden.": "没有隐藏的内容。",
  "Edit sidebar": "编辑侧边栏",
  "Show all tabs": "显示所有标签页",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "从推荐中隐藏分类。在侧边栏中单独自定义标签页。",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "在首页、发现、热门前 10 和目录中隐藏动漫。西方动画仍会显示。若要隐藏“动漫”标签页，请编辑侧边栏。",
  "Could not sync your display name. Check your connection and try again.":
    "无法同步你的显示名称。请检查网络连接后重试。",
  "Syncing display name…": "正在同步显示名称…",
  "Display name saved to your Harbor account.": "显示名称已保存到你的 Harbor 账户。",
  "Show ignore title button": "显示“忽略此内容”按钮",
  "Display a button on the content advisory card to permanently ignore the title.":
    "在内容警告卡片上显示一个按钮，用于永久忽略该内容。",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "这是 Stremio 插件清单。请从“插件”页面添加。",
  "Skipped: {reason}": "已跳过：{reason}",
  "Share as link": "以链接分享",
  "Back in two weeks": "两周后再提示",
  "Never shown again": "不再显示",
  "Directed by {name}": "导演：{name}",
  "Click to choose": "点按以选择",
  Boat: "小船",
  GIF: "GIF",
  Use: "使用",
  "Highest rated on IMDb": "IMDb 评分最高",
  "Prefer episode still artwork": "优先使用剧集剧照",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "在卡片上显示详情页的剧集剧照，而不是你保存的画面。没有剧照时，会退回使用已保存的画面。",
  "A short note about this list": "关于此列表的简短备注",
  "Couldn't save the update channel. Free some storage and try again.":
    "无法保存更新通道。请释放一些存储空间后重试。",
  "Finish the current download or installation before changing channels.":
    "请先完成当前的下载或安装，再切换通道。",
  "Everything from {name}": "来自 {name} 的全部内容",
  "Filter, sort and search the full catalogue": "筛选、排序和搜索完整目录",
  Launch: "启动",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "每次打开应用时，以适合沙发观看的大屏模式布局启动 Harbor。",
  "Animate backdrop art on Big Picture screens.": "在大屏模式界面上为背景图添加动画。",
  "Press Esc to stop.": "按 Esc 停止。",
  "Harbor and the installer": "Harbor 与安装程序",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "大屏模式的开场动画，以及 Harbor 安装时自行搭建的小船。",
  "The General": "The General",
  "Anime upscalers": "动漫超分工具",
  "Desktop notifications": "桌面通知",
  "Get a system notification on this device when something you follow drops.":
    "你关注的内容上线时，在此设备上收到系统通知。",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Harbor 的通知已被屏蔽。请在系统设置中启用，然后重新开启此项。",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "请先添加 Discord 或 Telegram 目标，或开启“桌面通知”。规则需要有地方发送提醒。",
  "Show a system notification on this device.": "在此设备上显示系统通知。",
  "Turn on Desktop notifications on the Destinations tab first.":
    "请先在“目标位置”标签页中开启“桌面通知”。",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Harbor 测试消息（{service}）。如果你能看到这条消息，说明已连接成功。",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "连接 Discord 或 Telegram，或开启桌面通知，Harbor 会在你关注的内容即将上线时提醒你。先点按“发送测试”给自己发一条示例。",
  "Show cursor": "显示光标",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "关闭后，右摇杆不再在屏幕上显示光标。焦点导航仍可使用。",
  "Hide after idle": "闲置后隐藏",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "停止推动摇杆后光标会淡出。再次推动即可重新显示。",
  "{n} s": "{n} 秒",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "选择内容警告以全彩显示，还是以克制的单色调显示。",
  "Content advisory theme": "内容警告主题",
  Monochrome: "单色",
  "#": "#",
  "%": "%",
  "1 minute": "1 分钟",
  "1 second": "1 秒",
  "1280 × 720.": "1280 × 720。",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080。“观看预告片”按钮以此为目标。",
  "2 minutes": "2 分钟",
  "640 × 360. Fastest to start, softest picture.": "640 × 360。启动最快，画面最柔和。",
  "90 seconds": "90 秒",
  "A Letterboxd list you added by address.": "你通过地址添加的 Letterboxd 列表。",
  "A list by {owner}, {n} films.": "{owner} 的列表，共 {n} 部电影。",
  "A list by {owner}.": "{owner} 的列表。",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "图包文件会列出你的图片及其名称和分组。可以让条目指向 JSON 旁边的文件、http 链接，或以 data URI 内嵌。将鼠标悬停在已导入的分组上并点按“导出”即可写出一份。",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "图包可替换 Harbor 内置的徽章图案，也可添加全新的徽章。",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Harbor 会用正则表达式测试每个播放源标题。每个匹配的播放源都会获得此徽章。",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "一份精选的简短列表，外加一个可粘贴他人发给你的 badges.json 链接的输入框。",
  "A stream row in the play picker": "播放选择器中的一行播放源",
  "API-Sports": "API-Sports",
  Acknowledgements: "致谢",
  "Add a Discord webhook URL on the Destinations tab first.":
    "请先在“目标位置”标签页中添加 Discord Webhook 网址。",
  "Add a Telegram bot token on the Destinations tab first.":
    "请先在“目标位置”标签页中添加 Telegram 机器人令牌。",
  "Add a rule": "添加规则",
  "Add another home server": "添加另一台家庭服务器",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "请先在自定义日历管理器中添加人员，然后再回到此规则。",
  "Add teams": "添加战队",
  "Add to your teams": "添加到你的战队",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "在电影、剧集和单集页面添加评论区。无需 Trakt 账户即可阅读。",
  "Adds it to the top of your list, already switched on.": "添加到列表顶部，并且已开启。",
  "Advanced: use an access token": "高级：使用访问令牌",
  "Aggregator addons": "聚合插件",
  "All listed rules": "所有已列出的规则",
  "Animated sidebar icons": "动态侧边栏图标",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "任何 badges.json 地址都可以：原始 gist、Pastebin 或仓库中的文件。损坏的 JSON 会被自动修复。",
  "Attach a stream": "附加播放源",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "自动模式会在 Harbor 能连接 mpv 时使用 mpv，否则退回内置播放器。如果播放异常，请自行选择。",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "你从社区商店安装的徽章图包。移除某个图包即可让其徽章恢复为 Harbor 默认样式。",
  "Badges you have changed": "你修改过的徽章",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "通过 Stremboxd 桥接，将你的 Letterboxd 想看清单、日记、喜欢的电影和列表带入 Harbor。",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "用其中一个工具制作图包，导出 JSON，托管为 gist，然后将原始链接粘贴到下方。",
  "Built on": "构建于",
  "Built-in format chips first, then any of your rules that match.":
    "先显示内置的格式标签，然后是你匹配的规则。",
  "Buttons, states, and the things that live on a card.": "按钮、状态，以及卡片上的各种元素。",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "已缓存的播放源文件和 DHT 缓存将被删除。下一个播放源会从头开始。",
  "Came off": "已关闭",
  "Came on": "已开启",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "限制海报上显示的评分标签数量。多余的会从末尾省略。你已开启 {n} 个。",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "限制 Harbor 请求 {name} 发送的内容。“原始”会原样串流文件。",
  "Change the ratio while watching": "观看时更改画面比例",
  "Change the shortcut for {name}": "更改 {name} 的快捷键",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "用 Stremboxd 核对用户名，并开启找到的目录。",
  "Chips are off, so the row stays bare.": "标签已关闭，因此这一行保持空白。",
  "Choose a file": "选择文件",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "选择“播放”是询问你、优先使用本设备、优先使用在线来源，还是直接使用你的某台家庭服务器。",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "选择哪些服务为“继续观看”行提供内容。可以开启任意数量，Harbor 会合并它们，并为每个标题保留最新进度。无论你在此选择什么，你观看的内容仍会同步播放记录到所有已连接的服务。",
  "Clear home team": "清除主队",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "清除这些内容始终是安全的。你主动下载的内容不会被删除。",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare 是单一源站，因此在极快的线路上，这里的读数可能低于多服务器测速。最多使用 150 MB，冷却时间为 90 秒。",
  "Comments and reviews posted by other Trakt members.": "其他 Trakt 成员发表的评论和评价。",
  Compatibility: "兼容性",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "在此设备上连接 Jellyfin、Emby 和 Plex 媒体库。凭据保存在原生密钥存储中。每台服务器有各自的刷新计划，服务器离线时已缓存的内容仍可使用。",
  "Connected. {n} catalogs are available.": "已连接。有 {n} 个目录可用。",
  "Continue Watching on Home": "首页的继续观看",
  "Continue Watching sources": "继续观看来源",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "将你的徽章图案和规则以 JSON 格式复制到剪贴板，可直接粘贴到 gist 中分享。",
  "Copy JSON": "复制 JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "将你的 Harbor 想看清单复制到 Trakt，或将 Trakt 想看清单拉取到 Harbor。",
  "Could not reach that page.": "无法访问该页面。",
  "Curated packs and link import": "精选图包和链接导入",
  "Decide whether the genres below apply to movies or to series.":
    "决定下方的类型适用于电影还是剧集。",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "保留暗部层次，让昏暗的场景依然清晰可辨。",
  "Direct media link": "直接媒体链接",
  "Directed by {names}": "导演：{names}",
  Display: "显示",
  Donate: "捐赠",
  "Download folder": "下载文件夹",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "已下载，可直接使用。重新下载可获取作者发布的新版本。",
  Draws: "平局",
  Drew: "战平",
  Elsewhere: "其他地方",
  "Embedded player": "内嵌播放器",
  "Enter a full http:// or https:// address.": "请输入完整的 http:// 或 https:// 地址。",
  Essentials: "基础",
  Estimated: "估算",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "此页面上的每项更改都会先显示在这里。你在下方选择的图案会应用到与此完全相同的行上。",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Harbor 可在播放源上显示的所有格式徽章。选择一个即可更换图案、隐藏或恢复。更改会应用到所有显示徽章的位置。",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "所有已保存的画面都会被清除。再次点按以确认，或等待取消。",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "所有缓存都将被移除。重新打开的内容会从头下载。",
  "Everything else that moves": "其他所有会动的元素",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "一切向中间收敛，深夜里不会有任何突兀的变化。",
  "Export again": "再次导出",
  "Export failed: {error}": "导出失败：{error}",
  "Export log": "导出日志",
  "Export pack": "导出图包",
  "Exporting…": "正在导出…",
  "Fade the text back if it sits too hard over bright scenes.":
    "如果文字在明亮场景中过于刺眼，可将其调淡。",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "文件会存放在以电影或剧集命名的文件夹中，而不是散落在下载文件夹里。",
  "Find a stream on a page": "在网页上查找播放源",
  "Find streams": "查找播放源",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "在配置页面完成设置，然后将其返回的清单网址粘贴到此处。",
  "Follow a club to pin its fixtures and results": "关注俱乐部即可固定其赛程和赛果",
  "Frosts the still image on each unwatched episode in the list.":
    "为列表中每个未看过的剧集的剧照添加磨砂效果。",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "完整模式已启用，因此日记、好友动态和你的评分都可使用。",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "完整模式使用你的 Letterboxd 密码登录，因此日记、好友动态和个人评分也可使用。密码只会发送给 Stremboxd 以获取令牌，Harbor 绝不会保存它。",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "完整的图包格式说明：Harbor 仓库中的 docs/avatar-packs.md。",
  GB: "GB",
  GD: "GD",
  GP: "GP",
  "GPU (compatibility)": "GPU（兼容模式）",
  "GPU next": "GPU next",
  Graphics: "图形",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "将“刷新”与“返回”一起放在选择器标题栏的开头。关闭后，它会放在最末端，与“返回”相对。",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor 不托管任何媒体，也不为任何媒体建立索引。你可使用的来源和插件均由你自行选择配置，其使用须遵守你所在司法管辖区的法律以及相关服务的条款。",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor 是一个独立的客户端。它与 Stremio，或本应用中提及的任何公司、插件作者或商标持有人均无关联，也未获其认可或赞助。所有商标均归其各自所有者所有。",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor 是自由开源软件，基于 MIT 许可证发布。",
  "Harbor library": "Harbor 媒体库",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor 会向 speed.cloudflare.com 同时发起 4 个请求，舍弃前 1.2 秒以免 TCP 慢启动拉低结果，然后持续测量，直到达到 150 MB 或 8 秒的稳定传输。",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor 只会打开你在此粘贴的地址，并列出在该页面自身源码中找到的媒体。它不会在其他地方搜索。",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor 会挑选能找到的最佳播放源并立即开始播放。",
  "Harbor picks the size your connection can keep up with.":
    "Harbor 会选择你的网络能够承受的大小。",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor 会优先使用这些语言的播放源、音轨和字幕。留空则接受任何语言。",
  "Harbor reads your display and lands between the two.":
    "Harbor 会读取你的显示器并选取两者之间的值。",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor 会根据剧集时长调整提示时机，因此较短的剧集不会这么早就询问。进度条显示最后三分钟。",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor 会将你的播放记录同步到 Trakt，并保持你的想看清单同步。",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor 每次都会显示完整的播放源列表，由你自己选择。",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor 会尝试 HTTP、HTTPS、反向代理以及提供商的默认端口。凭据单独存储。",
  "Heads-up time": "提前提醒时间",
  "Hide email address": "隐藏邮箱地址",
  "Hide the code editors": "隐藏代码编辑器",
  "Hides the episode name, which often gives the twist away on its own.":
    "隐藏剧集名称，因为名称本身往往就会剧透。",
  "Hides the synopsis text under each unwatched episode.": "隐藏每个未看过剧集下方的简介文字。",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "按住 Ctrl 或 Cmd 并滚动，可平滑缩放 Harbor 界面。此项无法更改。",
  "Home team": "主队",
  "How big the handle sits on the timeline while you scrub.":
    "拖动进度条时，滑块在时间轴上的大小。",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "首页焦点内容后方渐变的深浅。100% 为经典外观。",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Harbor 在开始前多久提醒你。它每 30 分钟扫描一次你的播放列表 EPG。",
  "How heavy the stroke around each letter is.": "每个字母描边的粗细。",
  "How large every poster card is drawn across Home and search.":
    "首页和搜索中每张海报卡片的大小。",
  "How large subtitles are drawn on the video, at any window size.":
    "视频上字幕的大小，适用于任意窗口大小。",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "指针经过时，海报放大并稳定下来所需的时间。",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Harbor 暂停询问之前，自动连续播放的集数。",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Harbor 多久重新读取一次 {name} 的媒体库索引。“手动”仅在你点按“立即同步”时刷新。",
  "How rounded the corners of every poster card are.": "每张海报卡片的圆角大小。",
  "How solid the panel behind the text looks over the video.": "视频上文字后方面板的不透明程度。",
  "How strongly the buffered part stands out against the rest of the bar.":
    "已缓冲部分相对于进度条其余部分的突出程度。",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "各场景下按键的映射方式。先列出 Xbox 图标，其次是 PlayStation。布局固定，无法更改。",
  "How the navigation icons behave.": "导航图标的行为方式。",
  "How thick the timeline sits at the bottom of the player.": "播放器底部时间轴的粗细。",
  Hue: "色相",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "如果播放源或视频播放器出现异常，日志通常会指出原因。",
  "Image address": "图片地址",
  "Import from a file": "从文件导入",
  "Import from a link": "从链接导入",
  "Import or export a .json pack": "导入或导出 .json 图包",
  "Import pack (.json)": "导入图包 (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "即使关闭了电视，也包含动漫的剧集和季。",
  "Include film releases from every source you turned on above.":
    "包含你在上方开启的所有来源的电影上映信息。",
  "Include series premieres and new episodes. Anime is counted separately.":
    "包含剧集首播和新剧集。动漫单独统计。",
  Independence: "独立性",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "播放器缩小为悬浮小窗时保持字幕可见。关闭后将在小窗中隐藏字幕。",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd 要求进行第二步验证。请输入六位验证码，然后重新连接。",
  "Licence texts": "许可证文本",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "本应用包含 GPL 软件，因此依据 GNU GPL 第 3 版或更高版本分发，不提供任何担保。Harbor 自身的代码采用 MIT 许可证。",
  "Source code for this version": "此版本的源代码",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "将字幕抬高，避开黑边或烧录的徽标。",
  "Live TV, {scope}, {minutes} min lead": "直播电视，{scope}，提前 {minutes} 分钟",
  "Loaders, boats, and the bits between screens.": "加载动画、小船，以及各界面之间的过渡。",
  "Look any of them up before you give, or find a cause of your own.":
    "捐赠前请先查证其中任何一个，或自行找到你认可的机构。",
  "Low end lifted, for weight on speakers that do not have it.":
    "提升低频，为低频不足的扬声器增加厚度。",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "削减低频，对小型扬声器和邻居更友好。",
  "Manage this rule": "管理此规则",
  "Match preview": "比赛预览",
  "Match report": "比赛报告",
  "Measure this connection": "测量此连接",
  Meetings: "交锋",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "提升中频，让对白比音乐和音效更靠前。",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "徽章名称",
  "Name or pattern": "名称或匹配模式",
  "Narrow the list below by rule name or by the pattern text.":
    "按规则名称或匹配模式文本缩小下方列表范围。",
  "Navigation animations": "导航动画",
  "Needs an API-Sports key. The free plan covers it.": "需要 API-Sports 密钥。免费套餐即可。",
  "Next match": "下一场比赛",
  "No fixtures on this day.": "这一天没有赛程。",
  "No fixtures scheduled": "没有已安排的赛程",
  "No number": "无编号",
  "No playable media was found in that page's source.": "在该页面源码中没有找到可播放的媒体。",
  "No prompt. The episode plays out and stops.": "不提示。该集播完后停止。",
  "No shaping. The track plays exactly as it was mixed.": "不做整形。音轨按混音原样播放。",
  "No subtitle addons installed yet.": "尚未安装字幕插件。",
  "No teams available for these competitions yet.": "这些赛事暂无战队。",
  "No teams match that search.": "没有与该搜索匹配的战队。",
  "None of the images in that pack could be loaded.": "该图包中的图片均无法加载。",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "暂无。这会打开“流媒体来源”，字幕插件在那里安装。",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "尚未在 macOS 上验证。它需要 gpu-next 渲染器，该渲染器在 Windows 上很可靠。",
  "Nothing in this title to badge.": "此标题中没有可添加徽章的内容。",
  OTL: "OTL",
  "Off the row": "移出此行",
  "On the pad, hold {button} to stop.": "使用手柄时，按住 {button} 停止。",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "只有卡片会变宽。文字大小不变，因此卡片越大，图片越大，屏幕上显示的卡片就越少。",
  "Opens Stremio's donation page in your browser.": "在浏览器中打开 Stremio 的捐赠页面。",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "打开 stremboxd.com，这是代表 Harbor 读取 Letterboxd 的社区桥接服务。",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "打开三个编辑器，分别用于 CSS、JavaScript 和 HTML 叠加层。更改会随输入实时生效。",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "可选。指向 png、webp 或 svg 图片，以显示图片而不是文字徽章。",
  P: "P",
  PCT: "PCT",
  PD: "PD",
  PTS: "PTS",
  "Page metadata": "页面元数据",
  "Page source": "页面源码",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "粘贴 png、webp 或 svg 图片的链接。Harbor 会在所有显示格式标签的位置为此徽章使用该图片。",
  "Paste from clipboard": "从剪贴板粘贴",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "粘贴任意公开 Letterboxd 列表的地址，即可将其添加为单独的一行。",
  "Paste the page address": "粘贴页面地址",
  "Pattern to match": "要匹配的模式",
  "Peek at a title on hover": "悬停时预览标题",
  "Pick a badges.json that is already saved on this computer.":
    "选择已保存在这台电脑上的 badges.json。",
  "Pick as many as you like. With none picked, every genre counts.":
    "可任意多选。未选择时，所有类型都会计入。",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "选择你的网络能够持续支撑的上限。需求高于此上限的播放源排名会降低，这样 Harbor 就不会向你推荐实际无法播放的文件。",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "选择你关注的俱乐部，其下一场比赛和上一场结果会固定显示在这里。",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "选择你关注的出品国家或地区。未选择时，所有国家和地区都会计入。",
  "Pick the services you care about. With none picked, every service counts.":
    "选择你关心的服务。未选择时，所有服务都会计入。",
  "Pick which corner of the poster the bookmark sits in.": "选择书签位于海报的哪个角。",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "选择 Harbor 优先查找哪些语言，以及退而求其次的语言。",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "选择此规则关注的人。未选择任何人时，你关注的所有人都会计入。",
  Picked: "已选",
  "Pin this competition": "固定此赛事",
  "Play opens the stream list so you pick the release yourself.":
    "“播放”会打开播放源列表，由你自己选择版本。",
  "Play starts the best-ranked stream straight away.": "“播放”会立即开始播放排名最高的播放源。",
  "Player config": "播放器配置",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "将 Harbor 指向托管的图包链接、上传你自己的图片，或导入 .zip。Harbor 只保存链接，因此图片仍归创作者所有。",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "将提醒发布到“目标位置”标签页中设置的 Discord 频道。",
  "Prefer these sources": "优先使用这些来源",
  "Previous match": "上一场比赛",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "公开模式只需用户名即可读取你的账户。你可以获得想看清单、喜欢的电影、本周热门和 Top 250，无需密码。",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "将你 Trakt 想看清单中的所有标题拉取到 Harbor。已保存的内容保持不变。",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "将你在 Simkl 上看到一半的内容拉取到该行，并标有 Simkl 标志。需要已连接的 Simkl 账户。",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "将你在 Trakt 上看到一半的内容拉取到该行，并标有 Trakt 标志。需要已连接的 Trakt 账户。",
  "Puts a small bookmark on posters you have already saved.": "在你已保存的海报上显示一个小书签。",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "用 Z 或 X 微调字幕时间轴时，在屏幕上显示当前偏移量，方便你了解已偏移多少。",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "在 Letterboxd 上有你评分的地方，把你给电影的评分显示在海报角落。",
  "Read the source, file an issue, or fork it and send a patch.":
    "阅读源码、提交问题，或 fork 后发送补丁。",
  "Reading your environment details…": "正在读取你的环境信息…",
  "Reading {host}...": "正在读取 {host}…",
  "Recommended: sign in with Plex": "推荐：使用 Plex 登录",
  Red: "红色",
  "Red cards": "红牌",
  "Refresh every": "刷新间隔",
  "Refresh this library": "刷新此媒体库",
  "Relay update available": "有可用的中继更新",
  "Remove from your teams": "从你的战队中移除",
  Renderer: "渲染器",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "内嵌渲染 mpv，让播放直接在 Harbor 内进行。关闭后将在单独窗口中打开。",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "以更粗的字重渲染字幕。关闭后使用字体的常规字重。",
  "Reset size": "重置大小",
  "Resolved from {host}": "解析自 {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "将光标停在海报上，无需打开即可预览评分、剧情和快捷操作。默认关闭。",
  Role: "角色",
  "Rule is active": "规则已启用",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "规则集自带一整套徽章及其匹配规则。图案替换只会更换 Harbor 内置徽章的图片。以 badges.json 链接分享的内容也可在此导入。",
  "Run your own relay": "运行你自己的中继",
  "Running version {version} of the Watch Together protocol.":
    "正在运行“一起看”协议版本 {version}。",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "正在运行版本 {version}。Harbor 的公共中继会自动更新，你无需任何操作。",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "正在运行版本 {version}。请重新部署以获取最新的“一起看”修复。新版本上线后，应用内横幅会自动消失。",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "对 Cloudflare 进行一次简短的下载测试并在此显示结果，帮助你选择符合实际线路的上限。",
  "SUBDL API key": "SUBDL API 密钥",
  "SUBDL returns nothing until a key is saved here.": "在此保存密钥之前，SUBDL 不会返回任何内容。",
  "Saturation and brightness": "饱和度和亮度",
  "Save as SVG": "保存为 SVG",
  "Save the rule": "保存规则",
  "Search channels": "搜索频道",
  "Search rules": "搜索规则",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "无需密钥也可搜索。添加密钥后，Harbor 可自行将字幕与音频对齐。",
  "See which fixes are already in review before you start on one.":
    "开始处理前，先看看哪些修复已在审核中。",
  "Seek dot": "进度点",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "将 Harbor 想看清单中的所有标题发送到 Trakt。可放心重复运行，Trakt 会跳过已有的内容。",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "通过“目标位置”标签页中设置的 Telegram 机器人发送提醒。",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "仅发送一次给 Stremboxd 以获取登录令牌。Harbor 绝不会保留它。",
  "Set as home team": "设为主队",
  "Shader files": "着色器文件",
  "Shadow strength": "阴影强度",
  "Shots on target": "射正",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "显示一行你 Simkl 想看清单中的动漫。",
  "Show a row of the anime you are part way through.": "显示一行你看到一半的动漫。",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "显示一行你 Simkl 想看清单中的电影。",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "显示一行你 Simkl 想看清单中的剧集。",
  "Show a row of the shows you are part way through.": "显示一行你看到一半的剧集。",
  "Show email address": "显示邮箱地址",
  "Show the code editors": "显示代码编辑器",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "以较浅的填充显示已缓冲或预先下载的进度。播放源完全缓存后会自动隐藏（绿点）。",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "将鼠标悬停在侧边栏图标上时会播放一小段动画。关闭后图标保持为普通的静态图标。",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "登录后即可与 Stremio 同步你的媒体库、插件和观看记录。",
  "Sign in with Full mode to use this catalog.": "请使用完整模式登录以使用此目录。",
  "Sign out of Stremio": "退出 Stremio 登录",
  "Signed in": "已登录",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "已登录为 {email}。你的媒体库、插件和观看记录会与 Stremio 同步。",
  "Signed in. Enter your server address below.": "已登录。请在下方输入你的服务器地址。",
  Daily: "每天",
  Minutes: "分钟",
  Hours: "小时",
  Days: "天",
  Weeks: "周",
  "Refresh interval": "刷新间隔",
  "Refresh unit": "刷新单位",
  "No collections on these servers.": "这些服务器上没有合集。",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "登录 Letterboxd，解锁你的日记、好友动态和评分。",
  "Simkl progress": "Simkl 进度",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Simkl 行已关闭，因此下方的行都还不会出现在首页。",
  "Simple color mode": "简易色彩模式",
  "Space in use": "已用空间",
  Starter: "入门",
  "Starting soon": "即将开始",
  "Still watching check-in": "仍在观看确认",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "在此设备上停止同步。你的媒体库仍安全保存在 Stremio 账户中。",
  "Streaming catalogs need a TMDB key": "流媒体目录需要 TMDB 密钥",
  "Structured data": "结构化数据",
  "Subsource API key": "Subsource API 密钥",
  "Subsource returns nothing until a key is saved here.":
    "在此保存密钥之前，Subsource 不会返回任何内容。",
  "Swap the handle for a sticker, a cat, anything you like.":
    "把滑块换成贴纸、一只猫，或任何你喜欢的图片。",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "切换列表当前显示的所有规则。搜索时只会影响匹配的规则。",
  "Switch relay": "切换中继",
  T: "T",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB、Fanart、TVDB、OMDb 和 RPDB 提供海报、图片和评分。添加你自己的免费密钥可让图片加载得更快、更完整。",
  "Test a stream title": "测试播放源标题",
  "That pack could not be imported.": "无法导入该图包。",
  "That page answered {status} and sent nothing back.":
    "该页面返回了 {status}，且没有返回任何内容。",
  "That page answered {status}, so there was nothing to read.":
    "该页面返回了 {status}，因此没有可读取的内容。",
  "That page sent back no readable content.": "该页面没有返回可读取的内容。",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "《背水一战》已播出最后一集，因此会从该行中移除，待有新一集时再回来。",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "《背水一战》会保留在该行中，并以琥珀色倒计时显示距下一集的时间。",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "“接下来”标签会在结束前 {lead} 出现。进度条显示最后三分钟。",
  "The account identifier Stremio uses for your library and addon collection.":
    "Stremio 用于你的媒体库和插件集合的账户标识符。",
  "The address of the streaming server, including its port.": "流媒体服务器的地址，包括端口。",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "进度条最高到 {pct}%。超过标记的部分为增益。",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "abiyyu 为播放器绘制的界面：播放控制、字幕、着色器等。",
  "The color of the panel behind the text.": "文字后方面板的颜色。",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "最暗的几级会合并在一起，这正是 LCD 屏幕的真实表现。",
  "The fill color of the subtitle letters themselves.": "字幕文字本身的填充颜色。",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "时间轴已填充的部分。默认跟随你的 Harbor 强调色。",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Harbor 随附的所有软件所适用的许可证全文。选择任意条目即可保存副本。",
  "The handle in your profile address, letterboxd.com/your-name.":
    "你个人资料地址中的用户名，即 letterboxd.com/your-name。",
  "The principal open source components Harbor is built from.": "构建 Harbor 所用的主要开源组件。",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Harbor 关注的版本。此页面上的其他选项会进一步缩小范围。",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "阴影能让标题和按钮保持清晰可读。降得过低，文字就会和画面混在一起。",
  "The sidebar set. Click any one to save the SVG.": "侧边栏图标集。点按任意一个即可保存 SVG。",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "播放时用 Z 和 X 微调字幕时间轴时出现的屏幕小提示。自动同步在“同步”标签页中。",
  "The stroke or halo drawn behind the letters.": "绘制在文字后方的描边或光晕。",
  "The text Harbor prints on the badge, for example REMUX.":
    "Harbor 在徽章上显示的文字，例如 REMUX。",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "此字体无法用于带样式的 (ASS) 字幕。请重新导入为 TTF 或 OTF 文件。",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "字幕所用的字体。如果这些都不合适，可添加你自己的 TTF、OTF 或 WOFF 文件。",
  "The volume bar stops at 100 percent. No boost is available.": "音量条最高到 100%。没有增益。",
  "Then notify": "然后通知",
  "These organisations provide their services to Harbor at no cost.":
    "这些机构免费为 Harbor 提供服务。",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "这些行已开启，但在你的首页中被隐藏。选择“显示”即可恢复某一行。",
  "This badge is hidden everywhere streams show format chips.":
    "此徽章在所有显示格式标签的位置都被隐藏。",
  "This badge uses art you picked instead of Harbor's default.":
    "此徽章使用你选择的图案，而不是 Harbor 的默认图案。",
  "This cannot be undone. You would need to deploy a new relay.":
    "此操作无法撤销。你需要部署一个新的中继。",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "这会从你的媒体库中删除这些条目。再次播放它们会重新添加。",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "将你自己的图片平铺在时间轴上，而不是纯色填充。",
  "Titles you are part-way through in your local downloads, even offline.":
    "你在本地下载内容中看到一半的标题，即使离线也可使用。",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Trakt 进度",
  Trigger: "触发条件",
  "Turn on AniList comments first.": "请先开启 AniList 评论。",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "关闭后保留此规则，但暂时不再发送任何内容。",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "开启后，Harbor 只关注你加星标的直播电视频道。关闭则关注播放列表中的所有频道。",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "开启后，会在首页添加你的 Letterboxd 目录，并在每个电影页面添加 Letterboxd 面板。",
  "Type any release name here to see what Harbor would badge it with.":
    "在此输入任意版本名称，查看 Harbor 会为其添加哪些徽章。",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "当“继续观看”对每个个人资料保持私密时不可用，因为 Simkl 进度由此账户下的所有个人资料共享。",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "当“继续观看”对每个个人资料保持私密时不可用，因为 Trakt 进度由此账户下的所有个人资料共享。",
  "Unavailable while Continue Watching is kept private to each profile.":
    "当“继续观看”对每个个人资料保持私密时不可用。",
  "Unpin this competition": "取消固定此赛事",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "源文件支持时最高为 3840 × 2160。启动会稍慢一些。",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "上传的文件保留在这台电脑上。请将文件控制在 250 KB 以内。",
  "Use for this fixture": "用于此场比赛",
  "Using these": "正在使用",
  "Video element": "视频元素",
  "Warming up…": "正在预热…",
  "What the sidebar icons do when you land on them.": "切换到侧边栏图标时它们的表现。",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "此规则在列表中的名称。留空则 Harbor 会按触发条件命名。",
  "Where Play looks first": "“播放”优先查找的位置",
  "Where a subtitle line sits across the width of the video.": "字幕行在视频宽度方向上的位置。",
  "Where badges come from": "徽章的来源",
  "Yellow cards": "黄牌",
  "You have not added any favourites yet": "你还没有添加任何收藏",
  "Your AniList account": "你的 AniList 账户",
  "Your Trakt account": "你的 Trakt 账户",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "你自己的 Harbor 账户进度。对几乎所有人来说都是主要来源。",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "你的偏好设置、布局状态和小型查询缓存。清除缓存会让它变小。",
  at: "于",
  icons: "图标",
  "in 4d 6h": "4 天 6 小时后",
  "in {d}d": "{d} 天后",
  "in {d}d {h}h": "{d} 天 {h} 小时后",
  "in {h}h": "{h} 小时后",
  "in {h}h {m}m": "{h} 小时 {m} 分钟后",
  "in {m}m": "{m} 分钟后",
  "in {n}m": "{n} 分钟后",
  "in {n}s": "{n} 秒后",
  "nowhere yet": "暂无",
  "{count} installed. Their results are merged in with everything else.":
    "已安装 {count} 个。它们的结果会与其他所有内容合并。",
  "{ms} ms": "{ms} 毫秒",
  "{m} of {n} on": "已开启 {m}/{n}",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} 个徽章使用你选择的图案，而不是 Harbor 的默认图案。",
  "{n} badges, by {name}": "{n} 个徽章，作者 {name}",
  "{n} films.": "{n} 部电影。",
  "{n} followed": "已关注 {n} 个",
  "{n} found": "找到 {n} 个",
  "{n} images in that pack could not be loaded.": "该图包中有 {n} 张图片无法加载。",
  "{n} seconds": "{n} 秒",
  "{n}x card width": "{n} 倍卡片宽度",
  "{trigger}. Sends to {channels}.": "{trigger}。发送到 {channels}。",
  "Player controls in Big Picture": "大屏模式中的播放器控制",
  Desktop: "桌面",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "观看时在后台将整个种子下载到 Harbor 的播放源缓存中，即使暂停也会继续，因此大体积 remux 可以预加载。仅限 P2P：debrid 和其他 HTTPS 播放源保留在内存中，绝不会写入磁盘。会占用更多磁盘和带宽；切换或关闭时会清除。",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "根据这台电脑的内存确定缓存大小：约为内存的 1/16，介于 256 MB 和 1 GB 之间，其中 75% 用于前向缓冲，25% 用于后向缓冲。推荐大多数网络使用。",
  "Maximum memory used for buffered video, ahead and behind.":
    "用于缓冲视频（前向和后向）的最大内存。",
  "Capped to {size} to protect memory.": "为保护内存，已限制为 {size}。",
  "Sign out of Nuvio": "退出 Nuvio 登录",
  "Sign in to Nuvio": "登录 Nuvio",
  "Sign in to Nuvio to open your profile.": "登录 Nuvio 以打开你的个人资料。",
  "Paused on PublicMetaDB": "已在 PublicMetaDB 上暂停",
  "Airing soon": "即将播出",
  "in {days}d {hours}h": "{days} 天 {hours} 小时后",
  "in {hours}h {minutes}m": "{hours} 小时 {minutes} 分钟后",
  "in {minutes}m": "{minutes} 分钟后",
  "Browse by Country": "按国家或地区浏览",
  "The canon": "经典",
  "Layout Style": "布局样式",
  "In {n} days": "{n} 天后",
  "In {d}d {h}h {m}m": "{d} 天 {h} 小时 {m} 分钟后",
  "In {h}h {m}m": "{h} 小时 {m} 分钟后",
  "In {n} min": "{n} 分钟后",
  "My Groups": "我的分组",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "请在浏览器中批准 Harbor，然后返回此处。如果 Harbor 没有自动打开，请使用确认页面上的“打开 Harbor”，或粘贴下方的代码。",
  Nuvio: "Nuvio",
  "Waiting in browser...": "正在浏览器中等待…",
  "Sign in with Nuvio": "使用 Nuvio 登录",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "在浏览器中打开 nuvio.tv/link。输入代码或在线批准。",
  "Show chapter marks on seekbar": "在进度条上显示章节标记",
  "Remove profile PIN": "移除个人资料 PIN",
  "Confirm your current PIN to remove protection.": "确认当前 PIN 以移除保护。",
  "Enter PIN to delete": "输入 PIN 以删除",
  "Nuvio account": "Nuvio 账户",
  "Use primary addons": "使用主个人资料的插件",
  "Inherit installed addons and providers configured by the primary profile.":
    "继承主个人资料已安装并配置的插件和提供商。",
  "Use separate addons": "使用独立插件",
  "Install and configure independent addons and providers for this profile.":
    "为此个人资料安装并配置独立的插件和提供商。",
  "Pick a 4-digit PIN to lock this profile.": "选择一个 4 位数字 PIN 来锁定此个人资料。",
  "Enter the 4-digit PIN to edit this profile.": "输入 4 位数字 PIN 以编辑此个人资料。",
  "Set up Live TV to watch these events.": "设置直播电视后才能观看这些赛事。",
  "mpv could not start": "mpv 无法启动",
  "Playing in your mpv": "正在你的 mpv 中播放",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor 会在播放时保持你的进度同步。关闭 mpv 即可回到这里。",
  "Bringing your Nuvio library?": "要带上你的 Nuvio 媒体库吗？",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "连接 Nuvio 以同步你的个人资料、想看清单和插件。",
  "Open Nuvio settings": "打开 Nuvio 设置",
  "Backdrop mosaic": "背景马赛克",
  "Backdrop zoom": "背景缩放",
  "Snapshot {date}": "快照 {date}",
  "Inducted {year}": "{year} 年入选",
  Credits: "演职员",
  "Essay by {name}": "{name} 撰写的文章",
  "Essay from the Library": "来自图书馆的文章",
  "Showing {shown} of {total} from the last snapshot.": "显示上次快照中的 {shown}/{total}。",
  "Spine {n}": "书脊 {n}",
  "Film Registry": "影片登记库",
  "One other screen version": "另有一个银幕版本",
  "{n} other screen versions": "另有 {n} 个银幕版本",
  Television: "电视",
  Private: "私密",
  "Remove {title} from {list} on PMDB": "将 {title} 从 PMDB 上的 {list} 中移除",
  "Add {title} to {list} on PMDB": "将 {title} 添加到 PMDB 上的 {list}",
  "In PMDB": "在 PMDB 中",
  "Add to PMDB": "添加到 PMDB",
  "No Season": "无季",
  "One episode · Apple Podcasts": "1 集 · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} 集 · Apple Podcasts",
  "Based on": "改编自",
  Soundtrack: "原声音乐",
  "Discussed on": "讨论于",
  "Cinema release": "影院上映",
  "Digital release": "数字发行",
  "Remove from {list} on PMDB": "从 PMDB 上的 {list} 中移除",
  "Add to {list} on PMDB": "添加到 PMDB 上的 {list}",
  ShotOnWhat: "ShotOnWhat",
  Digital: "数字",
  "Shot on": "拍摄设备",
  Camera: "相机",
  Cameras: "相机",
  Lens: "镜头",
  Lenses: "镜头",
  "Film stock": "胶片",
  Finish: "成片处理",
  "Shares crew with 1 other film": "与另外 1 部电影共用主创",
  "Shares crew with {n} other films": "与另外 {n} 部电影共用主创",
  "Shares crew with": "共用主创的作品",
  "Three or more of the same crew": "三位或更多相同的主创",
  "Same source": "相同来源",
  "Shares {n} crew": "共用 {n} 位主创",
  "Synced to Nuvio Cloud": "已同步到 Nuvio Cloud",
  Setting: "场景设定",
  Period: "时期",
  "The series that carried {name} beyond its own borders": "让{name}走出国门的剧集",
  "The films that carried {name} beyond its own borders": "让{name}走出国门的电影",
  "1 title from {name}": "来自{name}的 1 部作品",
  "{n} titles from {name}": "来自{name}的 {n} 部作品",
  "The country's biggest names, ranked across their whole careers":
    "该国最重量级的人物，按整个职业生涯排名",
  "The directors from {name}, ranked across their whole careers":
    "来自{name}的导演，按整个职业生涯排名",
  "Top ten films of {year}": "{year} 年十佳电影",
  "Classic layout": "经典布局",
  "Grid layout": "网格布局",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "登录你的 Nuvio 账户，以同步继续观看和观看记录。",
  "Back to My Groups": "返回我的分组",
  "Edit group": "编辑分组",
  "Add to Home": "添加到首页",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "删除此分组？MDBList 和 Trakt 上的原始列表不会受到影响。",
  "Enter an MDBList or Trakt list URL.": "请输入 MDBList 或 Trakt 列表网址。",
  "This list is already in this group.": "此列表已在该分组中。",
  "MDBList or Trakt list URL": "MDBList 或 Trakt 列表网址",
  "Add an MDBList or Trakt list to start filling this group.":
    "添加一个 MDBList 或 Trakt 列表，开始充实此分组。",
  "Edit list": "编辑列表",
  "Choose a PNG, JPEG, or WebP image under 10 MB.": "请选择小于 10 MB 的 PNG、JPEG 或 WebP 图片。",
  "Could not read this image.": "无法读取此图片。",
  "This image is too large. Choose a smaller image.": "此图片太大。请选择更小的图片。",
  "New group": "新建分组",
  "Use an HTTPS image URL or upload an image.": "请使用 HTTPS 图片网址或上传图片。",
  "Group name": "分组名称",
  "Group artwork": "分组图片",
  "Group artwork preview": "分组图片预览",
  "Leave the image empty to use the Harbor logo.": "图片留空则使用 Harbor 徽标。",
  "Could not load this list.": "无法加载此列表。",
  "Back to group": "返回分组",
  "This list is empty.": "此列表为空。",
  "Added 1 new title from your folders": "已从你的文件夹中新增 1 个标题",
  "Added {n} new titles from your folders": "已从你的文件夹中新增 {n} 个标题",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "创建分组、选择图片，并在其中整理 MDBList 和 Trakt 列表。",
  "{n} lists": "{n} 个列表",
  "Unavailable list": "列表不可用",
  "PublicMetaDB list": "PublicMetaDB 列表",
  "Default list": "默认列表",
  "Set as default": "设为默认",
  "Refresh PublicMetaDB lists": "刷新 PublicMetaDB 列表",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "你的默认 PublicMetaDB 列表不可用。请选择一个列表并设为默认。",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "“添加到 PMDB”会保存到你的默认列表。浏览其他列表不会改变这一点。",
  'Your first "Add to PMDB" will create a private watchlist.':
    "你的第一次“添加到 PMDB”会创建一个私密想看清单。",
  "This PublicMetaDB list is empty.": "此 PublicMetaDB 列表为空。",
  "{n} in your Nuvio library": "你的 Nuvio 媒体库中有 {n} 个",
  "Release to place": "松开以放置",
  "Born today": "今日生日",
  "Seen all {total} films": "已看完全部 {total} 部电影",
  "Seen {n} of {total} films": "已看 {n}/{total} 部电影",
  Editing: "剪辑",
  "Production Design": "美术设计",
  "Costume Design": "服装设计",
  "Searching streams": "正在搜索播放源",
  "Sources unavailable": "来源不可用",
  "The service refused the request, so there was nothing for the plugin to return.":
    "服务拒绝了请求，因此脚本插件没有可返回的内容。",
  "No synopsis yet.": "暂无简介。",
  "Return to playback": "返回播放",
  "You just finished": "你刚刚看完",
  "Closing in {n}s": "{n} 秒后关闭",
  "Arrange the plugin tab": "整理脚本插件标签页",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "这会整理“所有脚本插件”页面。单个脚本插件仍会按其自身上报的内容列出各行。",
  "No plugin has any rows to arrange.": "没有脚本插件包含可整理的行。",
  "All plugins": "所有脚本插件",
  "Filter plugins...": "筛选脚本插件…",
  "Results for {q}": "{q} 的搜索结果",
  "Search the plugins for a title": "在脚本插件中搜索标题",
  "No plugin has anything for that title.": "没有脚本插件提供该标题的内容。",
  "Every row is hidden. Use Arrange to bring one back.": "所有行都已隐藏。使用“整理”可恢复某一行。",
  "No plugin catalogs yet": "暂无脚本插件目录",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "安装带有自有行的脚本插件后，它们会以海报栏的形式显示在这里。",
  "Manage plugins": "管理脚本插件",
  Anyone: "任何人",
  Selected: "已选择",
  "Account Provider": "账户提供方",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "选择由哪个流媒体服务来支持你当前使用的身份、个人资料、观看进度和插件。",
  "Connected as {email}": "已连接为 {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "使用 Stremio 的云端后台。你的媒体库、已安装的流媒体插件和官方观看记录会与你的 Stremio 账户保持同步。",
  "Single cloud account": "单一云端账户",
  "Stremio Addon Protocol": "Stremio 插件协议",
  "Harbor local profiles": "Harbor 本地个人资料",
  "Connect Stremio": "连接 Stremio",
  "Select Stremio": "选择 Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "使用 Nuvio 的云端后台。最多同步 6 个云端个人资料、服务器端 PIN 锁、各个人资料独立的继续观看，以及继承自主个人资料的插件。",
  "6 cloud profiles": "6 个云端个人资料",
  "Cloud PIN protection": "云端 PIN 保护",
  "Isolated continue watching": "独立的继续观看",
  "Connect Nuvio": "连接 Nuvio",
  "Select Nuvio": "选择 Nuvio",
  "How Account Provider works:": "“账户提供方”的工作方式：",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "选择提供方会把你的个人资料、观看记录和插件切换到该提供方的体系中。两个账户都保持已验证状态，因此你可以随时在它们之间切换而不会丢失数据。",
  "Profile name is synced directly with your Nuvio account.":
    "个人资料名称会直接与你的 Nuvio 账户同步。",
  "Reset to Nuvio avatar": "重置为 Nuvio 头像",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "登录或通过 nuvio.tv/link 关联，以同步个人资料、想看清单和插件。",
  "Connected to Nuvio": "已连接到 Nuvio",
  "Nuvio Account ID": "Nuvio 账户 ID",
  "Unique identifier for your Nuvio cloud account.": "你的 Nuvio 云端账户的唯一标识符。",
  "Stops syncing with your Nuvio account on this device.": "在此设备上停止与你的 Nuvio 账户同步。",
  "Sync with Nuvio Profile": "与 Nuvio 个人资料同步",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "将此 Harbor 个人资料（{name}）关联到某个 Nuvio 云端个人资料位。观看进度和继续观看将保持仅属于此个人资料。",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio 最多支持 6 个云端个人资料，具备独立的继续观看、同步插件和 PIN 锁。",
  "Connect Nuvio account": "连接 Nuvio 账户",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "选择要切换的个人资料。你可以编辑自己个人资料的详细信息和设置。",
  "Sync profiles now": "立即同步个人资料",
  "Syncing...": "正在同步…",
  "Nuvio collection": "Nuvio 合集",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "请先连接你的 Nuvio 账户。你已安装的插件会从那里同步。",
  "Pulled from your Nuvio account.": "已从你的 Nuvio 账户拉取。",
  "Addon collection mode": "插件合集模式",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "选择 Nuvio 使用自己独立的插件，还是与你的 Stremio 媒体库合并。",
  "Maintain separate addons": "保持插件独立",
  Isolated: "独立",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "为 Nuvio 维护一份独立的插件清单。Stremio 插件会保持隔离，不会混入 Nuvio 页面或播放源。",
  "Display combined addons": "显示合并的插件",
  "With tags": "带标签",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "在你的媒体库中同时显示 Nuvio 和 Stremio 插件，并在“插件”管理器和流媒体来源中带有 [Nuvio] 和 [Stremio] 来源标签。",
  "Privileges for secondary profiles": "次要个人资料的权限",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "默认情况下，次要个人资料只能自定义自己的个人资料和偏好设置。你可以授予次要个人资料执行下方管理操作的权限。",
  "Allow adding new profiles": "允许添加新的个人资料",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "为次要个人资料在“设置”和“谁在观看”中显示“+ 添加个人资料”按钮。",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "此文件位于 OneDrive 中。如果开启了“按需文件”，该文件在下载之前只是云端占位符。在访达中按住 Control 点按它，然后选择",
  "Allow configuring the profile prompt": "允许配置个人资料提示",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "允许次要个人资料更改 Harbor 何时询问谁在观看，以及是否播放个人资料提示音。",
  "Allow switching account provider": "允许切换账户提供方",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "允许次要个人资料访问“账户提供方”标签页，并在 Stremio 和 Nuvio 模式之间切换。",
  "Allow managing Harbor account": "允许管理 Harbor 账户",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "允许次要个人资料访问 Harbor 账户标签页，查看同步状态并管理云端凭据。",
  "Allow managing Stremio & Nuvio account": "允许管理 Stremio 和 Nuvio 账户",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "允许次要个人资料访问 Stremio 或 Nuvio 账户标签页，查看凭据、个人资料映射、安装链接和已同步的插件。",
  "Allow signing out of Stremio & Nuvio from menu": "允许从菜单中退出 Stremio 和 Nuvio 登录",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "允许次要个人资料通过右上角的个人资料下拉菜单断开或退出根 Stremio 或 Nuvio 账户。",
  "Account provider": "账户提供方",
  "Accessible for primary profile": "主个人资料可访问",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "账户提供方设置允许在 Stremio 和 Nuvio 之间切换。此操作仅限主个人资料使用。",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Harbor 主云端账户管理仅限主个人资料使用。",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Nuvio 账户凭据、个人资料位映射和云端插件仅限主个人资料使用。",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Stremio 账户凭据、安装链接和已同步的插件仅限主个人资料使用。",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "要访问管理类账户设置，请切换到主个人资料，或让主个人资料在“设置 > 个人资料 > 次要个人资料的权限”中启用权限。",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "连接你的 Nuvio 账户，以同步观看进度、个人资料位和插件。",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor 会拉取你 Nuvio 个人资料中配置的插件。",
  "Smoothed frame rate": "平滑帧率",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "倍增最为干净：24fps 的电影变为恰好 48，每一帧间隔均匀。固定 60 无法被 24 整除，是画面闪烁或运动撕裂的常见原因。",
  "Turn on SVP above to choose the frame rate.": "请先在上方开启 SVP，再选择帧率。",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "匹配显示器",
  "Autoplay trailer resolution": "自动播放预告片的分辨率",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "在首页和详情页自动播放的预告片的分辨率。分辨率越高，启动可能越慢。",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "在卡片、选择器和你的 Discord 状态中显示动漫标题时的首选语言。",
  "Nuvio library": "Nuvio 媒体库",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "你自己的 Nuvio 账户进度。对几乎所有人来说都是主要来源。",
  "PublicMetaDB progress": "PublicMetaDB 进度",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "将你在 PublicMetaDB 上看到一半的内容拉取到该行，并标有 PublicMetaDB 标志。需要已连接的 PublicMetaDB 账户。",
  "Keep folders up to date": "保持文件夹为最新",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "打开时检查媒体库中已有的文件夹，并添加新发现的内容。你已有的标题不会改动，包括你用“识别”修正过的标题。",
  "mpv window": "mpv 窗口",
  "External player": "外部播放器",
  "Play in my own mpv": "使用我自己的 mpv 播放",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "使用你已安装的 mpv 打开视频，沿用你自己的 mpv.conf、脚本和按键。Harbor 会跟踪它以保存你的进度并将剧集标记为已看。",
  "mpv location": "mpv 位置",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "要打开的 mpv 程序。留空则使用 PATH 中的 mpv。",
  "mpv options": "mpv 选项",
  "Extra command line options passed to mpv. Optional.": "传递给 mpv 的额外命令行选项。可选。",
  "Picture in picture": "画中画",
  "Picture in picture style": "画中画样式",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "“调整大小”会缩小 Harbor 窗口本身，应用也随之缩小。“分离”会将视频移到独立的悬浮窗口并把 Harbor 还给你，这样播放时你仍可继续浏览。",
  Resize: "调整大小",
  Detached: "分离",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor 无法启动 Android 扩展所需的运行环境。请重新安装 Harbor，或安装 Java 17 或更高版本，然后重试。",
  "Plugins are disabled for this installation.": "此安装已停用脚本插件。",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "这看起来不是脚本插件仓库。Harbor 只读取自己的脚本插件清单、提供商脚本清单和 Android 扩展仓库。",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "这是应用链接，不是网址。请在浏览器中打开该仓库，并粘贴其 JSON 文件的 https 链接。",
  "This kind of extension can only be installed in the desktop app.":
    "这类扩展只能在桌面应用中安装。",
  "Could not install: {error}": "无法安装：{error}",
  "Stopped after {n} failures.": "失败 {n} 次后已停止。",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "脚本插件会在 Harbor 不了解的网站上查找播放源。这里的一切都由你从自己选择的仓库安装。",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "一次性暂停或恢复所有脚本插件，不会移除任何内容。下方的开关决定在哪些位置询问它们。",
  "Use plugins outside the Plugins page": "在“脚本插件”页面之外使用脚本插件",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "让自带行的 Android 扩展也能在首页、发现、目录、搜索和“播放”按钮中被调用。没有自带行的脚本插件没有其他地方可以找到，因此无论如何都会被调用。",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "让自动下载和下一集预取也调用脚本插件。关闭后，脚本插件不参与后台任务。",
  "Show languages on plugin posters": "在脚本插件海报上显示语言",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "有些脚本插件会用其包含的全部内容来命名条目，因此语言信息就在标题里。Harbor 会将其读出并在海报上添加徽章。仅在脚本插件提供时显示。",
  "Show quality on plugin posters": "在脚本插件海报上显示画质",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "为脚本插件条目名称中提到的分辨率添加徽章，最高的在前，并统计其余的数量。仅在脚本插件提供时显示。",
  "Refresh all": "全部刷新",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "运行 Harbor 已停用的所有脚本插件。有响应的会恢复，其他的仍保持暂停。",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "粘贴你信任的仓库的清单链接。Harbor 会原样读取自己的脚本插件仓库、提供商脚本仓库和 Android 扩展仓库，在你选择之前不会安装任何内容。",
  "Reopen playing broadcasts after changing this setting.":
    "更改此设置后，请重新打开正在播放的直播。",
  "Please enter your PublicMetaDB API key": "请输入你的 PublicMetaDB API 密钥",
  "Invalid API key or unable to reach PublicMetaDB": "API 密钥无效，或无法连接 PublicMetaDB",
  "Connection failed. Check your network or API key": "连接失败。请检查网络或 API 密钥",
  "Connection verified": "连接已验证",
  "Connection failed": "连接失败",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "跟踪你的观看记录，并与 PublicMetaDB 同步播放续播点。请在你的 PublicMetaDB 个人资料设置中生成 API 密钥以连接。",
  "Username (optional)": "用户名（可选）",
  "e.g. username": "例如：username",
  "API Key": "API 密钥",
  "Hide key": "隐藏密钥",
  "Show key": "显示密钥",
  "Connect PublicMetaDB": "连接 PublicMetaDB",
  "Get an API key": "获取 API 密钥",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor 会将你的播放进度同步到 PublicMetaDB，并同步观看记录。",
  "Tracking & Scrobble": "跟踪与播放记录同步",
  "Scrobble playback progress": "同步播放进度",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "观看时自动保存续播点，并在 PublicMetaDB 中标记已看完的内容。",
  "Show in Continue Watching": "在“继续观看”中显示",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "将 PublicMetaDB 的续播点加入 Harbor 首页的“继续观看”栏。",
  "Account & Connection": "账户与连接",
  "PublicMetaDB username": "PublicMetaDB 用户名",
  "Profile linked to publicmetadb.com/u/{username}":
    "个人资料已关联到 publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "设置用户名，即可直接链接到你的公开个人资料。",
  "Set username": "设置用户名",
  "Verify connection": "验证连接",
  "Test that your stored API key is still valid and reachable.":
    "测试你保存的 API 密钥是否仍然有效且可访问。",
  "Testing...": "正在测试…",
  "Test Connection": "测试连接",
  "Disconnect PublicMetaDB?": "断开 PublicMetaDB？",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "此个人资料将停止与 PublicMetaDB 同步播放记录和续播点。",
  "Choose trailer playback quality.": "选择预告片的播放画质。",
  Seconds: "秒",
  sec: "秒",
  "More like this at the end": "结尾显示更多类似内容",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "电影、剧集大结局或动漫电影播完时显示推荐。结尾处卡片会铺满屏幕；结束前电影会缩小到角落并在其后继续播放。",
  "Custom lead time": "自定义提前时间",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "输入最长 30 分钟的精确时间。只填分钟时秒数按 00 计；只填秒数时分钟按 0 计。",
  Countdown: "倒计时",
  "Act automatically if nothing is chosen before time runs out.":
    "如果在倒计时结束前没有做出选择，则自动执行。",
  "Countdown length": "倒计时时长",
  "How long Harbor waits before acting on the countdown.":
    "Harbor 在按倒计时执行操作之前等待多久。",
  "{n}s": "{n} 秒",
  "When the countdown ends": "倒计时结束时",
  "Close the player, or start whichever recommendation is focused.":
    "关闭播放器，或开始播放当前聚焦的推荐。",
  "Play focused": "播放聚焦项",
  "Episode and season metadata": "剧集和季元数据",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "已缓存的剧集列表、季详情和图片引用。会在你浏览时重建。",
  "{n} entries": "{n} 个条目",
  "{n} cache hits": "{n} 次缓存命中",
  "{n} cache misses": "{n} 次缓存未命中",
  "Poster thumbnails": "海报缩略图",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "剧集缩略图和海报，在 2 GB 上限内保留最多 30 天。会在你浏览时重建。",
  "{size} across {n} files": "{n} 个文件共 {size}",
  "How often Harbor re-reads this library automatically.": "Harbor 自动重新读取此媒体库的频率。",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "如果你打算捐赠，请捐给上面的 Stremio，或下面的某个慈善机构。它们都能让这笔钱发挥更大的作用。",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "支持 Stremio，或向下方任一慈善机构捐赠，徽章就会出现在你的个人资料上。",
  Halloween: "万圣节",
  "Temporary seasonal settings for Spooktober.": "Spooktober 的限时季节性设置。",
  "Spooktober banner": "Spooktober 横幅",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "隐藏横幅、在焦点推荐右上角显示小横幅，或在焦点推荐下方显示完整横幅。",
  "Small - Top Right": "小 - 右上角",
  "Below hero": "焦点推荐下方",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "分别调整行标题、海报卡片下方的标题和播放器标题的大小。你也可以让播放器标题以剧集名称开头，而不是单集名称。",
  "Card title size": "卡片标题大小",
  "Movie and TV show titles beneath poster cards.": "海报卡片下方的电影和电视剧标题。",
  "Card title preview": "卡片标题预览",
  "The Lord of the Rings: The Fellowship of the Ring": "指环王：护戒使者",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "请先登录 Nuvio，以便 Harbor 知道要同步哪个想看清单。",
  "Prize pool": "奖金池",
  "Match list only; bracket structure is not available for this title.":
    "仅提供比赛列表；此标题没有对阵图结构。",
  "Race time": "比赛用时",
  "Average speed (mph)": "平均速度 (mph)",
  Leader: "领先者",
  "Full score": "完整比分",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "已在此设备上移除。部分提供商的播放进度无法清除。",
  "Also clear provider playback progress": "同时清除提供商的播放进度",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "移除“继续观看”卡片时，同时从所有已连接的提供商中删除其已保存的播放位置。观看记录、评分和想看清单状态保持不变。",
  "Search audio language": "搜索音频语言",
  "No audio track in that language.": "没有该语言的音轨。",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "此播放列表没有节目指南来源。添加 EPG 网址即可查看节目列表。",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "节目指南不可用。请检查 EPG 来源或刷新播放列表。",
  "Move subtitles above player controls": "将字幕移到播放器控件上方",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "显示播放器控件时抬高字幕，避免控件遮挡。你已经设置得更高的字幕保持原位。",
  "Seekr · preview thumbnails": "Seekr · 预览缩略图",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "可选。粘贴你自己的免费 Seekr API 密钥，优先显示 Seekr 的预览缩略图，Seekr 没有匹配时退回使用本地 FFmpeg trickplay。留空则仅使用本地预览。",
  "Get a key at seekr.tv": "在 seekr.tv 获取密钥",
  "Seekr preview thumbnails": "Seekr 预览缩略图",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "《{title}》将从“继续观看”中移除，并在支持的已连接跟踪器上标记为“弃剧”。",
  "Allow playing unreleased episodes": "允许播放尚未发布的剧集",
  "Also remove hardcoded styling": "同时移除硬编码样式",
  "Auto pre-download next episode": "自动预下载下一集",
  "Automatic (audio track)": "自动（音轨）",
  "Automatic (Silero → Moonshine)": "自动 (Silero → Moonshine)",
  "Automatic next-episode downloads turned off": "已关闭自动下载下一集",
  "Automatic next-episode downloads turned on": "已开启自动下载下一集",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "“自动”先使用 Silero，需要时再使用 Moonshine。“Moonshine 直连”会跳过“从播放同步”测试中的 Silero 时间匹配。",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "“自动”使用当前选中的音轨。它绝不会根据字幕猜测，也不会在未经批准时下载模型。如果某条音轨的语言元数据有误，请在此覆盖。",
  "Award badge": "奖项徽章",
  "Award display mode": "奖项显示模式",
  "Award tabs": "奖项标签",
  "Cached pages": "已缓存页面",
  "Catalogs only": "仅目录",
  "Checking Moonshine…": "正在检查 Moonshine…",
  "Checking speech model…": "正在检查语音模型…",
  "Choose external subtitle for Auto sync": "为“自动同步”选择外部字幕",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "选择获奖信息在卡片上的显示方式。电视奖项标签始终显示在顶部。",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "选择获奖信息在卡片上的显示方式。你可以在下方设置奖项标签的位置。",
  "Connecting to model server…": "正在连接模型服务器…",
  "Could not find a source for the next episode.": "找不到下一集的来源。",
  "Could not prepare the next-episode download.": "无法准备下一集的下载。",
  "Could not start the next-episode download.": "无法开始下载下一集。",
  "Couldn't prepare this download. Try another source.": "无法准备此下载。请尝试其他来源。",
  "Couldn't start this download. Try another source.": "无法开始此下载。请尝试其他来源。",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "在此创建分区，然后在编辑分组时选择一个首页分区。使用“自定义首页”来整理各行。",
  "Done selecting": "完成选择",
  "Download {language} model": "下载 {language} 模型",
  "Download a Moonshine language model?": "下载 Moonshine 语言模型？",
  "Download completed": "下载完成",
  "Download language model": "下载语言模型",
  "Download model": "下载模型",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "只下载你需要的语言。模型会在多次播放之间保留；切换语言不会触发下载。Silero 无需 Moonshine 模型即可工作。",
  "Download preparation timed out. Choose another source.": "下载准备超时。请选择其他来源。",
  "Download queued · {pct}%": "已加入下载队列 · {pct}%",
  "Downloading model": "正在下载模型",
  "Drop show": "弃剧",
  "Drop show?": "弃剧？",
  "Dropped {title}": "已弃剧 {title}",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "内嵌字幕在不同标题间大小不一，或显示为空白方框？请选择“使用我的样式”。如果文字仍保留自己的字体或颜色，请开启“同时移除硬编码样式”。出现方框时，还请在“字体”下选择阿拉伯语。",
  "Estimated timing applied": "已应用估算的时间偏移",
  "Failed to transfer primary profile.": "转移主个人资料失败。",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "转移主个人资料失败。请检查凭据后重试。",
  Fast: "快",
  Feed: "动态",
  "Find external subtitles for Auto sync": "为“自动同步”查找外部字幕",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "将你设定的大小、字体和颜色强制应用到带样式的字幕上，让每个文件看起来一致。最适合阿拉伯语或显示为方框的字幕。",
  "Hide advanced": "隐藏高级选项",
  "Hide group title on Home": "在首页隐藏分组标题",
  "Home section": "首页分区",
  "Home sections": "首页分区",
  "Install Moonshine test runtime": "安装 Moonshine 测试运行环境",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "已安装在本地。该模型用于较难的字幕同步尝试。",
  "Installed size": "已安装大小",
  "Keep the file's look": "保留文件原有样式",
  "Language model installed": "语言模型已安装",
  "Language model not installed": "语言模型未安装",
  "Language model to manage": "要管理的语言模型",
  "Listening to playback": "正在监听播放内容",
  "Manage Moonshine models": "管理 Moonshine 模型",
  "Manually stopped for this episode": "已为此集手动停止",
  "Match my size": "匹配我的大小",
  "Matched embedded subtitles": "已匹配内嵌字幕",
  "Matching source": "匹配的来源",
  "Moonshine direct (testing)": "Moonshine 直连（测试）",
  "Moonshine language": "Moonshine 语言",
  "Moonshine language selection": "Moonshine 语言选择",
  "Moonshine operation failed": "Moonshine 操作失败",
  "Moonshine's manual language override is set to": "Moonshine 的手动语言覆盖设置为",
  "New Home section": "新建首页分区",
  "Next episode downloaded": "下一集已下载",
  "Next episode: no matching source found": "下一集：未找到匹配的来源",
  "No award": "无奖项",
  "No downloadable next-episode source is available.": "没有可下载的下一集来源。",
  "No matching release found for the next episode.": "未找到与下一集匹配的版本。",
  "No matching source": "没有匹配的来源",
  "Not available while only the font changes.": "仅更改字体时不可用。",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "默认开启：即使发布日期仍在未来，“继续观看”也允许你播放下一集。关闭后，将在播出前禁止播放。无论哪种方式，倒计时和“即将上线”标签都会保持显示。",
  "On still-airing series": "对连载中的剧集",
  "On the TV": "在电视上",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "可选的一次性下载。语音识别在你的设备上运行；模型会在应用更新之间保留。",
  "Pre-download notifications": "预下载通知",
  "Pre-download skipped to protect the currently playing torrent.":
    "为保护当前正在播放的种子，已跳过预下载。",
  "Pre-downloading {episode}": "正在预下载 {episode}",
  "Preparing in the background": "正在后台准备",
  "Primary profile PIN": "主个人资料 PIN",
  "Processing Moonshine request…": "正在处理 Moonshine 请求…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB 会将此剧标记为“弃剧”，如果它在你的 PMDB 想看清单中则将其移除，并清除已保存的续播进度。已看剧集的记录会保留。",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "参考字幕建议进行偏移，但无法通过视频音频验证。保留之前请先确认时间。",
  "Remove model": "移除模型",
  "Remove section": "移除分区",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "移除字幕逐行硬编码的标签，例如其自带的字体或颜色。当“使用我的样式”无法改变文字时需要这样做。会破坏标识文字和卡拉 OK 字幕。",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "移除分区会把其中的分组移回“我的分组”。你的分组和列表会保留。",
  "Searching in the background": "正在后台搜索",
  "Section name": "分区名称",
  "Select best available source automatically": "自动选择最佳可用来源",
  "Select downloads for {title}": "选择 {title} 的下载内容",
  "Select multiple": "多选",
  "Selected downloads": "已选择的下载",
  "Show in": "显示于",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "在最新已播出的一集之后显示“更多类似内容”，即使列出了未来的剧集。它仍不会出现在最新已播出的一集之前。",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "有图片时，在播放器顶部显示电影或剧集的徽标，而不是名称。",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "没有它 Silero 仍可同步。此模型只有在你批准后才会下载。如果音频语言不对，请在“设置”中更改 Moonshine 的覆盖项。",
  "Speech engine": "语音引擎",
  "Speech engine (testing)": "语音引擎（测试）",
  "Speech model operation failed": "语音模型操作失败",
  "Sync from playback": "从播放同步",
  "Target profile PIN": "目标个人资料 PIN",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "实验性运行环境需要 Python 3。此版本尚不支持打包原生运行环境。",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "“新上线”“影院上映”“重播”标签。关闭后网格更简洁。评分标签另行设置，见下方。",
  "The next-episode source is not downloadable.": "下一集的来源无法下载。",
  "The selected audio track is labeled": "所选音轨被标记为",
  "The show could not be dropped.": "无法弃剧。",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "此估算值与视频内嵌字幕相符。它们与语音之间也可能存在时间偏差。",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "此偏移量是根据你当前场景附近的内嵌对白测得的。应用后会移动整条字幕轨道；其他场景可能仍需要不同的时间调整。",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "此来源会打开网站，无法下载。请选择其他来源。",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "此种子正在播放。请选择其他来源，以免中断播放。",
  "to a template to switch between landscape and poster.": "到模板中，即可在横版和海报之间切换。",
  "Toggle off and on to retry": "关闭后再开启即可重试",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "在你的设备上转写简短的语音样本，以同步较难的字幕。Harbor 会使用与你的音轨匹配的已安装模型，缺少时会先询问再下载。",
  "Transferring...": "正在转移…",
  "Turn off pre-download notifications": "关闭预下载通知",
  "Turn on pre-download notifications": "开启预下载通知",
  "TV cards use 16:9 art when the service supports it; add":
    "当服务支持时，电视卡片使用 16:9 图片；请添加",
  "Use same release as current playback": "使用与当前播放相同的版本",
  "Use title artwork in the player": "在播放器中使用标题图片",
  "Using remembered online source": "正在使用已记住的在线来源",
  "Video type": "视频类型",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "当语言不同时，Harbor 可以将同一版本的字幕作为时间参考。启用语音识别并安装其模型后，“自动同步”和“从播放同步”还可以比较语音和停顿，给出供你查看的时间偏移建议。",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "此版本不含 Whisper。请安装支持 Whisper 的 Windows 版 Harbor。",
  "Whisper model download progress": "Whisper 模型下载进度",
  "Whisper Tiny speech model": "Whisper Tiny 语音模型",
  "You can add up to {count} catalogs. Remove one first.":
    "你最多可以添加 {count} 个目录。请先移除一个。",
  "Sync watch progress with AniList": "与 AniList 同步观看进度",
  "Sync watch progress with MyAnimeList": "与 MyAnimeList 同步观看进度",
  "Offset badge position": "偏移徽章位置",
  "Offset badge size": "偏移徽章大小",
  "Sync badge position": "同步徽章位置",
  "Your library is empty": "你的媒体库是空的",
  "Titles you save show up here. What you have watched is under History.":
    "你保存的标题会显示在这里。你看过的内容在“历史记录”中。",
  "End of film": "影片结束",
  "The filled part of the timeline. White unless you pick a color.":
    "时间轴已填充的部分。除非你选择颜色，否则为白色。",
  "Default (white)": "默认（白色）",
  "Image subtitles": "图像字幕",
  "Drawn as pictures: only their position and size can be changed.":
    "以图片形式绘制：只能更改其位置和大小。",
  "Picture and aspect ratio": "画面和宽高比",
  "Anime4K and shaders": "Anime4K 和着色器",
  "Unknown quality": "画质未知",
  "Signed in as {name}.": "已登录为 {name}。",
  "Not signed in. You can sign in from Settings.": "未登录。你可以在“设置”中登录。",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "还没有流媒体来源。你第一次点按“播放”时，Harbor 会询问。",
  "One streaming source is ready.": "已有一个流媒体来源就绪。",
  "{n} streaming sources are ready.": "已有 {n} 个流媒体来源就绪。",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "字幕语言、流媒体服务和 TMDB 密钥都在“设置”中。",
  "For Harbor's menus and labels. You can change it in Settings.":
    "用于 Harbor 的菜单和标签。你可以在“设置”中更改。",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "带上你的媒体库、继续观看和插件。你可以跳过此步，稍后在“设置”中登录。",
  "{name} was added, but it does not find streams. Add one that does.":
    "已添加 {name}，但它找不到播放源。请再添加一个能找到播放源的插件。",
  "Add a streaming source": "添加流媒体来源",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor 会列出电影和剧集，但并不存放视频。流媒体来源是一个负责找到视频的插件。",
  "These are ready:": "这些已就绪：",
  "You need one to play {title}.": "播放 {title} 需要一个。",
  "You need one to play anything.": "播放任何内容都需要一个。",
  "Looking for your addons…": "正在查找你的插件…",
  "Addon link": "插件链接",
  "Adding…": "正在添加…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "你的 Stremio 账户还没有流媒体来源。请粘贴插件页面上的链接；stremio:// 链接也可以。",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "请粘贴插件页面上的链接；stremio:// 链接也可以。",
  "Customize pages": "自定义页面",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "重新排序、隐藏和重命名页面上的行。页面打开后即可编辑；完成后选择“完成编辑”。",
  "Show all settings": "显示所有设置",
  "More settings": "更多设置",
  "Fewer settings": "更少设置",
  "On the wide card": "在宽卡片上",
  "Show release filenames in the Condensed picker.": "在“精简”选择器中显示版本文件名。",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "在 Stremio 选择器和下载中显示完整的插件描述。",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Harbor 排序会把得分最高的来源排在前面。插件顺序则保持每个插件返回结果的原始顺序，与 Stremio 一致。下方的播放源优先级决定哪个插件排在最前，两种模式皆然。",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "按插件返回的顺序显示每个插件的结果，并按你的插件列表分组，与 Stremio 一致。",
  "Move focus with the arrow keys and Return.": "用方向键和 Return 键移动焦点。",
  "Keyboard navigation": "键盘导航",
  "Keyboard navigation in the player": "播放器中的键盘导航",
  "Turn on keyboard navigation above to use it in the player.":
    "请先在上方开启键盘导航，才能在播放器中使用。",
  "During playback": "播放期间",
  "Title pages": "标题页",
  "Keep unwatched episode details hidden.": "保持未看剧集的详情隐藏。",
  "Card previews": "卡片预览",
  "Play previews on cards": "在卡片上播放预览",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "将指针停在卡片上，卡片会向一侧展开播放预告片，旁边是“播放”。关闭：卡片保持原样。",
  "All films": "所有电影",
  "Choose where videos are saved, and how their folders are organized.":
    "选择视频的保存位置，以及文件夹的组织方式。",
  "The icon in the Dock updates right away.": "程序坞中的图标会立即更新。",
  "Re-apply to the Dock now": "立即重新应用到程序坞",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "填满屏幕，但标题栏、菜单栏和程序坞仍然保留。",
  "Same coverage, but still a window, so switching apps stays instant.":
    "覆盖范围相同，但仍是窗口，因此切换应用依然即时。",
  "Covers everything. The menu bar and the Dock are hidden.":
    "覆盖所有内容。菜单栏和程序坞会被隐藏。",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 可播放系统 Web 视图支持的所有内容。mpv 负责 TrueHD、DTS-HD、AV1、特殊容器和 HDR。“自动”会根据来源选择。",
  "Video downloads are managed on the Downloads page.": "视频下载在“下载”页面中管理。",
  "Stop playback when you minimize Harbor to the Dock.": "将 Harbor 最小化到程序坞时停止播放。",
  "API keys": "API 密钥",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "在“设置”中输入的密钥和令牌：TMDB、debrid 服务、字幕等。",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "你保存的 Trakt、Simkl、MAL、AniList、Letterboxd、Nuvio、Last.fm 和媒体服务器登录信息，以及 Harbor 账户。",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "登录信息和密钥会用密码短语加密封存在文件中。恢复它们需要相同的密码短语；一旦丢失，任何方式都无法找回。",
  Passphrase: "密码短语",
  "Passphrase again": "再次输入密码短语",
  "The two passphrases are not the same.": "两次输入的密码短语不一致。",
  "Use at least {n} characters.": "请至少使用 {n} 个字符。",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "其登录信息和密钥已用密码短语加密封存。输入密码短语即可一并恢复，或不带它们恢复其他所有内容。",
  "That passphrase does not open this backup's sign-ins.": "该密码短语无法打开此备份的登录信息。",
  "Restore without sign-ins": "不恢复登录信息",
  "Restore with sign-ins": "连同登录信息一起恢复",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "部分历史记录或设置过大，无法同步。能容纳的部分仍会同步；其余内容保留在这台电脑上。",
  "Request log": "请求日志",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "如果标题、图片或剧集图片加载缓慢，此日志会显示哪些请求较慢。",
  "Request timing log": "请求耗时日志",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "最近请求所用的时间，最慢的在前。它会一直保留在此设备上，直到你把它发给别人；地址会被缩短，因此密钥和账户信息不会出现。",
  "Copy request log": "复制请求日志",
  "Save request log…": "保存请求日志…",
  "Request log copied.": "已复制请求日志。",
  "Request log saved.": "已保存请求日志。",
  "Could not copy the request log.": "无法复制请求日志。",
  "nav.sports": "体育",
  "{award} Winner": "{award}获奖者",
  "{award} Nominee": "{award}提名者",
  MT: "MT",
  "Press Enter or Space to type": "按 Enter 或空格键开始输入",
  "Text mode — Esc to exit": "文本模式 — 按 Esc 退出",
  "Saudi Pro League": "沙特职业联赛",
  "Saudi King's Cup": "沙特国王杯",
  "Arabian Gulf Cup": "阿拉伯海湾杯",
  "AFC Asian Cup": "亚洲杯",
  "AFC Champions League Elite": "亚冠精英联赛",
  "AFC Champions League Two": "亚冠二级联赛",
  "AFC Champions League Qualifying": "亚冠联赛资格赛",
  "CAF Champions League": "非洲冠军联赛",
  "CAF Confederation Cup": "非洲联合会杯",
  "Africa Cup of Nations": "非洲国家杯",
  "Brasileirao Serie A": "巴西甲级联赛",
  "Brasileirao Serie B": "巴西乙级联赛",
  "Copa do Brasil": "巴西杯",
  "Campeonato Paulista": "圣保罗州锦标赛",
  "Campeonato Carioca": "里约州锦标赛",
  "Campeonato Mineiro": "米纳斯州锦标赛",
  "Campeonato Gaucho": "南大河州锦标赛",
  "Copa Libertadores": "解放者杯",
  "Copa Sudamericana": "南美杯",
  "Copa America": "美洲杯",
  "World Cup Qualifying: CONMEBOL": "世界杯预选赛：南美区",
  "World Cup Qualifying: CAF": "世界杯预选赛：非洲区",
  "World Cup Qualifying: AFC": "世界杯预选赛：亚洲区",
  "Supercopa Rei": "巴西国王超级杯",
  "AFC Women's Asian Cup": "女足亚洲杯",
  "Women's Africa Cup of Nations": "女足非洲国家杯",
  "Africa Cup of Nations Qualifying": "非洲国家杯预选赛",
  "Brasileirão Série C": "巴西丙级联赛",
  "Brasileirão Série D": "巴西丁级联赛",
  "Brasileirão Feminino": "巴西女子甲级联赛",
  "Copa do Nordeste": "东北杯",
  "Copa Verde": "绿色杯",
  "Campeonato Baiano": "巴伊亚州锦标赛",
  "Egyptian Premier League": "埃及超级联赛",
  "Botola Pro": "摩洛哥超级联赛",
  "Algerian Ligue 1": "阿尔及利亚甲级联赛",
  "Tunisian Ligue 1": "突尼斯甲级联赛",
  "UAE Pro League": "阿联酋职业联赛",
  "Qatar Stars League": "卡塔尔星级联赛",
  "Saudi First Division": "沙特甲级联赛",
  "Saudi Super Cup": "沙特超级杯",
  "Iraq Stars League": "伊拉克星级联赛",
  "Jordanian Pro League": "约旦职业联赛",
};

export default newStrings;
