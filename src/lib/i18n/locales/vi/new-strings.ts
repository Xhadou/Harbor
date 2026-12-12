const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    'Chọn việc sẽ xảy ra khi bạn nhấn Phát trên một nội dung. "Chọn nguồn" cho bạn toàn quyền kiểm soát chất lượng và nguồn phát.',
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "Harbor kiểm tra các bản phát hành trên GitHub để tìm phiên bản mới. Sẽ không có gì được tải xuống cho đến khi bạn đồng ý, và bản cập nhật đã bỏ qua sẽ không làm phiền bạn nữa.",
  "Checking GitHub for a newer build.": "Đang kiểm tra GitHub để tìm bản dựng mới hơn.",
  "Episode information is unavailable": "Không có thông tin về tập phim",
  "Use TMDB for Top Match in search": "Dùng TMDB cho Kết quả phù hợp nhất khi tìm kiếm",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "Dùng khóa TMDB đã lưu cho Kết quả phù hợp nhất, kể cả ở chế độ chỉ dùng tiện ích bổ sung. Nếu không có hoặc đã tắt, sẽ dùng kết quả tìm kiếm của tiện ích bổ sung siêu dữ liệu có mức ưu tiên cao nhất.",
  "Disable built-in metadata": "Tắt siêu dữ liệu tích hợp sẵn",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "Dùng các tiện ích bổ sung đã cài và các nhà cung cấp bạn đã cấu hình. Tắt siêu dữ liệu tích hợp không cần khóa của Harbor và các nguồn dự phòng. Hãy khởi động lại Harbor sau khi thay đổi tùy chọn này.",
  "Metadata source priority": "Mức ưu tiên nguồn siêu dữ liệu",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "Chọn tiện ích bổ sung và nhà cung cấp đã cấu hình sẽ cung cấp dữ liệu cho từng mục. Nguồn đầu tiên có giá trị sẽ được dùng.",
  "Configure metadata sources": "Cấu hình nguồn siêu dữ liệu",
  "Each section falls through in order until a source provides a value.":
    "Mỗi mục sẽ lần lượt thử từng nguồn cho đến khi có nguồn cung cấp giá trị.",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "Mỗi mục sẽ lần lượt thử từng nguồn cho đến khi có nguồn cung cấp giá trị. Kéo một nguồn hoặc dùng các mũi tên để sắp xếp lại.",
  "fallback order": "thứ tự dự phòng",
  "No sources are available for this section.": "Không có nguồn nào cho mục này.",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "Chỉ các nhà cung cấp đã cấu hình mới hiện ở đây. Cách đánh số tập và mùa được giữ từ một nguồn tại một thời điểm.",
  "Reset section": "Đặt lại mục này",
  "Episode and Seasons": "Tập và Mùa",
  "Search / Top Match": "Tìm kiếm / Kết quả phù hợp nhất",
  "Addon and TMDB order used by search results and Top Match.":
    "Thứ tự tiện ích bổ sung và TMDB dùng cho kết quả tìm kiếm và Kết quả phù hợp nhất.",
  "Show source labels on the detail page": "Hiện nhãn nguồn trên trang chi tiết",
  "Useful for checking which addon or provider supplied each part.":
    "Hữu ích để biết tiện ích bổ sung hoặc nhà cung cấp nào đã cung cấp từng phần thông tin.",
  Key: "Khóa",
  Transform: "Chuyển đổi",
  "Controlled by disabled built-in metadata": "Do tùy chọn tắt siêu dữ liệu tích hợp điều khiển",
  "Hide watched movies": "Ẩn phim đã xem",
  "Checking watched movies...": "Đang kiểm tra các phim đã xem...",
  "No unwatched titles available": "Không có nội dung nào chưa xem",
  "No titles available": "Không có nội dung nào",
  "Season explorer": "Trình khám phá mùa",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "Hiện một dải mùa kèm áp phích, tên và tóm tắt phía trên danh sách tập. Anime dùng dịch vụ TVDB của Harbor mà không cần khóa. Các chương trình thông thường dùng khóa TVDB của bạn nếu có, nếu không sẽ dùng siêu dữ liệu TMDB. Tắt tùy chọn này để ẩn dải mùa và ngừng các yêu cầu siêu dữ liệu của nó.",
  "Previous seasons": "Các mùa trước",
  "More seasons": "Thêm mùa",
  "No season synopsis available.": "Không có tóm tắt cho mùa này.",
  "Hide watched titles in the featured hero": "Ẩn nội dung đã xem trong phần nổi bật",
  "Hide watched titles": "Ẩn nội dung đã xem",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "Bỏ qua các đề xuất bạn đã xem. Dùng cùng lịch sử xem với tùy chọn Ẩn nội dung đã xem trong phần nổi bật.",
  "Hide watched titles in More like this": "Ẩn nội dung đã xem trong Nội dung tương tự",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "Phim và chương trình bạn đã xem dở sẽ bị bỏ qua trong phần nổi bật và được thay bằng nội dung chưa xem tiếp theo trong cùng hàng. Dùng lịch sử xem cục bộ, Trakt và Simkl.",
  "Rewatching on AniList": "Đang xem lại trên AniList",
  "Rewatched on AniList": "Đã xem lại trên AniList",
  "Rewatching on MyAnimeList": "Đang xem lại trên MyAnimeList",
  "Rewatched on MyAnimeList": "Đã xem lại trên MyAnimeList",
  "Count AniList rewatches": "Đếm lượt xem lại trên AniList",
  "Count MyAnimeList rewatches": "Đếm lượt xem lại trên MyAnimeList",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "Xem một anime bạn đã xem xong sẽ đánh dấu là Đang xem lại và tính một lượt xem lại, thay vì đặt lại tiến trình của bạn.",
  "Turn on Sync watch progress first.": "Hãy bật Đồng bộ tiến trình xem trước.",
  "A source couldn't be reached": "Không thể kết nối tới một nguồn",
  "{n} sources couldn't be reached": "Không thể kết nối tới {n} nguồn",
  "blocked by the network policy": "bị chính sách mạng chặn",
  "timed out": "hết thời gian chờ",
  "returned an error": "trả về lỗi",
  "couldn't be reached": "không thể kết nối",
  "Added · refresh for updates": "Đã thêm · làm mới để cập nhật",
  "Refresh subtitle": "Làm mới phụ đề",
  "Translating… we'll add it when it's ready": "Đang dịch… chúng tôi sẽ thêm khi xong",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "Gửi HDR tới màn hình qua macOS EDR thay vì chuyển xuống SDR. Cần tắt chuyển đổi HDR sang SDR, bật mpv nhúng và có màn hình hỗ trợ HDR. Có hiệu lực từ video tiếp theo. Thử nghiệm: màu có thể trông phẳng, và video SDR sau video HDR có thể cần đổi kích thước cửa sổ.",
  "Hide this tab": "Ẩn tab này",
  "Show this tab": "Hiện tab này",
  "Nothing hidden.": "Không có gì bị ẩn.",
  "Edit sidebar": "Chỉnh sửa thanh bên",
  "Show all tabs": "Hiện tất cả tab",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "Ẩn các danh mục khỏi phần đề xuất. Tùy chỉnh các tab riêng trong thanh bên.",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "Ẩn các tựa anime khỏi Trang chủ, Khám phá, Top 10 và danh mục. Hoạt hình phương Tây vẫn hiển thị. Để ẩn tab Anime, hãy chỉnh sửa thanh bên.",
  "Could not sync your display name. Check your connection and try again.":
    "Không thể đồng bộ tên hiển thị của bạn. Hãy kiểm tra kết nối và thử lại.",
  "Syncing display name…": "Đang đồng bộ tên hiển thị…",
  "Display name saved to your Harbor account.": "Đã lưu tên hiển thị vào tài khoản Harbor của bạn.",
  "Show ignore title button": "Hiện nút bỏ qua nội dung",
  "Display a button on the content advisory card to permanently ignore the title.":
    "Hiện một nút trên thẻ cảnh báo nội dung để bỏ qua vĩnh viễn nội dung đó.",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "Đây là tệp kê khai tiện ích bổ sung Stremio. Hãy thêm nó từ trang Tiện ích bổ sung.",
  "Skipped: {reason}": "Đã bỏ qua: {reason}",
  "Share as link": "Chia sẻ dưới dạng liên kết",
  "Back in two weeks": "Quay lại sau hai tuần",
  "Never shown again": "Không hiện lại nữa",
  "Directed by {name}": "Đạo diễn: {name}",
  "Click to choose": "Nhấp để chọn",
  Boat: "Thuyền",
  GIF: "GIF",
  Use: "Dùng",
  "Highest rated on IMDb": "Được đánh giá cao nhất trên IMDb",
  "Prefer episode still artwork": "Ưu tiên ảnh tĩnh của tập",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "Hiện ảnh tĩnh của tập trên trang chi tiết thay vì khung hình bạn đã lưu trên thẻ. Khung hình đã lưu được giữ làm dự phòng khi không có ảnh tĩnh.",
  "A short note about this list": "Một ghi chú ngắn về danh sách này",
  "Couldn't save the update channel. Free some storage and try again.":
    "Không thể lưu kênh cập nhật. Hãy giải phóng bộ nhớ và thử lại.",
  "Finish the current download or installation before changing channels.":
    "Hãy hoàn tất lượt tải xuống hoặc cài đặt hiện tại trước khi đổi kênh.",
  "Everything from {name}": "Mọi nội dung từ {name}",
  "Filter, sort and search the full catalogue": "Lọc, sắp xếp và tìm kiếm toàn bộ danh mục",
  Launch: "Khởi chạy",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "Khởi động Harbor ở giao diện Big Picture thân thiện với ghế sofa mỗi khi mở ứng dụng.",
  "Animate backdrop art on Big Picture screens.": "Làm động ảnh nền trên các màn hình Big Picture.",
  "Press Esc to stop.": "Nhấn Esc để dừng.",
  "Harbor and the installer": "Harbor và trình cài đặt",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "Màn hình mở đầu Big Picture và con thuyền tự dựng lên khi Harbor đang cài đặt.",
  "The General": "The General",
  "Anime upscalers": "Trình nâng cấp anime",
  "Desktop notifications": "Thông báo trên máy tính",
  "Get a system notification on this device when something you follow drops.":
    "Nhận thông báo hệ thống trên thiết bị này khi có nội dung bạn theo dõi sắp ra mắt.",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Thông báo của Harbor đang bị chặn. Hãy bật chúng trong cài đặt hệ thống, rồi bật lại tùy chọn này.",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "Hãy thêm đích Discord hoặc Telegram, hoặc bật Thông báo trên máy tính trước. Các quy tắc cần nơi để gửi cảnh báo.",
  "Show a system notification on this device.": "Hiện thông báo hệ thống trên thiết bị này.",
  "Turn on Desktop notifications on the Destinations tab first.":
    "Hãy bật Thông báo trên máy tính ở tab Điểm đến trước.",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Tin nhắn thử của Harbor ({service}). Nếu bạn đọc được dòng này, mọi thứ đã được kết nối.",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "Kết nối Discord hoặc Telegram, hoặc bật thông báo trên máy tính, và Harbor sẽ báo cho bạn khi nội dung bạn theo dõi sắp ra mắt. Hãy nhấn Gửi thử để tự gửi một tin mẫu trước.",
  "Show cursor": "Hiện con trỏ",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "Khi tắt, cần analog phải không còn hiện con trỏ trên màn hình. Điều hướng bằng tiêu điểm vẫn hoạt động.",
  "Hide after idle": "Ẩn sau khi không dùng",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "Con trỏ mờ dần khi bạn ngừng di chuyển cần analog. Di chuyển lại để hiện con trỏ.",
  "{n} s": "{n} giây",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "Chọn xem cảnh báo nội dung hiện đủ màu hay ở tông đơn sắc kín đáo.",
  "Content advisory theme": "Chủ đề cảnh báo nội dung",
  Monochrome: "Đơn sắc",
  "#": "#",
  "%": "%",
  "1 minute": "1 phút",
  "1 second": "1 giây",
  "1280 × 720.": "1280 × 720.",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080. Đây là độ phân giải mà nút Xem đoạn giới thiệu nhắm tới.",
  "2 minutes": "2 phút",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360. Bắt đầu nhanh nhất, hình ảnh mềm nhất.",
  "90 seconds": "90 giây",
  "A Letterboxd list you added by address.": "Một danh sách Letterboxd bạn đã thêm bằng địa chỉ.",
  "A list by {owner}, {n} films.": "Danh sách của {owner}, {n} phim.",
  "A list by {owner}.": "Danh sách của {owner}.",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "Tệp gói liệt kê các hình ảnh của bạn cùng tên và bộ. Trỏ các mục tới tệp cạnh tệp JSON, tới liên kết http, hoặc nhúng chúng dưới dạng data URI. Di chuột qua một bộ đã nhập và nhấn Xuất để ghi ra tệp.",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "Một gói sẽ thay hình huy hiệu tích hợp sẵn của Harbor, hoặc thêm các huy hiệu hoàn toàn mới.",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Một biểu thức chính quy mà Harbor kiểm tra với từng tiêu đề luồng. Mọi luồng khớp đều nhận huy hiệu này.",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "Một danh sách ngắn được chọn lọc, cùng ô để dán bất kỳ liên kết badges.json nào bạn được gửi.",
  "A stream row in the play picker": "Một hàng luồng trong bộ chọn phát",
  "API-Sports": "API-Sports",
  Acknowledgements: "Ghi nhận đóng góp",
  "Add a Discord webhook URL on the Destinations tab first.":
    "Hãy thêm URL webhook Discord ở tab Điểm đến trước.",
  "Add a Telegram bot token on the Destinations tab first.":
    "Hãy thêm mã bot Telegram ở tab Điểm đến trước.",
  "Add a rule": "Thêm quy tắc",
  "Add another home server": "Thêm máy chủ gia đình khác",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "Hãy thêm người trong trình quản lý lịch tùy chỉnh trước, rồi quay lại quy tắc này.",
  "Add teams": "Thêm đội",
  "Add to your teams": "Thêm vào đội của bạn",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "Thêm phần bình luận vào trang phim, chương trình và tập. Không cần tài khoản Trakt để đọc.",
  "Adds it to the top of your list, already switched on.":
    "Thêm vào đầu danh sách của bạn, đã bật sẵn.",
  "Advanced: use an access token": "Nâng cao: dùng mã truy cập",
  "Aggregator addons": "Tiện ích bổ sung tổng hợp",
  "All listed rules": "Tất cả quy tắc trong danh sách",
  "Animated sidebar icons": "Biểu tượng thanh bên có hoạt ảnh",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "Mọi địa chỉ badges.json đều dùng được: gist thô, Pastebin hoặc một tệp trong kho mã. JSON lỗi sẽ được tự động sửa.",
  "Attach a stream": "Đính kèm một luồng",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "Tự động dùng mpv khi Harbor kết nối được và chuyển sang trình phát tích hợp nếu không. Hãy tự chọn nếu việc phát gặp trục trặc.",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "Các gói hình huy hiệu bạn đã cài từ cửa hàng cộng đồng. Gỡ một gói để trả huy hiệu về mặc định của Harbor.",
  "Badges you have changed": "Huy hiệu bạn đã thay đổi",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Đưa danh sách xem, nhật ký, phim đã thích và danh sách Letterboxd của bạn vào Harbor qua cầu nối Stremboxd.",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "Tạo gói bằng một trong các công cụ này, xuất JSON, đăng lên gist rồi dán liên kết thô vào bên dưới.",
  "Built on": "Xây dựng trên",
  "Built-in format chips first, then any of your rules that match.":
    "Các chip định dạng tích hợp sẵn trước, rồi đến những quy tắc của bạn khớp với nội dung.",
  "Buttons, states, and the things that live on a card.":
    "Nút, trạng thái và những thứ nằm trên một thẻ.",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "Các tệp luồng đã lưu đệm và bộ nhớ đệm DHT sẽ bị xóa. Luồng tiếp theo sẽ bắt đầu lại từ đầu.",
  "Came off": "Đã tắt",
  "Came on": "Đã bật",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "Giới hạn số chip điểm số hiển thị trên áp phích. Phần dư sẽ bị bỏ ở cuối. Bạn đang bật {n}.",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    'Giới hạn mức Harbor yêu cầu {name} gửi. "Gốc" phát tệp đúng như đang lưu trữ.',
  "Change the ratio while watching": "Đổi tỷ lệ khung hình khi đang xem",
  "Change the shortcut for {name}": "Đổi phím tắt cho {name}",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "Kiểm tra tên người dùng với Stremboxd và bật các danh mục tìm thấy.",
  "Chips are off, so the row stays bare.": "Chip đang tắt nên hàng này để trống.",
  "Choose a file": "Chọn tệp",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "Chọn việc Phát sẽ hỏi bạn, ưu tiên thiết bị này, ưu tiên nguồn trực tuyến hay chuyển thẳng tới một máy chủ gia đình của bạn.",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "Chọn các dịch vụ cung cấp cho hàng Xem tiếp của bạn. Bật bao nhiêu tùy thích và Harbor sẽ gộp lại, giữ tiến trình gần nhất cho từng nội dung. Nội dung bạn xem vẫn được scrobble tới mọi dịch vụ đã kết nối, bất kể bạn chọn gì ở đây.",
  "Clear home team": "Xóa đội nhà",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "Xóa những mục này luôn an toàn. Không có gì bạn chủ động tải xuống bị xóa.",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflare chỉ có một điểm gốc, nên trên đường truyền rất nhanh, kết quả có thể thấp hơn bài kiểm tra nhiều máy chủ. Dùng tối đa 150 MB, với thời gian chờ 90 giây.",
  "Comments and reviews posted by other Trakt members.":
    "Bình luận và đánh giá do các thành viên Trakt khác đăng.",
  Compatibility: "Khả năng tương thích",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "Kết nối thư viện Jellyfin, Emby và Plex trên thiết bị này. Thông tin đăng nhập được giữ trong kho bí mật gốc. Mỗi máy chủ có lịch làm mới riêng, và các nội dung đã lưu đệm vẫn dùng được khi máy chủ ngoại tuyến.",
  "Connected. {n} catalogs are available.": "Đã kết nối. Có {n} danh mục.",
  "Continue Watching on Home": "Xem tiếp trên Trang chủ",
  "Continue Watching sources": "Nguồn Xem tiếp",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "Sao chép hình huy hiệu và quy tắc của bạn vào bảng nhớ tạm dưới dạng JSON, sẵn sàng dán vào gist để chia sẻ.",
  "Copy JSON": "Sao chép JSON",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "Sao chép danh sách xem của Harbor sang Trakt, hoặc kéo danh sách xem Trakt về Harbor.",
  "Could not reach that page.": "Không thể truy cập trang đó.",
  "Curated packs and link import": "Gói tuyển chọn và nhập bằng liên kết",
  "Decide whether the genres below apply to movies or to series.":
    "Quyết định các thể loại bên dưới áp dụng cho phim lẻ hay phim bộ.",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "Vùng tối sâu giữ được các mức độ, nên cảnh tối vẫn dễ xem.",
  "Direct media link": "Liên kết phương tiện trực tiếp",
  "Directed by {names}": "Đạo diễn: {names}",
  Display: "Hiển thị",
  Donate: "Ủng hộ",
  "Download folder": "Thư mục tải xuống",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "Đã tải xuống và sẵn sàng dùng. Hãy tải lại để nhận phiên bản mới hơn từ tác giả.",
  Draws: "Hòa",
  Drew: "Hòa",
  Elsewhere: "Nơi khác",
  "Embedded player": "Trình phát nhúng",
  "Enter a full http:// or https:// address.": "Nhập địa chỉ http:// hoặc https:// đầy đủ.",
  Essentials: "Cốt lõi",
  Estimated: "Ước tính",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "Mọi thay đổi trên trang này sẽ hiện ở đây trước. Hình bạn chọn bên dưới nằm trên các hàng giống hệt hàng này.",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Mọi huy hiệu định dạng Harbor có thể hiện trên luồng. Chọn một huy hiệu để đổi hình, ẩn hoặc khôi phục. Thay đổi áp dụng ở mọi nơi có huy hiệu.",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "Mọi khung hình đã lưu sẽ bị xóa. Nhấn lại để xác nhận, hoặc chờ để hủy.",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "Mọi thứ đã lưu đệm sẽ bị xóa. Nội dung nào bạn mở lại sẽ tải lại từ đầu.",
  "Everything else that moves": "Mọi thứ còn lại có chuyển động",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "Mọi thứ được kéo về giữa, nên không có gì làm bạn giật mình vào đêm khuya.",
  "Export again": "Xuất lại",
  "Export failed: {error}": "Xuất không thành công: {error}",
  "Export log": "Xuất nhật ký",
  "Export pack": "Xuất gói",
  "Exporting…": "Đang xuất…",
  "Fade the text back if it sits too hard over bright scenes.":
    "Làm nhạt chữ nếu nó quá chói trên các cảnh sáng.",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "Tệp được lưu vào thư mục đặt theo tên phim hoặc bộ phim thay vì nằm lẫn trong thư mục tải xuống.",
  "Find a stream on a page": "Tìm luồng trên một trang",
  "Find streams": "Tìm luồng",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "Hoàn tất thiết lập trên trang cấu hình, rồi dán URL tệp kê khai mà trang đó đưa lại vào đây.",
  "Follow a club to pin its fixtures and results":
    "Theo dõi một câu lạc bộ để ghim lịch thi đấu và kết quả",
  "Frosts the still image on each unwatched episode in the list.":
    "Làm mờ mờ ảnh tĩnh của từng tập chưa xem trong danh sách.",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "Chế độ đầy đủ đang bật, nên nhật ký, hoạt động của bạn bè và xếp hạng của bạn đều dùng được.",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "Chế độ đầy đủ đăng nhập bằng mật khẩu Letterboxd của bạn để nhật ký, hoạt động của bạn bè và xếp hạng cá nhân cũng dùng được. Mật khẩu chỉ được gửi tới Stremboxd để lấy mã, và Harbor không bao giờ lưu nó.",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "Tài liệu tham khảo đầy đủ về định dạng gói: docs/avatar-packs.md trong kho mã Harbor.",
  GB: "GB",
  GD: "GD",
  GP: "GP",
  "GPU (compatibility)": "GPU (tương thích)",
  "GPU next": "GPU next",
  Graphics: "Đồ họa",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "Nhóm Làm mới cạnh Quay lại ở đầu tiêu đề bộ chọn. Khi tắt, nút nằm ở cuối phía đối diện với Quay lại.",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harbor không lưu trữ và không lập chỉ mục bất kỳ nội dung nào. Các nguồn và tiện ích bổ sung bạn có là do bạn tự chọn cấu hình, và việc sử dụng chúng tuân theo pháp luật nơi bạn ở và điều khoản của các dịch vụ liên quan.",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harbor là một ứng dụng khách độc lập. Harbor không liên kết, không được bảo trợ hay tài trợ bởi Stremio, hoặc bởi bất kỳ công ty, tác giả tiện ích bổ sung hay chủ sở hữu nhãn hiệu nào được nhắc tới trong ứng dụng này. Mọi nhãn hiệu thuộc về chủ sở hữu tương ứng.",
  "Harbor is free and open source software, released under the MIT License.":
    "Harbor là phần mềm tự do nguồn mở, được phát hành theo Giấy phép MIT.",
  "Harbor library": "Thư viện Harbor",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harbor mở 4 yêu cầu song song tới speed.cloudflare.com, bỏ 1,2 giây đầu để TCP slow-start không làm hỏng kết quả, rồi đo cho đến khi đủ 150 MB hoặc 8 giây truyền ổn định.",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harbor chỉ mở địa chỉ bạn dán vào đây và liệt kê các nội dung tìm thấy trong mã nguồn của chính trang đó. Harbor không tìm ở nơi nào khác.",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harbor chọn luồng tốt nhất tìm được và bắt đầu phát ngay.",
  "Harbor picks the size your connection can keep up with.":
    "Harbor chọn kích thước mà kết nối của bạn theo kịp.",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harbor đưa các luồng, bản âm thanh và phụ đề bằng những ngôn ngữ này lên trước. Để trống để chấp nhận mọi ngôn ngữ.",
  "Harbor reads your display and lands between the two.":
    "Harbor đọc màn hình của bạn và chọn mức nằm giữa hai lựa chọn.",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harbor điều chỉnh lời nhắc theo độ dài tập, nên tập ngắn sẽ không hỏi quá sớm. Thanh hiển thị ba phút cuối.",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harbor scrobble lượt phát của bạn lên Trakt và giữ danh sách xem được đồng bộ.",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harbor luôn hiện đầy đủ danh sách luồng để bạn tự chọn.",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harbor thử HTTP, HTTPS, proxy ngược và cổng mặc định của nhà cung cấp. Thông tin đăng nhập được lưu riêng.",
  "Heads-up time": "Thời gian báo trước",
  "Hide email address": "Ẩn địa chỉ email",
  "Hide the code editors": "Ẩn trình soạn thảo mã",
  "Hides the episode name, which often gives the twist away on its own.":
    "Ẩn tên tập, vì tên tập thường tự tiết lộ nội dung bất ngờ.",
  "Hides the synopsis text under each unwatched episode.": "Ẩn phần tóm tắt dưới mỗi tập chưa xem.",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "Giữ Ctrl hoặc Cmd và cuộn để đổi kích thước giao diện Harbor mượt mà. Mục này không thể thay đổi.",
  "Home team": "Đội nhà",
  "How big the handle sits on the timeline while you scrub.":
    "Độ lớn của núm kéo trên thanh thời gian khi bạn tua.",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "Độ tối của lớp chuyển màu phía sau nội dung nổi bật trên Trang chủ. 100% là kiểu cổ điển.",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "Harbor báo trước giờ bắt đầu bao lâu. Harbor quét EPG danh sách phát của bạn mỗi 30 phút.",
  "How heavy the stroke around each letter is.": "Độ dày của nét viền quanh mỗi chữ.",
  "How large every poster card is drawn across Home and search.":
    "Kích thước của mọi thẻ áp phích trên Trang chủ và trong tìm kiếm.",
  "How large subtitles are drawn on the video, at any window size.":
    "Kích thước phụ đề hiển thị trên video, ở mọi kích thước cửa sổ.",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "Thời gian áp phích phóng to và ổn định khi con trỏ đi qua.",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Số tập tự động phát liên tiếp trước khi Harbor tạm dừng để hỏi.",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    'Tần suất Harbor đọc lại chỉ mục thư viện từ {name}. "Thủ công" chỉ làm mới khi bạn nhấn Đồng bộ ngay.',
  "How rounded the corners of every poster card are.": "Độ bo tròn góc của mọi thẻ áp phích.",
  "How solid the panel behind the text looks over the video.":
    "Độ đậm đặc của bảng nền phía sau chữ trên video.",
  "How strongly the buffered part stands out against the rest of the bar.":
    "Mức độ nổi bật của phần đã tải đệm so với phần còn lại của thanh.",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "Cách các nút được gán trong từng ngữ cảnh. Biểu tượng Xbox được liệt kê trước, PlayStation sau. Bố cục này cố định và không thể thay đổi.",
  "How the navigation icons behave.": "Cách các biểu tượng điều hướng hoạt động.",
  "How thick the timeline sits at the bottom of the player.":
    "Độ dày của thanh thời gian ở cuối trình phát.",
  Hue: "Sắc độ",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "Nếu một luồng hoặc trình phát video gặp trục trặc, nhật ký thường chỉ ra nguyên nhân.",
  "Image address": "Địa chỉ hình ảnh",
  "Import from a file": "Nhập từ tệp",
  "Import from a link": "Nhập từ liên kết",
  "Import or export a .json pack": "Nhập hoặc xuất gói .json",
  "Import pack (.json)": "Nhập gói (.json)",
  "Include anime episodes and seasons, even when TV is turned off.":
    "Bao gồm các tập và mùa anime, kể cả khi TV bị tắt.",
  "Include film releases from every source you turned on above.":
    "Bao gồm các phim ra rạp từ mọi nguồn bạn đã bật ở trên.",
  "Include series premieres and new episodes. Anime is counted separately.":
    "Bao gồm các phim bộ mới ra mắt và tập mới. Anime được tính riêng.",
  Independence: "Độc lập",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "Giữ phụ đề hiển thị khi trình phát thu nhỏ thành cửa sổ nổi. Tắt để ẩn chúng ở đó.",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxd yêu cầu thêm một bước. Nhập mã sáu chữ số, rồi kết nối lại.",
  "Licence texts": "Văn bản giấy phép",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "Ứng dụng này có phần mềm GPL nên được phân phối theo GNU GPL, phiên bản 3 trở lên, không có bảo hành. Mã của riêng Harbor theo Giấy phép MIT.",
  "Source code for this version": "Mã nguồn của phiên bản này",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "Nâng phụ đề lên khỏi dải đen letterbox hoặc logo gắn cứng vào hình.",
  "Live TV, {scope}, {minutes} min lead": "TV trực tiếp, {scope}, báo trước {minutes} phút",
  "Loaders, boats, and the bits between screens.":
    "Trình tải, thuyền và những phần giữa các màn hình.",
  "Look any of them up before you give, or find a cause of your own.":
    "Hãy tra cứu từng tổ chức trước khi ủng hộ, hoặc tự tìm một mục đích của riêng bạn.",
  "Low end lifted, for weight on speakers that do not have it.":
    "Nâng âm trầm, tăng độ dày cho loa không có đủ âm trầm.",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "Giảm âm trầm, dịu hơn với loa nhỏ và hàng xóm.",
  "Manage this rule": "Quản lý quy tắc này",
  "Match preview": "Xem trước trận đấu",
  "Match report": "Báo cáo trận đấu",
  "Measure this connection": "Đo kết nối này",
  Meetings: "Cuộc họp",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "Nâng âm trung, để lời thoại nổi hơn nhạc và hiệu ứng.",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "Tên huy hiệu",
  "Name or pattern": "Tên hoặc mẫu",
  "Narrow the list below by rule name or by the pattern text.":
    "Thu hẹp danh sách bên dưới theo tên quy tắc hoặc văn bản mẫu.",
  "Navigation animations": "Hoạt ảnh điều hướng",
  "Needs an API-Sports key. The free plan covers it.": "Cần khóa API-Sports. Gói miễn phí là đủ.",
  "Next match": "Trận tiếp theo",
  "No fixtures on this day.": "Không có trận đấu nào trong ngày này.",
  "No fixtures scheduled": "Không có trận đấu nào được lên lịch",
  "No number": "Không có số",
  "No playable media was found in that page's source.":
    "Không tìm thấy phương tiện phát được trong mã nguồn của trang đó.",
  "No prompt. The episode plays out and stops.": "Không nhắc. Tập phát hết rồi dừng.",
  "No shaping. The track plays exactly as it was mixed.":
    "Không tạo hình. Bản nhạc phát đúng như khi được phối.",
  "No subtitle addons installed yet.": "Chưa cài tiện ích bổ sung phụ đề nào.",
  "No teams available for these competitions yet.": "Chưa có đội nào cho các giải đấu này.",
  "No teams match that search.": "Không có đội nào khớp với tìm kiếm đó.",
  "None of the images in that pack could be loaded.": "Không tải được hình nào trong gói đó.",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "Chưa có. Mục này mở Nguồn phát, nơi cài các tiện ích bổ sung phụ đề.",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "Chưa được xác minh trên macOS. Cần trình kết xuất gpu-next, vốn ổn định trên Windows.",
  "Nothing in this title to badge.": "Không có gì trong nội dung này để gắn huy hiệu.",
  OTL: "OTL",
  "Off the row": "Ra khỏi hàng",
  "On the pad, hold {button} to stop.": "Trên tay cầm, giữ {button} để dừng.",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "Chỉ thẻ được rộng ra. Chữ giữ nguyên kích thước, nên thẻ lớn hơn nghĩa là hình lớn hơn và ít thẻ hơn trên màn hình.",
  "Opens Stremio's donation page in your browser.":
    "Mở trang quyên góp của Stremio trong trình duyệt của bạn.",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Mở stremboxd.com, cầu nối cộng đồng đọc Letterboxd thay mặt Harbor.",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "Mở ba trình soạn thảo cho CSS, JavaScript và lớp phủ HTML. Thay đổi được áp dụng khi bạn gõ.",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "Tùy chọn. Trỏ tới tệp png, webp hoặc svg để hiện hình thay cho huy hiệu chữ.",
  P: "P",
  PCT: "PCT",
  PD: "PD",
  PTS: "PTS",
  "Page metadata": "Siêu dữ liệu trang",
  "Page source": "Mã nguồn trang",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "Dán liên kết tới tệp png, webp hoặc svg. Harbor sẽ dùng nó cho huy hiệu này ở mọi nơi luồng hiện chip định dạng.",
  "Paste from clipboard": "Dán từ bảng nhớ tạm",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "Dán địa chỉ của bất kỳ danh sách Letterboxd công khai nào để thêm nó thành một hàng riêng.",
  "Paste the page address": "Dán địa chỉ trang",
  "Pattern to match": "Mẫu cần khớp",
  "Peek at a title on hover": "Xem nhanh nội dung khi di chuột",
  "Pick a badges.json that is already saved on this computer.":
    "Chọn một tệp badges.json đã lưu trên máy tính này.",
  "Pick as many as you like. With none picked, every genre counts.":
    "Chọn bao nhiêu tùy thích. Nếu không chọn, mọi thể loại đều được tính.",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "Chọn mức giới hạn mà kết nối của bạn duy trì được. Các luồng cần nhiều hơn mức này sẽ xếp thấp hơn, để Harbor không đề xuất những tệp bạn thực sự không phát được.",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "Chọn các câu lạc bộ bạn theo dõi, trận kế tiếp và kết quả gần nhất của họ sẽ được ghim ở đây.",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "Chọn các quốc gia xuất xứ bạn theo dõi. Nếu không chọn, mọi quốc gia đều được tính.",
  "Pick the services you care about. With none picked, every service counts.":
    "Chọn các dịch vụ bạn quan tâm. Nếu không chọn, mọi dịch vụ đều được tính.",
  "Pick which corner of the poster the bookmark sits in.": "Chọn góc áp phích nơi dấu trang nằm.",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Chọn ngôn ngữ Harbor tìm trước, và những ngôn ngữ dự phòng.",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "Chọn người mà quy tắc này theo dõi. Nếu không chọn ai, tất cả những người bạn theo dõi đều được tính.",
  Picked: "Đã chọn",
  "Pin this competition": "Ghim giải đấu này",
  "Play opens the stream list so you pick the release yourself.":
    "Phát sẽ mở danh sách luồng để bạn tự chọn bản phát hành.",
  "Play starts the best-ranked stream straight away.":
    "Phát sẽ bắt đầu luồng xếp hạng cao nhất ngay lập tức.",
  "Player config": "Cấu hình trình phát",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Trỏ Harbor tới liên kết gói được lưu trữ, tải lên hình ảnh của bạn hoặc nhập tệp .zip. Harbor lưu liên kết, nên hình ảnh vẫn thuộc về người tạo ra nó.",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "Đăng cảnh báo lên kênh Discord đã thiết lập ở tab Điểm đến.",
  "Prefer these sources": "Ưu tiên các nguồn này",
  "Previous match": "Trận trước",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "Chế độ công khai đọc tài khoản của bạn chỉ bằng tên người dùng. Bạn có danh sách xem, phim đã thích, phim phổ biến trong tuần và Top 250, không cần mật khẩu.",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Kéo mọi nội dung trong danh sách xem Trakt của bạn về Harbor. Những gì đã lưu sẽ được giữ nguyên.",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Kéo những nội dung bạn xem dở trên Simkl vào hàng, kèm logo Simkl. Yêu cầu tài khoản Simkl đã kết nối.",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Kéo những nội dung bạn xem dở trên Trakt vào hàng, kèm logo Trakt. Yêu cầu tài khoản Trakt đã kết nối.",
  "Puts a small bookmark on posters you have already saved.":
    "Đặt một dấu trang nhỏ trên các áp phích bạn đã lưu.",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "Hiện độ lệch hiện tại trên màn hình khi bạn chỉnh thời gian phụ đề bằng Z hoặc X, để bạn thấy mình đã dịch bao nhiêu.",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Đặt điểm bạn chấm cho một bộ phim ở góc áp phích của phim, ở nơi Letterboxd có điểm của bạn.",
  "Read the source, file an issue, or fork it and send a patch.":
    "Đọc mã nguồn, báo lỗi, hoặc fork và gửi bản vá.",
  "Reading your environment details…": "Đang đọc thông tin môi trường của bạn…",
  "Reading {host}...": "Đang đọc {host}...",
  "Recommended: sign in with Plex": "Khuyên dùng: đăng nhập bằng Plex",
  Red: "Đỏ",
  "Red cards": "Thẻ đỏ",
  "Refresh every": "Làm mới mỗi",
  "Refresh this library": "Làm mới thư viện này",
  "Relay update available": "Có bản cập nhật relay",
  "Remove from your teams": "Xóa khỏi đội của bạn",
  Renderer: "Trình kết xuất",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "Kết xuất mpv trực tiếp để việc phát nằm ngay trong Harbor. Tắt để mở nó trong cửa sổ riêng.",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "Kết xuất phụ đề với độ đậm cao hơn. Tắt để dùng độ đậm thông thường của phông chữ.",
  "Reset size": "Đặt lại kích thước",
  "Resolved from {host}": "Được phân giải từ {host}",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "Đặt con trỏ lên áp phích để xem nhanh điểm đánh giá, cốt truyện và thao tác nhanh mà không cần mở. Mặc định tắt.",
  Role: "Vai trò",
  "Rule is active": "Quy tắc đang hoạt động",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "Bộ quy tắc mang theo cả bộ huy hiệu với cách khớp riêng. Ánh xạ hình chỉ thay hình ảnh của các huy hiệu tích hợp sẵn của Harbor. Mọi thứ được chia sẻ dưới dạng liên kết badges.json cũng nhập vào được ở đây.",
  "Run your own relay": "Tự chạy relay của bạn",
  "Running version {version} of the Watch Together protocol.":
    "Đang chạy phiên bản {version} của giao thức Xem cùng nhau.",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "Đang chạy phiên bản {version}. Relay công khai của Harbor tự cập nhật, nên bạn không cần làm gì.",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "Đang chạy phiên bản {version}. Hãy triển khai lại để nhận các bản sửa lỗi Xem cùng nhau mới nhất. Biểu ngữ trong ứng dụng sẽ biến mất khi phiên bản mới hoạt động.",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Chạy một bài kiểm tra tải xuống ngắn với Cloudflare và hiện kết quả ở đây, để bạn chọn mức giới hạn phù hợp với đường truyền thực tế.",
  "SUBDL API key": "Khóa API SUBDL",
  "SUBDL returns nothing until a key is saved here.":
    "SUBDL sẽ không trả về gì cho đến khi khóa được lưu ở đây.",
  "Saturation and brightness": "Độ bão hòa và độ sáng",
  "Save as SVG": "Lưu dưới dạng SVG",
  "Save the rule": "Lưu quy tắc",
  "Search channels": "Tìm kênh",
  "Search rules": "Tìm quy tắc",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "Tìm kiếm hoạt động không cần khóa. Thêm khóa cho phép Harbor tự căn phụ đề khớp với âm thanh.",
  "See which fixes are already in review before you start on one.":
    "Xem những bản sửa lỗi nào đang được xem xét trước khi bạn bắt đầu làm một bản.",
  "Seek dot": "Chấm tua",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Gửi mọi nội dung trong danh sách xem Harbor của bạn lên Trakt. Có thể chạy lại an toàn, Trakt bỏ qua những gì đã có.",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "Gửi cảnh báo qua bot Telegram đã thiết lập ở tab Điểm đến.",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "Chỉ gửi một lần tới Stremboxd để lấy mã đăng nhập. Harbor không bao giờ giữ nó.",
  "Set as home team": "Đặt làm đội nhà",
  "Shader files": "Tệp shader",
  "Shadow strength": "Độ đậm của bóng",
  "Shots on target": "Cú sút trúng đích",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Hiện một hàng anime trong danh sách muốn xem trên Simkl của bạn.",
  "Show a row of the anime you are part way through.": "Hiện một hàng anime bạn đang xem dở.",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Hiện một hàng phim lẻ trong danh sách muốn xem trên Simkl của bạn.",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Hiện một hàng chương trình trong danh sách muốn xem trên Simkl của bạn.",
  "Show a row of the shows you are part way through.":
    "Hiện một hàng chương trình bạn đang xem dở.",
  "Show email address": "Hiện địa chỉ email",
  "Show the code editors": "Hiện trình soạn thảo mã",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "Hiện phần tô nhạt hơn cho lượng đã tải đệm hoặc tải xuống trước. Tự ẩn khi luồng đã được lưu đệm hoàn toàn (chấm xanh).",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "Biểu tượng thanh bên phát một hoạt ảnh ngắn khi bạn di chuột qua. Tắt để giữ chúng là biểu tượng tĩnh thông thường.",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "Đăng nhập để đồng bộ thư viện, tiện ích bổ sung và lịch sử xem với Stremio.",
  "Sign in with Full mode to use this catalog.":
    "Hãy đăng nhập bằng chế độ Đầy đủ để dùng danh mục này.",
  "Sign out of Stremio": "Đăng xuất khỏi Stremio",
  "Signed in": "Đã đăng nhập",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "Đã đăng nhập với tư cách {email}. Thư viện, tiện ích bổ sung và lịch sử xem của bạn được đồng bộ với Stremio.",
  "Signed in. Enter your server address below.":
    "Đã đăng nhập. Nhập địa chỉ máy chủ của bạn bên dưới.",
  Daily: "Hằng ngày",
  Minutes: "Phút",
  Hours: "Giờ",
  Days: "Ngày",
  Weeks: "Tuần",
  "Refresh interval": "Chu kỳ làm mới",
  "Refresh unit": "Đơn vị làm mới",
  "No collections on these servers.": "Không có bộ sưu tập nào trên các máy chủ này.",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Đăng nhập vào Letterboxd và mở khóa nhật ký, hoạt động của bạn bè và xếp hạng.",
  "Simkl progress": "Tiến trình Simkl",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Các hàng Simkl đang tắt, nên chưa có hàng nào bên dưới hiện trên Trang chủ.",
  "Simple color mode": "Chế độ màu đơn giản",
  "Space in use": "Dung lượng đang dùng",
  Starter: "Cơ bản",
  "Starting soon": "Sắp bắt đầu",
  "Still watching check-in": "Nhắc xác nhận còn đang xem",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "Ngừng đồng bộ trên thiết bị này. Thư viện của bạn vẫn an toàn trong tài khoản Stremio.",
  "Streaming catalogs need a TMDB key": "Danh mục phát trực tuyến cần khóa TMDB",
  "Structured data": "Dữ liệu có cấu trúc",
  "Subsource API key": "Khóa API Subsource",
  "Subsource returns nothing until a key is saved here.":
    "Subsource sẽ không trả về gì cho đến khi khóa được lưu ở đây.",
  "Swap the handle for a sticker, a cat, anything you like.":
    "Đổi núm kéo thành nhãn dán, một chú mèo, hay bất cứ thứ gì bạn thích.",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "Bật hoặc tắt mọi quy tắc mà danh sách đang hiển thị. Khi đang tìm kiếm, chỉ áp dụng cho các kết quả khớp.",
  "Switch relay": "Đổi relay",
  T: "T",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "TMDB, Fanart, TVDB, OMDb và RPDB cung cấp áp phích, hình ảnh và điểm đánh giá. Thêm khóa miễn phí của riêng bạn giúp hình ảnh tải nhanh và đầy đủ hơn.",
  "Test a stream title": "Thử một tiêu đề luồng",
  "That pack could not be imported.": "Không thể nhập gói đó.",
  "That page answered {status} and sent nothing back.":
    "Trang đó trả về {status} và không gửi lại gì.",
  "That page answered {status}, so there was nothing to read.":
    "Trang đó trả về {status}, nên không có gì để đọc.",
  "That page sent back no readable content.": "Trang đó không gửi lại nội dung nào đọc được.",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "Trận chiến cuối cùng đã phát tập cuối, nên nó rời khỏi hàng và quay lại khi có tập mới.",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "Trận chiến cuối cùng vẫn ở trên hàng với đồng hồ đếm ngược màu hổ phách tới tập tiếp theo.",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "Nút Tiếp theo xuất hiện {lead} trước khi kết thúc. Thanh hiển thị ba phút cuối.",
  "The account identifier Stremio uses for your library and addon collection.":
    "Mã định danh tài khoản mà Stremio dùng cho thư viện và bộ sưu tập tiện ích bổ sung của bạn.",
  "The address of the streaming server, including its port.":
    "Địa chỉ của máy chủ phát trực tuyến, kèm cổng.",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "Thanh chạy tới {pct} phần trăm. Mọi thứ vượt quá vạch là phần tăng cường.",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "Giao diện điều khiển abiyyu vẽ cho trình phát: điều khiển phát, phụ đề, shader và các phần còn lại.",
  "The color of the panel behind the text.": "Màu của bảng nền phía sau chữ.",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "Các mức tối nhất bị dồn lại với nhau, đúng như cách màn hình LCD thực sự hoạt động.",
  "The fill color of the subtitle letters themselves.": "Màu tô của chính các chữ phụ đề.",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "Phần được tô của thanh thời gian. Mặc định theo màu nhấn của Harbor.",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Toàn văn mọi giấy phép áp dụng cho phần mềm được phân phối cùng Harbor. Chọn một mục bất kỳ để lưu bản sao.",
  "The handle in your profile address, letterboxd.com/your-name.":
    "Tên người dùng trong địa chỉ hồ sơ của bạn, letterboxd.com/ten-cua-ban.",
  "The principal open source components Harbor is built from.":
    "Các thành phần nguồn mở chính mà Harbor được xây dựng từ đó.",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Bản phát hành mà Harbor theo dõi. Mọi thứ khác trên trang này thu hẹp phạm vi của nó.",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "Bóng giúp tiêu đề và nút dễ đọc. Giảm quá mức thì chữ sẽ bắt đầu chìm vào hình nền.",
  "The sidebar set. Click any one to save the SVG.":
    "Bộ biểu tượng thanh bên. Nhấp vào bất kỳ biểu tượng nào để lưu SVG.",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "Dòng hiển thị nhỏ trên màn hình khi bạn chỉnh thời gian phụ đề bằng Z và X lúc phát. Đồng bộ tự động nằm ở tab Đồng bộ.",
  "The stroke or halo drawn behind the letters.": "Nét viền hoặc quầng sáng vẽ phía sau các chữ.",
  "The text Harbor prints on the badge, for example REMUX.":
    "Chữ Harbor in trên huy hiệu, ví dụ REMUX.",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "Phông chữ này không dùng được cho phụ đề có kiểu (ASS). Hãy nhập lại dưới dạng tệp TTF hoặc OTF.",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "Kiểu chữ dùng để vẽ phụ đề. Thêm tệp TTF, OTF hoặc WOFF của riêng bạn nếu không có kiểu nào phù hợp.",
  "The volume bar stops at 100 percent. No boost is available.":
    "Thanh âm lượng dừng ở 100 phần trăm. Không có tăng cường.",
  "Then notify": "Sau đó thông báo",
  "These organisations provide their services to Harbor at no cost.":
    "Các tổ chức này cung cấp dịch vụ cho Harbor miễn phí.",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "Các hàng này đã bật nhưng bị ẩn khỏi trang chủ của bạn. Chọn Hiện để đưa một hàng trở lại.",
  "This badge is hidden everywhere streams show format chips.":
    "Huy hiệu này bị ẩn ở mọi nơi luồng hiện chip định dạng.",
  "This badge uses art you picked instead of Harbor's default.":
    "Huy hiệu này dùng hình bạn chọn thay vì mặc định của Harbor.",
  "This cannot be undone. You would need to deploy a new relay.":
    "Không thể hoàn tác. Bạn sẽ phải triển khai một relay mới.",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "Thao tác này xóa các mục đó khỏi thư viện của bạn. Phát lại chúng sẽ thêm lại.",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "Lát hình ảnh của riêng bạn dọc thanh thời gian thay vì tô màu trơn.",
  "Titles you are part-way through in your local downloads, even offline.":
    "Nội dung bạn xem dở trong các tệp tải xuống cục bộ, kể cả khi ngoại tuyến.",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Tiến trình Trakt",
  Trigger: "Điều kiện kích hoạt",
  "Turn on AniList comments first.": "Hãy bật bình luận AniList trước.",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "Tắt mục này để giữ quy tắc nhưng tạm ngừng gửi bất cứ gì.",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "Bật mục này và Harbor chỉ theo dõi các kênh TV trực tiếp bạn đã gắn sao. Tắt nghĩa là mọi kênh trong danh sách phát.",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "Bật mục này sẽ thêm các danh mục Letterboxd vào trang chủ và một bảng Letterboxd vào mọi trang phim.",
  "Type any release name here to see what Harbor would badge it with.":
    "Nhập bất kỳ tên bản phát hành nào ở đây để xem Harbor sẽ gắn huy hiệu gì.",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Không dùng được khi Xem tiếp được giữ riêng tư cho từng hồ sơ, vì tiến trình Simkl được chia sẻ giữa mọi hồ sơ trong tài khoản này.",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Không dùng được khi Xem tiếp được giữ riêng tư cho từng hồ sơ, vì tiến trình Trakt được chia sẻ giữa mọi hồ sơ trong tài khoản này.",
  "Unavailable while Continue Watching is kept private to each profile.":
    "Không dùng được khi Xem tiếp được giữ riêng tư cho từng hồ sơ.",
  "Unpin this competition": "Bỏ ghim giải đấu này",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "Lên tới 3840 × 2160 khi nguồn có. Bắt đầu chậm hơn một chút.",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "Tệp tải lên vẫn nằm trên máy tính này. Giữ tệp dưới 250 KB.",
  "Use for this fixture": "Dùng cho trận này",
  "Using these": "Đang dùng",
  "Video element": "Phần tử video",
  "Warming up…": "Đang khởi động…",
  "What the sidebar icons do when you land on them.":
    "Biểu tượng thanh bên làm gì khi bạn chuyển tới chúng.",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "Tên của quy tắc này trong danh sách của bạn. Để trống và Harbor sẽ đặt tên theo điều kiện kích hoạt.",
  "Where Play looks first": "Nơi Phát tìm trước",
  "Where a subtitle line sits across the width of the video.":
    "Vị trí dòng phụ đề theo chiều ngang của video.",
  "Where badges come from": "Huy hiệu đến từ đâu",
  "Yellow cards": "Thẻ vàng",
  "You have not added any favourites yet": "Bạn chưa thêm mục yêu thích nào",
  "Your AniList account": "Tài khoản AniList của bạn",
  "Your Trakt account": "Tài khoản Trakt của bạn",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "Tiến trình tài khoản Harbor của chính bạn. Nguồn chính của hầu hết mọi người.",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "Tùy chọn, trạng thái bố cục và bộ nhớ đệm tra cứu nhỏ của bạn. Xóa bộ nhớ đệm sẽ làm mục này nhỏ lại.",
  at: "lúc",
  icons: "biểu tượng",
  "in 4d 6h": "sau 4 ngày 6 giờ",
  "in {d}d": "sau {d} ngày",
  "in {d}d {h}h": "sau {d} ngày {h} giờ",
  "in {h}h": "sau {h} giờ",
  "in {h}h {m}m": "sau {h} giờ {m} phút",
  "in {m}m": "sau {m} phút",
  "in {n}m": "sau {n} phút",
  "in {n}s": "sau {n} giây",
  "nowhere yet": "chưa có nơi nào",
  "{count} installed. Their results are merged in with everything else.":
    "Đã cài {count}. Kết quả của chúng được gộp với mọi thứ khác.",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{m} trên {n} đang bật",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n} huy hiệu dùng hình bạn chọn thay vì mặc định của Harbor.",
  "{n} badges, by {name}": "{n} huy hiệu, của {name}",
  "{n} films.": "{n} phim.",
  "{n} followed": "{n} đang theo dõi",
  "{n} found": "Tìm thấy {n}",
  "{n} images in that pack could not be loaded.": "Không tải được {n} hình trong gói đó.",
  "{n} seconds": "{n} giây",
  "{n}x card width": "Chiều rộng thẻ x{n}",
  "{trigger}. Sends to {channels}.": "{trigger}. Gửi tới {channels}.",
  "Player controls in Big Picture": "Điều khiển trình phát trong Big Picture",
  Desktop: "Máy tính",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "Tải toàn bộ torrent vào bộ nhớ đệm luồng của Harbor ở chế độ nền khi bạn xem, kể cả lúc tạm dừng, để các bản remux lớn được tải trước. Chỉ P2P: debrid và các luồng HTTPS khác nằm trong bộ nhớ và không bao giờ ghi ra đĩa. Dùng nhiều đĩa và băng thông hơn; được xóa khi bạn chuyển hoặc đóng.",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "Đặt kích thước bộ nhớ đệm theo bộ nhớ của máy tính này: khoảng 1/16 RAM, từ 256 MB đến 1 GB, chia 75% phía trước và 25% phía sau. Khuyên dùng cho hầu hết các kết nối.",
  "Maximum memory used for buffered video, ahead and behind.":
    "Bộ nhớ tối đa dùng cho video đã tải đệm, phía trước và phía sau.",
  "Capped to {size} to protect memory.": "Giới hạn ở {size} để bảo vệ bộ nhớ.",
  "Sign out of Nuvio": "Đăng xuất khỏi Nuvio",
  "Sign in to Nuvio": "Đăng nhập Nuvio",
  "Sign in to Nuvio to open your profile.": "Đăng nhập Nuvio để mở hồ sơ của bạn.",
  "Paused on PublicMetaDB": "Tạm dừng trên PublicMetaDB",
  "Airing soon": "Sắp phát sóng",
  "in {days}d {hours}h": "sau {days} ngày {hours} giờ",
  "in {hours}h {minutes}m": "sau {hours} giờ {minutes} phút",
  "in {minutes}m": "sau {minutes} phút",
  "Browse by Country": "Duyệt theo quốc gia",
  "The canon": "Kinh điển",
  "Layout Style": "Kiểu bố cục",
  "In {n} days": "Sau {n} ngày",
  "In {d}d {h}h {m}m": "Sau {d} ngày {h} giờ {m} phút",
  "In {h}h {m}m": "Sau {h} giờ {m} phút",
  "In {n} min": "Sau {n} phút",
  "My Groups": "Nhóm của tôi",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "Hãy phê duyệt Harbor trong trình duyệt, rồi quay lại đây. Nếu Harbor không tự mở, hãy dùng Mở Harbor trên trang xác nhận hoặc dán mã bên dưới.",
  Nuvio: "Nuvio",
  "Waiting in browser...": "Đang chờ trong trình duyệt...",
  "Sign in with Nuvio": "Đăng nhập bằng Nuvio",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "Mở nuvio.tv/link trong trình duyệt của bạn. Nhập mã hoặc phê duyệt trực tuyến.",
  "Show chapter marks on seekbar": "Hiện dấu chương trên thanh tua",
  "Remove profile PIN": "Xóa mã PIN hồ sơ",
  "Confirm your current PIN to remove protection.": "Xác nhận mã PIN hiện tại để gỡ bảo vệ.",
  "Enter PIN to delete": "Nhập mã PIN để xóa",
  "Nuvio account": "Tài khoản Nuvio",
  "Use primary addons": "Dùng tiện ích bổ sung của hồ sơ chính",
  "Inherit installed addons and providers configured by the primary profile.":
    "Kế thừa các tiện ích bổ sung và nhà cung cấp đã cài do hồ sơ chính cấu hình.",
  "Use separate addons": "Dùng tiện ích bổ sung riêng",
  "Install and configure independent addons and providers for this profile.":
    "Cài và cấu hình các tiện ích bổ sung và nhà cung cấp độc lập cho hồ sơ này.",
  "Pick a 4-digit PIN to lock this profile.": "Chọn mã PIN 4 chữ số để khóa hồ sơ này.",
  "Enter the 4-digit PIN to edit this profile.": "Nhập mã PIN 4 chữ số để chỉnh sửa hồ sơ này.",
  "Set up Live TV to watch these events.": "Hãy thiết lập TV trực tiếp để xem các sự kiện này.",
  "mpv could not start": "mpv không khởi động được",
  "Playing in your mpv": "Đang phát trong mpv của bạn",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "Harbor giữ tiến trình của bạn đồng bộ trong khi phát. Hãy đóng mpv để quay lại đây.",
  "Bringing your Nuvio library?": "Bạn mang thư viện Nuvio sang?",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Kết nối Nuvio để đồng bộ hồ sơ, danh sách xem và tiện ích bổ sung.",
  "Open Nuvio settings": "Mở cài đặt Nuvio",
  "Backdrop mosaic": "Ghép ảnh nền",
  "Backdrop zoom": "Thu phóng ảnh nền",
  "Snapshot {date}": "Ảnh chụp {date}",
  "Inducted {year}": "Được vinh danh năm {year}",
  Credits: "Danh sách tham gia",
  "Essay by {name}": "Bài luận của {name}",
  "Essay from the Library": "Bài luận từ Thư viện",
  "Showing {shown} of {total} from the last snapshot.":
    "Hiện {shown} trên {total} từ ảnh chụp gần nhất.",
  "Spine {n}": "Gáy {n}",
  "Film Registry": "Danh sách phim lưu trữ",
  "One other screen version": "Một phiên bản màn ảnh khác",
  "{n} other screen versions": "{n} phiên bản màn ảnh khác",
  Television: "Truyền hình",
  Private: "Riêng tư",
  "Remove {title} from {list} on PMDB": "Xóa {title} khỏi {list} trên PMDB",
  "Add {title} to {list} on PMDB": "Thêm {title} vào {list} trên PMDB",
  "In PMDB": "Trong PMDB",
  "Add to PMDB": "Thêm vào PMDB",
  "No Season": "Không có mùa",
  "One episode · Apple Podcasts": "Một tập · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n} tập · Apple Podcasts",
  "Based on": "Dựa trên",
  Soundtrack: "Nhạc phim",
  "Discussed on": "Được thảo luận trên",
  "Cinema release": "Ra rạp",
  "Digital release": "Phát hành kỹ thuật số",
  "Remove from {list} on PMDB": "Xóa khỏi {list} trên PMDB",
  "Add to {list} on PMDB": "Thêm vào {list} trên PMDB",
  ShotOnWhat: "ShotOnWhat",
  Digital: "Kỹ thuật số",
  "Shot on": "Quay bằng",
  Camera: "Máy ảnh",
  Cameras: "Máy ảnh",
  Lens: "Ống kính",
  Lenses: "Ống kính",
  "Film stock": "Phim chụp",
  Finish: "Hoàn thiện",
  "Shares crew with 1 other film": "Chung êkíp với 1 phim khác",
  "Shares crew with {n} other films": "Chung êkíp với {n} phim khác",
  "Shares crew with": "Chung êkíp với",
  "Three or more of the same crew": "Ba người trở lên trong cùng êkíp",
  "Same source": "Cùng nguồn",
  "Shares {n} crew": "Chung {n} người trong êkíp",
  "Synced to Nuvio Cloud": "Đã đồng bộ với Nuvio Cloud",
  Setting: "Bối cảnh",
  Period: "Thời kỳ",
  "The series that carried {name} beyond its own borders":
    "Những bộ phim bộ đã đưa {name} vượt ra ngoài biên giới của mình",
  "The films that carried {name} beyond its own borders":
    "Những bộ phim đã đưa {name} vượt ra ngoài biên giới của mình",
  "1 title from {name}": "1 tựa từ {name}",
  "{n} titles from {name}": "{n} tựa từ {name}",
  "The country's biggest names, ranked across their whole careers":
    "Những tên tuổi lớn nhất của đất nước, xếp hạng trên toàn bộ sự nghiệp",
  "The directors from {name}, ranked across their whole careers":
    "Các đạo diễn từ {name}, xếp hạng trên toàn bộ sự nghiệp",
  "Top ten films of {year}": "Mười phim hay nhất năm {year}",
  "Classic layout": "Bố cục cổ điển",
  "Grid layout": "Bố cục lưới",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Đăng nhập tài khoản Nuvio để đồng bộ danh sách xem tiếp và lịch sử xem.",
  "Back to My Groups": "Quay lại Nhóm của tôi",
  "Edit group": "Sửa nhóm",
  "Add to Home": "Thêm vào Trang chủ",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "Xóa nhóm này? Các danh sách gốc trên MDBList và Trakt sẽ không bị thay đổi.",
  "Enter an MDBList or Trakt list URL.": "Nhập URL danh sách MDBList hoặc Trakt.",
  "This list is already in this group.": "Danh sách này đã có trong nhóm.",
  "MDBList or Trakt list URL": "URL danh sách MDBList hoặc Trakt",
  "Add an MDBList or Trakt list to start filling this group.":
    "Thêm một danh sách MDBList hoặc Trakt để bắt đầu lấp đầy nhóm này.",
  "Edit list": "Sửa danh sách",
  "Choose a PNG, JPEG, or WebP image under 10 MB.": "Chọn hình ảnh PNG, JPEG hoặc WebP dưới 10 MB.",
  "Could not read this image.": "Không thể đọc hình ảnh này.",
  "This image is too large. Choose a smaller image.":
    "Hình ảnh này quá lớn. Hãy chọn hình nhỏ hơn.",
  "New group": "Nhóm mới",
  "Use an HTTPS image URL or upload an image.": "Dùng URL hình ảnh HTTPS hoặc tải hình lên.",
  "Group name": "Tên nhóm",
  "Group artwork": "Hình ảnh nhóm",
  "Group artwork preview": "Xem trước hình ảnh nhóm",
  "Leave the image empty to use the Harbor logo.": "Để trống hình ảnh để dùng logo Harbor.",
  "Could not load this list.": "Không thể tải danh sách này.",
  "Back to group": "Quay lại nhóm",
  "This list is empty.": "Danh sách này trống.",
  "Added 1 new title from your folders": "Đã thêm 1 nội dung mới từ các thư mục của bạn",
  "Added {n} new titles from your folders": "Đã thêm {n} nội dung mới từ các thư mục của bạn",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "Tạo nhóm, chọn hình ảnh và sắp xếp các danh sách MDBList và Trakt bên trong.",
  "{n} lists": "{n} danh sách",
  "Unavailable list": "Danh sách không khả dụng",
  "PublicMetaDB list": "Danh sách PublicMetaDB",
  "Default list": "Danh sách mặc định",
  "Set as default": "Đặt làm mặc định",
  "Refresh PublicMetaDB lists": "Làm mới danh sách PublicMetaDB",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "Danh sách PublicMetaDB mặc định của bạn không khả dụng. Hãy chọn một danh sách và đặt làm mặc định.",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    '"Thêm vào PMDB" lưu vào danh sách mặc định của bạn. Duyệt một danh sách khác không làm thay đổi điều đó.',
  'Your first "Add to PMDB" will create a private watchlist.':
    'Lần "Thêm vào PMDB" đầu tiên sẽ tạo một danh sách xem riêng tư.',
  "This PublicMetaDB list is empty.": "Danh sách PublicMetaDB này trống.",
  "{n} in your Nuvio library": "{n} trong thư viện Nuvio của bạn",
  "Release to place": "Thả để đặt",
  "Born today": "Sinh hôm nay",
  "Seen all {total} films": "Đã xem cả {total} phim",
  "Seen {n} of {total} films": "Đã xem {n} trên {total} phim",
  Editing: "Dựng phim",
  "Production Design": "Thiết kế sản xuất",
  "Costume Design": "Thiết kế trang phục",
  "Searching streams": "Đang tìm luồng",
  "Sources unavailable": "Nguồn không khả dụng",
  "The service refused the request, so there was nothing for the plugin to return.":
    "Dịch vụ đã từ chối yêu cầu, nên plugin không có gì để trả về.",
  "No synopsis yet.": "Chưa có tóm tắt nội dung.",
  "Return to playback": "Quay lại phát",
  "You just finished": "Bạn vừa xem xong",
  "Closing in {n}s": "Đóng sau {n} giây",
  "Arrange the plugin tab": "Sắp xếp tab plugin",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "Mục này sắp xếp trang Tất cả plugin. Một plugin riêng lẻ vẫn liệt kê các hàng của nó như nó báo cáo.",
  "No plugin has any rows to arrange.": "Không có plugin nào có hàng để sắp xếp.",
  "All plugins": "Tất cả plugin",
  "Filter plugins...": "Lọc plugin...",
  "Results for {q}": "Kết quả cho {q}",
  "Search the plugins for a title": "Tìm nội dung trong các plugin",
  "No plugin has anything for that title.": "Không có plugin nào có gì cho nội dung đó.",
  "Every row is hidden. Use Arrange to bring one back.":
    "Mọi hàng đều bị ẩn. Dùng Sắp xếp để đưa một hàng trở lại.",
  "No plugin catalogs yet": "Chưa có danh mục plugin nào",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "Cài một plugin có các hàng riêng và chúng sẽ hiện ở đây dưới dạng dải áp phích.",
  "Manage plugins": "Quản lý plugin",
  Anyone: "Bất kỳ ai",
  Selected: "Đã chọn",
  "Account Provider": "Nhà cung cấp tài khoản",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "Chọn dịch vụ phát trực tuyến nào vận hành danh tính, hồ sơ, tiến trình xem và tiện ích bổ sung đang dùng của bạn.",
  "Connected as {email}": "Đã kết nối với tư cách {email}",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Dùng nền tảng đám mây của Stremio. Thư viện, các tiện ích bổ sung phát trực tuyến đã cài và lịch sử xem chính thức của bạn luôn đồng bộ với tài khoản Stremio.",
  "Single cloud account": "Một tài khoản đám mây",
  "Stremio Addon Protocol": "Giao thức tiện ích bổ sung Stremio",
  "Harbor local profiles": "Hồ sơ cục bộ Harbor",
  "Connect Stremio": "Kết nối Stremio",
  "Select Stremio": "Chọn Stremio",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Dùng nền tảng đám mây của Nuvio. Đồng bộ tối đa 6 hồ sơ đám mây, khóa PIN phía máy chủ, Xem tiếp riêng cho từng hồ sơ và tiện ích bổ sung kế thừa từ hồ sơ chính.",
  "6 cloud profiles": "6 hồ sơ đám mây",
  "Cloud PIN protection": "Bảo vệ PIN trên đám mây",
  "Isolated continue watching": "Xem tiếp tách biệt",
  "Connect Nuvio": "Kết nối Nuvio",
  "Select Nuvio": "Chọn Nuvio",
  "How Account Provider works:": "Cách Nhà cung cấp tài khoản hoạt động:",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "Việc chọn nhà cung cấp sẽ chuyển hồ sơ, lịch sử xem và tiện ích bổ sung của bạn sang hệ sinh thái của nhà cung cấp đó. Cả hai tài khoản vẫn được xác thực để bạn có thể chuyển đổi qua lại bất cứ lúc nào mà không mất dữ liệu.",
  "Profile name is synced directly with your Nuvio account.":
    "Tên hồ sơ được đồng bộ trực tiếp với tài khoản Nuvio của bạn.",
  "Reset to Nuvio avatar": "Đặt lại về ảnh đại diện Nuvio",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "Đăng nhập hoặc liên kết qua nuvio.tv/link để đồng bộ hồ sơ, danh sách xem và tiện ích bổ sung.",
  "Connected to Nuvio": "Đã kết nối với Nuvio",
  "Nuvio Account ID": "ID tài khoản Nuvio",
  "Unique identifier for your Nuvio cloud account.":
    "Mã định danh duy nhất cho tài khoản đám mây Nuvio của bạn.",
  "Stops syncing with your Nuvio account on this device.":
    "Ngừng đồng bộ với tài khoản Nuvio trên thiết bị này.",
  "Sync with Nuvio Profile": "Đồng bộ với hồ sơ Nuvio",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "Liên kết hồ sơ Harbor này ({name}) với một ô hồ sơ đám mây Nuvio cụ thể. Tiến trình xem và Xem tiếp sẽ được giữ riêng cho hồ sơ này.",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvio hỗ trợ tối đa 6 hồ sơ đám mây với Xem tiếp tách biệt, tiện ích bổ sung đồng bộ và khóa PIN.",
  "Connect Nuvio account": "Kết nối tài khoản Nuvio",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "Chọn một hồ sơ để chuyển. Bạn có thể sửa chi tiết và cài đặt của hồ sơ chính mình.",
  "Sync profiles now": "Đồng bộ hồ sơ ngay",
  "Syncing...": "Đang đồng bộ...",
  "Nuvio collection": "Bộ sưu tập Nuvio",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "Hãy kết nối tài khoản Nuvio trước. Các tiện ích bổ sung đã cài của bạn được đồng bộ từ đó.",
  "Pulled from your Nuvio account.": "Lấy từ tài khoản Nuvio của bạn.",
  "Addon collection mode": "Chế độ bộ sưu tập tiện ích bổ sung",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Chọn việc Nuvio dùng các tiện ích bổ sung tách biệt của riêng nó hay gộp với thư viện Stremio của bạn.",
  "Maintain separate addons": "Giữ tiện ích bổ sung riêng",
  Isolated: "Tách biệt",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Giữ một danh sách tiện ích bổ sung độc lập cho Nuvio. Tiện ích bổ sung Stremio được giữ riêng và sẽ không lẫn vào các trang Nuvio hay nguồn luồng khi phát.",
  "Display combined addons": "Hiện tiện ích bổ sung kết hợp",
  "With tags": "Có thẻ",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "Hiện cả tiện ích bổ sung Nuvio và Stremio cùng nhau trong thư viện, với thẻ nguồn gốc [Nuvio] và [Stremio] trong trình quản lý Tiện ích bổ sung và các nguồn phát trực tuyến.",
  "Privileges for secondary profiles": "Đặc quyền cho hồ sơ phụ",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "Theo mặc định, hồ sơ phụ chỉ có thể tùy chỉnh hồ sơ và tùy chọn của riêng mình. Bạn có thể cấp cho hồ sơ phụ quyền thực hiện các thao tác quản trị bên dưới.",
  "Allow adding new profiles": "Cho phép thêm hồ sơ mới",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "Hiện nút '+ Thêm hồ sơ' trong Cài đặt và 'Ai đang xem' cho hồ sơ phụ.",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    'Tệp này nằm trong OneDrive. Nếu "Files On-Demand" đang bật, tệp chỉ là phần giữ chỗ trên đám mây cho đến khi được tải xuống. Nhấp chuột phải vào tệp trong Finder và chọn',
  "Allow configuring the profile prompt": "Cho phép cấu hình lời nhắc hồ sơ",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Cho phép hồ sơ phụ thay đổi thời điểm Harbor hỏi ai đang xem và có phát âm thanh hồ sơ hay không.",
  "Allow switching account provider": "Cho phép đổi nhà cung cấp tài khoản",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "Cho phép hồ sơ phụ vào tab Nhà cung cấp tài khoản và chuyển giữa chế độ Stremio và Nuvio.",
  "Allow managing Harbor account": "Cho phép quản lý tài khoản Harbor",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "Cho phép hồ sơ phụ vào tab tài khoản Harbor để xem trạng thái đồng bộ và quản lý thông tin xác thực đám mây.",
  "Allow managing Stremio & Nuvio account": "Cho phép quản lý tài khoản Stremio & Nuvio",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "Cho phép hồ sơ phụ vào tab tài khoản Stremio hoặc Nuvio để xem thông tin xác thực, ánh xạ hồ sơ, liên kết cài đặt và tiện ích bổ sung đã đồng bộ.",
  "Allow signing out of Stremio & Nuvio from menu": "Cho phép đăng xuất Stremio & Nuvio từ menu",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "Cho phép hồ sơ phụ ngắt kết nối hoặc đăng xuất tài khoản Stremio hoặc Nuvio gốc từ menu hồ sơ ở góc trên bên phải.",
  "Account provider": "Nhà cung cấp tài khoản",
  "Accessible for primary profile": "Có thể truy cập với hồ sơ chính",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "Cài đặt nhà cung cấp tài khoản cho phép chuyển giữa Stremio và Nuvio. Thao tác này chỉ dành cho hồ sơ chính.",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Việc quản lý tài khoản đám mây chính của Harbor chỉ dành cho hồ sơ chính.",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Thông tin xác thực tài khoản Nuvio, ánh xạ ô hồ sơ và tiện ích bổ sung đám mây chỉ dành cho hồ sơ chính.",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Thông tin xác thực tài khoản Stremio, liên kết cài đặt và tiện ích bổ sung đã đồng bộ chỉ dành cho hồ sơ chính.",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "Để vào cài đặt tài khoản quản trị, hãy chuyển sang hồ sơ chính hoặc nhờ hồ sơ chính bật quyền trong Cài đặt > Hồ sơ > Đặc quyền cho hồ sơ phụ.",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Kết nối tài khoản Nuvio để đồng bộ tiến trình xem, ô hồ sơ và tiện ích bổ sung.",
  "Harbor pulls addons configured in your Nuvio profile.":
    "Harbor lấy các tiện ích bổ sung đã cấu hình trong hồ sơ Nuvio của bạn.",
  "Smoothed frame rate": "Tốc độ khung hình đã làm mượt",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "Nhân đôi là sạch nhất: phim 24fps thành đúng 48, nên mọi khung hình cách đều nhau. 60 cố định chia 24 không đều và là nguyên nhân thường gặp của hiện tượng nhấp nháy hoặc chuyển động bị xé.",
  "Turn on SVP above to choose the frame rate.": "Hãy bật SVP ở trên để chọn tốc độ khung hình.",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "Khớp màn hình",
  "Autoplay trailer resolution": "Độ phân giải đoạn giới thiệu tự phát",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "Độ phân giải cho các đoạn giới thiệu tự phát trên Trang chủ và trang chi tiết. Độ phân giải cao hơn có thể mất nhiều thời gian hơn để bắt đầu.",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "Ngôn ngữ ưu tiên cho tên anime hiển thị trên thẻ, trong bộ chọn và trong trạng thái Discord của bạn.",
  "Nuvio library": "Thư viện Nuvio",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "Tiến trình tài khoản Nuvio của chính bạn. Nguồn chính của hầu hết mọi người.",
  "PublicMetaDB progress": "Tiến trình PublicMetaDB",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "Kéo những nội dung bạn xem dở trên PublicMetaDB vào hàng, kèm logo PublicMetaDB. Yêu cầu tài khoản PublicMetaDB đã kết nối.",
  "Keep folders up to date": "Luôn cập nhật các thư mục",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "Kiểm tra các thư mục đã có trong thư viện khi bạn mở và thêm bất cứ thứ gì mới tìm thấy. Nội dung bạn đã có được giữ nguyên, kể cả những mục bạn đã sửa bằng Nhận dạng.",
  "mpv window": "Cửa sổ mpv",
  "External player": "Trình phát bên ngoài",
  "Play in my own mpv": "Phát bằng mpv của riêng tôi",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "Mở video trong mpv bạn đã cài, với mpv.conf, script và phím của riêng bạn. Harbor theo dõi nó để lưu tiến trình và đánh dấu các tập đã xem.",
  "mpv location": "Vị trí mpv",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "Chương trình mpv cần mở. Để trống để dùng mpv trong PATH của bạn.",
  "mpv options": "Tùy chọn mpv",
  "Extra command line options passed to mpv. Optional.":
    "Các tùy chọn dòng lệnh bổ sung truyền cho mpv. Tùy chọn.",
  "Picture in picture": "Hình trong hình",
  "Picture in picture style": "Kiểu hình trong hình",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "Đổi kích thước thu nhỏ chính cửa sổ Harbor, nên ứng dụng thu nhỏ theo. Tách rời chuyển video sang cửa sổ nổi riêng và trả Harbor lại cho bạn, để bạn tiếp tục duyệt trong khi video phát.",
  Resize: "Đổi kích thước",
  Detached: "Tách rời",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "Harbor không thể khởi động môi trường chạy mà các tiện ích mở rộng Android cần. Hãy cài lại Harbor, hoặc cài Java 17 trở lên, rồi thử lại.",
  "Plugins are disabled for this installation.": "Plugin bị tắt cho bản cài đặt này.",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "Đây có vẻ không phải kho plugin. Harbor đọc tệp kê khai plugin, tệp kê khai script nhà cung cấp và kho tiện ích mở rộng Android của chính mình.",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "Đó là liên kết ứng dụng, không phải địa chỉ web. Hãy mở kho trong trình duyệt và dán liên kết https tới tệp JSON của nó.",
  "This kind of extension can only be installed in the desktop app.":
    "Loại tiện ích mở rộng này chỉ cài được trong ứng dụng máy tính.",
  "Could not install: {error}": "Không thể cài đặt: {error}",
  "Stopped after {n} failures.": "Đã dừng sau {n} lần thất bại.",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "Plugin tìm luồng trên các trang mà Harbor không biết. Mọi thứ ở đây đều do bạn cài, từ các kho bạn chọn.",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "Tạm dừng hoặc tiếp tục mọi plugin cùng lúc mà không gỡ gì. Công tắc bên dưới quyết định nơi chúng được hỏi.",
  "Use plugins outside the Plugins page": "Dùng plugin ngoài trang Plugin",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "Cho phép tiện ích mở rộng Android, vốn có các hàng riêng, cũng được hỏi từ Trang chủ, Khám phá, Danh mục, tìm kiếm và nút Phát. Plugin không có hàng riêng thì không còn nơi nào khác để tìm thấy, nên nó luôn được hỏi.",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "Cho phép tự động tải xuống và tải trước tập tiếp theo cũng hỏi plugin. Tắt để giữ plugin ngoài các tác vụ nền.",
  "Show languages on plugin posters": "Hiện ngôn ngữ trên áp phích plugin",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "Một số plugin đặt tên mục theo mọi thứ nó có, nên ngôn ngữ nằm trong tiêu đề. Harbor đọc lại chúng và gắn huy hiệu lên áp phích. Chỉ hiện khi plugin cung cấp.",
  "Show quality on plugin posters": "Hiện chất lượng trên áp phích plugin",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "Gắn huy hiệu các độ phân giải mà mục của plugin nêu tên, cao nhất trước, và đếm phần còn lại. Chỉ hiện khi plugin cung cấp.",
  "Refresh all": "Làm mới tất cả",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Chạy mọi plugin mà Harbor đã ngừng dùng. Plugin nào phản hồi sẽ quay lại; những plugin khác vẫn tạm dừng.",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "Dán liên kết tệp kê khai của một kho bạn tin tưởng. Harbor đọc các kho plugin, kho script nhà cung cấp và kho tiện ích mở rộng Android của chính mình như vốn có, và không cài gì cho đến khi bạn chọn.",
  "Reopen playing broadcasts after changing this setting.":
    "Hãy mở lại các chương trình đang phát sau khi đổi cài đặt này.",
  "Please enter your PublicMetaDB API key": "Vui lòng nhập khóa API PublicMetaDB của bạn",
  "Invalid API key or unable to reach PublicMetaDB":
    "Khóa API không hợp lệ hoặc không thể kết nối PublicMetaDB",
  "Connection failed. Check your network or API key":
    "Kết nối thất bại. Hãy kiểm tra mạng hoặc khóa API",
  "Connection verified": "Đã xác minh kết nối",
  "Connection failed": "Kết nối thất bại",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "Theo dõi lịch sử xem và đồng bộ điểm tiếp tục phát với PublicMetaDB. Hãy tạo khóa API trong cài đặt hồ sơ PublicMetaDB để kết nối.",
  "Username (optional)": "Tên người dùng (tùy chọn)",
  "e.g. username": "ví dụ: tên người dùng",
  "API Key": "Khóa API",
  "Hide key": "Ẩn khóa",
  "Show key": "Hiện khóa",
  "Connect PublicMetaDB": "Kết nối PublicMetaDB",
  "Get an API key": "Lấy khóa API",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harbor sẽ scrobble tiến trình phát và đồng bộ lịch sử xem với PublicMetaDB.",
  "Tracking & Scrobble": "Theo dõi & Scrobble",
  "Scrobble playback progress": "Scrobble tiến trình phát",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "Tự động lưu điểm tiếp tục phát và đánh dấu các mục đã xem xong trong PublicMetaDB khi bạn xem.",
  "Show in Continue Watching": "Hiện trong Xem tiếp",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "Đưa điểm tiếp tục phát của PublicMetaDB vào dải Xem tiếp trên Trang chủ của Harbor.",
  "Account & Connection": "Tài khoản & Kết nối",
  "PublicMetaDB username": "Tên người dùng PublicMetaDB",
  "Profile linked to publicmetadb.com/u/{username}":
    "Hồ sơ được liên kết tới publicmetadb.com/u/{username}",
  "Set your username to link directly to your public profile.":
    "Đặt tên người dùng để liên kết trực tiếp tới hồ sơ công khai của bạn.",
  "Set username": "Đặt tên người dùng",
  "Verify connection": "Xác minh kết nối",
  "Test that your stored API key is still valid and reachable.":
    "Kiểm tra khóa API đã lưu của bạn còn hợp lệ và truy cập được hay không.",
  "Testing...": "Đang kiểm tra...",
  "Test Connection": "Kiểm tra kết nối",
  "Disconnect PublicMetaDB?": "Ngắt kết nối PublicMetaDB?",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "Việc scrobble phát và đồng bộ điểm tiếp tục phát với PublicMetaDB sẽ dừng cho hồ sơ này.",
  "Choose trailer playback quality.": "Chọn chất lượng phát đoạn giới thiệu.",
  Seconds: "Giây",
  sec: "giây",
  "More like this at the end": "Nội dung tương tự ở cuối",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "Hiện đề xuất khi phim lẻ, tập cuối của phim bộ hoặc phim anime kết thúc. Ở phần cuối, thẻ lấp đầy màn hình; trước khi kết thúc, phim thu nhỏ vào góc và tiếp tục phát phía sau.",
  "Custom lead time": "Thời gian báo trước tùy chỉnh",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "Nhập thời gian chính xác tối đa 30 phút. Chỉ nhập phút thì giây tính là 00; chỉ nhập giây thì phút tính là 0.",
  Countdown: "Đếm ngược",
  "Act automatically if nothing is chosen before time runs out.":
    "Tự động thực hiện nếu không có lựa chọn nào trước khi hết thời gian.",
  "Countdown length": "Thời lượng đếm ngược",
  "How long Harbor waits before acting on the countdown.":
    "Harbor chờ bao lâu trước khi hành động theo đếm ngược.",
  "{n}s": "{n} giây",
  "When the countdown ends": "Khi đếm ngược kết thúc",
  "Close the player, or start whichever recommendation is focused.":
    "Đóng trình phát, hoặc bắt đầu đề xuất đang được chọn.",
  "Play focused": "Phát mục đang chọn",
  "Episode and season metadata": "Siêu dữ liệu tập và mùa",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "Danh sách tập, chi tiết mùa và tham chiếu hình ảnh đã lưu đệm. Được dựng lại khi bạn duyệt.",
  "{n} entries": "{n} mục",
  "{n} cache hits": "{n} lượt trúng bộ nhớ đệm",
  "{n} cache misses": "{n} lượt trượt bộ nhớ đệm",
  "Poster thumbnails": "Ảnh thu nhỏ áp phích",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "Ảnh thu nhỏ và áp phích của tập, giữ tối đa 30 ngày trong giới hạn 2 GB. Được dựng lại khi bạn duyệt.",
  "{size} across {n} files": "{size} trong {n} tệp",
  "How often Harbor re-reads this library automatically.":
    "Tần suất Harbor tự động đọc lại thư viện này.",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "Nếu bạn định gửi gì đó, hãy gửi cho Stremio ở trên, hoặc một trong các tổ chức từ thiện bên dưới. Họ đều làm được nhiều điều tốt đẹp hơn với khoản đó.",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Ủng hộ Stremio, hoặc quyên góp cho bất kỳ tổ chức từ thiện nào bên dưới, và huy hiệu sẽ xuất hiện trên hồ sơ của bạn.",
  Halloween: "Halloween",
  "Temporary seasonal settings for Spooktober.": "Cài đặt theo mùa tạm thời cho Spooktober.",
  "Spooktober banner": "Biểu ngữ Spooktober",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "Ẩn biểu ngữ, giữ nhỏ ở góc trên bên phải của phần nổi bật, hoặc hiện biểu ngữ đầy đủ bên dưới phần nổi bật.",
  "Small - Top Right": "Nhỏ - Góc trên bên phải",
  "Below hero": "Dưới phần nổi bật",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "Đổi kích thước tiêu đề hàng, tiêu đề dưới thẻ áp phích và tiêu đề trình phát một cách độc lập. Bạn cũng có thể đặt tên phim bộ lên trước tiêu đề trình phát thay vì tên tập.",
  "Card title size": "Cỡ tiêu đề thẻ",
  "Movie and TV show titles beneath poster cards.":
    "Tiêu đề phim lẻ và chương trình TV bên dưới thẻ áp phích.",
  "Card title preview": "Xem trước tiêu đề thẻ",
  "The Lord of the Rings: The Fellowship of the Ring":
    "Chúa tể những chiếc nhẫn: Hiệp hội nhẫn thần",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Hãy đăng nhập Nuvio trước để Harbor biết cần đồng bộ danh sách xem nào.",
  "Prize pool": "Tổng giải thưởng",
  "Match list only; bracket structure is not available for this title.":
    "Chỉ có danh sách trận đấu; không có cấu trúc nhánh đấu cho tựa này.",
  "Race time": "Thời gian đua",
  "Average speed (mph)": "Tốc độ trung bình (mph)",
  Leader: "Dẫn đầu",
  "Full score": "Tỷ số chung cuộc",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "Đã xóa trên thiết bị này. Không thể xóa một số tiến trình phát của nhà cung cấp.",
  "Also clear provider playback progress": "Cũng xóa tiến trình phát của nhà cung cấp",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "Khi bạn loại bỏ một thẻ Xem tiếp, cũng xóa vị trí phát đã lưu của nó khỏi mọi nhà cung cấp đã kết nối. Lịch sử xem, xếp hạng và trạng thái danh sách xem không thay đổi.",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "Danh sách phát này không có nguồn lịch phát sóng. Hãy thêm URL EPG để xem danh sách chương trình.",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "Không có lịch phát sóng. Hãy kiểm tra nguồn EPG hoặc làm mới danh sách phát.",
  "Move subtitles above player controls": "Đưa phụ đề lên trên các nút điều khiển trình phát",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "Nâng phụ đề lên khi các nút điều khiển trình phát đang hiện để chúng không che phụ đề. Phụ đề bạn đã đặt cao hơn vẫn giữ nguyên vị trí.",
  "Seekr · preview thumbnails": "Seekr · ảnh xem trước",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "Tùy chọn. Dán khóa API Seekr miễn phí của riêng bạn để hiện ảnh xem trước của Seekr trước và quay về trickplay FFmpeg cục bộ khi Seekr không có kết quả khớp. Để trống để chỉ dùng bản xem trước cục bộ.",
  "Get a key at seekr.tv": "Lấy khóa tại seekr.tv",
  "Seekr preview thumbnails": "Ảnh xem trước Seekr",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    '"{title}" sẽ bị xóa khỏi Xem tiếp và được đánh dấu Đã bỏ trên các trình theo dõi đã kết nối có hỗ trợ.',
  "Allow playing unreleased episodes": "Cho phép phát các tập chưa phát hành",
  "Also remove hardcoded styling": "Cũng gỡ kiểu định dạng được gắn cứng",
  "Auto pre-download next episode": "Tự động tải trước tập tiếp theo",
  "Automatic (audio track)": "Tự động (bản âm thanh)",
  "Automatic (Silero → Moonshine)": "Tự động (Silero → Moonshine)",
  "Automatic next-episode downloads turned off": "Đã tắt tự động tải xuống tập tiếp theo",
  "Automatic next-episode downloads turned on": "Đã bật tự động tải xuống tập tiếp theo",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "Tự động dùng Silero trước, rồi Moonshine khi cần. Moonshine trực tiếp bỏ qua việc khớp thời gian Silero cho các bài kiểm tra Đồng bộ từ phát.",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "Tự động dùng bản âm thanh đang được chọn. Không bao giờ đoán từ phụ đề hay tải mô hình khi chưa được chấp thuận. Hãy ghi đè nếu bản âm thanh có siêu dữ liệu ngôn ngữ sai.",
  "Award badge": "Huy hiệu giải thưởng",
  "Award display mode": "Chế độ hiển thị giải thưởng",
  "Award tabs": "Thẻ giải thưởng",
  "Cached pages": "Trang đã lưu đệm",
  "Catalogs only": "Chỉ danh mục",
  "Checking Moonshine…": "Đang kiểm tra Moonshine…",
  "Checking speech model…": "Đang kiểm tra mô hình giọng nói…",
  "Choose external subtitle for Auto sync": "Chọn phụ đề bên ngoài cho Tự động đồng bộ",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "Chọn cách hiện các giải thưởng đã giành trên thẻ. Thẻ giải thưởng TV luôn hiện ở trên cùng.",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "Chọn cách hiện các giải thưởng đã giành trên thẻ. Bạn có thể đặt vị trí thẻ giải thưởng bên dưới.",
  "Connecting to model server…": "Đang kết nối tới máy chủ mô hình…",
  "Could not find a source for the next episode.": "Không tìm thấy nguồn cho tập tiếp theo.",
  "Could not prepare the next-episode download.":
    "Không thể chuẩn bị lượt tải xuống tập tiếp theo.",
  "Could not start the next-episode download.": "Không thể bắt đầu tải xuống tập tiếp theo.",
  "Couldn't prepare this download. Try another source.":
    "Không thể chuẩn bị lượt tải xuống này. Hãy thử nguồn khác.",
  "Couldn't start this download. Try another source.":
    "Không thể bắt đầu lượt tải xuống này. Hãy thử nguồn khác.",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "Tạo các mục tại đây, rồi chọn một mục Trang chủ khi chỉnh sửa nhóm. Dùng Tùy chỉnh Trang chủ để sắp xếp các hàng.",
  "Done selecting": "Xong chọn",
  "Download {language} model": "Tải mô hình {language}",
  "Download a Moonshine language model?": "Tải mô hình ngôn ngữ Moonshine?",
  "Download completed": "Đã tải xuống xong",
  "Download language model": "Tải mô hình ngôn ngữ",
  "Download model": "Tải mô hình",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "Chỉ tải những ngôn ngữ bạn muốn. Mô hình được giữ lại giữa các phiên phát; đổi ngôn ngữ không kích hoạt tải xuống. Silero hoạt động mà không cần mô hình Moonshine.",
  "Download preparation timed out. Choose another source.":
    "Việc chuẩn bị tải xuống đã hết thời gian chờ. Hãy chọn nguồn khác.",
  "Download queued · {pct}%": "Đã xếp hàng tải xuống · {pct}%",
  "Downloading model": "Đang tải mô hình",
  "Drop show": "Bỏ phim bộ",
  "Drop show?": "Bỏ phim bộ này?",
  "Dropped {title}": "Đã bỏ {title}",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "Phụ đề nhúng đổi kích thước giữa các nội dung, hoặc hiện ô trống? Hãy chọn Dùng kiểu của tôi. Nếu chữ vẫn giữ phông hoặc màu riêng, hãy bật Cũng gỡ kiểu định dạng được gắn cứng. Với ô trống, hãy chọn thêm Arabic trong Phông chữ.",
  "Estimated timing applied": "Đã áp dụng thời gian ước tính",
  "Failed to transfer primary profile.": "Không thể chuyển hồ sơ chính.",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "Không thể chuyển hồ sơ chính. Hãy kiểm tra thông tin xác thực và thử lại.",
  Fast: "Nhanh",
  Feed: "Nguồn cấp",
  "Find external subtitles for Auto sync": "Tìm phụ đề bên ngoài cho Tự động đồng bộ",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "Áp kích thước, phông chữ và màu của bạn lên phụ đề có kiểu để mọi tệp trông đồng nhất. Tốt nhất cho tiếng Ả Rập hoặc phụ đề hiện ô trống.",
  "Hide advanced": "Ẩn nâng cao",
  "Hide group title on Home": "Ẩn tiêu đề nhóm trên Trang chủ",
  "Home section": "Mục Trang chủ",
  "Home sections": "Các mục Trang chủ",
  "Install Moonshine test runtime": "Cài môi trường chạy thử Moonshine",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "Đã cài cục bộ. Mô hình được dùng cho các lần đồng bộ phụ đề khó.",
  "Installed size": "Dung lượng đã cài",
  "Keep the file's look": "Giữ nguyên kiểu của tệp",
  "Language model installed": "Đã cài mô hình ngôn ngữ",
  "Language model not installed": "Chưa cài mô hình ngôn ngữ",
  "Language model to manage": "Mô hình ngôn ngữ cần quản lý",
  "Listening to playback": "Đang nghe âm thanh đang phát",
  "Manage Moonshine models": "Quản lý mô hình Moonshine",
  "Manually stopped for this episode": "Đã dừng thủ công cho tập này",
  "Match my size": "Khớp kích thước của tôi",
  "Matched embedded subtitles": "Đã khớp phụ đề nhúng",
  "Matching source": "Nguồn khớp",
  "Moonshine direct (testing)": "Moonshine trực tiếp (thử nghiệm)",
  "Moonshine language": "Ngôn ngữ Moonshine",
  "Moonshine language selection": "Chọn ngôn ngữ Moonshine",
  "Moonshine operation failed": "Thao tác Moonshine thất bại",
  "Moonshine's manual language override is set to":
    "Ghi đè ngôn ngữ thủ công của Moonshine được đặt thành",
  "New Home section": "Mục Trang chủ mới",
  "Next episode downloaded": "Đã tải xuống tập tiếp theo",
  "Next episode: no matching source found": "Tập tiếp theo: không tìm thấy nguồn khớp",
  "No award": "Không có giải thưởng",
  "No downloadable next-episode source is available.":
    "Không có nguồn tập tiếp theo nào có thể tải xuống.",
  "No matching release found for the next episode.":
    "Không tìm thấy bản phát hành khớp cho tập tiếp theo.",
  "No matching source": "Không có nguồn khớp",
  "Not available while only the font changes.": "Không khả dụng khi chỉ đổi phông chữ.",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "Mặc định bật: Xem tiếp cho phép bạn phát tập tiếp theo kể cả khi ngày phát hành còn ở tương lai. Tắt để chặn Phát cho đến khi tập được phát sóng. Đồng hồ đếm ngược và nhãn Sắp ra mắt vẫn hiện trong cả hai trường hợp.",
  "On still-airing series": "Với phim bộ đang phát sóng",
  "On the TV": "Trên TV",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "Tải xuống một lần, tùy chọn. Nhận dạng giọng nói chạy trên thiết bị của bạn; mô hình được giữ qua các lần cập nhật ứng dụng.",
  "Pre-download notifications": "Thông báo tải trước",
  "Pre-download skipped to protect the currently playing torrent.":
    "Đã bỏ qua tải trước để bảo vệ torrent đang phát.",
  "Pre-downloading {episode}": "Đang tải trước {episode}",
  "Preparing in the background": "Đang chuẩn bị ở chế độ nền",
  "Primary profile PIN": "PIN hồ sơ chính",
  "Processing Moonshine request…": "Đang xử lý yêu cầu Moonshine…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDB sẽ đánh dấu phim bộ này là Đã bỏ, xóa khỏi danh sách xem PMDB của bạn nếu có, và xóa tiến trình tiếp tục đã lưu. Lịch sử các tập đã xem được giữ lại.",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "Phụ đề tham chiếu gợi ý nên dịch thời gian, nhưng không thể xác minh bằng âm thanh video. Hãy xác nhận thời gian trước khi giữ lại.",
  "Remove model": "Gỡ mô hình",
  "Remove section": "Xóa mục",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "Gỡ các thẻ mà phụ đề gắn cứng cho từng dòng, như phông chữ hoặc màu riêng. Cần khi Dùng kiểu của tôi không làm đổi chữ. Làm hỏng chữ biển hiệu và karaoke.",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "Xóa một mục sẽ chuyển các nhóm của nó về Nhóm của tôi. Nhóm và danh sách của bạn được giữ lại.",
  "Searching in the background": "Đang tìm ở chế độ nền",
  "Section name": "Tên mục",
  "Select best available source automatically": "Tự động chọn nguồn tốt nhất có sẵn",
  "Select downloads for {title}": "Chọn lượt tải xuống cho {title}",
  "Select multiple": "Chọn nhiều",
  "Selected downloads": "Lượt tải xuống đã chọn",
  "Show in": "Hiện trong",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "Hiện Nội dung tương tự sau tập mới phát sóng gần nhất, kể cả khi các tập tương lai đã được liệt kê. Nó vẫn sẽ không hiện trước tập mới phát sóng gần nhất.",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "Hiện logo phim lẻ hoặc phim bộ thay cho tên ở đầu trình phát khi có hình ảnh.",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Silero vẫn có thể đồng bộ mà không cần nó. Mô hình này chỉ tải khi bạn đồng ý. Nếu ngôn ngữ âm thanh sai, hãy đổi ghi đè của Moonshine trong Cài đặt.",
  "Speech engine": "Công cụ giọng nói",
  "Speech engine (testing)": "Công cụ giọng nói (thử nghiệm)",
  "Speech model operation failed": "Thao tác mô hình giọng nói thất bại",
  "Sync from playback": "Đồng bộ từ phát",
  "Target profile PIN": "PIN hồ sơ đích",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "Môi trường chạy thử nghiệm cần Python 3. Bản dựng này chưa hỗ trợ đóng gói môi trường chạy gốc.",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "Các nhãn Mới, Đang chiếu rạp, Chiếu lại. Tắt để lưới gọn hơn. Chip điểm số tách riêng, bên dưới.",
  "The next-episode source is not downloadable.": "Nguồn tập tiếp theo không thể tải xuống.",
  "The selected audio track is labeled": "Bản âm thanh đã chọn được gắn nhãn",
  "The show could not be dropped.": "Không thể bỏ phim bộ này.",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "Ước tính này khớp với phụ đề nhúng trong video. Chúng cũng có thể lệch thời gian so với lời nói.",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "Độ lệch này được đo dựa trên lời thoại nhúng gần cảnh hiện tại của bạn. Áp dụng sẽ dịch toàn bộ bản phụ đề; các cảnh khác vẫn có thể cần thời gian khác.",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "Nguồn này mở một trang web và không thể tải xuống. Hãy chọn nguồn khác.",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "Torrent này đang phát. Hãy chọn nguồn khác để tránh làm gián đoạn việc phát.",
  "to a template to switch between landscape and poster.":
    "vào mẫu để chuyển giữa ngang và áp phích.",
  "Toggle off and on to retry": "Tắt rồi bật lại để thử lại",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "Chuyển giọng nói ngắn thành văn bản trên thiết bị của bạn để đồng bộ phụ đề khó. Harbor dùng mô hình đã cài khớp với bản âm thanh của bạn và hỏi trước khi tải mô hình còn thiếu.",
  "Transferring...": "Đang chuyển...",
  "Turn off pre-download notifications": "Tắt thông báo tải trước",
  "Turn on pre-download notifications": "Bật thông báo tải trước",
  "TV cards use 16:9 art when the service supports it; add":
    "Thẻ TV dùng hình 16:9 khi dịch vụ hỗ trợ; hãy thêm",
  "Use same release as current playback": "Dùng cùng bản phát hành với đang phát",
  "Use title artwork in the player": "Dùng hình ảnh nội dung trong trình phát",
  "Using remembered online source": "Đang dùng nguồn trực tuyến đã ghi nhớ",
  "Video type": "Loại video",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "Khi ngôn ngữ khác nhau, Harbor có thể dùng phụ đề của cùng bản phát hành làm tham chiếu thời gian. Khi bật nhận dạng giọng nói và đã cài mô hình, Tự động đồng bộ và Đồng bộ từ phát cũng có thể so sánh lời nói và quãng nghỉ để gợi ý độ lệch thời gian cho bạn xem xét.",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "Whisper không có trong bản dựng này. Hãy cài bản dựng Harbor cho Windows có hỗ trợ Whisper.",
  "Whisper model download progress": "Tiến trình tải mô hình Whisper",
  "Whisper Tiny speech model": "Mô hình giọng nói Whisper Tiny",
  "You can add up to {count} catalogs. Remove one first.":
    "Bạn có thể thêm tối đa {count} danh mục. Hãy xóa một danh mục trước.",
  "Sync watch progress with AniList": "Đồng bộ tiến trình xem với AniList",
  "Sync watch progress with MyAnimeList": "Đồng bộ tiến trình xem với MyAnimeList",
  "Offset badge position": "Vị trí huy hiệu độ lệch",
  "Offset badge size": "Kích thước huy hiệu độ lệch",
  "Sync badge position": "Vị trí huy hiệu đồng bộ",
  "Your library is empty": "Thư viện của bạn đang trống",
  "Titles you save show up here. What you have watched is under History.":
    "Những nội dung bạn lưu sẽ hiện ở đây. Những gì bạn đã xem nằm trong Lịch sử.",
  "End of film": "Hết phim",
  "The filled part of the timeline. White unless you pick a color.":
    "Phần được tô của thanh thời gian. Màu trắng trừ khi bạn chọn màu khác.",
  "Default (white)": "Mặc định (trắng)",
  "Image subtitles": "Phụ đề hình ảnh",
  "Drawn as pictures: only their position and size can be changed.":
    "Được vẽ dưới dạng hình ảnh: chỉ có thể đổi vị trí và kích thước.",
  "Picture and aspect ratio": "Hình ảnh và tỷ lệ khung hình",
  "Anime4K and shaders": "Anime4K và shader",
  Chapters: "Chương",
  "Unknown quality": "Chất lượng không rõ",
  "Signed in as {name}.": "Đã đăng nhập với tên {name}.",
  "Not signed in. You can sign in from Settings.":
    "Chưa đăng nhập. Bạn có thể đăng nhập từ Cài đặt.",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "Chưa có nguồn phát trực tuyến. Harbor sẽ hỏi lần đầu bạn nhấn Phát.",
  "One streaming source is ready.": "Một nguồn phát trực tuyến đã sẵn sàng.",
  "{n} streaming sources are ready.": "{n} nguồn phát trực tuyến đã sẵn sàng.",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "Ngôn ngữ phụ đề, dịch vụ phát trực tuyến và khóa TMDB nằm trong Cài đặt.",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Dành cho menu và nhãn của Harbor. Bạn có thể đổi trong Cài đặt.",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "Mang theo thư viện, Xem tiếp và tiện ích bổ sung của bạn. Bạn có thể bỏ qua bước này và đăng nhập sau từ Cài đặt.",
  "{name} was added, but it does not find streams. Add one that does.":
    "Đã thêm {name}, nhưng nó không tìm luồng. Hãy thêm một cái có tìm luồng.",
  "Add a streaming source": "Thêm nguồn phát trực tuyến",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harbor liệt kê phim và chương trình, nhưng không chứa video. Nguồn phát trực tuyến là một tiện ích bổ sung tìm ra video.",
  "These are ready:": "Những cái này đã sẵn sàng:",
  "You need one to play {title}.": "Bạn cần một cái để phát {title}.",
  "You need one to play anything.": "Bạn cần một cái để phát bất cứ thứ gì.",
  "Looking for your addons…": "Đang tìm tiện ích bổ sung của bạn…",
  "Addon link": "Liên kết tiện ích bổ sung",
  "Adding…": "Đang thêm…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Tài khoản Stremio của bạn chưa có nguồn phát trực tuyến. Hãy dán liên kết từ trang của một tiện ích bổ sung; liên kết stremio:// cũng dùng được.",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "Dán liên kết từ trang của một tiện ích bổ sung; liên kết stremio:// cũng dùng được.",
  "Customize pages": "Tùy chỉnh trang",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "Sắp xếp lại, ẩn và đổi tên các hàng trên một trang. Trang mở ra sẵn sàng để chỉnh sửa; chọn Xong chỉnh sửa khi bạn hoàn tất.",
  "Show all settings": "Hiện tất cả cài đặt",
  "More settings": "Thêm cài đặt",
  "Fewer settings": "Ít cài đặt hơn",
  "On the wide card": "Trên thẻ rộng",
  "Show release filenames in the Condensed picker.":
    "Hiện tên tệp bản phát hành trong bộ chọn Rút gọn.",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Hiện mô tả đầy đủ của tiện ích bổ sung trong bộ chọn Stremio và tải xuống.",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Xếp hạng Harbor đưa các nguồn có điểm cao nhất lên trước. Thứ tự tiện ích bổ sung giữ kết quả của từng tiện ích theo thứ tự nó trả về, như Stremio. Ưu tiên luồng bên dưới quyết định tiện ích nào đứng đầu, ở cả hai chế độ.",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Hiện kết quả của từng tiện ích bổ sung theo thứ tự nó trả về, nhóm theo danh sách tiện ích bổ sung của bạn, như Stremio.",
  "Move focus with the arrow keys and Return.": "Di chuyển tiêu điểm bằng phím mũi tên và Return.",
  "Keyboard navigation": "Điều hướng bằng bàn phím",
  "Keyboard navigation in the player": "Điều hướng bằng bàn phím trong trình phát",
  "Turn on keyboard navigation above to use it in the player.":
    "Hãy bật điều hướng bằng bàn phím ở trên để dùng trong trình phát.",
  "During playback": "Trong khi phát",
  "Title pages": "Trang nội dung",
  "Keep unwatched episode details hidden.": "Giữ ẩn chi tiết các tập chưa xem.",
  "Card previews": "Xem trước trên thẻ",
  "Play previews on cards": "Phát bản xem trước trên thẻ",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "Đặt con trỏ lên thẻ và thẻ mở sang bên để phát đoạn giới thiệu, với nút Phát bên cạnh. Tắt: thẻ giữ nguyên.",
  "All films": "Tất cả phim",
  "Choose where videos are saved, and how their folders are organized.":
    "Chọn nơi lưu video và cách sắp xếp thư mục của chúng.",
  "The icon in the Dock updates right away.": "Biểu tượng trên Dock được cập nhật ngay.",
  "Re-apply to the Dock now": "Áp dụng lại cho Dock ngay",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Lấp đầy màn hình, nhưng thanh tiêu đề, thanh menu và Dock vẫn còn.",
  "Same coverage, but still a window, so switching apps stays instant.":
    "Phủ rộng tương tự, nhưng vẫn là cửa sổ, nên chuyển ứng dụng vẫn tức thì.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Phủ mọi thứ. Thanh menu và Dock bị ẩn.",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5 phát mọi thứ mà web view của hệ thống hỗ trợ. mpv xử lý TrueHD, DTS-HD, AV1, các container lạ và HDR. Tự động chọn theo nguồn.",
  "Video downloads are managed on the Downloads page.":
    "Tải xuống video được quản lý ở trang Nội dung tải xuống.",
  "Stop playback when you minimize Harbor to the Dock.":
    "Dừng phát khi bạn thu nhỏ Harbor vào Dock.",
  "API keys": "Khóa API",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "Các khóa và mã thông báo nhập trong Cài đặt: TMDB, dịch vụ debrid, phụ đề và những mục khác.",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "Các đăng nhập Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm và máy chủ phương tiện đã lưu của bạn, cùng tài khoản Harbor.",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "Đăng nhập và khóa được niêm phong trong tệp bằng cụm mật khẩu. Khôi phục chúng cần cùng cụm mật khẩu; không thể lấy lại nếu mất.",
  Passphrase: "Cụm mật khẩu",
  "Passphrase again": "Nhập lại cụm mật khẩu",
  "The two passphrases are not the same.": "Hai cụm mật khẩu không giống nhau.",
  "Use at least {n} characters.": "Dùng ít nhất {n} ký tự.",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "Đăng nhập và khóa của nó được niêm phong bằng cụm mật khẩu. Hãy nhập để khôi phục cả chúng, hoặc khôi phục mọi thứ khác mà không có chúng.",
  "That passphrase does not open this backup's sign-ins.":
    "Cụm mật khẩu đó không mở được các đăng nhập của bản sao lưu này.",
  "Restore without sign-ins": "Khôi phục không kèm đăng nhập",
  "Restore with sign-ins": "Khôi phục kèm đăng nhập",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "Một số lịch sử hoặc cài đặt quá lớn để đồng bộ. Phần vừa được vẫn đồng bộ; phần còn lại vẫn được lưu trên máy tính này.",
  "Request log": "Nhật ký yêu cầu",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "Nếu nội dung, hình ảnh hoặc ảnh tập tải chậm, nhật ký này cho thấy yêu cầu nào chậm.",
  "Request timing log": "Nhật ký thời gian yêu cầu",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "Thời gian các yêu cầu gần đây mất bao lâu, chậm nhất trước. Nhật ký giữ trên thiết bị này cho đến khi bạn gửi cho ai đó, và địa chỉ được rút gọn để loại bỏ khóa và thông tin tài khoản.",
  "Copy request log": "Sao chép nhật ký yêu cầu",
  "Save request log…": "Lưu nhật ký yêu cầu…",
  "Request log copied.": "Đã sao chép nhật ký yêu cầu.",
  "Request log saved.": "Đã lưu nhật ký yêu cầu.",
  "Could not copy the request log.": "Không thể sao chép nhật ký yêu cầu.",
  Adding: "Đang thêm",
  Dark: "Tối",
  ONA: "ONA",
  OVA: "OVA",
  Page: "Trang",
  Run: "Chạy",
  Sides: "Hai bên",
  Special: "Đặc biệt",
  becomes: "trở thành",
  into: "thành",
  like: "như",
  Licensed: "Được cấp phép",
  "{award} Winner": "Người chiến thắng {award}",
  "{award} Nominee": "Đề cử {award}",
  MT: "MT",
  "Press Enter or Space to type": "Nhấn Enter hoặc Space để nhập",
  "Text mode — Esc to exit": "Chế độ văn bản — Esc để thoát",
  "Saudi Pro League": "Saudi Pro League",
  "Saudi King's Cup": "Cúp Nhà vua Ả Rập Xê Út",
  "Arabian Gulf Cup": "Cúp vùng Vịnh Ả Rập",
  "AFC Asian Cup": "Cúp bóng đá châu Á",
  "AFC Champions League Elite": "AFC Champions League Elite",
  "AFC Champions League Two": "AFC Champions League Two",
  "AFC Champions League Qualifying": "Vòng loại AFC Champions League",
  "CAF Champions League": "CAF Champions League",
  "CAF Confederation Cup": "CAF Confederation Cup",
  "Africa Cup of Nations": "Cúp bóng đá châu Phi",
  "Brasileirao Serie A": "Brasileirao Serie A",
  "Brasileirao Serie B": "Brasileirao Serie B",
  "Copa do Brasil": "Copa do Brasil",
  "Campeonato Paulista": "Campeonato Paulista",
  "Campeonato Carioca": "Campeonato Carioca",
  "Campeonato Mineiro": "Campeonato Mineiro",
  "Campeonato Gaucho": "Campeonato Gaucho",
  "Copa Libertadores": "Copa Libertadores",
  "Copa Sudamericana": "Copa Sudamericana",
  "Copa America": "Copa América",
  "World Cup Qualifying: CONMEBOL": "Vòng loại World Cup: CONMEBOL",
  "World Cup Qualifying: CAF": "Vòng loại World Cup: CAF",
  "World Cup Qualifying: AFC": "Vòng loại World Cup: AFC",
  "Supercopa Rei": "Supercopa Rei",
  "AFC Women's Asian Cup": "Cúp bóng đá nữ châu Á",
  "Women's Africa Cup of Nations": "Cúp bóng đá nữ châu Phi",
  "Africa Cup of Nations Qualifying": "Vòng loại Cúp bóng đá châu Phi",
  "Brasileirão Série C": "Brasileirão Série C",
  "Brasileirão Série D": "Brasileirão Série D",
  "Brasileirão Feminino": "Brasileirão Feminino",
  "Copa do Nordeste": "Copa do Nordeste",
  "Copa Verde": "Copa Verde",
  "Campeonato Baiano": "Campeonato Baiano",
  "Egyptian Premier League": "Giải Ngoại hạng Ai Cập",
  "Botola Pro": "Botola Pro",
  "Algerian Ligue 1": "Ligue 1 Algeria",
  "Tunisian Ligue 1": "Ligue 1 Tunisia",
  "UAE Pro League": "UAE Pro League",
  "Qatar Stars League": "Qatar Stars League",
  "Saudi First Division": "Giải hạng Nhất Ả Rập Xê Út",
  "Saudi Super Cup": "Siêu cúp Ả Rập Xê Út",
  "Iraq Stars League": "Iraq Stars League",
  "Jordanian Pro League": "Giải Chuyên nghiệp Jordan",
  " through ": " qua ",
  "Bottom center": "Giữa dưới",
  "its name": "tên của nó",
  "TV Short": "TV ngắn",
};

export default newStrings;
