const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "타이틀에서 재생을 눌렀을 때의 동작을 선택합니다. 소스 선택을 고르면 화질과 소스를 직접 정할 수 있습니다.",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor는 GitHub에서 새 버전이 있는지 확인합니다. 직접 선택하기 전에는 아무것도 다운로드되지 않으며, 넘긴 업데이트는 다시 알려 주지 않습니다.",
  "Checking GitHub for a newer build.": "GitHub에서 새 빌드를 확인하는 중입니다.",
  "Episode information is unavailable": "에피소드 정보를 사용할 수 없습니다",
  "Use TMDB for Top Match in search": "검색의 최상위 일치에 TMDB 사용",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "애드온 전용 모드에서도 저장된 TMDB 키를 최상위 일치에 사용합니다. 사용할 수 없거나 꺼져 있으면 우선순위가 가장 높은 메타데이터 애드온의 검색 결과를 사용합니다.",
  "Disable built-in metadata": "내장 메타데이터 사용 안 함",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "설치된 애드온과 직접 설정한 제공업체를 사용합니다. Harbor의 키가 필요 없는 내장 메타데이터와 대체 소스를 끕니다. 이 옵션을 변경한 후 Harbor를 다시 시작하세요.",
  "Metadata source priority": "메타데이터 소스 우선순위",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "각 섹션에 정보를 제공할 애드온과 설정된 제공업체를 선택합니다. 값이 있는 첫 번째 소스가 사용됩니다.",
  "Configure metadata sources": "메타데이터 소스 설정",
  "Each section falls through in order until a source provides a value.":
    "각 섹션은 소스가 값을 제공할 때까지 순서대로 넘어갑니다.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "각 섹션은 소스가 값을 제공할 때까지 순서대로 넘어갑니다. 소스를 끌어 놓거나 화살표로 순서를 바꿀 수 있습니다.",
  "fallback order": "대체 순서",
  "No sources are available for this section.": "이 섹션에서 사용할 수 있는 소스가 없습니다.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "설정된 제공업체만 여기에 표시됩니다. 에피소드와 시즌 번호는 한 번에 한 소스의 것으로 유지됩니다.",
  "Reset section": "섹션 초기화",
  "Episode and Seasons": "에피소드 및 시즌",
  "Search / Top Match": "검색 / 최상위 일치",
  "Addon and TMDB order used by search results and Top Match.":
    "검색 결과와 최상위 일치에 사용되는 애드온 및 TMDB 순서입니다.",
  "Show source labels on the detail page": "상세 페이지에 소스 라벨 표시",
  "Useful for checking which addon or provider supplied each part.":
    "각 정보를 어느 애드온이나 제공업체가 제공했는지 확인할 때 유용합니다.",
  Key: "키",
  Transform: "변환",
  "Controlled by disabled built-in metadata": "내장 메타데이터 사용 안 함 설정에 따라 제어됩니다",
  "Hide watched movies": "시청한 영화 숨기기",
  "Checking watched movies...": "시청한 영화를 확인하는 중...",
  "No unwatched titles available": "미시청 작품이 없습니다",
  "No titles available": "작품이 없습니다",
  "Season explorer": "시즌 탐색기",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "에피소드 목록 위에 포스터, 이름, 줄거리가 있는 시즌 선반을 표시합니다. 애니메이션은 키 없이 Harbor의 TVDB 서비스를 사용합니다. 일반 프로그램은 TVDB 키가 있으면 그것을, 없으면 TMDB 메타데이터를 사용합니다. 끄면 선반이 숨겨지고 관련 메타데이터 요청도 중지됩니다.",
  "Previous seasons": "이전 시즌",
  "More seasons": "더 많은 시즌",
  "No season synopsis available.": "시즌 줄거리가 없습니다.",
  "Hide watched titles in the featured hero": "추천 히어로에서 시청한 작품 숨기기",
  "Hide watched titles": "시청한 작품 숨기기",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "이미 시청한 추천 항목을 건너뜁니다. 추천 히어로에서 시청한 작품 숨기기와 같은 시청 기록을 사용합니다.",
  "Hide watched titles in More like this": '"이런 작품도 추천"에서 시청한 작품 숨기기',
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "시청한 영화와 진행 중인 프로그램은 추천 히어로에서 건너뛰고, 같은 행의 다음 미시청 작품으로 대체됩니다. 로컬 시청 기록, Trakt, Simkl을 사용합니다.",
  "Rewatching on AniList": "AniList에서 재시청 중",
  "Rewatched on AniList": "AniList에서 재시청함",
  "Rewatching on MyAnimeList": "MyAnimeList에서 재시청 중",
  "Rewatched on MyAnimeList": "MyAnimeList에서 재시청함",
  "Count AniList rewatches": "AniList 재시청 횟수 집계",
  "Count MyAnimeList rewatches": "MyAnimeList 재시청 횟수 집계",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "이미 끝까지 본 애니메이션을 다시 보면 진행 상황을 초기화하는 대신 재시청 중으로 표시하고 재시청 횟수를 집계합니다.",
  "Turn on Sync watch progress first.": "먼저 시청 진행 상황 동기화를 켜세요.",
  "A source couldn't be reached": "소스에 연결할 수 없었습니다",
  "{n} sources couldn't be reached": "소스 {n}개에 연결할 수 없었습니다",
  "blocked by the network policy": "네트워크 정책에 의해 차단됨",
  "timed out": "시간 초과",
  "returned an error": "오류가 반환됨",
  "couldn't be reached": "연결할 수 없음",
  "Added · refresh for updates": "추가됨 · 새로고침하여 업데이트 확인",
  "Refresh subtitle": "자막 새로고침",
  "Translating… we'll add it when it's ready": "번역하는 중… 준비되면 추가됩니다",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "HDR을 SDR로 낮추지 않고 macOS EDR을 통해 디스플레이로 전송합니다. HDR-SDR 톤 매핑이 꺼져 있고, mpv가 내장되어 있으며, HDR 여유가 있는 디스플레이가 필요합니다. 다음 동영상부터 적용됩니다. 실험적 기능: 색이 밋밋해 보일 수 있으며, HDR 동영상 다음에 SDR 동영상을 재생하면 창 크기를 조정해야 할 수 있습니다.",
  "Hide this tab": "이 탭 숨기기",
  "Show this tab": "이 탭 표시",
  "Nothing hidden.": "숨겨진 항목이 없습니다.",
  "Edit sidebar": "사이드바 편집",
  "Show all tabs": "모든 탭 표시",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "추천에서 카테고리를 숨깁니다. 탭은 사이드바에서 따로 설정할 수 있습니다.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "홈, 둘러보기, Top 10, 카탈로그에서 애니메이션 작품을 숨깁니다. 서양 애니메이션은 계속 표시됩니다. 애니메이션 탭을 숨기려면 사이드바를 편집하세요.",
  "Could not sync your display name. Check your connection and try again.":
    "표시 이름을 동기화할 수 없습니다. 연결을 확인한 후 다시 시도하세요.",
  "Syncing display name…": "표시 이름 동기화 중…",
  "Display name saved to your Harbor account.": "표시 이름이 Harbor 계정에 저장되었습니다.",
  "Show ignore title button": "무시 버튼 표시",
  "Display a button on the content advisory card to permanently ignore the title.":
    "콘텐츠 안내 카드에 해당 작품을 영구적으로 무시하는 버튼을 표시합니다.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "이것은 Stremio 애드온 매니페스트입니다. 대신 애드온 페이지에서 추가하세요.",
  "Skipped: {reason}": "건너뜀: {reason}",
  "Share as link": "링크로 공유",
  "Back in two weeks": "2주 후에 다시 표시",
  "Never shown again": "다시 표시하지 않음",
  "Directed by {name}": "감독: {name}",
  "Click to choose": "클릭하여 선택",
  Boat: "보트",
  GIF: "GIF",
  Use: "사용",
  "Highest rated on IMDb": "IMDb 최고 평점",
  "Prefer episode still artwork": "에피소드 스틸 이미지 우선",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "저장한 프레임 대신 상세 페이지의 에피소드 스틸을 카드에 표시합니다. 스틸이 없으면 저장한 프레임이 대체로 사용됩니다.",
  "A short note about this list": "이 목록에 대한 짧은 메모",
  "Couldn't save the update channel. Free some storage and try again.":
    "업데이트 채널을 저장할 수 없습니다. 저장 공간을 확보한 후 다시 시도하세요.",
  "Finish the current download or installation before changing channels.":
    "채널을 변경하기 전에 진행 중인 다운로드 또는 설치를 완료하세요.",
  "Everything from {name}": "{name}의 모든 콘텐츠",
  "Filter, sort and search the full catalogue": "전체 카탈로그 필터링, 정렬, 검색",
  Launch: "실행",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "앱을 열 때마다 소파에서 쓰기 편한 빅 픽처 레이아웃으로 Harbor를 시작합니다.",
  "Animate backdrop art on Big Picture screens.": "빅 픽처 화면에서 배경 아트를 움직이게 합니다.",
  "Press Esc to stop.": "Esc 키를 누르면 중지됩니다.",
  "Harbor and the installer": "Harbor와 설치 프로그램",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "빅 픽처 오프닝과 Harbor를 설치하는 동안 스스로 만들어지는 보트입니다.",
  "The General": "더 제너럴",
  "Anime upscalers": "애니메이션 업스케일러",
  "Desktop notifications": "데스크톱 알림",
  "Get a system notification on this device when something you follow drops.":
    "팔로우 중인 작품이 공개될 때 이 기기에서 시스템 알림을 받습니다.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Harbor의 알림이 차단되어 있습니다. 시스템 설정에서 허용한 후 다시 켜세요.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "먼저 Discord 또는 Telegram 대상을 추가하거나 데스크톱 알림을 켜세요. 규칙에는 알림을 보낼 곳이 필요합니다.",
  "Show a system notification on this device.": "이 기기에 시스템 알림을 표시합니다.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "먼저 대상 탭에서 데스크톱 알림을 켜세요.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Harbor 테스트 메시지({service}). 이 메시지가 보인다면 연결이 완료된 것입니다.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Discord 또는 Telegram을 연결하거나 데스크톱 알림을 켜면, 팔로우 중인 작품이 곧 공개될 때 Harbor가 알려 드립니다. 먼저 테스트 전송을 눌러 샘플 알림을 받아 보세요.",
  "Show cursor": "커서 표시",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "끄면 오른쪽 스틱을 움직여도 화면에 커서가 표시되지 않습니다. 포커스 이동은 계속 사용할 수 있습니다.",
  "Hide after idle": "유휴 후 숨기기",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "스틱 조작을 멈추면 커서가 사라집니다. 다시 움직이면 나타납니다.",
  "{n} s": "{n}초",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "콘텐츠 안내를 풀 컬러로 표시할지, 절제된 모노크롬 톤으로 표시할지 선택합니다.",
  "Content advisory theme": "콘텐츠 안내 테마",
  Monochrome: "모노크롬",
  "#": "#",
  "%": "%",
  "1 minute": "1분",
  "1 second": "1초",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. 예고편 보기 버튼이 목표로 하는 화질입니다.",
  "2 minutes": "2분",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. 시작이 가장 빠르고 화질은 가장 낮습니다.",
  "90 seconds": "90초",
  "A Letterboxd list you added by address.": "주소로 추가한 Letterboxd 리스트입니다.",
  "A list by {owner}, {n} films.": "{owner}의 리스트, 영화 {n}편.",
  "A list by {owner}.": "{owner}의 리스트.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "팩 파일에는 이름과 세트가 포함된 이미지가 나열됩니다. 항목은 JSON 옆의 파일, http 링크로 지정하거나 데이터 URI로 인라인 포함할 수 있습니다. 가져온 세트에 마우스를 올리고 내보내기를 누르면 파일로 저장됩니다.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "팩은 Harbor의 기본 배지 아트를 교체하거나 완전히 새로운 배지를 추가합니다.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Harbor가 각 스트림 제목과 비교하는 정규식입니다. 일치하는 모든 스트림에 이 배지가 붙습니다.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "엄선한 짧은 목록과, 받은 badges.json 링크를 붙여 넣을 수 있는 입력란입니다.",
  "A stream row in the play picker": "재생 선택기의 스트림 행",
  "API-Sports": "API-Sports",
  Acknowledgements: "감사의 말",
  "Add a Discord webhook URL on the Destinations tab first.":
    "먼저 대상 탭에서 Discord 웹훅 URL을 추가하세요.",
  "Add a Telegram bot token on the Destinations tab first.":
    "먼저 대상 탭에서 Telegram 봇 토큰을 추가하세요.",
  "Add a rule": "규칙 추가",
  "Add another home server": "홈 서버 추가",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "먼저 사용자 지정 캘린더 관리자에서 사람을 추가한 후 이 규칙으로 돌아오세요.",
  "Add teams": "팀 추가",
  "Add to your teams": "내 팀에 추가",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "영화, 프로그램, 에피소드 페이지에 댓글 섹션을 추가합니다. 댓글을 읽는 데 Trakt 계정은 필요하지 않습니다.",
  "Adds it to the top of your list, already switched on.":
    "목록 맨 위에 이미 켜진 상태로 추가합니다.",
  "Advanced: use an access token": "고급: 액세스 토큰 사용",
  "Aggregator addons": "애그리게이터 애드온",
  "All listed rules": "표시된 모든 규칙",
  "Animated sidebar icons": "애니메이션 사이드바 아이콘",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "badges.json 주소라면 무엇이든 사용할 수 있습니다. 원본 gist, Pastebin, 저장소의 파일 등이 가능합니다. 손상된 JSON은 자동으로 복구됩니다.",
  "Attach a stream": "스트림 첨부",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "자동은 Harbor가 mpv에 접근할 수 있으면 mpv를 사용하고, 그렇지 않으면 내장 플레이어로 전환합니다. 재생에 문제가 있으면 직접 선택하세요.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "커뮤니티 스토어에서 설치한 배지 아트 팩입니다. 삭제하면 해당 배지가 Harbor 기본값으로 돌아갑니다.",
  "Badges you have changed": "변경한 배지",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Stremboxd 브리지를 통해 Letterboxd의 관심 목록, 다이어리, 좋아요한 영화, 리스트를 Harbor로 가져옵니다.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "이 도구 중 하나로 팩을 만들고 JSON을 내보낸 뒤 gist로 호스팅하고, 아래에 원본 링크를 붙여 넣으세요.",
  "Built on": "제작 기반",
  "Built-in format chips first, then any of your rules that match.":
    "내장 형식 칩이 먼저 표시되고, 그다음 일치하는 사용자 규칙이 표시됩니다.",
  "Buttons, states, and the things that live on a card.":
    "버튼, 상태, 카드에 표시되는 요소들입니다.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "캐시된 스트림 파일과 DHT 캐시가 삭제됩니다. 다음 스트림은 처음부터 시작됩니다.",
  "Came off": "꺼짐",
  "Came on": "켜짐",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "포스터에 표시할 점수 칩의 수를 제한합니다. 초과분은 끝에서부터 사라집니다. 현재 {n}개가 켜져 있습니다.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Harbor가 {name}에 요청하는 내용의 상한을 정합니다. 원본은 저장된 그대로 파일을 스트리밍합니다.",
  "Change the ratio while watching": "시청 중 화면 비율 변경",
  "Change the shortcut for {name}": "{name} 단축키 변경",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Stremboxd에서 사용자 이름을 확인하고 찾은 카탈로그를 켭니다.",
  "Chips are off, so the row stays bare.": "칩이 꺼져 있어 행이 비어 있습니다.",
  "Choose a file": "파일 선택",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "재생을 눌렀을 때 매번 묻거나, 이 기기를 우선하거나, 온라인 소스를 우선하거나, 홈 서버 중 하나로 바로 연결하도록 선택합니다.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "이어 보기 행에 반영할 서비스를 선택합니다. 원하는 만큼 켤 수 있으며, Harbor가 이를 합쳐 각 작품의 가장 최근 진행 상황을 사용합니다. 여기서 무엇을 선택하든 시청 내역은 연결된 모든 서비스로 스크로블됩니다.",
  "Clear home team": "홈 팀 해제",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "이 항목을 삭제해도 항상 안전합니다. 직접 다운로드한 파일은 삭제되지 않습니다.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare는 단일 오리진이라 매우 빠른 회선에서는 여러 서버 테스트보다 낮게 나올 수 있습니다. 최대 150 MB를 사용하며 90초의 대기 시간이 있습니다.",
  "Comments and reviews posted by other Trakt members.":
    "다른 Trakt 회원이 작성한 댓글과 리뷰입니다.",
  Compatibility: "호환성",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "이 기기에서 Jellyfin, Emby, Plex 라이브러리를 연결합니다. 자격 증명은 기본 보안 저장소에 보관됩니다. 각 서버는 자체 새로고침 일정을 가지며, 서버가 오프라인이어도 캐시된 작품은 계속 사용할 수 있습니다.",
  "Connected. {n} catalogs are available.": "연결되었습니다. 카탈로그 {n}개를 사용할 수 있습니다.",
  "Continue Watching on Home": "홈의 이어 보기",
  "Continue Watching sources": "이어 보기 소스",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "배지 아트와 규칙을 JSON으로 클립보드에 복사합니다. gist에 붙여 넣어 공유할 수 있습니다.",
  "Copy JSON": "JSON 복사",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Harbor 관심 목록을 Trakt로 복사하거나, Trakt 관심 목록을 Harbor로 가져옵니다.",
  "Could not reach that page.": "해당 페이지에 접속할 수 없습니다.",
  "Curated packs and link import": "엄선한 팩과 링크 가져오기",
  "Decide whether the genres below apply to movies or to series.":
    "아래 장르를 영화에 적용할지 시리즈에 적용할지 정합니다.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "어두운 부분의 단계를 유지하여 어두운 장면도 잘 보이게 합니다.",
  "Direct media link": "미디어 직접 링크",
  "Directed by {names}": "감독: {names}",
  Display: "디스플레이",
  Donate: "기부",
  "Download folder": "다운로드 폴더",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "다운로드되어 사용할 수 있습니다. 제작자의 최신 버전을 받으려면 다시 다운로드하세요.",
  Draws: "무승부",
  Drew: "무승부",
  Elsewhere: "다른 곳",
  "Embedded player": "내장 플레이어",
  "Enter a full http:// or https:// address.":
    "http:// 또는 https://로 시작하는 전체 주소를 입력하세요.",
  Essentials: "필수 항목",
  Estimated: "추정",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "이 페이지에서 변경한 내용은 먼저 여기에 표시됩니다. 아래에서 고른 아트는 이와 똑같은 행에 적용됩니다.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Harbor가 스트림에 표시할 수 있는 모든 형식 배지입니다. 하나를 선택하여 아트를 바꾸거나, 숨기거나, 되돌릴 수 있습니다. 변경 사항은 배지가 표시되는 모든 곳에 적용됩니다.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "저장된 모든 프레임이 삭제됩니다. 확인하려면 다시 누르고, 취소하려면 기다리세요.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "캐시된 모든 항목이 삭제됩니다. 다시 여는 항목은 처음부터 다시 다운로드됩니다.",
  "Everything else that moves": "그 밖에 움직이는 모든 것",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "모든 것이 중앙으로 모여 늦은 밤에도 갑작스럽지 않습니다.",
  "Export again": "다시 내보내기",
  "Export failed: {error}": "내보내기 실패: {error}",
  "Export log": "로그 내보내기",
  "Export pack": "팩 내보내기",
  "Exporting…": "내보내는 중…",
  "Fade the text back if it sits too hard over bright scenes.":
    "밝은 장면 위에서 텍스트가 너무 강하게 보이면 텍스트를 흐리게 합니다.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "파일이 다운로드 폴더에 흩어지지 않고 영화나 시리즈 이름의 폴더에 저장됩니다.",
  "Find a stream on a page": "페이지에서 스트림 찾기",
  "Find streams": "스트림 찾기",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "구성 페이지에서 설정을 마친 후 거기서 받은 매니페스트 URL을 여기에 붙여 넣으세요.",
  "Follow a club to pin its fixtures and results":
    "클럽을 팔로우하면 경기 일정과 결과가 고정됩니다",
  "Frosts the still image on each unwatched episode in the list.":
    "목록에서 미시청 에피소드의 스틸 이미지를 흐리게 처리합니다.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "전체 모드가 활성화되어 다이어리, 친구 활동, 평점이 모두 작동합니다.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "전체 모드는 Letterboxd 비밀번호로 로그인하므로 다이어리, 친구 활동, 개인 평점도 사용할 수 있습니다. 비밀번호는 토큰을 받기 위해 Stremboxd로만 전송되며 Harbor는 저장하지 않습니다.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "팩 형식 전체 참조: Harbor 저장소의 docs/avatar-packs.md.",
  GB: "GB",
  GD: "GD",
  GP: "GP",
  "GPU (compatibility)": "GPU(호환성)",
  "GPU next": "GPU next",
  Graphics: "그래픽",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "선택기 헤더의 맨 앞에서 새로고침을 뒤로 가기 옆에 묶습니다. 끄면 뒤로 가기 반대편 끝에 둡니다.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor는 미디어를 호스팅하거나 색인하지 않습니다. 사용할 수 있는 소스와 애드온은 사용자가 직접 설정한 것이며, 그 사용은 거주 지역의 법률과 해당 서비스의 약관을 따릅니다.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor는 독립 클라이언트입니다. Stremio 및 이 앱에서 언급된 어떤 회사, 애드온 제작자, 상표권자와도 제휴, 보증, 후원 관계가 없습니다. 모든 상표는 각 소유자의 자산입니다.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor는 MIT 라이선스로 배포되는 무료 오픈 소스 소프트웨어입니다.",
  "Harbor library": "Harbor 라이브러리",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor는 speed.cloudflare.com에 병렬 요청 4개를 열고, TCP 슬로 스타트가 결과를 떨어뜨리지 않도록 처음 1.2초를 버린 뒤 150 MB 또는 8초 동안 안정적으로 전송될 때까지 측정합니다.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor는 여기에 붙여 넣은 주소만 열고, 해당 페이지 자체 소스에서 찾은 미디어를 나열합니다. 다른 곳은 검색하지 않습니다.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor가 찾을 수 있는 최적의 스트림을 골라 바로 재생을 시작합니다.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor가 연결이 감당할 수 있는 크기를 선택합니다.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor는 스트림, 오디오 트랙, 자막을 이 언어들 순으로 먼저 사용합니다. 비워 두면 모두 허용합니다.",
  "Harbor reads your display and lands between the two.":
    "Harbor가 디스플레이를 읽어 두 값의 중간으로 맞춥니다.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor가 에피소드 길이에 맞춰 안내 시점을 조정하므로 짧은 에피소드에서는 이렇게 일찍 표시되지 않습니다. 막대는 마지막 3분을 보여 줍니다.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor가 재생 내역을 Trakt에 스크로블하고 관심 목록을 동기화된 상태로 유지합니다.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor가 매번 전체 스트림 목록을 보여 주므로 직접 선택할 수 있습니다.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor는 HTTP, HTTPS, 리버스 프록시, 제공업체의 기본 포트를 시도합니다. 자격 증명은 별도로 저장됩니다.",
  "Heads-up time": "사전 알림 시간",
  "Hide email address": "이메일 주소 숨기기",
  "Hide the code editors": "코드 편집기 숨기기",
  "Hides the episode name, which often gives the twist away on its own.":
    "에피소드 이름을 숨깁니다. 이름만으로 반전이 드러나는 경우가 많습니다.",
  "Hides the synopsis text under each unwatched episode.":
    "미시청 에피소드 아래의 줄거리 텍스트를 숨깁니다.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Ctrl 또는 Cmd를 누른 채 스크롤하면 Harbor 인터페이스 크기를 부드럽게 조절할 수 있습니다. 이 동작은 변경할 수 없습니다.",
  "Home team": "홈 팀",
  "How big the handle sits on the timeline while you scrub.":
    "탐색하는 동안 타임라인의 핸들 크기입니다.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "홈의 추천 작품 뒤에 깔리는 그라데이션의 어두운 정도입니다. 100%가 기본 스타일입니다.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "시작 시간보다 얼마나 앞서 Harbor가 알릴지 정합니다. 재생 목록 EPG를 30분마다 검사합니다.",
  "How heavy the stroke around each letter is.": "각 글자 외곽선의 두께입니다.",
  "How large every poster card is drawn across Home and search.":
    "홈과 검색에서 포스터 카드가 표시되는 크기입니다.",
  "How large subtitles are drawn on the video, at any window size.":
    "창 크기와 관계없이 동영상에 표시되는 자막의 크기입니다.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "포인터가 지나갈 때 포스터가 커졌다가 자리 잡는 데 걸리는 시간입니다.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Harbor가 일시 중지하고 묻기 전까지 연속으로 자동 재생할 에피소드 수입니다.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Harbor가 {name}에서 라이브러리 색인을 다시 읽는 빈도입니다. 수동은 지금 동기화를 누를 때만 새로고침합니다.",
  "How rounded the corners of every poster card are.": "모든 포스터 카드 모서리의 둥근 정도입니다.",
  "How solid the panel behind the text looks over the video.":
    "동영상 위 텍스트 뒤 패널의 불투명도입니다.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "버퍼된 부분이 막대의 나머지 부분에 비해 얼마나 두드러지는지 정합니다.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "각 상황에서 버튼이 어떻게 매핑되는지 보여 줍니다. Xbox 글리프가 먼저, PlayStation이 그다음에 표시됩니다. 레이아웃은 고정되어 변경할 수 없습니다.",
  "How the navigation icons behave.": "탐색 아이콘의 동작 방식입니다.",
  "How thick the timeline sits at the bottom of the player.":
    "플레이어 하단 타임라인의 두께입니다.",
  Hue: "색조",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "스트림이나 동영상 플레이어에 문제가 있으면 로그에 원인이 나와 있는 경우가 많습니다.",
  "Image address": "이미지 주소",
  "Import from a file": "파일에서 가져오기",
  "Import from a link": "링크에서 가져오기",
  "Import or export a .json pack": ".json 팩 가져오기 또는 내보내기",
  "Import pack (.json)": "팩 가져오기(.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "TV가 꺼져 있어도 애니메이션 에피소드와 시즌을 포함합니다.",
  "Include film releases from every source you turned on above.":
    "위에서 켠 모든 소스의 영화 개봉작을 포함합니다.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "시리즈 첫 방송과 새 에피소드를 포함합니다. 애니메이션은 별도로 집계됩니다.",
  Independence: "독립성",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "플레이어가 작은 플로팅 창으로 줄어들어도 자막을 계속 표시합니다. 끄면 그 창에서는 숨겨집니다.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd에서 2단계 인증을 요구했습니다. 6자리 코드를 입력한 후 다시 연결하세요.",
  "Licence texts": "라이선스 전문",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "이 앱에는 GPL 소프트웨어가 포함되어 있어 GNU GPL 버전 3 이상에 따라 보증 없이 배포됩니다. Harbor 자체 코드는 MIT 라이선스입니다.",
  "Source code for this version": "이 버전의 소스 코드",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "자막을 레터박스 바나 삽입된 로고 위로 올립니다.",
  "Live TV, {scope}, {minutes} min lead": "라이브 TV, {scope}, {minutes}분 전 알림",
  "Loaders, boats, and the bits between screens.": "로더, 보트, 화면 사이의 연출입니다.",
  "Look any of them up before you give, or find a cause of your own.":
    "기부하기 전에 하나씩 알아보거나, 직접 후원할 곳을 찾아보세요.",
  "Low end lifted, for weight on speakers that do not have it.":
    "저음을 높여, 저음이 부족한 스피커에서도 묵직하게 들리게 합니다.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "저음을 줄여 작은 스피커와 이웃에게 더 부드럽게 합니다.",
  "Manage this rule": "이 규칙 관리",
  "Match preview": "경기 프리뷰",
  "Match report": "경기 리포트",
  "Measure this connection": "이 연결 측정",
  Meetings: "대결",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "중음을 높여 대사가 음악과 효과음보다 앞에 들리게 합니다.",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "배지 이름",
  "Name or pattern": "이름 또는 패턴",
  "Narrow the list below by rule name or by the pattern text.":
    "규칙 이름이나 패턴 텍스트로 아래 목록을 좁힙니다.",
  "Navigation animations": "탐색 애니메이션",
  "Needs an API-Sports key. The free plan covers it.":
    "API-Sports 키가 필요합니다. 무료 플랜으로 사용할 수 있습니다.",
  "Next match": "다음 경기",
  "No fixtures on this day.": "이 날에는 경기가 없습니다.",
  "No fixtures scheduled": "예정된 경기가 없습니다",
  "No number": "번호 없음",
  "No playable media was found in that page's source.":
    "해당 페이지의 소스에서 재생 가능한 미디어를 찾을 수 없습니다.",
  "No prompt. The episode plays out and stops.":
    "프롬프트 없음. 에피소드가 끝까지 재생된 후 멈춥니다.",
  "No shaping. The track plays exactly as it was mixed.":
    "가공 없음. 트랙이 믹싱된 그대로 재생됩니다.",
  "No subtitle addons installed yet.": "설치된 자막 애드온이 아직 없습니다.",
  "No teams available for these competitions yet.": "이 대회에 사용할 수 있는 팀이 아직 없습니다.",
  "No teams match that search.": "검색과 일치하는 팀이 없습니다.",
  "None of the images in that pack could be loaded.": "해당 팩의 이미지를 불러올 수 없습니다.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "아직 없습니다. 자막 애드온을 설치하는 스트리밍 소스 화면이 열립니다.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "macOS에서는 아직 검증되지 않았습니다. Windows에서 안정적인 gpu-next 렌더러가 필요합니다.",
  "Nothing in this title to badge.": "이 작품에는 배지를 붙일 항목이 없습니다.",
  OTL: "OTL",
  "Off the row": "행에서 제외됨",
  "On the pad, hold {button} to stop.": "패드에서는 {button}을(를) 길게 눌러 중지합니다.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "카드만 넓어집니다. 텍스트 크기는 그대로이므로 카드가 클수록 아트워크는 커지고 화면에 표시되는 수는 줄어듭니다.",
  "Opens Stremio's donation page in your browser.": "브라우저에서 Stremio 기부 페이지를 엽니다.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Harbor를 대신해 Letterboxd를 읽는 커뮤니티 브리지인 stremboxd.com을 엽니다.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "CSS, JavaScript, HTML 오버레이용 편집기 세 개를 엽니다. 입력하는 대로 변경 사항이 적용됩니다.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "선택 사항. png, webp, svg를 지정하면 텍스트 배지 대신 이미지를 표시합니다.",
  P: "P",
  PCT: "PCT",
  PD: "PD",
  PTS: "PTS",
  "Page metadata": "페이지 메타데이터",
  "Page source": "페이지 소스",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "png, webp, svg 링크를 붙여 넣으세요. 스트림에 형식 칩이 표시되는 모든 곳에서 Harbor가 이 배지에 사용합니다.",
  "Paste from clipboard": "클립보드에서 붙여넣기",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "공개된 Letterboxd 리스트 주소를 붙여 넣으면 별도의 행으로 추가됩니다.",
  "Paste the page address": "페이지 주소 붙여넣기",
  "Pattern to match": "일치시킬 패턴",
  "Peek at a title on hover": "마우스를 올려 작품 미리 보기",
  "Pick a badges.json that is already saved on this computer.":
    "이 컴퓨터에 이미 저장된 badges.json을 선택합니다.",
  "Pick as many as you like. With none picked, every genre counts.":
    "원하는 만큼 선택하세요. 아무것도 선택하지 않으면 모든 장르가 포함됩니다.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "회선이 감당할 수 있는 상한을 선택하세요. 이보다 큰 대역폭이 필요한 스트림은 순위가 내려가, 실제로 재생할 수 없는 파일은 더 이상 제안되지 않습니다.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "팔로우하는 클럽을 선택하면 다음 경기와 마지막 결과가 여기에 고정됩니다.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "팔로우할 제작 국가를 선택하세요. 아무것도 선택하지 않으면 모든 국가가 포함됩니다.",
  "Pick the services you care about. With none picked, every service counts.":
    "관심 있는 서비스를 선택하세요. 아무것도 선택하지 않으면 모든 서비스가 포함됩니다.",
  "Pick which corner of the poster the bookmark sits in.":
    "북마크를 포스터의 어느 모서리에 표시할지 선택합니다.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Harbor가 먼저 찾을 언어와 그다음으로 사용할 언어를 선택합니다.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "이 규칙이 감시할 대상을 선택하세요. 아무도 선택하지 않으면 추적 중인 모든 사람이 포함됩니다.",
  Picked: "선택됨",
  "Pin this competition": "이 대회 고정",
  "Play opens the stream list so you pick the release yourself.":
    "재생을 누르면 스트림 목록이 열려 릴리스를 직접 선택할 수 있습니다.",
  "Play starts the best-ranked stream straight away.":
    "재생을 누르면 순위가 가장 높은 스트림이 바로 시작됩니다.",
  "Player config": "플레이어 설정",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Harbor에 호스팅된 팩 링크를 지정하거나, 직접 이미지를 업로드하거나, .zip을 가져옵니다. Harbor는 링크를 저장하므로 아트워크는 제작자에게 남아 있습니다.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "대상 탭에서 설정한 Discord 채널로 알림을 보냅니다.",
  "Prefer these sources": "이 소스 우선",
  "Previous match": "이전 경기",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "공개 모드는 사용자 이름만으로 계정을 읽습니다. 관심 목록, 좋아요한 영화, 이번 주 인기작, Top 250을 볼 수 있으며 비밀번호는 필요하지 않습니다.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Trakt 관심 목록의 모든 작품을 Harbor로 가져옵니다. 이미 저장된 항목은 그대로 둡니다.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Simkl에서 부분적으로 시청한 작품을 Simkl 로고와 함께 행으로 가져옵니다. Simkl 계정 연결이 필요합니다.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Trakt에서 부분적으로 시청한 작품을 Trakt 로고와 함께 행으로 가져옵니다. Trakt 계정 연결이 필요합니다.",
  "Puts a small bookmark on posters you have already saved.":
    "이미 저장한 포스터에 작은 북마크를 표시합니다.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Z 또는 X로 자막 싱크를 조정하는 동안 현재 오프셋을 화면에 표시하여 얼마나 이동했는지 볼 수 있습니다.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Letterboxd에 내 평점이 있는 영화의 포스터 모서리에 내가 준 평점을 표시합니다.",
  "Read the source, file an issue, or fork it and send a patch.":
    "소스를 읽고, 이슈를 등록하거나, 포크하여 패치를 보낼 수 있습니다.",
  "Reading your environment details…": "환경 정보를 읽는 중…",
  "Reading {host}...": "{host} 읽는 중...",
  "Recommended: sign in with Plex": "권장: Plex로 로그인",
  Red: "빨강",
  "Red cards": "레드 카드",
  "Refresh every": "새로고침 주기",
  "Refresh this library": "이 라이브러리 새로고침",
  "Relay update available": "릴레이 업데이트 있음",
  "Remove from your teams": "내 팀에서 제거",
  Renderer: "렌더러",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "mpv를 인라인으로 렌더링하여 재생이 Harbor 안에서 이루어집니다. 끄면 별도 창에서 엽니다.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "자막을 더 굵은 두께로 렌더링합니다. 끄면 글꼴의 기본 두께를 사용합니다.",
  "Reset size": "크기 초기화",
  "Resolved from {host}": "{host}에서 확인됨",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "포스터에 커서를 올려 두면 열지 않고도 평점, 줄거리, 빠른 작업을 미리 볼 수 있습니다. 기본적으로 꺼져 있습니다.",
  Role: "역할",
  "Rule is active": "규칙 활성화됨",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "규칙 세트는 자체 매칭이 포함된 배지 세트 전체를 제공합니다. 아트 교체는 Harbor 내장 배지의 이미지만 바꿉니다. badges.json 링크로 공유된 것도 여기서 가져올 수 있습니다.",
  "Run your own relay": "내 릴레이 운영",
  "Running version {version} of the Watch Together protocol.":
    "같이 보기 프로토콜 버전 {version}을(를) 실행 중입니다.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "버전 {version}을(를) 실행 중입니다. Harbor의 공개 릴레이는 자동으로 업데이트되므로 따로 할 일은 없습니다.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "버전 {version}을(를) 실행 중입니다. 최신 같이 보기 수정 사항을 받으려면 다시 배포하세요. 새 버전이 적용되면 앱 내 배너가 사라집니다.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Cloudflare에 짧은 다운로드 테스트를 실행하고 결과를 여기에 표시하므로 실제 회선에 맞는 상한을 고를 수 있습니다.",
  "SUBDL API key": "SUBDL API 키",
  "SUBDL returns nothing until a key is saved here.":
    "여기에 키를 저장하기 전까지 SUBDL은 아무것도 반환하지 않습니다.",
  "Saturation and brightness": "채도 및 밝기",
  "Save as SVG": "SVG로 저장",
  "Save the rule": "규칙 저장",
  "Search channels": "채널 검색",
  "Search rules": "규칙 검색",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "검색은 키 없이도 작동합니다. 키를 추가하면 Harbor가 자막을 오디오에 자동으로 맞출 수 있습니다.",
  "See which fixes are already in review before you start on one.":
    "작업을 시작하기 전에 이미 검토 중인 수정 사항을 확인하세요.",
  "Seek dot": "탐색 점",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Harbor 관심 목록의 모든 작품을 Trakt로 보냅니다. 다시 실행해도 안전하며, Trakt는 이미 있는 항목을 건너뜁니다.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "대상 탭에서 설정한 Telegram 봇으로 알림을 보냅니다.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "로그인 토큰을 받기 위해 Stremboxd로 한 번만 전송됩니다. Harbor는 보관하지 않습니다.",
  "Set as home team": "홈 팀으로 설정",
  "Shader files": "셰이더 파일",
  "Shadow strength": "그림자 강도",
  "Shots on target": "유효 슈팅",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Simkl 보고 싶은 목록에 있는 애니메이션 행을 표시합니다.",
  "Show a row of the anime you are part way through.": "시청 중인 애니메이션 행을 표시합니다.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Simkl 보고 싶은 목록에 있는 영화 행을 표시합니다.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Simkl 보고 싶은 목록에 있는 프로그램 행을 표시합니다.",
  "Show a row of the shows you are part way through.": "시청 중인 프로그램 행을 표시합니다.",
  "Show email address": "이메일 주소 표시",
  "Show the code editors": "코드 편집기 표시",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "버퍼링되었거나 미리 다운로드된 양을 더 연한 채우기로 표시합니다. 스트림이 완전히 캐시되면(녹색 점) 자동으로 숨겨집니다.",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "사이드바 아이콘은 마우스를 올리면 짧은 애니메이션을 재생합니다. 끄면 움직이지 않는 일반 아이콘으로 유지됩니다.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "로그인하여 라이브러리, 애드온, 시청 기록을 Stremio와 동기화하세요.",
  "Sign in with Full mode to use this catalog.":
    "이 카탈로그를 사용하려면 전체 모드로 로그인하세요.",
  "Sign out of Stremio": "Stremio에서 로그아웃",
  "Signed in": "로그인됨",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "{email}(으)로 로그인했습니다. 라이브러리, 애드온, 시청 기록이 Stremio와 동기화됩니다.",
  "Signed in. Enter your server address below.": "로그인했습니다. 아래에 서버 주소를 입력하세요.",
  Daily: "매일",
  Minutes: "분",
  Hours: "시간",
  Days: "일",
  Weeks: "주",
  "Refresh interval": "새로고침 간격",
  "Refresh unit": "새로고침 단위",
  "No collections on these servers.": "이 서버에는 컬렉션이 없습니다.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Letterboxd에 로그인하여 다이어리, 친구 활동, 평점을 사용할 수 있게 합니다.",
  "Simkl progress": "Simkl 진행 상황",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Simkl 행이 꺼져 있어 아래 행은 아직 홈에 표시되지 않습니다.",
  "Simple color mode": "간단한 색상 모드",
  "Space in use": "사용 중인 공간",
  Starter: "스타터",
  "Starting soon": "곧 시작",
  "Still watching check-in": "계속 시청 중인지 확인",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "이 기기에서 동기화를 중지합니다. 라이브러리는 Stremio 계정에 안전하게 남아 있습니다.",
  "Streaming catalogs need a TMDB key": "스트리밍 카탈로그에는 TMDB 키가 필요합니다",
  "Structured data": "구조화된 데이터",
  "Subsource API key": "Subsource API 키",
  "Subsource returns nothing until a key is saved here.":
    "여기에 키를 저장하기 전까지 Subsource는 아무것도 반환하지 않습니다.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "핸들을 스티커, 고양이 등 원하는 무엇으로든 바꿔 보세요.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "목록에 현재 표시된 모든 규칙을 전환합니다. 검색 중에는 일치하는 항목에만 적용됩니다.",
  "Switch relay": "릴레이 전환",
  T: "T",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "포스터, 아트워크, 평점은 TMDB, Fanart, TVDB, OMDb, RPDB에서 제공합니다. 무료 키를 직접 추가하면 아트워크가 더 빠르고 완전하게 로드됩니다.",
  "Test a stream title": "스트림 제목 테스트",
  "That pack could not be imported.": "해당 팩을 가져올 수 없습니다.",
  "That page answered {status} and sent nothing back.":
    "해당 페이지가 {status}을(를) 응답했으며 아무것도 보내지 않았습니다.",
  "That page answered {status}, so there was nothing to read.":
    "해당 페이지가 {status}을(를) 응답하여 읽을 내용이 없었습니다.",
  "That page sent back no readable content.":
    "해당 페이지가 읽을 수 있는 콘텐츠를 보내지 않았습니다.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "최후의 저항은 마지막 에피소드가 방송되어 행에서 사라지며, 새 에피소드가 나오면 다시 돌아옵니다.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "최후의 저항은 행에 남아 다음 에피소드까지의 카운트다운이 주황색으로 표시됩니다.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "다음 콘텐츠 버튼은 종료 {lead} 전에 나타납니다. 막대는 마지막 3분을 보여 줍니다.",
  "The account identifier Stremio uses for your library and addon collection.":
    "Stremio가 라이브러리와 애드온 컬렉션에 사용하는 계정 식별자입니다.",
  "The address of the streaming server, including its port.":
    "스트리밍 서버의 주소이며 포트를 포함합니다.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "막대는 {pct}퍼센트까지 늘어납니다. 표시 이후는 부스트입니다.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "abiyyu가 플레이어용으로 그린 크롬: 재생 컨트롤, 자막, 셰이더 등입니다.",
  "The color of the panel behind the text.": "텍스트 뒤 패널의 색상입니다.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "가장 어두운 단계가 한데 뭉개지는데, 이것이 실제 LCD의 동작 방식입니다.",
  "The fill color of the subtitle letters themselves.": "자막 글자 자체의 채우기 색상입니다.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "타임라인의 채워진 부분입니다. 기본값은 Harbor 강조 색상을 따릅니다.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Harbor와 함께 배포되는 모든 소프트웨어의 라이선스 전문입니다. 항목을 선택하면 사본을 저장할 수 있습니다.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "프로필 주소 letterboxd.com/your-name의 핸들입니다.",
  "The principal open source components Harbor is built from.":
    "Harbor를 구성하는 주요 오픈 소스 구성 요소입니다.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Harbor가 감시하는 릴리스입니다. 이 페이지의 나머지 항목이 범위를 좁힙니다.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "그림자는 제목과 버튼을 읽기 쉽게 유지해 줍니다. 너무 낮추면 텍스트가 아트워크와 겹쳐 보이기 시작합니다.",
  "The sidebar set. Click any one to save the SVG.":
    "사이드바 아이콘 세트입니다. 하나를 클릭하면 SVG를 저장합니다.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "재생 중 Z와 X로 자막 싱크를 조정할 때 나타나는 작은 화면 표시입니다. 자동 동기화는 동기화 탭에 있습니다.",
  "The stroke or halo drawn behind the letters.": "글자 뒤에 그려지는 외곽선 또는 후광입니다.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Harbor가 배지에 표시하는 텍스트입니다(예: REMUX).",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "이 글꼴은 스타일 적용(ASS) 자막에서 사용할 수 없습니다. TTF 또는 OTF 파일로 다시 가져오세요.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "자막에 사용할 서체입니다. 맞는 것이 없으면 TTF, OTF, WOFF 파일을 직접 추가하세요.",
  "The volume bar stops at 100 percent. No boost is available.":
    "볼륨 막대는 100퍼센트에서 멈춥니다. 부스트는 사용할 수 없습니다.",
  "Then notify": "그다음 알림",
  "These organisations provide their services to Harbor at no cost.":
    "이 기관들은 Harbor에 서비스를 무료로 제공합니다.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "이 행들은 켜져 있지만 홈 페이지에서 숨겨져 있습니다. 표시를 선택하면 다시 나타납니다.",
  "This badge is hidden everywhere streams show format chips.":
    "이 배지는 스트림에 형식 칩이 표시되는 모든 곳에서 숨겨집니다.",
  "This badge uses art you picked instead of Harbor's default.":
    "이 배지는 Harbor 기본값 대신 직접 고른 아트를 사용합니다.",
  "This cannot be undone. You would need to deploy a new relay.":
    "이 작업은 되돌릴 수 없습니다. 새 릴레이를 배포해야 합니다.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "이 항목이 라이브러리에서 삭제됩니다. 다시 재생하면 다시 추가됩니다.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "단색 채우기 대신 나만의 아트워크를 타임라인에 타일처럼 깝니다.",
  "Titles you are part-way through in your local downloads, even offline.":
    "오프라인에서도 로컬 다운로드에서 부분적으로 시청한 작품입니다.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Trakt 진행 상황",
  Trigger: "트리거",
  "Turn on AniList comments first.": "먼저 AniList 댓글을 켜세요.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "규칙은 유지하되 당분간 아무것도 보내지 않으려면 끄세요.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "켜면 Harbor가 별표를 표시한 라이브 TV 채널만 감시합니다. 끄면 재생 목록의 모든 채널이 대상입니다.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "켜면 홈 페이지에 Letterboxd 카탈로그가 추가되고 모든 영화 페이지에 Letterboxd 패널이 표시됩니다.",
  "Type any release name here to see what Harbor would badge it with.":
    "여기에 릴리스 이름을 입력하면 Harbor가 어떤 배지를 붙일지 확인할 수 있습니다.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Simkl 진행 상황은 이 계정의 모든 프로필에서 공유되므로, 이어 보기를 프로필별로 비공개로 유지하는 동안은 사용할 수 없습니다.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Trakt 진행 상황은 이 계정의 모든 프로필에서 공유되므로, 이어 보기를 프로필별로 비공개로 유지하는 동안은 사용할 수 없습니다.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "이어 보기를 프로필별로 비공개로 유지하는 동안은 사용할 수 없습니다.",
  "Unpin this competition": "이 대회 고정 해제",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "소스가 지원하면 최대 3840 × 2160입니다. 시작하는 데 조금 더 걸립니다.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "업로드한 파일은 이 컴퓨터에 남습니다. 파일은 250 KB 미만으로 유지하세요.",
  "Use for this fixture": "이 경기에 사용",
  "Using these": "사용 중",
  "Video element": "비디오 요소",
  "Warming up…": "준비 중…",
  "What the sidebar icons do when you land on them.":
    "사이드바 아이콘에 포커스가 갔을 때의 동작입니다.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "목록에 표시되는 이 규칙의 이름입니다. 비워 두면 Harbor가 트리거를 따라 이름을 붙입니다.",
  "Where Play looks first": "재생이 가장 먼저 찾는 곳",
  "Where a subtitle line sits across the width of the video.":
    "동영상 너비에서 자막 줄이 놓이는 위치입니다.",
  "Where badges come from": "배지 출처",
  "Yellow cards": "옐로 카드",
  "You have not added any favourites yet": "아직 추가한 즐겨찾기가 없습니다",
  "Your AniList account": "내 AniList 계정",
  "Your Trakt account": "내 Trakt 계정",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "내 Harbor 계정의 진행 상황입니다. 거의 모든 사용자에게 기본 소스입니다.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "환경설정, 레이아웃 상태, 작은 조회용 캐시입니다. 캐시를 지우면 줄어듭니다.",
  at: "@",
  icons: "아이콘",
  "in 4d 6h": "4일 6시간 후",
  "in {d}d": "{d}일 후",
  "in {d}d {h}h": "{d}일 {h}시간 후",
  "in {h}h": "{h}시간 후",
  "in {h}h {m}m": "{h}시간 {m}분 후",
  "in {m}m": "{m}분 후",
  "in {n}m": "{n}분 후",
  "in {n}s": "{n}초 후",
  "nowhere yet": "아직 보낼 곳 없음",
  "{count} installed. Their results are merged in with everything else.":
    "{count}개 설치됨. 해당 결과는 나머지 모든 결과와 합쳐집니다.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{n}개 중 {m}개 켜짐",
  "{n} badges use art you picked instead of Harbor's default.":
    "배지 {n}개가 Harbor 기본값 대신 직접 고른 아트를 사용합니다.",
  "{n} badges, by {name}": "배지 {n}개, 제작자: {name}",
  "{n} films.": "영화 {n}편.",
  "{n} followed": "{n}개 팔로우 중",
  "{n} found": "{n}개 찾음",
  "{n} images in that pack could not be loaded.": "해당 팩의 이미지 {n}개를 불러올 수 없습니다.",
  "{n} seconds": "{n}초",
  "{n}x card width": "카드 너비의 {n}배",
  "{trigger}. Sends to {channels}.": "{trigger}. {channels}(으)로 전송합니다.",
  "Player controls in Big Picture": "빅 픽처의 플레이어 컨트롤",
  Desktop: "데스크톱",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "시청하는 동안, 일시 중지 중에도 백그라운드에서 토렌트 전체를 Harbor의 스트림 캐시로 다운로드하여 용량이 큰 리믹스도 미리 불러옵니다. P2P 전용: debrid 및 기타 HTTPS 스트림은 메모리에 유지되며 디스크에 기록되지 않습니다. 디스크와 대역폭을 더 사용하며, 전환하거나 닫으면 삭제됩니다.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "이 컴퓨터의 메모리를 기준으로 캐시 크기를 정합니다. RAM의 약 1/16이며 256 MB에서 1 GB 사이이고, 앞쪽 75%와 뒤쪽 25%로 나눕니다. 대부분의 연결에 권장됩니다.",
  "Maximum memory used for buffered video, ahead and behind.":
    "앞뒤로 버퍼링된 동영상에 사용되는 최대 메모리입니다.",
  "Capped to {size} to protect memory.": "메모리 보호를 위해 {size}(으)로 제한되었습니다.",
  "Sign out of Nuvio": "Nuvio에서 로그아웃",
  "Sign in to Nuvio": "Nuvio에 로그인",
  "Sign in to Nuvio to open your profile.": "프로필을 열려면 Nuvio에 로그인하세요.",
  "Paused on PublicMetaDB": "PublicMetaDB에서 일시 중지됨",
  "Airing soon": "곧 방영",
  "in {days}d {hours}h": "{days}일 {hours}시간 후",
  "in {hours}h {minutes}m": "{hours}시간 {minutes}분 후",
  "in {minutes}m": "{minutes}분 후",
  "Browse by Country": "국가별 둘러보기",
  "The canon": "명작선",
  "Layout Style": "레이아웃 스타일",
  "In {n} days": "{n}일 후",
  "In {d}d {h}h {m}m": "{d}일 {h}시간 {m}분 후",
  "In {h}h {m}m": "{h}시간 {m}분 후",
  "In {n} min": "{n}분 후",
  "My Groups": "내 그룹",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "브라우저에서 Harbor를 승인한 후 여기로 돌아오세요. Harbor가 자동으로 열리지 않으면 확인 페이지의 Harbor 열기를 사용하거나 아래에 코드를 붙여 넣으세요.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "브라우저에서 대기 중...",
  "Sign in with Nuvio": "Nuvio로 로그인",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "브라우저에서 nuvio.tv/link를 엽니다. 코드를 입력하거나 온라인에서 승인하세요.",
  "Show chapter marks on seekbar": "탐색 막대에 챕터 표시",
  "Remove profile PIN": "프로필 PIN 삭제",
  "Confirm your current PIN to remove protection.": "보호를 해제하려면 현재 PIN을 확인하세요.",
  "Enter PIN to delete": "삭제하려면 PIN 입력",
  "Nuvio account": "Nuvio 계정",
  "Use primary addons": "기본 프로필의 애드온 사용",
  "Inherit installed addons and providers configured by the primary profile.":
    "기본 프로필에 설정된 설치된 애드온과 제공업체를 그대로 사용합니다.",
  "Use separate addons": "별도의 애드온 사용",
  "Install and configure independent addons and providers for this profile.":
    "이 프로필에 독립적인 애드온과 제공업체를 설치하고 설정합니다.",
  "Pick a 4-digit PIN to lock this profile.": "이 프로필을 잠글 4자리 PIN을 선택하세요.",
  "Enter the 4-digit PIN to edit this profile.": "이 프로필을 편집하려면 4자리 PIN을 입력하세요.",
  "Set up Live TV to watch these events.": "이 이벤트를 시청하려면 라이브 TV를 설정하세요.",
  "mpv could not start": "mpv를 시작할 수 없습니다",
  "Playing in your mpv": "내 mpv에서 재생 중",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "재생하는 동안 Harbor가 진행 상황을 동기화합니다. 여기로 돌아오려면 mpv를 닫으세요.",
  "Bringing your Nuvio library?": "Nuvio 라이브러리를 가져오시나요?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Nuvio를 연결하여 프로필, 관심 목록, 애드온을 동기화하세요.",
  "Open Nuvio settings": "Nuvio 설정 열기",
  "Backdrop mosaic": "배경 모자이크",
  "Backdrop zoom": "배경 확대",
  "Snapshot {date}": "스냅샷 {date}",
  "Inducted {year}": "{year}년 헌액",
  Credits: "크레딧",
  "Essay by {name}": "{name}의 에세이",
  "Essay from the Library": "라이브러리의 에세이",
  "Showing {shown} of {total} from the last snapshot.":
    "마지막 스냅샷에서 {total}개 중 {shown}개를 표시하고 있습니다.",
  "Spine {n}": "스파인 {n}",
  "Film Registry": "필름 레지스트리",
  "One other screen version": "다른 영상화 작품 1편",
  "{n} other screen versions": "다른 영상화 작품 {n}편",
  Television: "텔레비전",
  Private: "비공개",
  "Remove {title} from {list} on PMDB": "PMDB의 {list}에서 {title} 제거",
  "Add {title} to {list} on PMDB": "PMDB의 {list}에 {title} 추가",
  "In PMDB": "PMDB에 있음",
  "Add to PMDB": "PMDB에 추가",
  "No Season": "시즌 없음",
  "One episode · Apple Podcasts": "1개 에피소드 · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n}개 에피소드 · Apple Podcasts",
  "Based on": "원작",
  Soundtrack: "사운드트랙",
  "Discussed on": "논의된 곳",
  "Cinema release": "극장 개봉",
  "Digital release": "디지털 개봉",
  "Remove from {list} on PMDB": "PMDB의 {list}에서 제거",
  "Add to {list} on PMDB": "PMDB의 {list}에 추가",
  ShotOnWhat: "ShotOnWhat",
  Digital: "디지털",
  "Shot on": "촬영 장비",
  Camera: "카메라",
  Cameras: "카메라",
  Lens: "렌즈",
  Lenses: "렌즈",
  "Film stock": "필름",
  Finish: "마감",
  "Shares crew with 1 other film": "다른 영화 1편과 제작진이 겹침",
  "Shares crew with {n} other films": "다른 영화 {n}편과 제작진이 겹침",
  "Shares crew with": "제작진이 겹치는 작품",
  "Three or more of the same crew": "같은 제작진 3명 이상",
  "Same source": "같은 소스",
  "Shares {n} crew": "제작진 {n}명 겹침",
  "Synced to Nuvio Cloud": "Nuvio 클라우드에 동기화됨",
  Setting: "배경",
  Period: "시대",
  "The series that carried {name} beyond its own borders": "{name}의 경계를 넘어 알려진 시리즈",
  "The films that carried {name} beyond its own borders": "{name}의 경계를 넘어 알려진 영화",
  "1 title from {name}": "{name}의 작품 1편",
  "{n} titles from {name}": "{name}의 작품 {n}편",
  "The country's biggest names, ranked across their whole careers":
    "전체 커리어를 기준으로 순위를 매긴 해당 국가의 대표 인물",
  "The directors from {name}, ranked across their whole careers":
    "전체 커리어를 기준으로 순위를 매긴 {name} 출신 감독",
  "Top ten films of {year}": "{year}년 영화 톱 10",
  "Classic layout": "클래식 레이아웃",
  "Grid layout": "그리드 레이아웃",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Nuvio 계정에 로그인하여 이어 보기와 시청 기록을 동기화하세요.",
  "Back to My Groups": "내 그룹으로 돌아가기",
  "Edit group": "그룹 편집",
  "Add to Home": "홈에 추가",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "이 그룹을 삭제할까요? MDBList와 Trakt의 원본 리스트는 변경되지 않습니다.",
  "Enter an MDBList or Trakt list URL.": "MDBList 또는 Trakt 리스트 URL을 입력하세요.",
  "This list is already in this group.": "이 리스트는 이미 이 그룹에 있습니다.",
  "MDBList or Trakt list URL": "MDBList 또는 Trakt 리스트 URL",
  "Add an MDBList or Trakt list to start filling this group.":
    "MDBList 또는 Trakt 리스트를 추가하여 이 그룹을 채워 보세요.",
  "Edit list": "리스트 편집",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "10 MB 미만의 PNG, JPEG, WebP 이미지를 선택하세요.",
  "Could not read this image.": "이 이미지를 읽을 수 없습니다.",
  "This image is too large. Choose a smaller image.":
    "이미지가 너무 큽니다. 더 작은 이미지를 선택하세요.",
  "New group": "새 그룹",
  "Use an HTTPS image URL or upload an image.":
    "HTTPS 이미지 URL을 사용하거나 이미지를 업로드하세요.",
  "Group name": "그룹 이름",
  "Group artwork": "그룹 아트워크",
  "Group artwork preview": "그룹 아트워크 미리보기",
  "Leave the image empty to use the Harbor logo.": "이미지를 비워 두면 Harbor 로고가 사용됩니다.",
  "Could not load this list.": "이 리스트를 불러올 수 없습니다.",
  "Back to group": "그룹으로 돌아가기",
  "This list is empty.": "이 리스트는 비어 있습니다.",
  "Added 1 new title from your folders": "폴더에서 새 작품 1편을 추가했습니다",
  "Added {n} new titles from your folders": "폴더에서 새 작품 {n}편을 추가했습니다",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "그룹을 만들고 아트워크를 선택한 뒤, 그 안에서 MDBList와 Trakt 리스트를 정리하세요.",
  "{n} lists": "리스트 {n}개",
  "Unavailable list": "사용할 수 없는 리스트",
  "PublicMetaDB list": "PublicMetaDB 리스트",
  "Default list": "기본 리스트",
  "Set as default": "기본값으로 설정",
  "Refresh PublicMetaDB lists": "PublicMetaDB 리스트 새로고침",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "기본 PublicMetaDB 리스트를 사용할 수 없습니다. 리스트를 선택하여 기본값으로 설정하세요.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    '"PMDB에 추가"는 기본 리스트에 저장됩니다. 다른 리스트를 둘러봐도 바뀌지 않습니다.',
  'Your first "Add to PMDB" will create a private watchlist.':
    '처음 "PMDB에 추가"를 누르면 비공개 관심 목록이 만들어집니다.',
  "This PublicMetaDB list is empty.": "이 PublicMetaDB 리스트는 비어 있습니다.",
  "{n} in your Nuvio library": "Nuvio 라이브러리에 {n}개",
  "Release to place": "놓아서 배치",
  "Born today": "오늘 태어남",
  "Seen all {total} films": "영화 {total}편을 모두 봄",
  "Seen {n} of {total} films": "영화 {total}편 중 {n}편을 봄",
  Editing: "편집",
  "Production Design": "미술",
  "Costume Design": "의상",
  "Searching streams": "스트림 검색 중",
  "Sources unavailable": "소스를 사용할 수 없음",
  "The service refused the request, so there was nothing for the plugin to return.":
    "서비스가 요청을 거부하여 플러그인이 반환할 내용이 없었습니다.",
  "No synopsis yet.": "아직 줄거리가 없습니다.",
  "Return to playback": "재생으로 돌아가기",
  "You just finished": "방금 시청을 마쳤습니다",
  "Closing in {n}s": "{n}초 후 닫힘",
  "Arrange the plugin tab": "플러그인 탭 정렬",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "모든 플러그인 페이지를 정렬합니다. 단일 플러그인은 보고한 행을 그대로 표시합니다.",
  "No plugin has any rows to arrange.": "정렬할 행이 있는 플러그인이 없습니다.",
  "All plugins": "모든 플러그인",
  "Filter plugins...": "플러그인 필터링...",
  "Results for {q}": "{q} 검색 결과",
  "Search the plugins for a title": "플러그인에서 작품 검색",
  "No plugin has anything for that title.": "해당 작품에 대한 항목이 있는 플러그인이 없습니다.",
  "Every row is hidden. Use Arrange to bring one back.":
    "모든 행이 숨겨져 있습니다. 정렬을 사용하여 다시 표시하세요.",
  "No plugin catalogs yet": "플러그인 카탈로그가 아직 없습니다",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "자체 행을 제공하는 플러그인을 설치하면 포스터 레일로 여기에 표시됩니다.",
  "Manage plugins": "플러그인 관리",
  Anyone: "누구나",
  Selected: "선택됨",
  "Account Provider": "계정 제공업체",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "활성 ID, 프로필, 시청 진행 상황, 애드온을 제공할 스트리밍 서비스를 선택합니다.",
  "Connected as {email}": "{email}(으)로 연결됨",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Stremio의 클라우드 백엔드를 사용합니다. 라이브러리, 설치된 스트리밍 애드온, 공식 시청 기록이 Stremio 계정과 동기화됩니다.",
  "Single cloud account": "단일 클라우드 계정",
  "Stremio Addon Protocol": "Stremio 애드온 프로토콜",
  "Harbor local profiles": "Harbor 로컬 프로필",
  "Connect Stremio": "Stremio 연결",
  "Select Stremio": "Stremio 선택",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Nuvio의 클라우드 백엔드를 사용합니다. 최대 6개의 클라우드 프로필, 서버 측 PIN 잠금, 프로필별 이어 보기, 상속되는 기본 애드온을 동기화합니다.",
  "6 cloud profiles": "클라우드 프로필 6개",
  "Cloud PIN protection": "클라우드 PIN 보호",
  "Isolated continue watching": "분리된 이어 보기",
  "Connect Nuvio": "Nuvio 연결",
  "Select Nuvio": "Nuvio 선택",
  "How Account Provider works:": "계정 제공업체의 작동 방식:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "제공업체를 선택하면 프로필, 시청 기록, 애드온이 해당 제공업체의 환경으로 이동합니다. 두 계정 모두 인증된 상태로 유지되므로 데이터 손실 없이 언제든 전환할 수 있습니다.",
  "Profile name is synced directly with your Nuvio account.":
    "프로필 이름이 Nuvio 계정과 직접 동기화됩니다.",
  "Reset to Nuvio avatar": "Nuvio 아바타로 초기화",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "nuvio.tv/link에서 로그인하거나 연결하여 프로필, 관심 목록, 애드온을 동기화하세요.",
  "Connected to Nuvio": "Nuvio에 연결됨",
  "Nuvio Account ID": "Nuvio 계정 ID",
  "Unique identifier for your Nuvio cloud account.": "Nuvio 클라우드 계정의 고유 식별자입니다.",
  "Stops syncing with your Nuvio account on this device.":
    "이 기기에서 Nuvio 계정과의 동기화를 중지합니다.",
  "Sync with Nuvio Profile": "Nuvio 프로필과 동기화",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "이 Harbor 프로필({name})을 특정 Nuvio 클라우드 프로필 슬롯에 연결합니다. 시청 진행 상황과 이어 보기는 이 프로필에만 분리되어 유지됩니다.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio는 분리된 이어 보기, 동기화된 애드온, PIN 잠금을 지원하는 클라우드 프로필을 최대 6개까지 지원합니다.",
  "Connect Nuvio account": "Nuvio 계정 연결",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "전환할 프로필을 선택하세요. 내 프로필의 세부 정보와 설정은 편집할 수 있습니다.",
  "Sync profiles now": "지금 프로필 동기화",
  "Syncing...": "동기화 중...",
  "Nuvio collection": "Nuvio 컬렉션",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "먼저 Nuvio 계정을 연결하세요. 설치된 애드온이 거기에서 동기화됩니다.",
  "Pulled from your Nuvio account.": "Nuvio 계정에서 가져왔습니다.",
  "Addon collection mode": "애드온 컬렉션 모드",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Nuvio가 자체 분리된 애드온으로 작동할지, Stremio 라이브러리와 합칠지 선택합니다.",
  "Maintain separate addons": "애드온 분리 유지",
  Isolated: "분리됨",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Nuvio용 독립 애드온 목록을 유지합니다. Stremio 애드온은 별도로 유지되며 Nuvio 페이지나 재생 스트림 소스에 섞이지 않습니다.",
  "Display combined addons": "통합 애드온 표시",
  "With tags": "태그 포함",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "라이브러리에서 Nuvio와 Stremio 애드온을 함께 표시하며, 애드온 관리자와 스트리밍 소스에 [Nuvio] 및 [Stremio] 출처 태그를 붙입니다.",
  "Privileges for secondary profiles": "보조 프로필 권한",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "기본적으로 보조 프로필은 자신의 프로필과 환경설정만 사용자 지정할 수 있습니다. 아래의 관리 작업을 수행할 권한을 보조 프로필에 부여할 수 있습니다.",
  "Allow adding new profiles": "새 프로필 추가 허용",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "보조 프로필의 설정과 시청자 선택 화면에 '+ 프로필 추가' 버튼을 표시합니다.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "이 파일은 OneDrive에 있습니다. '파일 온디맨드'가 켜져 있으면 다운로드되기 전까지는 클라우드 자리 표시자입니다. Finder에서 Control 키를 누른 채 클릭하여 선택하세요",
  "Allow configuring the profile prompt": "프로필 프롬프트 설정 허용",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Harbor가 누가 시청하는지 묻는 시점과 프로필 사운드 재생 여부를 보조 프로필이 변경할 수 있게 합니다.",
  "Allow switching account provider": "계정 제공업체 전환 허용",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "보조 프로필이 계정 제공업체 탭에 접근하여 Stremio 모드와 Nuvio 모드를 전환할 수 있게 합니다.",
  "Allow managing Harbor account": "Harbor 계정 관리 허용",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "보조 프로필이 Harbor 계정 탭에 접근하여 동기화 상태를 확인하고 클라우드 자격 증명을 관리할 수 있게 합니다.",
  "Allow managing Stremio & Nuvio account": "Stremio 및 Nuvio 계정 관리 허용",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "보조 프로필이 Stremio 또는 Nuvio 계정 탭에 접근하여 자격 증명, 프로필 매핑, 설치 링크, 동기화된 애드온을 볼 수 있게 합니다.",
  "Allow signing out of Stremio & Nuvio from menu": "메뉴에서 Stremio 및 Nuvio 로그아웃 허용",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "보조 프로필이 오른쪽 위 프로필 드롭다운에서 루트 Stremio 또는 Nuvio 계정의 연결을 해제하거나 로그아웃할 수 있게 합니다.",
  "Account provider": "계정 제공업체",
  "Accessible for primary profile": "기본 프로필에서 접근 가능",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "계정 제공업체 설정에서 Stremio와 Nuvio 간 전환을 할 수 있습니다. 이 작업은 기본 프로필로 제한됩니다.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Harbor 마스터 클라우드 계정 관리는 기본 프로필로 제한됩니다.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Nuvio 계정 자격 증명, 프로필 슬롯 매핑, 클라우드 애드온은 기본 프로필로 제한됩니다.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Stremio 계정 자격 증명, 설치 링크, 동기화된 애드온은 기본 프로필로 제한됩니다.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "관리용 계정 설정에 접근하려면 기본 프로필로 전환하거나, 기본 프로필에서 설정 > 프로필 > 보조 프로필 권한에서 권한을 켜도록 하세요.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Nuvio 계정을 연결하여 시청 진행 상황, 프로필 슬롯, 애드온을 동기화하세요.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor가 Nuvio 프로필에 설정된 애드온을 가져옵니다.",
  "Smoothed frame rate": "보간된 프레임 속도",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "2배가 가장 깔끔합니다. 24fps 영화는 정확히 48이 되어 모든 프레임이 균등하게 배치됩니다. 60 고정은 24로 나누어떨어지지 않아 깜빡임이나 화면 찢김의 흔한 원인이 됩니다.",
  "Turn on SVP above to choose the frame rate.": "프레임 속도를 선택하려면 위에서 SVP를 켜세요.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "디스플레이에 맞춤",
  "Autoplay trailer resolution": "예고편 자동 재생 해상도",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "홈과 상세 페이지에서 자동으로 재생되는 예고편의 해상도입니다. 해상도가 높을수록 시작하는 데 더 오래 걸릴 수 있습니다.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "카드, 선택기, Discord 프레즌스에 표시되는 애니메이션 작품의 선호 언어입니다.",
  "Nuvio library": "Nuvio 라이브러리",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "내 Nuvio 계정의 진행 상황입니다. 거의 모든 사용자에게 기본 소스입니다.",
  "PublicMetaDB progress": "PublicMetaDB 진행 상황",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "PublicMetaDB에서 부분적으로 시청한 작품을 PublicMetaDB 로고와 함께 행으로 가져옵니다. PublicMetaDB 계정 연결이 필요합니다.",
  "Keep folders up to date": "폴더를 최신 상태로 유지",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "라이브러리를 열 때 이미 라이브러리에 있는 폴더를 확인하고 새로 발견된 항목을 추가합니다. 이미 있는 작품은 그대로 두며, 식별로 수정한 항목도 포함됩니다.",
  "mpv window": "mpv 창",
  "External player": "외부 플레이어",
  "Play in my own mpv": "내 mpv로 재생",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "설치된 mpv에서 사용자의 mpv.conf, 스크립트, 단축키로 동영상을 엽니다. Harbor가 이를 따라가며 진행 상황을 저장하고 에피소드를 시청함으로 표시합니다.",
  "mpv location": "mpv 위치",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "열 mpv 프로그램입니다. 비워 두면 PATH의 mpv를 사용합니다.",
  "mpv options": "mpv 옵션",
  "Extra command line options passed to mpv. Optional.":
    "mpv에 전달할 추가 명령줄 옵션입니다. 선택 사항입니다.",
  "Picture in picture": "화면 속 화면",
  "Picture in picture style": "화면 속 화면 스타일",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "크기 조절은 Harbor 창 자체를 줄이므로 앱도 함께 작아집니다. 분리는 동영상을 별도의 플로팅 창으로 옮기고 Harbor를 돌려주므로 재생하면서 계속 둘러볼 수 있습니다.",
  Resize: "크기 조절",
  Detached: "분리",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor가 Android 확장 프로그램에 필요한 런타임을 시작할 수 없습니다. Harbor를 다시 설치하거나 Java 17 이상을 설치한 후 다시 시도하세요.",
  "Plugins are disabled for this installation.": "이 설치에서는 플러그인이 비활성화되어 있습니다.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "플러그인 저장소가 아닌 것 같습니다. Harbor는 자체 플러그인 매니페스트, 제공업체 스크립트 매니페스트, Android 확장 프로그램 저장소를 읽습니다.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "웹 주소가 아니라 앱 링크입니다. 브라우저에서 저장소를 열고 해당 JSON 파일의 https 링크를 붙여 넣으세요.",
  "This kind of extension can only be installed in the desktop app.":
    "이 종류의 확장 프로그램은 데스크톱 앱에서만 설치할 수 있습니다.",
  "Could not install: {error}": "설치할 수 없음: {error}",
  "Stopped after {n} failures.": "{n}번 실패 후 중지되었습니다.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "플러그인은 Harbor가 알지 못하는 사이트에서 스트림을 찾습니다. 여기 있는 모든 것은 사용자가 선택한 저장소에서 직접 설치한 것입니다.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "아무것도 제거하지 않고 모든 플러그인을 한 번에 일시 중지하거나 다시 시작합니다. 아래 스위치로 어디서 호출할지 정합니다.",
  "Use plugins outside the Plugins page": "플러그인 페이지 밖에서도 플러그인 사용",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "자체 행을 만드는 Android 확장 프로그램을 홈, 둘러보기, 카탈로그, 검색, 재생 버튼에서도 호출할 수 있게 합니다. 자체 행이 없는 플러그인은 다른 곳에서 찾을 수 없으므로 어느 쪽이든 호출됩니다.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "자동 다운로드와 다음 에피소드 미리 가져오기에서도 플러그인을 호출합니다. 끄면 백그라운드 작업에서 플러그인이 제외됩니다.",
  "Show languages on plugin posters": "플러그인 포스터에 언어 표시",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "일부 플러그인은 목록 이름에 포함된 모든 것을 나열하므로 언어가 제목에 들어 있습니다. Harbor가 이를 다시 읽어 포스터에 배지를 붙입니다. 플러그인이 제공하는 경우에만 표시됩니다.",
  "Show quality on plugin posters": "플러그인 포스터에 화질 표시",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "플러그인 목록에 명시된 해상도를 높은 순으로 배지로 표시하고 나머지는 개수로 표시합니다. 플러그인이 제공하는 경우에만 표시됩니다.",
  "Refresh all": "모두 새로고침",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Harbor가 중단한 모든 플러그인을 실행합니다. 응답하는 것은 다시 켜지고 나머지는 일시 중지된 상태로 유지됩니다.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "신뢰하는 저장소의 매니페스트 링크를 붙여 넣으세요. Harbor는 자체 플러그인 저장소, 제공업체 스크립트 저장소, Android 확장 프로그램 저장소를 있는 그대로 읽으며, 사용자가 선택하기 전에는 아무것도 설치하지 않습니다.",
  "Reopen playing broadcasts after changing this setting.":
    "이 설정을 변경한 후 재생 중인 방송을 다시 여세요.",
  "Please enter your PublicMetaDB API key": "PublicMetaDB API 키를 입력하세요",
  "Invalid API key or unable to reach PublicMetaDB":
    "API 키가 잘못되었거나 PublicMetaDB에 연결할 수 없습니다",
  "Connection failed. Check your network or API key":
    "연결에 실패했습니다. 네트워크 또는 API 키를 확인하세요",
  "Connection verified": "연결 확인됨",
  "Connection failed": "연결 실패",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "시청 기록을 추적하고 재생 이어보기 지점을 PublicMetaDB와 동기화합니다. 연결하려면 PublicMetaDB 프로필 설정에서 API 키를 생성하세요.",
  "Username (optional)": "사용자 이름(선택 사항)",
  "e.g. username": "예: username",
  "API Key": "API 키",
  "Hide key": "키 숨기기",
  "Show key": "키 표시",
  "Connect PublicMetaDB": "PublicMetaDB 연결",
  "Get an API key": "API 키 받기",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor가 재생 진행 상황을 스크로블하고 시청 기록을 PublicMetaDB와 동기화합니다.",
  "Tracking & Scrobble": "추적 및 스크로블",
  "Scrobble playback progress": "재생 진행 상황 스크로블",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "시청하는 동안 이어보기 지점을 자동으로 저장하고 완료된 항목을 PublicMetaDB에 표시합니다.",
  "Show in Continue Watching": "이어 보기에 표시",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Harbor 홈의 이어 보기 레일에 PublicMetaDB 이어보기 지점을 포함합니다.",
  "Account & Connection": "계정 및 연결",
  "PublicMetaDB username": "PublicMetaDB 사용자 이름",
  "Profile linked to publicmetadb.com/u/{username}":
    "프로필이 publicmetadb.com/u/{username}에 연결됨",
  "Set your username to link directly to your public profile.":
    "사용자 이름을 설정하면 공개 프로필에 바로 연결할 수 있습니다.",
  "Set username": "사용자 이름 설정",
  "Verify connection": "연결 확인",
  "Test that your stored API key is still valid and reachable.":
    "저장된 API 키가 아직 유효하고 접속 가능한지 테스트합니다.",
  "Testing...": "테스트 중...",
  "Test Connection": "연결 테스트",
  "Disconnect PublicMetaDB?": "PublicMetaDB 연결을 해제할까요?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "이 프로필에서 PublicMetaDB와의 재생 스크로블 및 이어보기 지점 동기화가 중지됩니다.",
  "Choose trailer playback quality.": "예고편 재생 화질을 선택합니다.",
  Seconds: "초",
  sec: "초",
  "More like this at the end": "마지막에 비슷한 작품 추천",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "영화, 시리즈 최종화, 애니메이션 영화가 끝나면 추천을 표시합니다. 끝나는 시점에는 카드가 화면을 채우고, 끝나기 전에는 영화가 모서리로 줄어들어 그 뒤에서 계속 재생됩니다.",
  "Custom lead time": "사용자 지정 사전 알림 시간",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "최대 30분까지 정확한 시간을 입력하세요. 분만 입력하면 초는 00초, 초만 입력하면 분은 0분으로 계산합니다.",
  Countdown: "카운트다운",
  "Act automatically if nothing is chosen before time runs out.":
    "시간이 다 될 때까지 아무것도 선택하지 않으면 자동으로 실행합니다.",
  "Countdown length": "카운트다운 길이",
  "How long Harbor waits before acting on the countdown.":
    "카운트다운 후 Harbor가 실행하기까지 기다리는 시간입니다.",
  "{n}s": "{n}초",
  "When the countdown ends": "카운트다운이 끝나면",
  "Close the player, or start whichever recommendation is focused.":
    "플레이어를 닫거나 포커스된 추천 작품을 시작합니다.",
  "Play focused": "포커스된 항목 재생",
  "Episode and season metadata": "에피소드 및 시즌 메타데이터",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "캐시된 에피소드 목록, 시즌 세부 정보, 아트워크 참조입니다. 둘러보는 동안 다시 생성됩니다.",
  "{n} entries": "항목 {n}개",
  "{n} cache hits": "캐시 적중 {n}회",
  "{n} cache misses": "캐시 미스 {n}회",
  "Poster thumbnails": "포스터 썸네일",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "에피소드 썸네일과 포스터를 2 GB 한도 내에서 최대 30일 동안 보관합니다. 둘러보는 동안 다시 생성됩니다.",
  "{size} across {n} files": "파일 {n}개에 {size}",
  "How often Harbor re-reads this library automatically.":
    "Harbor가 이 라이브러리를 자동으로 다시 읽는 빈도입니다.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "무언가를 보내려 한다면 위의 Stremio나 아래 자선 단체 중 한 곳에 보내세요. 모두 그 돈을 더 값지게 쓰고 있습니다.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Stremio를 후원하거나 아래 자선 단체에 기부하면 프로필에 배지가 부여됩니다.",
  Halloween: "할로윈",
  "Temporary seasonal settings for Spooktober.": "Spooktober 기간 한정 설정입니다.",
  "Spooktober banner": "Spooktober 배너",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "배너를 숨기거나, 히어로 오른쪽 위에 작게 표시하거나, 히어로 아래에 전체 배너로 표시합니다.",
  "Small - Top Right": "작게 - 오른쪽 위",
  "Below hero": "히어로 아래",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "행 제목, 포스터 카드 아래의 제목, 플레이어 제목의 크기를 각각 조절합니다. 플레이어 제목을 에피소드 대신 시리즈 이름으로 시작할 수도 있습니다.",
  "Card title size": "카드 제목 크기",
  "Movie and TV show titles beneath poster cards.":
    "포스터 카드 아래의 영화 및 TV 프로그램 제목입니다.",
  "Card title preview": "카드 제목 미리보기",
  "The Lord of the Rings: The Fellowship of the Ring": "반지의 제왕: 반지 원정대",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Harbor가 어떤 관심 목록을 동기화할지 알 수 있도록 먼저 Nuvio에 로그인하세요.",
  "Prize pool": "상금 총액",
  "Match list only; bracket structure is not available for this title.":
    "경기 목록만 표시됩니다. 이 작품에는 대진표 구조를 사용할 수 없습니다.",
  "Race time": "레이스 타임",
  "Average speed (mph)": "평균 속도(mph)",
  Leader: "선두",
  "Full score": "전체 점수",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "이 기기에서 삭제했습니다. 일부 제공업체의 재생 진행 상황은 지울 수 없었습니다.",
  "Also clear provider playback progress": "제공업체의 재생 진행 상황도 함께 삭제",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "이어 보기 카드를 닫으면 연결된 모든 제공업체에서 저장된 재생 위치도 삭제합니다. 시청 기록, 평점, 관심 목록 상태는 변경되지 않습니다.",
  "Search audio language": "오디오 언어 검색",
  "No audio track in that language.": "해당 언어의 오디오 트랙이 없습니다.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "이 재생 목록에는 가이드 소스가 없습니다. 프로그램 편성표를 보려면 EPG URL을 추가하세요.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "가이드를 사용할 수 없습니다. EPG 소스를 확인하거나 재생 목록을 새로고침하세요.",
  "Move subtitles above player controls": "자막을 플레이어 컨트롤 위로 이동",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "플레이어 컨트롤이 표시되는 동안 자막을 위로 올려 컨트롤이 자막을 가리지 않게 합니다. 이미 더 높게 배치한 자막은 그대로 유지됩니다.",
  "Seekr · preview thumbnails": "Seekr · 미리보기 썸네일",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "선택 사항. 무료 Seekr API 키를 붙여 넣으면 Seekr의 미리보기 썸네일을 먼저 표시하고, Seekr에 일치하는 항목이 없으면 로컬 FFmpeg 트릭플레이로 대체합니다. 비워 두면 로컬 미리보기만 사용합니다.",
  "Get a key at seekr.tv": "seekr.tv에서 키 받기",
  "Seekr preview thumbnails": "Seekr 미리보기 썸네일",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    '"{title}"이(가) 이어 보기에서 삭제되고, 지원하는 연결된 트래커에서 중단함으로 표시됩니다.',
  "Allow playing unreleased episodes": "미개봉 에피소드 재생 허용",
  "Also remove hardcoded styling": "하드코딩된 스타일도 제거",
  "Auto pre-download next episode": "다음 에피소드 자동 사전 다운로드",
  "Automatic (audio track)": "자동(오디오 트랙)",
  "Automatic (Silero → Moonshine)": "자동(Silero → Moonshine)",
  "Automatic next-episode downloads turned off": "다음 에피소드 자동 다운로드를 껐습니다",
  "Automatic next-episode downloads turned on": "다음 에피소드 자동 다운로드를 켰습니다",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "자동은 Silero를 먼저 사용하고 필요하면 Moonshine을 사용합니다. Moonshine 직접은 재생에서 동기화 테스트 시 Silero 타이밍 매칭을 건너뜁니다.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "자동은 현재 선택된 오디오 트랙을 사용합니다. 자막으로 추측하거나 승인 없이 모델을 다운로드하지 않습니다. 오디오 트랙의 언어 메타데이터가 잘못된 경우 이 설정을 재정의하세요.",
  "Award badge": "수상 배지",
  "Award display mode": "수상 표시 방식",
  "Award tabs": "수상 탭",
  "Cached pages": "캐시된 페이지",
  "Catalogs only": "카탈로그만",
  "Checking Moonshine…": "Moonshine 확인 중…",
  "Checking speech model…": "음성 모델 확인 중…",
  "Choose external subtitle for Auto sync": "자동 동기화에 사용할 외부 자막 선택",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "카드에 수상 내역을 표시하는 방식을 선택합니다. TV 수상 탭은 항상 맨 위에 표시됩니다.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "카드에 수상 내역을 표시하는 방식을 선택합니다. 수상 탭의 위치는 아래에서 지정할 수 있습니다.",
  "Connecting to model server…": "모델 서버에 연결하는 중…",
  "Could not find a source for the next episode.": "다음 에피소드의 소스를 찾을 수 없습니다.",
  "Could not prepare the next-episode download.": "다음 에피소드 다운로드를 준비할 수 없습니다.",
  "Could not start the next-episode download.": "다음 에피소드 다운로드를 시작할 수 없습니다.",
  "Couldn't prepare this download. Try another source.":
    "이 다운로드를 준비할 수 없습니다. 다른 소스를 시도해 보세요.",
  "Couldn't start this download. Try another source.":
    "이 다운로드를 시작할 수 없습니다. 다른 소스를 시도해 보세요.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "여기서 섹션을 만든 다음 그룹을 편집할 때 홈 섹션을 선택하세요. 행을 정렬하려면 홈 사용자 지정을 사용하세요.",
  "Done selecting": "선택 완료",
  "Download {language} model": "{language} 모델 다운로드",
  "Download a Moonshine language model?": "Moonshine 언어 모델을 다운로드할까요?",
  "Download completed": "다운로드 완료",
  "Download language model": "언어 모델 다운로드",
  "Download model": "모델 다운로드",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "필요한 언어만 다운로드하세요. 모델은 재생 세션 사이에도 설치된 상태로 유지되며, 언어를 전환해도 다운로드가 시작되지 않습니다. Silero는 Moonshine 모델 없이도 작동합니다.",
  "Download preparation timed out. Choose another source.":
    "다운로드 준비 시간이 초과되었습니다. 다른 소스를 선택하세요.",
  "Download queued · {pct}%": "다운로드 대기 중 · {pct}%",
  "Downloading model": "모델 다운로드 중",
  "Drop show": "프로그램 시청 중단",
  "Drop show?": "프로그램 시청을 중단할까요?",
  "Dropped {title}": "{title} 시청을 중단했습니다",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "내장 자막의 크기가 작품마다 달라지거나 빈 상자가 표시되나요? 내 스타일 사용을 선택하세요. 그래도 텍스트가 자체 글꼴이나 색상을 유지하면 하드코딩된 스타일도 제거를 켜세요. 상자가 표시되면 글꼴에서 아랍어도 선택하세요.",
  "Estimated timing applied": "추정된 타이밍이 적용되었습니다",
  "Failed to transfer primary profile.": "기본 프로필을 이전하지 못했습니다.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "기본 프로필을 이전하지 못했습니다. 자격 증명을 확인한 후 다시 시도하세요.",
  Fast: "빠름",
  Feed: "피드",
  "Find external subtitles for Auto sync": "자동 동기화에 사용할 외부 자막 찾기",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "스타일이 적용된 자막에 내 크기, 글꼴, 색상을 강제로 적용하여 모든 파일이 일관되게 보이도록 합니다. 아랍어이거나 자막에 상자가 표시될 때 가장 좋습니다.",
  "Hide advanced": "고급 숨기기",
  "Hide group title on Home": "홈에서 그룹 제목 숨기기",
  "Home section": "홈 섹션",
  "Home sections": "홈 섹션",
  "Install Moonshine test runtime": "Moonshine 테스트 런타임 설치",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "로컬에 설치되었습니다. 이 모델은 어려운 자막 동기화 시도에 사용됩니다.",
  "Installed size": "설치된 크기",
  "Keep the file's look": "파일의 원래 스타일 유지",
  "Language model installed": "언어 모델이 설치되었습니다",
  "Language model not installed": "언어 모델이 설치되지 않았습니다",
  "Language model to manage": "관리할 언어 모델",
  "Listening to playback": "재생 소리 듣는 중",
  "Manage Moonshine models": "Moonshine 모델 관리",
  "Manually stopped for this episode": "이 에피소드에서는 수동으로 중지됨",
  "Match my size": "내 크기에 맞춤",
  "Matched embedded subtitles": "내장 자막과 일치함",
  "Matching source": "일치하는 소스",
  "Moonshine direct (testing)": "Moonshine 직접(테스트)",
  "Moonshine language": "Moonshine 언어",
  "Moonshine language selection": "Moonshine 언어 선택",
  "Moonshine operation failed": "Moonshine 작업에 실패했습니다",
  "Moonshine's manual language override is set to":
    "Moonshine의 수동 언어 재정의가 다음으로 설정되어 있습니다:",
  "New Home section": "새 홈 섹션",
  "Next episode downloaded": "다음 에피소드를 다운로드했습니다",
  "Next episode: no matching source found": "다음 에피소드: 일치하는 소스를 찾을 수 없음",
  "No award": "수상 없음",
  "No downloadable next-episode source is available.":
    "다운로드할 수 있는 다음 에피소드 소스가 없습니다.",
  "No matching release found for the next episode.":
    "다음 에피소드와 일치하는 릴리스를 찾을 수 없습니다.",
  "No matching source": "일치하는 소스 없음",
  "Not available while only the font changes.": "글꼴만 변경하는 경우에는 사용할 수 없습니다.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "기본적으로 켜져 있음: 이어 보기에서 공개일이 아직 미래인 에피소드도 다음 에피소드로 재생할 수 있습니다. 끄면 방영될 때까지 재생이 차단됩니다. 카운트다운과 공개 예정 라벨은 어느 쪽이든 계속 표시됩니다.",
  "On still-airing series": "방영 중인 시리즈에서",
  "On the TV": "TV에서",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "선택 사항인 1회성 다운로드입니다. 음성 인식은 사용자의 기기에서 실행되며, 모델은 앱을 업데이트해도 유지됩니다.",
  "Pre-download notifications": "사전 다운로드 알림",
  "Pre-download skipped to protect the currently playing torrent.":
    "현재 재생 중인 토렌트를 보호하기 위해 사전 다운로드를 건너뛰었습니다.",
  "Pre-downloading {episode}": "{episode} 사전 다운로드 중",
  "Preparing in the background": "백그라운드에서 준비 중",
  "Primary profile PIN": "기본 프로필 PIN",
  "Processing Moonshine request…": "Moonshine 요청 처리 중…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB가 이 프로그램을 중단함으로 표시하고, PMDB 관심 목록에 있으면 제거하며, 저장된 이어보기 진행 상황을 지웁니다. 시청한 에피소드 기록은 유지됩니다.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "참조 자막이 이동을 제안하지만 동영상 오디오 검증은 사용할 수 없었습니다. 유지하기 전에 타이밍을 확인하세요.",
  "Remove model": "모델 삭제",
  "Remove section": "섹션 삭제",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "자막이 줄마다 고정해 둔 태그(예: 자체 글꼴이나 색상)를 제거합니다. 내 스타일 사용으로 텍스트가 바뀌지 않을 때 필요합니다. 간판 문구와 가라오케 효과가 깨집니다.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "섹션을 삭제하면 해당 그룹이 내 그룹으로 돌아갑니다. 그룹과 리스트는 유지됩니다.",
  "Searching in the background": "백그라운드에서 검색 중",
  "Section name": "섹션 이름",
  "Select best available source automatically": "사용 가능한 최적의 소스를 자동으로 선택",
  "Select downloads for {title}": "{title}의 다운로드 선택",
  "Select multiple": "여러 개 선택",
  "Selected downloads": "선택한 다운로드",
  "Show in": "표시 위치",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "공개된 최신 에피소드 이후에 비슷한 작품 추천을 표시합니다. 앞으로 방영될 에피소드가 목록에 있어도 마찬가지입니다. 공개된 최신 에피소드 전에는 표시되지 않습니다.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "아트워크가 있으면 플레이어 상단에 영화나 프로그램 이름 대신 로고를 표시합니다.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero는 이것 없이도 동기화할 수 있습니다. 이 모델은 승인한 경우에만 다운로드됩니다. 오디오 언어가 잘못되었다면 설정에서 Moonshine 재정의를 변경하세요.",
  "Speech engine": "음성 엔진",
  "Speech engine (testing)": "음성 엔진(테스트)",
  "Speech model operation failed": "음성 모델 작업에 실패했습니다",
  "Sync from playback": "재생에서 동기화",
  "Target profile PIN": "대상 프로필 PIN",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "실험적 런타임에는 Python 3가 필요합니다. 이 빌드에서는 네이티브 런타임 번들링을 아직 사용할 수 없습니다.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "신작, 극장 상영 중, 재방송 표시입니다. 더 깔끔한 그리드를 원하면 끄세요. 점수 칩은 아래에서 별도로 설정합니다.",
  "The next-episode source is not downloadable.": "다음 에피소드 소스를 다운로드할 수 없습니다.",
  "The selected audio track is labeled": "선택한 오디오 트랙의 라벨은",
  "The show could not be dropped.": "프로그램의 시청을 중단하지 못했습니다.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "이 추정치는 동영상에 내장된 자막과 비교한 것입니다. 이 자막도 음성과 어긋나 있을 수 있습니다.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "이 오프셋은 현재 장면 근처의 내장 대사를 기준으로 측정되었습니다. 적용하면 자막 트랙 전체가 이동하며, 다른 장면에서는 다른 타이밍이 필요할 수 있습니다.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "이 소스는 웹사이트를 열며 다운로드할 수 없습니다. 다른 소스를 선택하세요.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "이 토렌트는 이미 재생 중입니다. 재생이 끊기지 않도록 다른 소스를 선택하세요.",
  "to a template to switch between landscape and poster.":
    "를 템플릿에 추가하면 가로형과 포스터를 전환할 수 있습니다.",
  "Toggle off and on to retry": "껐다 켜서 다시 시도",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "짧은 음성 샘플을 기기에서 받아 적어 어려운 자막을 동기화합니다. Harbor는 오디오 트랙에 맞는 설치된 모델을 사용하며, 없으면 다운로드하기 전에 묻습니다.",
  "Transferring...": "이전하는 중...",
  "Turn off pre-download notifications": "사전 다운로드 알림 끄기",
  "Turn on pre-download notifications": "사전 다운로드 알림 켜기",
  "TV cards use 16:9 art when the service supports it; add":
    "TV 카드는 서비스가 지원하면 16:9 아트를 사용합니다.",
  "Use same release as current playback": "현재 재생과 같은 릴리스 사용",
  "Use title artwork in the player": "플레이어에서 작품 아트워크 사용",
  "Using remembered online source": "기억해 둔 온라인 소스 사용 중",
  "Video type": "동영상 유형",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "언어가 다를 때 Harbor는 같은 릴리스의 자막을 타이밍 기준으로 사용할 수 있습니다. 음성 인식을 켜고 모델을 설치하면 자동 동기화와 재생에서 동기화가 음성과 무음 구간도 비교하여 검토할 타이밍 이동을 제안할 수 있습니다.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "이 빌드에는 Whisper가 포함되어 있지 않습니다. Whisper를 지원하는 Windows용 Harbor 빌드를 설치하세요.",
  "Whisper model download progress": "Whisper 모델 다운로드 진행률",
  "Whisper Tiny speech model": "Whisper Tiny 음성 모델",
  "You can add up to {count} catalogs. Remove one first.":
    "카탈로그는 최대 {count}개까지 추가할 수 있습니다. 먼저 하나를 제거하세요.",
  "Sync watch progress with AniList": "AniList와 시청 진행 상황 동기화",
  "Sync watch progress with MyAnimeList": "MyAnimeList와 시청 진행 상황 동기화",
  "Offset badge position": "배지 위치 오프셋",
  "Offset badge size": "배지 크기 오프셋",
  "Sync badge position": "배지 위치 동기화",
  "Your library is empty": "라이브러리가 비어 있습니다",
  "Titles you save show up here. What you have watched is under History.":
    "저장한 작품이 여기에 표시됩니다. 시청한 작품은 기록에 있습니다.",
  "End of film": "영화 끝",
  "The filled part of the timeline. White unless you pick a color.":
    "타임라인의 채워진 부분입니다. 색상을 선택하지 않으면 흰색입니다.",
  "Default (white)": "기본값(흰색)",
  "Image subtitles": "이미지 자막",
  "Drawn as pictures: only their position and size can be changed.":
    "이미지로 그려지므로 위치와 크기만 변경할 수 있습니다.",
  "Picture and aspect ratio": "화면 및 화면 비율",
  "Anime4K and shaders": "Anime4K 및 셰이더",
  "Unknown quality": "알 수 없는 화질",
  "Signed in as {name}.": "{name}(으)로 로그인했습니다.",
  "Not signed in. You can sign in from Settings.":
    "로그인하지 않았습니다. 설정에서 로그인할 수 있습니다.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "스트리밍 소스가 아직 없습니다. 처음 재생을 누르면 Harbor가 요청합니다.",
  "One streaming source is ready.": "스트리밍 소스 1개가 준비되었습니다.",
  "{n} streaming sources are ready.": "스트리밍 소스 {n}개가 준비되었습니다.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "자막 언어, 스트리밍 서비스, TMDB 키는 설정에 있습니다.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Harbor의 메뉴와 라벨에 사용할 언어입니다. 설정에서 변경할 수 있습니다.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "라이브러리, 이어 보기, 애드온을 그대로 가져옵니다. 건너뛰고 나중에 설정에서 로그인해도 됩니다.",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name}을(를) 추가했지만 스트림을 찾지 못합니다. 스트림을 찾는 것을 추가하세요.",
  "Add a streaming source": "스트리밍 소스 추가",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor는 영화와 프로그램을 나열하지만 동영상 자체는 보유하지 않습니다. 스트리밍 소스는 이를 찾아 주는 애드온입니다.",
  "These are ready:": "준비된 항목:",
  "You need one to play {title}.": "{title}을(를) 재생하려면 하나가 필요합니다.",
  "You need one to play anything.": "무엇이든 재생하려면 하나가 필요합니다.",
  "Looking for your addons…": "애드온을 찾는 중…",
  "Addon link": "애드온 링크",
  "Adding…": "추가하는 중…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Stremio 계정에 아직 스트리밍 소스가 없습니다. 애드온 페이지의 링크를 붙여 넣으세요. stremio:// 링크도 사용할 수 있습니다.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "애드온 페이지의 링크를 붙여 넣으세요. stremio:// 링크도 사용할 수 있습니다.",
  "Customize pages": "페이지 사용자 지정",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "페이지의 행을 정렬하고, 숨기고, 이름을 바꿉니다. 페이지가 편집할 수 있는 상태로 열리며, 끝나면 편집 완료를 선택하세요.",
  "Show all settings": "모든 설정 표시",
  "More settings": "설정 더 보기",
  "Fewer settings": "설정 줄이기",
  "On the wide card": "와이드 카드에서",
  "Show release filenames in the Condensed picker.": "간략 선택기에 릴리스 파일 이름을 표시합니다.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Stremio 선택기와 다운로드에 애드온 설명을 전체 표시합니다.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Harbor 순위는 점수가 높은 소스를 먼저 표시합니다. 애드온 순서는 Stremio처럼 각 애드온이 반환한 순서대로 결과를 유지합니다. 아래의 스트림 우선순위는 두 모드 모두에서 어느 애드온이 앞서는지 결정합니다.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Stremio처럼 각 애드온이 반환한 순서대로 결과를 표시하며, 애드온 목록별로 묶습니다.",
  "Move focus with the arrow keys and Return.": "방향키와 Return 키로 포커스를 이동합니다.",
  "Keyboard navigation": "키보드 탐색",
  "Keyboard navigation in the player": "플레이어에서 키보드 탐색",
  "Turn on keyboard navigation above to use it in the player.":
    "플레이어에서 사용하려면 위에서 키보드 탐색을 켜세요.",
  "During playback": "재생 중",
  "Title pages": "작품 페이지",
  "Keep unwatched episode details hidden.": "미시청 에피소드의 세부 정보를 계속 숨깁니다.",
  "Card previews": "카드 미리보기",
  "Play previews on cards": "카드에서 미리보기 재생",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "카드에 포인터를 올려 두면 옆으로 열리면서 예고편이 재생되고, 옆에 재생 버튼이 표시됩니다. 끄면 카드는 그대로 유지됩니다.",
  "All films": "모든 영화",
  "Choose where videos are saved, and how their folders are organized.":
    "동영상을 저장할 위치와 폴더를 정리하는 방식을 선택합니다.",
  "The icon in the Dock updates right away.": "Dock의 아이콘이 즉시 업데이트됩니다.",
  "Re-apply to the Dock now": "지금 Dock에 다시 적용",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "화면을 채우지만 제목 표시줄, 메뉴 막대, Dock은 유지됩니다.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "같은 범위를 차지하지만 여전히 창이므로 앱 전환이 즉시 이루어집니다.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "모든 것을 덮습니다. 메뉴 막대와 Dock이 숨겨집니다.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5는 시스템 웹 뷰가 지원하는 모든 것을 재생합니다. mpv는 TrueHD, DTS-HD, AV1, 특이한 컨테이너, HDR을 처리합니다. 자동은 소스에 따라 선택합니다.",
  "Video downloads are managed on the Downloads page.":
    "동영상 다운로드는 다운로드 페이지에서 관리합니다.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Harbor를 Dock으로 최소화하면 재생을 중지합니다.",
  "API keys": "API 키",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "설정에 입력한 키와 토큰: TMDB, debrid 서비스, 자막 등입니다.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "저장된 Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm, 미디어 서버 로그인 정보와 Harbor 계정입니다.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "로그인 정보와 키는 암호 문구로 파일에 봉인됩니다. 복원하려면 같은 암호 문구가 필요하며, 분실하면 복구할 방법이 없습니다.",
  Passphrase: "암호 문구",
  "Passphrase again": "암호 문구 다시 입력",
  "The two passphrases are not the same.": "두 암호 문구가 일치하지 않습니다.",
  "Use at least {n} characters.": "{n}자 이상으로 입력하세요.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "로그인 정보와 키는 암호 문구로 봉인되어 있습니다. 입력하면 함께 복원하고, 입력하지 않으면 이를 제외한 나머지만 복원합니다.",
  "That passphrase does not open this backup's sign-ins.":
    "해당 암호 문구로는 이 백업의 로그인 정보를 열 수 없습니다.",
  "Restore without sign-ins": "로그인 정보 제외하고 복원",
  "Restore with sign-ins": "로그인 정보 포함하여 복원",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "일부 기록 또는 설정이 너무 커서 동기화할 수 없습니다. 크기에 맞는 항목은 계속 동기화되고 나머지는 이 컴퓨터에 저장된 상태로 유지됩니다.",
  "Request log": "요청 로그",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "작품, 아트워크, 에피소드 이미지가 느리게 로드되면 이 로그에서 어떤 요청이 느렸는지 확인할 수 있습니다.",
  "Request timing log": "요청 시간 로그",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "최근 요청에 걸린 시간을 느린 순서로 표시합니다. 다른 사람에게 보내기 전까지 이 기기에만 보관되며, 키와 계정 정보가 노출되지 않도록 주소는 줄여서 표시됩니다.",
  "Copy request log": "요청 로그 복사",
  "Save request log…": "요청 로그 저장…",
  "Request log copied.": "요청 로그를 복사했습니다.",
  "Request log saved.": "요청 로그를 저장했습니다.",
  "Could not copy the request log.": "요청 로그를 복사할 수 없습니다.",
  "nav.sports": "스포츠",
  "{award} Winner": "{award} 수상",
  "{award} Nominee": "{award} 후보",
  MT: "MT",
  "Press Enter or Space to type": "Enter 또는 Space 키를 눌러 입력",
  "Text mode — Esc to exit": "텍스트 모드 — Esc로 종료",
  "Saudi Pro League": "사우디 프로 리그",
  "Saudi King's Cup": "사우디 킹스컵",
  "Arabian Gulf Cup": "아라비안 걸프컵",
  "AFC Asian Cup": "AFC 아시안컵",
  "AFC Champions League Elite": "AFC 챔피언스리그 엘리트",
  "AFC Champions League Two": "AFC 챔피언스리그 투",
  "AFC Champions League Qualifying": "AFC 챔피언스리그 예선",
  "CAF Champions League": "CAF 챔피언스리그",
  "CAF Confederation Cup": "CAF 컨페더레이션컵",
  "Africa Cup of Nations": "아프리카 네이션스컵",
  "Brasileirao Serie A": "브라질레이랑 세리에 A",
  "Brasileirao Serie B": "브라질레이랑 세리에 B",
  "Copa do Brasil": "코파 두 브라질",
  "Campeonato Paulista": "캄페오나투 파울리스타",
  "Campeonato Carioca": "캄페오나투 카리오카",
  "Campeonato Mineiro": "캄페오나투 미네이루",
  "Campeonato Gaucho": "캄페오나투 가우슈",
  "Copa Libertadores": "코파 리베르타도레스",
  "Copa Sudamericana": "코파 수다메리카나",
  "Copa America": "코파 아메리카",
  "World Cup Qualifying: CONMEBOL": "월드컵 예선: CONMEBOL",
  "World Cup Qualifying: CAF": "월드컵 예선: CAF",
  "World Cup Qualifying: AFC": "월드컵 예선: AFC",
  "Supercopa Rei": "수페르코파 헤이",
  "AFC Women's Asian Cup": "AFC 여자 아시안컵",
  "Women's Africa Cup of Nations": "여자 아프리카 네이션스컵",
  "Africa Cup of Nations Qualifying": "아프리카 네이션스컵 예선",
  "Brasileirão Série C": "브라질레이랑 세리에 C",
  "Brasileirão Série D": "브라질레이랑 세리에 D",
  "Brasileirão Feminino": "브라질레이랑 페미니누",
  "Copa do Nordeste": "코파 두 노르데스치",
  "Copa Verde": "코파 베르지",
  "Campeonato Baiano": "캄페오나투 바이아누",
  "Egyptian Premier League": "이집트 프리미어리그",
  "Botola Pro": "보톨라 프로",
  "Algerian Ligue 1": "알제리 리그 1",
  "Tunisian Ligue 1": "튀니지 리그 1",
  "UAE Pro League": "UAE 프로 리그",
  "Qatar Stars League": "카타르 스타스 리그",
  "Saudi First Division": "사우디 1부 리그",
  "Saudi Super Cup": "사우디 슈퍼컵",
  "Iraq Stars League": "이라크 스타스 리그",
  "Jordanian Pro League": "요르단 프로 리그",
};

export default newStrings;
