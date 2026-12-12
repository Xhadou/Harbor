const newStrings: Record<string, string> = {
  "Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source.":
    "タイトルで再生を押したときの動作を選びます。ソースを選択を選ぶと、画質とソースを細かく指定できます。",
  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.":
    "HarborはGitHubで新しいバージョンがないか確認します。ダウンロードはあなたが選ぶまで始まらず、見送った更新が何度も表示されることもありません。",
  "Checking GitHub for a newer build.": "GitHubで新しいビルドを確認しています。",
  "Episode information is unavailable": "エピソード情報はありません",
  "Use TMDB for Top Match in search": "検索のトップマッチにTMDBを使用",
  "Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results.":
    "アドオンのみのモードでも、保存したTMDBキーをトップマッチに使用します。使用できない場合やオフの場合は、優先度が最も高いメタデータアドオンの検索結果を使用します。",
  "Disable built-in metadata": "内蔵メタデータを無効にする",
  "Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks. Restart Harbor after changing this option.":
    "インストール済みのアドオンと設定したプロバイダーを使用します。Harborのキー不要の内蔵メタデータとフォールバックを無効にします。この設定を変更したらHarborを再起動してください。",
  "Metadata source priority": "メタデータソースの優先順位",
  "Choose which addons and configured providers supply each section. The first source with a value wins.":
    "各セクションに情報を提供するアドオンと設定済みプロバイダーを選びます。値を持つ最初のソースが採用されます。",
  "Configure metadata sources": "メタデータソースを設定",
  "Each section falls through in order until a source provides a value.":
    "各セクションは、いずれかのソースが値を提供するまで順番に参照されます。",
  "Each section falls through in order until a source provides a value. Drag a source or use the arrows to reorder.":
    "各セクションは、いずれかのソースが値を提供するまで順番に参照されます。ソースをドラッグするか矢印を使って並べ替えます。",
  "fallback order": "フォールバックの順序",
  "No sources are available for this section.": "このセクションで使用できるソースはありません。",
  "Only configured providers appear here. Episode and season numbering is kept from one source at a time.":
    "設定済みのプロバイダーのみ表示されます。エピソードとシーズンの番号は、一度に1つのソースのものが維持されます。",
  "Reset section": "セクションをリセット",
  "Episode and Seasons": "エピソードとシーズン",
  "Search / Top Match": "検索 / トップマッチ",
  "Addon and TMDB order used by search results and Top Match.":
    "検索結果とトップマッチで使うアドオンとTMDBの順序です。",
  "Show source labels on the detail page": "詳細ページにソースのラベルを表示",
  "Useful for checking which addon or provider supplied each part.":
    "各情報を提供したアドオンやプロバイダーを確認するのに便利です。",
  Key: "キー",
  Transform: "変換",
  "Controlled by disabled built-in metadata": "内蔵メタデータの無効化設定で制御されています",
  "Hide watched movies": "視聴済みの映画を非表示",
  "Checking watched movies...": "視聴済みの映画を確認中...",
  "No unwatched titles available": "未視聴の作品はありません",
  "No titles available": "作品はありません",
  "Season explorer": "シーズンエクスプローラー",
  "Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.":
    "エピソード一覧の上に、ポスター・名前・あらすじ付きのシーズン棚を表示します。アニメはキー不要でHarborのTVDBサービスを使用します。通常の番組は、設定されていればTVDBキーを、なければTMDBのメタデータを使用します。オフにすると棚が非表示になり、そのメタデータのリクエストも止まります。",
  "Previous seasons": "前のシーズン",
  "More seasons": "他のシーズン",
  "No season synopsis available.": "シーズンのあらすじはありません。",
  "Hide watched titles in the featured hero": "注目のヒーローで視聴済みの作品を非表示",
  "Hide watched titles": "視聴済みの作品を非表示",
  "Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero.":
    "すでに視聴したおすすめをスキップします。注目のヒーローで視聴済みの作品を非表示と同じ視聴履歴を使用します。",
  "Hide watched titles in More like this": "「こちらもおすすめ」で視聴済みの作品を非表示",
  "Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.":
    "視聴済みの映画や、途中まで見た番組は注目のヒーローでスキップされ、同じ行の次の未視聴の作品に置き換えられます。ローカルの視聴履歴、Trakt、Simklを使用します。",
  "Rewatching on AniList": "AniListで再視聴中",
  "Rewatched on AniList": "AniListで再視聴済み",
  "Rewatching on MyAnimeList": "MyAnimeListで再視聴中",
  "Rewatched on MyAnimeList": "MyAnimeListで再視聴済み",
  "Count AniList rewatches": "AniListの再視聴を数える",
  "Count MyAnimeList rewatches": "MyAnimeListの再視聴を数える",
  "Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress.":
    "すでに完走したアニメを見ると、進捗をリセットする代わりに「再視聴中」としてマークし、再視聴を数えます。",
  "Turn on Sync watch progress first.": "先に「視聴の進捗を同期」をオンにしてください。",
  "A source couldn't be reached": "ソースに接続できませんでした",
  "{n} sources couldn't be reached": "{n}件のソースに接続できませんでした",
  "blocked by the network policy": "ネットワークポリシーによりブロックされました",
  "timed out": "タイムアウトしました",
  "returned an error": "エラーが返されました",
  "couldn't be reached": "接続できませんでした",
  "Added · refresh for updates": "追加しました · 更新するには再読み込み",
  "Refresh subtitle": "字幕を更新",
  "Translating… we'll add it when it's ready": "翻訳中… 準備ができたら追加します",
  "Sends HDR to the display through macOS EDR instead of mapping it down to SDR. Needs HDR-to-SDR tonemapping off, mpv embedded, and a display with HDR headroom. Takes effect on the next video. Experimental: color can look flat, and an SDR video after an HDR one may need a window resize.":
    "HDRをSDRにマッピングせず、macOSのEDR経由でディスプレイに出力します。HDR-SDRトーンマッピングがオフで、mpvが埋め込み表示で、HDRの余裕があるディスプレイが必要です。次の動画から有効になります。試験的機能：色が平坦に見えることがあり、HDR動画の後にSDR動画を再生するとウィンドウのサイズ変更が必要になる場合があります。",
  "Hide this tab": "このタブを非表示",
  "Show this tab": "このタブを表示",
  "Nothing hidden.": "非表示のものはありません。",
  "Edit sidebar": "サイドバーを編集",
  "Show all tabs": "すべてのタブを表示",
  "Hide categories from recommendations. Customize tabs separately in the sidebar.":
    "おすすめからカテゴリを非表示にします。タブはサイドバーで別途カスタマイズできます。",
  "Hides anime titles from Home, Discover, Top 10, and catalogs. Western animation stays visible. To hide the Anime tab, edit the sidebar.":
    "ホーム、見つける、トップ10、カタログからアニメ作品を非表示にします。欧米のアニメーションは表示されたままです。アニメタブを非表示にするには、サイドバーを編集してください。",
  "Could not sync your display name. Check your connection and try again.":
    "表示名を同期できませんでした。接続を確認してもう一度お試しください。",
  "Syncing display name…": "表示名を同期中…",
  "Display name saved to your Harbor account.": "表示名をHarborアカウントに保存しました。",
  "Show ignore title button": "無視ボタンを表示",
  "Display a button on the content advisory card to permanently ignore the title.":
    "コンテンツアドバイザリーのカードに、作品を恒久的に無視するボタンを表示します。",
  "This is a Stremio addon manifest. Add it from the Addons page instead.":
    "これはStremioアドオンのマニフェストです。代わりにアドオンページから追加してください。",
  "Skipped: {reason}": "スキップしました：{reason}",
  "Share as link": "リンクとして共有",
  "Back in two weeks": "2週間後に再表示",
  "Never shown again": "二度と表示しない",
  "Directed by {name}": "監督：{name}",
  "Click to choose": "クリックして選択",
  Boat: "ボート",
  GIF: "GIF",
  Use: "使用",
  "Highest rated on IMDb": "IMDbで最高評価",
  "Prefer episode still artwork": "エピソードのスチル画像を優先",
  "Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.":
    "保存したフレームの代わりに、詳細ページのエピソードスチルをカードに表示します。スチルがない場合は、保存したフレームがフォールバックとして使われます。",
  "A short note about this list": "このリストについての短いメモ",
  "Couldn't save the update channel. Free some storage and try again.":
    "アップデートチャンネルを保存できませんでした。ストレージの空きを増やしてもう一度お試しください。",
  "Finish the current download or installation before changing channels.":
    "チャンネルを変更する前に、現在のダウンロードまたはインストールを完了してください。",
  "Everything from {name}": "{name}のすべて",
  "Filter, sort and search the full catalogue": "カタログ全体をフィルター・並べ替え・検索",
  Launch: "起動",
  "Start Harbor in the couch-friendly Big Picture layout whenever the app opens.":
    "アプリを開くたびに、ソファで使いやすいビッグピクチャーのレイアウトでHarborを起動します。",
  "Animate backdrop art on Big Picture screens.":
    "ビッグピクチャー画面で背景アートをアニメーションさせます。",
  "Press Esc to stop.": "Escキーで停止します。",
  "Harbor and the installer": "Harborとインストーラー",
  "The Big Picture opener and the boat that builds itself while Harbor installs.":
    "ビッグピクチャーのオープニングと、Harborのインストール中に自ら組み上がるボートです。",
  "The General": "ザ・ジェネラル",
  "Anime upscalers": "アニメ用アップスケーラー",
  "Desktop notifications": "デスクトップ通知",
  "Get a system notification on this device when something you follow drops.":
    "フォロー中の作品が配信される際に、このデバイスにシステム通知を送ります。",
  "Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.":
    "Harborの通知がブロックされています。システム設定で有効にしてから、これをオンに戻してください。",
  "Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts.":
    "先にDiscordまたはTelegramの出力先を追加するか、デスクトップ通知をオンにしてください。ルールにはアラートの送信先が必要です。",
  "Show a system notification on this device.": "このデバイスにシステム通知を表示します。",
  "Turn on Desktop notifications on the Destinations tab first.":
    "先に「出力先」タブでデスクトップ通知をオンにしてください。",
  "Harbor test message ({service}). If you can read this, it's wired up.":
    "Harborのテストメッセージ（{service}）。これが読めていれば、設定は完了です。",
  "Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first.":
    "DiscordまたはTelegramを接続するか、デスクトップ通知をオンにすると、フォロー中の作品がまもなく配信される際にHarborがお知らせします。まず「テスト送信」を押して、サンプルを自分に送ってみましょう。",
  "Show cursor": "カーソルを表示",
  "When off, the right stick no longer shows a cursor on screen. Focus navigation still works.":
    "オフにすると、右スティックで画面上にカーソルが表示されなくなります。フォーカス移動は引き続き使えます。",
  "Hide after idle": "アイドル後に非表示",
  "The cursor fades away when you stop moving the stick. Move it again to bring it back.":
    "スティックの操作をやめると、カーソルは消えます。もう一度動かすと再び表示されます。",
  "{n} s": "{n}秒",
  "Choose whether the content advisory appears in full color or a restrained monochrome tone.":
    "コンテンツアドバイザリーをフルカラーで表示するか、抑えたモノクロトーンで表示するかを選びます。",
  "Content advisory theme": "コンテンツアドバイザリーのテーマ",
  Monochrome: "モノクロ",
  "#": "#",
  "%": "%",
  "1 minute": "1分",
  "1 second": "1秒",
  "1280 × 720.": "1280 × 720。",
  "1920 × 1080. This is what the Watch Trailer button targets.":
    "1920 × 1080。予告編を見るボタンの対象となる画質です。",
  "2 minutes": "2分",
  "640 × 360. Fastest to start, softest picture.":
    "640 × 360。再生開始が最も速く、画質は最も粗くなります。",
  "90 seconds": "90秒",
  "A Letterboxd list you added by address.": "アドレスで追加したLetterboxdリストです。",
  "A list by {owner}, {n} films.": "{owner}のリスト、{n}本の映画。",
  "A list by {owner}.": "{owner}のリスト。",
  "A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.":
    "パックファイルには、名前とセット付きで画像が一覧されています。項目は、JSONの隣にあるファイル、httpリンク、またはデータURIとしてインライン化して指定できます。インポートしたセットにカーソルを合わせて「エクスポート」を押すと書き出せます。",
  "A pack swaps Harbor's built-in badge art, or adds whole new badges of its own.":
    "パックを使うと、Harbor内蔵のバッジアートを差し替えたり、独自のバッジをまるごと追加したりできます。",
  "A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.":
    "Harborが各ストリームのタイトルに対して照合する正規表現です。一致したストリームすべてにこのバッジが付きます。",
  "A short hand-picked list, plus a box for pasting any badges.json link you were sent.":
    "厳選した短いリストと、受け取ったbadges.jsonのリンクを貼り付ける欄があります。",
  "A stream row in the play picker": "再生ピッカーのストリーム行",
  "API-Sports": "API-Sports",
  Acknowledgements: "謝辞",
  "Add a Discord webhook URL on the Destinations tab first.":
    "先に「出力先」タブでDiscordのWebhook URLを追加してください。",
  "Add a Telegram bot token on the Destinations tab first.":
    "先に「出力先」タブでTelegramのボットトークンを追加してください。",
  "Add a rule": "ルールを追加",
  "Add another home server": "別のホームサーバーを追加",
  "Add people in the Custom calendar manager first, then come back to this rule.":
    "先にカスタムカレンダーマネージャーで人を追加してから、このルールに戻ってください。",
  "Add teams": "チームを追加",
  "Add to your teams": "マイチームに追加",
  "Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.":
    "映画・番組・エピソードのページにコメントセクションを追加します。閲覧にTraktアカウントは不要です。",
  "Adds it to the top of your list, already switched on.":
    "リストの先頭に、すでにオンの状態で追加します。",
  "Advanced: use an access token": "詳細設定：アクセストークンを使用",
  "Aggregator addons": "アグリゲーターアドオン",
  "All listed rules": "表示中のすべてのルール",
  "Animated sidebar icons": "アニメーションするサイドバーアイコン",
  "Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically.":
    "badges.jsonのアドレスならどれでも使えます。生のgist、Pastebin、リポジトリ内のファイルなど。壊れたJSONは自動的に修復されます。",
  "Attach a stream": "ストリームを添付",
  "Auto uses mpv when Harbor can reach it and falls back to the built in player. Pick one yourself if playback misbehaves.":
    "自動では、Harborがmpvに接続できる場合はmpvを使用し、できない場合は内蔵プレーヤーにフォールバックします。再生がうまくいかない場合は手動で選んでください。",
  "Badge art packs you installed from the community store. Remove one to put its badges back to Harbor's default.":
    "コミュニティストアからインストールしたバッジアートパックです。削除すると、そのバッジはHarborのデフォルトに戻ります。",
  "Badges you have changed": "変更したバッジ",
  "Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge.":
    "Stremboxdブリッジを通じて、Letterboxdのウォッチリスト、日記、お気に入りの映画、リストをHarborに取り込みます。",
  "Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.":
    "これらのツールのいずれかでパックを作成し、JSONをエクスポートしてgistとして公開し、下に生のリンクを貼り付けます。",
  "Built on": "ビルド元",
  "Built-in format chips first, then any of your rules that match.":
    "内蔵の形式タグが先に表示され、続いて一致するあなたのルールが表示されます。",
  "Buttons, states, and the things that live on a card.":
    "ボタン、状態、カード上に表示されるもの。",
  "Cached stream files and the DHT cache are deleted. The next stream starts from scratch.":
    "キャッシュされたストリームファイルとDHTキャッシュが削除されます。次のストリームは最初から始まります。",
  "Came off": "オフになりました",
  "Came on": "オンになりました",
  "Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.":
    "ポスターに表示するスコアタグの数を制限します。超えた分は末尾から外れます。現在{n}個がオンです。",
  "Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.":
    "Harborが{name}に要求する内容の上限を設定します。オリジナルは、保存されているままのファイルをストリーミングします。",
  "Change the ratio while watching": "視聴中にアスペクト比を変更",
  "Change the shortcut for {name}": "{name}のショートカットを変更",
  "Charity Navigator": "Charity Navigator",
  "Checks the username against Stremboxd and turns on the catalogs it finds.":
    "ユーザー名をStremboxdで確認し、見つかったカタログをオンにします。",
  "Chips are off, so the row stays bare.": "タグがオフのため、行には何も表示されません。",
  "Choose a file": "ファイルを選択",
  "Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers.":
    "再生を押したときに、毎回確認するか、このデバイスを優先するか、オンラインソースを優先するか、ホームサーバーのいずれかに直接つなぐかを選びます。",
  "Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.":
    "「続きを見る」の行に反映するサービスを選びます。いくつでもオンにでき、Harborがまとめて、各作品の最新の進捗を採用します。視聴内容は、ここでの選択にかかわらず、接続済みのすべてのサービスにスクロブルされます。",
  "Clear home team": "ホームチームを解除",
  "Clearing these is always safe. Nothing you downloaded on purpose is removed.":
    "これらを消去しても問題ありません。意図してダウンロードしたものは削除されません。",
  "Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.":
    "Cloudflareは単一のオリジンなので、非常に高速な回線では、複数サーバーのテストより低く表示されることがあります。最大150 MBを使用し、90秒のクールダウンがあります。",
  "Comments and reviews posted by other Trakt members.":
    "他のTraktメンバーが投稿したコメントとレビュー。",
  Compatibility: "互換性",
  "Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline.":
    "このデバイスでJellyfin、Emby、Plexのライブラリに接続します。認証情報はネイティブのシークレットストレージに保存されます。各サーバーは独自の更新スケジュールを持ち、サーバーがオフラインでもキャッシュ済みの作品は利用できます。",
  "Connected. {n} catalogs are available.": "接続しました。{n}件のカタログが利用できます。",
  "Continue Watching on Home": "ホームの「続きを見る」",
  "Continue Watching sources": "「続きを見る」のソース",
  "Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.":
    "バッジアートとルールをJSONとしてクリップボードにコピーします。gistに貼り付けて共有できます。",
  "Copy JSON": "JSONをコピー",
  "Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor.":
    "HarborのウォッチリストをTraktにコピーするか、TraktのウォッチリストをHarborに取り込みます。",
  "Could not reach that page.": "そのページにアクセスできませんでした。",
  "Curated packs and link import": "厳選パックとリンクからのインポート",
  "Decide whether the genres below apply to movies or to series.":
    "以下のジャンルを映画に適用するか、シリーズに適用するかを選びます。",
  "Deep shadows keep their steps, so dark scenes stay readable.":
    "暗部の階調を保つので、暗いシーンでも見やすくなります。",
  "Direct media link": "メディアへの直接リンク",
  "Directed by {names}": "監督：{names}",
  Display: "表示",
  Donate: "寄付",
  "Download folder": "ダウンロードフォルダ",
  "Downloaded and ready to use. Re-download to pick up a newer version from the author.":
    "ダウンロードして使用できる状態です。作者の新しいバージョンを取得するには、再ダウンロードしてください。",
  Draws: "引き分け",
  Drew: "引き分け",
  Elsewhere: "ほかの場所",
  "Embedded player": "内蔵プレーヤー",
  "Enter a full http:// or https:// address.":
    "http://またはhttps://から始まる完全なアドレスを入力してください。",
  Essentials: "基本",
  Estimated: "推定",
  "Every change on this page shows up here first. The art you pick below rides on rows exactly like this one.":
    "このページでの変更は、まずここに表示されます。下で選ぶアートは、この行とまったく同じ行に表示されます。",
  "Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear.":
    "Harborがストリームに表示できるすべての形式バッジです。1つ選んでアートの差し替え、非表示、元に戻す操作ができます。変更はバッジが表示されるすべての場所に反映されます。",
  "Every saved frame goes. Press again to confirm, or wait to cancel.":
    "保存したフレームがすべて削除されます。確認のためもう一度押すか、そのままにしてキャンセルしてください。",
  "Everything cached is removed. Anything you reopen downloads again from scratch.":
    "キャッシュされたものがすべて削除されます。再度開いたものは、最初からダウンロードし直されます。",
  "Everything else that moves": "そのほかの動くものすべて",
  "Everything pulled toward the middle, so nothing jolts you late at night.":
    "すべてを中央寄りに整えるので、夜遅くでも急な変化に驚きません。",
  "Export again": "もう一度エクスポート",
  "Export failed: {error}": "エクスポートに失敗しました：{error}",
  "Export log": "ログをエクスポート",
  "Export pack": "パックをエクスポート",
  "Exporting…": "エクスポート中…",
  "Fade the text back if it sits too hard over bright scenes.":
    "明るいシーンの上でテキストが強すぎる場合は、テキストを薄くします。",
  "Files land in a folder named after the movie or series instead of loose in the download folder.":
    "ファイルは、ダウンロードフォルダに散らばらず、映画やシリーズ名のフォルダにまとめられます。",
  "Find a stream on a page": "ページからストリームを探す",
  "Find streams": "ストリームを探す",
  "Finish the setup on the configure page, then paste the manifest URL it hands back here.":
    "設定ページでセットアップを完了し、そこで渡されたマニフェストURLをここに貼り付けてください。",
  "Follow a club to pin its fixtures and results": "クラブをフォローして、試合日程と結果をピン留め",
  "Frosts the still image on each unwatched episode in the list.":
    "リスト内の未視聴エピソードのスチル画像にぼかしをかけます。",
  "Full mode is active, so diary, friends activity and your ratings all work.":
    "フルモードが有効なので、日記、フレンドのアクティビティ、評価がすべて使えます。",
  "Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.":
    "フルモードではLetterboxdのパスワードでサインインするため、日記、フレンドのアクティビティ、個人の評価も使えます。パスワードはトークンを取得するためだけにStremboxdに送られ、Harborは保存しません。",
  "Full pack format reference: docs/avatar-packs.md in the Harbor repository.":
    "パック形式の完全なリファレンス：Harborリポジトリのdocs/avatar-packs.mdを参照してください。",
  GB: "GB",
  GD: "GD",
  GP: "GP",
  "GPU (compatibility)": "GPU（互換性）",
  "GPU next": "GPU next",
  Graphics: "グラフィックス",
  "Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.":
    "ピッカーのヘッダーの先頭で、更新を戻るの隣にまとめます。オフにすると、戻るの反対側の端に置かれます。",
  "Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned.":
    "Harborはメディアをホストせず、メディアのインデックスも作成しません。利用できるソースとアドオンは、あなたが設定したものであり、その利用はお住まいの法域の法律および関係するサービスの利用規約に従います。",
  "Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners.":
    "Harborは独立したクライアントです。Stremio、およびこのアプリで言及されている企業、アドオン作者、商標権者とは、提携・推薦・後援の関係にありません。すべての商標はそれぞれの所有者に帰属します。",
  "Harbor is free and open source software, released under the MIT License.":
    "Harborは、MITライセンスのもとで公開されているフリーのオープンソースソフトウェアです。",
  "Harbor library": "Harborライブラリ",
  "Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer.":
    "Harborはspeed.cloudflare.comに4本の並列リクエストを開き、TCPスロースタートが結果を下げないよう最初の1.2秒を破棄してから、150 MBまたは8秒間の安定した転送が得られるまで計測します。",
  "Harbor opens only the address you paste here and lists the media it finds in that page's own source. It does not search anywhere else.":
    "Harborは、ここに貼り付けたアドレスだけを開き、そのページ自身のソースで見つかったメディアを一覧表示します。ほかの場所は検索しません。",
  "Harbor picks the best stream it can find and starts playing straight away.":
    "Harborは見つかった中で最適なストリームを選び、すぐに再生を始めます。",
  "Harbor picks the size your connection can keep up with.":
    "Harborは、接続が追いつけるサイズを選びます。",
  "Harbor puts streams, audio tracks and subtitles in these languages first. Leave it empty to accept anything.":
    "Harborは、ストリーム、音声トラック、字幕をこれらの言語のものから優先して選びます。空のままにするとすべてを受け付けます。",
  "Harbor reads your display and lands between the two.":
    "Harborはディスプレイを読み取り、2つの中間に調整します。",
  "Harbor scales the prompt to the episode length, so a short episode does not ask this early. The bar shows the last three minutes.":
    "Harborはエピソードの長さに合わせてプロンプトの表示タイミングを調整するので、短いエピソードでこんなに早く表示されることはありません。バーには最後の3分間が表示されます。",
  "Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.":
    "Harborは再生をTraktにスクロブルし、ウォッチリストを同期し続けます。",
  "Harbor shows the full list of streams every time so you choose one yourself.":
    "Harborは毎回ストリームの全リストを表示するので、自分で選べます。",
  "Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately.":
    "Harborは、HTTP、HTTPS、リバースプロキシ、プロバイダーのデフォルトポートを試します。認証情報は別に保存されます。",
  "Heads-up time": "事前通知の時間",
  "Hide email address": "メールアドレスを隠す",
  "Hide the code editors": "コードエディターを隠す",
  "Hides the episode name, which often gives the twist away on its own.":
    "エピソード名を非表示にします。名前だけでどんでん返しがわかってしまうことがよくあります。",
  "Hides the synopsis text under each unwatched episode.":
    "未視聴エピソードの下のあらすじテキストを非表示にします。",
  "Hold Ctrl or Cmd and scroll to resize Harbor's interface smoothly. This one cannot be changed.":
    "CtrlまたはCmdキーを押しながらスクロールすると、Harborのインターフェイスをなめらかに拡大縮小できます。この操作は変更できません。",
  "Home team": "ホームチーム",
  "How big the handle sits on the timeline while you scrub.":
    "シークバーをドラッグしているときの、つまみの大きさです。",
  "How dark the gradient behind the featured title on Home is. 100% is the classic look.":
    "ホームの注目作品の背後にあるグラデーションの濃さです。100%がクラシックな見た目です。",
  "How far ahead of the start time Harbor pings you. It scans your playlist EPG every 30 minutes.":
    "開始時刻のどれだけ前にHarborがお知らせするかを設定します。プレイリストのEPGは30分ごとにスキャンされます。",
  "How heavy the stroke around each letter is.": "各文字の縁取りの太さです。",
  "How large every poster card is drawn across Home and search.":
    "ホームと検索で表示するポスターカードの大きさです。",
  "How large subtitles are drawn on the video, at any window size.":
    "ウィンドウサイズに関係なく、動画上に表示する字幕の大きさです。",
  "How long a poster takes to grow and settle as the pointer passes it.":
    "ポインターが通過したときに、ポスターが拡大して落ち着くまでの時間です。",
  "How many episodes auto-play back to back before Harbor pauses to ask.":
    "Harborが一時停止して確認するまでに、連続で自動再生するエピソード数です。",
  "How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.":
    "Harborが{name}のライブラリインデックスを再読み込みする頻度です。手動は「今すぐ同期」を押したときだけ更新します。",
  "How rounded the corners of every poster card are.": "すべてのポスターカードの角の丸みです。",
  "How solid the panel behind the text looks over the video.":
    "動画上でテキストの背後にあるパネルの濃さです。",
  "How strongly the buffered part stands out against the rest of the bar.":
    "バッファ済みの部分が、バーの残りの部分に対してどれだけ目立つかです。",
  "How the buttons map in each context. Xbox glyphs are listed first, PlayStation second. The layout is fixed and cannot be changed.":
    "各場面でのボタンの割り当てです。Xboxのグリフが先、PlayStationが後に表示されます。レイアウトは固定で、変更できません。",
  "How the navigation icons behave.": "ナビゲーションアイコンの動作です。",
  "How thick the timeline sits at the bottom of the player.":
    "プレーヤー下部のタイムラインの太さです。",
  Hue: "色相",
  "If a stream or the video player misbehaves, the log usually names the cause.":
    "ストリームやビデオプレーヤーの調子が悪いときは、たいていログに原因が書かれています。",
  "Image address": "画像のアドレス",
  "Import from a file": "ファイルからインポート",
  "Import from a link": "リンクからインポート",
  "Import or export a .json pack": ".jsonパックをインポートまたはエクスポート",
  "Import pack (.json)": "パックをインポート（.json）",
  "Include anime episodes and seasons, even when TV is turned off.":
    "TVがオフでも、アニメのエピソードとシーズンを含めます。",
  "Include film releases from every source you turned on above.":
    "上でオンにしたすべてのソースの映画の公開情報を含めます。",
  "Include series premieres and new episodes. Anime is counted separately.":
    "シリーズのプレミアと新エピソードを含めます。アニメは別に数えられます。",
  Independence: "独立性",
  "Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.":
    "プレーヤーが小さなフローティングウィンドウに縮小されたときも、字幕を表示したままにします。オフにするとそこでは非表示になります。",
  "Letterboxd asked for a second step. Enter the six digit code, then connect again.":
    "Letterboxdから2段階目の認証を求められました。6桁のコードを入力してから、もう一度接続してください。",
  "Licence texts": "ライセンス文書",
  "This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License.":
    "このアプリにはGPLソフトウェアが含まれているため、GNU GPLバージョン3以降のもとで、無保証で配布されます。Harbor自身のコードはMITライセンスです。",
  "Source code for this version": "このバージョンのソースコード",
  "Lift subtitles clear of a letterbox bar or a burned-in logo.":
    "字幕を、レターボックスの黒帯や焼き込みロゴからずらして表示します。",
  "Live TV, {scope}, {minutes} min lead": "ライブTV、{scope}、{minutes}分前通知",
  "Loaders, boats, and the bits between screens.": "ローダー、ボート、画面と画面のあいだの演出。",
  "Look any of them up before you give, or find a cause of your own.":
    "寄付する前にどれも調べてみるか、自分で支援したい理由を見つけてください。",
  "Low end lifted, for weight on speakers that do not have it.":
    "低音を持ち上げ、低音の出にくいスピーカーでも迫力を出します。",
  "Low end pulled back, kinder to small speakers and to the neighbours.":
    "低音を抑え、小さなスピーカーにも近所にも優しくします。",
  "Manage this rule": "このルールを管理",
  "Match preview": "試合プレビュー",
  "Match report": "試合レポート",
  "Measure this connection": "この接続を測定",
  Meetings: "対戦",
  "Mid range lifted, so dialogue sits forward of the music and effects.":
    "中音域を持ち上げ、セリフを音楽や効果音より前に出します。",
  NR: "NR",
  NRR: "NRR",
  "Name of the badge": "バッジの名前",
  "Name or pattern": "名前またはパターン",
  "Narrow the list below by rule name or by the pattern text.":
    "ルール名またはパターンのテキストで、下のリストを絞り込みます。",
  "Navigation animations": "ナビゲーションアニメーション",
  "Needs an API-Sports key. The free plan covers it.":
    "API-Sportsのキーが必要です。無料プランで利用できます。",
  "Next match": "次の試合",
  "No fixtures on this day.": "この日の試合予定はありません。",
  "No fixtures scheduled": "予定されている試合はありません",
  "No number": "番号なし",
  "No playable media was found in that page's source.":
    "そのページのソースに再生可能なメディアは見つかりませんでした。",
  "No prompt. The episode plays out and stops.":
    "プロンプトなし。エピソードは最後まで再生され、そこで停止します。",
  "No shaping. The track plays exactly as it was mixed.":
    "加工なし。トラックはミックスされたままの状態で再生されます。",
  "No subtitle addons installed yet.": "字幕アドオンはまだインストールされていません。",
  "No teams available for these competitions yet.":
    "これらの大会に対応するチームはまだありません。",
  "No teams match that search.": "検索に一致するチームはありません。",
  "None of the images in that pack could be loaded.": "そのパック内の画像を読み込めませんでした。",
  "None yet. This opens Streaming sources, where subtitle addons are installed.":
    "まだありません。字幕アドオンをインストールする「ストリーミングソース」が開きます。",
  "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.":
    "macOSではまだ検証されていません。Windowsでは安定しているgpu-nextレンダラーが必要です。",
  "Nothing in this title to badge.": "この作品にはバッジを付けられるものがありません。",
  OTL: "OTL",
  "Off the row": "行から外れました",
  "On the pad, hold {button} to stop.": "パッドでは{button}を長押しして停止します。",
  "Only the card gets wider. The text stays the same size, so bigger cards mean bigger artwork and fewer of them on screen.":
    "カードだけが広くなります。テキストのサイズは変わらないため、カードが大きいほどアートワークは大きくなり、画面に表示できる数は減ります。",
  "Opens Stremio's donation page in your browser.": "ブラウザでStremioの寄付ページを開きます。",
  "Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf.":
    "Harborに代わってLetterboxdを読み取るコミュニティブリッジ、stremboxd.comを開きます。",
  "Opens three editors for CSS, JavaScript, and an HTML overlay. Changes apply as you type.":
    "CSS、JavaScript、HTMLオーバーレイ用の3つのエディターを開きます。変更は入力するそばから反映されます。",
  "Optional. Point at a png, webp, or svg to show a picture instead of a text badge.":
    "任意。pngやwebp、svgを指定すると、テキストのバッジの代わりに画像を表示します。",
  P: "P",
  PCT: "PCT",
  PD: "PD",
  PTS: "PTS",
  "Page metadata": "ページのメタデータ",
  "Page source": "ページのソース",
  "Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips.":
    "png、webp、svgへのリンクを貼り付けてください。ストリームに形式タグが表示されるすべての場所で、Harborがこのバッジに使用します。",
  "Paste from clipboard": "クリップボードから貼り付け",
  "Paste the address of any public Letterboxd list to add it as its own row.":
    "公開されているLetterboxdリストのアドレスを貼り付けると、専用の行として追加されます。",
  "Paste the page address": "ページのアドレスを貼り付け",
  "Pattern to match": "一致させるパターン",
  "Peek at a title on hover": "ホバーで作品をのぞき見",
  "Pick a badges.json that is already saved on this computer.":
    "このコンピューターにすでに保存されているbadges.jsonを選びます。",
  "Pick as many as you like. With none picked, every genre counts.":
    "いくつでも選べます。何も選ばないと、すべてのジャンルが対象になります。",
  "Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.":
    "回線が維持できる上限を選びます。これを超える帯域が必要なストリームは順位が下がり、実際には再生できないファイルが提案されなくなります。",
  "Pick the clubs you follow and their next fixture and last result stay pinned here.":
    "フォローするクラブを選ぶと、次の試合と直近の結果がここに固定表示されます。",
  "Pick the countries of origin you follow. With none picked, every country counts.":
    "フォローする制作国を選びます。何も選ばないと、すべての国が対象になります。",
  "Pick the services you care about. With none picked, every service counts.":
    "気になるサービスを選びます。何も選ばないと、すべてのサービスが対象になります。",
  "Pick which corner of the poster the bookmark sits in.":
    "ブックマークをポスターのどの角に表示するかを選びます。",
  "Pick which languages Harbor looks for first, and which ones it falls back to.":
    "Harborが最初に探す言語と、その次にフォールバックする言語を選びます。",
  "Pick who this rule watches. With nobody picked, everyone you track counts.":
    "このルールが監視する対象を選びます。誰も選ばないと、追跡しているすべての人が対象になります。",
  Picked: "選択済み",
  "Pin this competition": "この大会をピン留め",
  "Play opens the stream list so you pick the release yourself.":
    "再生を押すとストリーム一覧が開き、リリースを自分で選べます。",
  "Play starts the best-ranked stream straight away.":
    "再生を押すと、最も順位の高いストリームがすぐに始まります。",
  "Player config": "プレーヤー設定",
  "Point Harbor at a hosted pack link, upload your own images, or import a .zip. Harbor stores the link, so the artwork stays with whoever made it.":
    "Harborにホスト済みパックのリンクを指定するか、自分の画像をアップロードするか、.zipをインポートします。Harborはリンクを保存するので、アートワークは作成者のもとに残ります。",
  "Post the alert to the Discord channel set up on the Destinations tab.":
    "出力先タブで設定したDiscordチャンネルにアラートを投稿します。",
  "Prefer these sources": "これらのソースを優先",
  "Previous match": "前の試合",
  "Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.":
    "パブリックモードは、ユーザー名だけでアカウントを読み取ります。ウォッチリスト、お気に入りの映画、今週の人気作、トップ250が使え、パスワードは不要です。",
  "Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone.":
    "Traktのウォッチリストにあるすべての作品をHarborに取り込みます。すでに保存済みのものはそのままです。",
  "Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account.":
    "Simklで途中まで視聴した作品を、Simklのロゴ付きで行に取り込みます。Simklアカウントの接続が必要です。",
  "Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account.":
    "Traktで途中まで視聴した作品を、Traktのロゴ付きで行に取り込みます。Traktアカウントの接続が必要です。",
  "Puts a small bookmark on posters you have already saved.":
    "すでに保存したポスターに小さなブックマークを付けます。",
  "Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.":
    "ZまたはXキーで字幕のタイミングを調整している間、現在のオフセットを画面に表示します。どれだけずらしたかがわかります。",
  "Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you.":
    "Letterboxdにあなたのスコアがある映画について、付けたスコアをポスターの角に表示します。",
  "Read the source, file an issue, or fork it and send a patch.":
    "ソースを読んだり、イシューを提出したり、フォークしてパッチを送ったりできます。",
  "Reading your environment details…": "環境の詳細を読み取っています…",
  "Reading {host}...": "{host}を読み込み中...",
  "Recommended: sign in with Plex": "おすすめ：Plexでサインイン",
  Red: "赤",
  "Red cards": "レッドカード",
  "Refresh every": "更新間隔",
  "Refresh this library": "このライブラリを更新",
  "Relay update available": "リレーの更新があります",
  "Remove from your teams": "マイチームから削除",
  Renderer: "レンダラー",
  "Renders mpv inline so playback lives in Harbor itself. Turn off to open it in a separate window instead.":
    "mpvをインラインで描画し、再生をHarbor内で完結させます。オフにすると、別ウィンドウで開きます。",
  "Renders subtitles in a heavier weight. Turn off to use your font's normal weight.":
    "字幕を太めのウェイトで描画します。オフにすると、フォントの通常のウェイトを使います。",
  "Reset size": "サイズをリセット",
  "Resolved from {host}": "{host}から解決されました",
  "Rest the cursor on a poster to peek at the rating, story, and quick actions without opening it. Off by default.":
    "ポスターにカーソルを置くと、開かなくても評価、あらすじ、クイックアクションをのぞけます。デフォルトではオフです。",
  Role: "役割",
  "Rule is active": "ルールは有効です",
  "Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too.":
    "ルールセットは、独自のマッチングを備えたバッジ一式をまとめて提供します。アートの置き換えは、Harbor内蔵バッジの画像だけを差し替えます。badges.jsonのリンクとして共有されたものもここにインポートできます。",
  "Run your own relay": "自分のリレーを運用",
  "Running version {version} of the Watch Together protocol.":
    "Watch Togetherプロトコルのバージョン{version}で動作中です。",
  "Running version {version}. Harbor's public relay updates itself, so there is nothing for you to do.":
    "バージョン{version}で動作中です。Harborの公開リレーは自動で更新されるため、操作は不要です。",
  "Running version {version}. Redeploy to pick up the latest Watch Together fixes. The in-app banner clears once the new version is live.":
    "バージョン{version}で動作中です。Watch Togetherの最新の修正を反映するには再デプロイしてください。新バージョンが公開されると、アプリ内のバナーは消えます。",
  "Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line.":
    "Cloudflareに対して短いダウンロードテストを実行し、結果をここに表示します。実際の回線に合った上限を選べます。",
  "SUBDL API key": "SUBDL APIキー",
  "SUBDL returns nothing until a key is saved here.":
    "ここにキーを保存するまで、SUBDLは何も返しません。",
  "Saturation and brightness": "彩度と明るさ",
  "Save as SVG": "SVGとして保存",
  "Save the rule": "ルールを保存",
  "Search channels": "チャンネルを検索",
  "Search rules": "ルールを検索",
  "Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own.":
    "検索はキーなしでも使えます。キーを追加すると、Harborが字幕を音声に自動で合わせられるようになります。",
  "See which fixes are already in review before you start on one.":
    "作業を始める前に、すでにレビュー中の修正を確認できます。",
  "Seek dot": "シークドット",
  "Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has.":
    "Harborのウォッチリストにあるすべての作品をTraktに送信します。再実行しても安全で、Traktはすでにあるものをスキップします。",
  "Send the alert through the Telegram bot set up on the Destinations tab.":
    "出力先タブで設定したTelegramボットからアラートを送信します。",
  "Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it.":
    "サインイントークンを取得するため、一度だけStremboxdに送信されます。Harborは保持しません。",
  "Set as home team": "ホームチームに設定",
  "Shader files": "シェーダーファイル",
  "Shadow strength": "影の強さ",
  "Shots on target": "枠内シュート",
  "Show a row of the anime on your Simkl plan-to-watch list.":
    "Simklの「見たい」リストにあるアニメの行を表示します。",
  "Show a row of the anime you are part way through.": "途中まで見たアニメの行を表示します。",
  "Show a row of the movies on your Simkl plan-to-watch list.":
    "Simklの「見たい」リストにある映画の行を表示します。",
  "Show a row of the shows on your Simkl plan-to-watch list.":
    "Simklの「見たい」リストにある番組の行を表示します。",
  "Show a row of the shows you are part way through.": "途中まで見た番組の行を表示します。",
  "Show email address": "メールアドレスを表示",
  "Show the code editors": "コードエディターを表示",
  "Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).":
    "バッファまたはダウンロード済みの先読み量を、薄い塗りで表示します。ストリームが完全にキャッシュされると（緑のドット）、自動的に非表示になります。",
  "Sidebar icons play a short animation when you hover them. Turn this off to keep them as plain static icons.":
    "サイドバーのアイコンは、ホバーすると短いアニメーションを再生します。オフにすると、静止した通常のアイコンのままになります。",
  "Sign in to sync your library, add-ons and watch history with Stremio.":
    "サインインして、ライブラリ、アドオン、視聴履歴をStremioと同期します。",
  "Sign in with Full mode to use this catalog.":
    "このカタログを使うには、フルモードでサインインしてください。",
  "Sign out of Stremio": "Stremioからサインアウト",
  "Signed in": "サインイン済み",
  "Signed in as {email}. Your library, add-ons and watch history sync with Stremio.":
    "{email}でサインイン中です。ライブラリ、アドオン、視聴履歴がStremioと同期されます。",
  "Signed in. Enter your server address below.":
    "サインインしました。下にサーバーのアドレスを入力してください。",
  Daily: "毎日",
  Minutes: "分",
  Hours: "時間",
  Days: "日",
  Weeks: "週",
  "Refresh interval": "更新間隔",
  "Refresh unit": "更新の単位",
  "No collections on these servers.": "これらのサーバーにコレクションはありません。",
  "Signs in to Letterboxd and unlocks your diary, friends activity and ratings.":
    "Letterboxdにサインインして、日記、フレンドのアクティビティ、評価を利用できるようにします。",
  "Simkl progress": "Simklの進捗",
  "Simkl rails are turned off, so none of the rows below appear on Home yet.":
    "Simklの行がオフのため、下の行はまだホームに表示されません。",
  "Simple color mode": "シンプルカラーモード",
  "Space in use": "使用中の容量",
  Starter: "スターター",
  "Starting soon": "まもなく開始",
  "Still watching check-in": "視聴継続の確認",
  "Stops syncing on this device. Your library stays safe in your Stremio account.":
    "この端末での同期を停止します。ライブラリはStremioアカウントに安全に保たれます。",
  "Streaming catalogs need a TMDB key": "ストリーミングのカタログにはTMDBキーが必要です",
  "Structured data": "構造化データ",
  "Subsource API key": "Subsource APIキー",
  "Subsource returns nothing until a key is saved here.":
    "ここにキーを保存するまで、Subsourceは何も返しません。",
  "Swap the handle for a sticker, a cat, anything you like.":
    "つまみをステッカーや猫など、好きなものに変えられます。",
  "Switch every rule the list currently shows. With a search active this only touches the matches.":
    "リストに現在表示されているすべてのルールを切り替えます。検索中は、一致したものだけが対象になります。",
  "Switch relay": "リレーを切り替え",
  T: "T",
  "TMDB, Fanart, TVDB, OMDb and RPDB supply posters, artwork and ratings. Adding your own free keys makes artwork load faster and more completely.":
    "ポスター、アートワーク、評価はTMDB、Fanart、TVDB、OMDb、RPDBが提供します。無料のキーをご自身で追加すると、アートワークがより速く、より完全に読み込まれます。",
  "Test a stream title": "ストリームのタイトルをテスト",
  "That pack could not be imported.": "そのパックをインポートできませんでした。",
  "That page answered {status} and sent nothing back.":
    "そのページは{status}を返し、何も送ってきませんでした。",
  "That page answered {status}, so there was nothing to read.":
    "そのページは{status}を返したため、読み取れるものがありませんでした。",
  "That page sent back no readable content.":
    "そのページから読み取れるコンテンツは返されませんでした。",
  "The Last Stand has aired its last episode, so it drops off the row and comes back when a new one lands.":
    "「最後の砦」は最終話が放送済みのため、行から消え、新しいエピソードが追加されると戻ってきます。",
  "The Last Stand stays on the row with an amber countdown to the next episode.":
    "「最後の砦」は行に残り、次のエピソードまでのカウントダウンがアンバー色で表示されます。",
  "The Up Next pill appears {lead} before the end. The bar shows the last three minutes.":
    "「次のエピソード」ピルは終了の{lead}前に表示されます。バーには最後の3分間が表示されます。",
  "The account identifier Stremio uses for your library and addon collection.":
    "Stremioがライブラリとアドオンのコレクションに使用するアカウント識別子です。",
  "The address of the streaming server, including its port.":
    "ストリーミングサーバーのアドレスです。ポートも含めます。",
  "The bar runs to {pct} percent. Everything past the mark is boost.":
    "バーは{pct}パーセントまで伸びます。目印より先はブーストです。",
  "The chrome abiyyu drew for the player: transport, subtitles, shaders, and the rest.":
    "abiyyuがプレーヤー用に描いたクローム：操作バー、字幕、シェーダーなど。",
  "The color of the panel behind the text.": "テキストの背後にあるパネルの色です。",
  "The darkest steps flatten together, which is how an LCD really behaves.":
    "最も暗い階調がまとめてつぶれます。これは実際のLCDの挙動です。",
  "The fill color of the subtitle letters themselves.": "字幕の文字そのものの塗り色です。",
  "The filled part of the timeline. Default follows your Harbor accent.":
    "タイムラインの塗りつぶし部分です。デフォルトではHarborのアクセントカラーに従います。",
  "The full text of every licence covering software distributed with Harbor. Select any entry to save a copy.":
    "Harborに同梱されて配布されるソフトウェアすべてのライセンス全文です。項目を選ぶとコピーを保存できます。",
  "The handle in your profile address, letterboxd.com/your-name.":
    "プロフィールのアドレス letterboxd.com/your-name にあるハンドル名です。",
  "The principal open source components Harbor is built from.":
    "Harborを構成している主なオープンソースコンポーネントです。",
  "The release Harbor watches for. Everything else on this page narrows it down.":
    "Harborが監視するリリースです。このページのほかの項目で絞り込まれます。",
  "The shadow is what keeps the title and buttons readable. Drop it too far and the text starts fighting the artwork.":
    "影はタイトルとボタンを読みやすく保ちます。下げすぎると、テキストがアートワークに埋もれ始めます。",
  "The sidebar set. Click any one to save the SVG.":
    "サイドバーのアイコンセットです。どれかをクリックするとSVGを保存できます。",
  "The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback. Automatic syncing lives in the Sync tab.":
    "再生中にZキーとXキーで字幕のタイミングを調整するとき、画面に表示される小さな読み出しです。自動同期は「同期」タブにあります。",
  "The stroke or halo drawn behind the letters.": "文字の背後に描かれる縁取りまたはハローです。",
  "The text Harbor prints on the badge, for example REMUX.":
    "Harborがバッジに表示するテキストです（例：REMUX）。",
  "This font is not available to styled (ASS) subtitles. Re-import it as a TTF or OTF file.":
    "このフォントはスタイル付き（ASS）字幕では使用できません。TTFまたはOTFファイルとして再インポートしてください。",
  "The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit.":
    "字幕に使用する書体です。どれも合わない場合は、TTF、OTF、WOFFファイルを追加してください。",
  "The volume bar stops at 100 percent. No boost is available.":
    "音量バーは100パーセントで止まります。ブーストは使えません。",
  "Then notify": "その後に通知",
  "These organisations provide their services to Harbor at no cost.":
    "これらの組織は、Harborにサービスを無償で提供しています。",
  "These rows are switched on but hidden from your home page. Choose Show to bring one back.":
    "これらの行はオンですが、ホームページでは非表示です。「表示」を選ぶと元に戻せます。",
  "This badge is hidden everywhere streams show format chips.":
    "このバッジは、ストリームに形式タグが表示されるすべての場所で非表示です。",
  "This badge uses art you picked instead of Harbor's default.":
    "このバッジには、Harborのデフォルトではなく、選んだアートが使われています。",
  "This cannot be undone. You would need to deploy a new relay.":
    "この操作は元に戻せません。新しいリレーをデプロイし直す必要があります。",
  "This deletes those entries from your library. Playing them again re-adds them.":
    "これらの項目がライブラリから削除されます。もう一度再生すると再び追加されます。",
  "Tile your own artwork across the timeline instead of a plain fill.":
    "単色の塗りつぶしの代わりに、独自のアートワークをタイムラインに敷き詰めます。",
  "Titles you are part-way through in your local downloads, even offline.":
    "オフラインでも、ローカルのダウンロード内で途中まで視聴した作品です。",
  "Torrentio 4K": "Torrentio 4K",
  "Trakt progress": "Traktの進捗",
  Trigger: "トリガー",
  "Turn on AniList comments first.": "先にAniListのコメントをオンにしてください。",
  "Turn this off to keep the rule but stop it sending anything for now.":
    "オフにすると、ルールは残したまま、当面は何も送信しなくなります。",
  "Turn this on and Harbor watches just the Live TV channels you starred. Off means every channel in your playlists.":
    "オンにすると、Harborはスターを付けたライブTVチャンネルだけを監視します。オフの場合は、プレイリスト内のすべてのチャンネルが対象です。",
  "Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page.":
    "オンにすると、ホームページにLetterboxdのカタログが追加され、すべての映画ページにLetterboxdパネルが表示されます。",
  "Type any release name here to see what Harbor would badge it with.":
    "リリース名を入力すると、Harborがどのバッジを付けるかを確認できます。",
  "Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.":
    "Simklの進捗はこのアカウントのすべてのプロフィールで共有されるため、「続きを見る」がプロフィールごとに非公開の間は利用できません。",
  "Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.":
    "Traktの進捗はこのアカウントのすべてのプロフィールで共有されるため、「続きを見る」がプロフィールごとに非公開の間は利用できません。",
  "Unavailable while Continue Watching is kept private to each profile.":
    "「続きを見る」がプロフィールごとに非公開の間は利用できません。",
  "Unpin this competition": "この大会のピン留めを解除",
  "Up to 3840 × 2160 when the source has it. Takes a beat longer to start.":
    "ソースが対応している場合は最大3840 × 2160です。開始までに少し時間がかかります。",
  "Uploads stay on this computer. Keep the file under 250 KB.":
    "アップロードしたファイルはこのコンピューターに残ります。ファイルは250 KB未満にしてください。",
  "Use for this fixture": "この試合に使用",
  "Using these": "使用中",
  "Video element": "ビデオ要素",
  "Warming up…": "ウォームアップ中…",
  "What the sidebar icons do when you land on them.":
    "フォーカスしたときのサイドバーアイコンの動作です。",
  "What this rule is called in your list. Leave it empty and Harbor names it after the trigger.":
    "リスト内でのこのルールの名前です。空のままにすると、Harborがトリガーにちなんだ名前を付けます。",
  "Where Play looks first": "再生が最初に探す場所",
  "Where a subtitle line sits across the width of the video.":
    "動画の幅のどこに字幕の行を配置するかを選びます。",
  "Where badges come from": "バッジの入手元",
  "Yellow cards": "イエローカード",
  "You have not added any favourites yet": "お気に入りはまだ追加されていません",
  "Your AniList account": "あなたのAniListアカウント",
  "Your Trakt account": "あなたのTraktアカウント",
  "Your own Harbor account progress. The primary source for almost everyone.":
    "あなた自身のHarborアカウントの進捗です。ほとんどの人にとって主要なソースです。",
  "Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.":
    "設定、レイアウトの状態、小さな参照キャッシュです。キャッシュを消去すると小さくなります。",
  at: "@",
  icons: "アイコン",
  "in 4d 6h": "4日6時間後",
  "in {d}d": "{d}日後",
  "in {d}d {h}h": "{d}日{h}時間後",
  "in {h}h": "{h}時間後",
  "in {h}h {m}m": "{h}時間{m}分後",
  "in {m}m": "{m}分後",
  "in {n}m": "{n}分後",
  "in {n}s": "{n}秒後",
  "nowhere yet": "まだ送信先なし",
  "{count} installed. Their results are merged in with everything else.":
    "{count}件インストール済みです。結果はほかのすべてと統合されます。",
  "{ms} ms": "{ms} ms",
  "{m} of {n} on": "{n}件中{m}件がオン",
  "{n} badges use art you picked instead of Harbor's default.":
    "{n}個のバッジが、Harborのデフォルトではなく選んだアートを使用しています。",
  "{n} badges, by {name}": "{n}個のバッジ（作成者：{name}）",
  "{n} films.": "{n}本の映画。",
  "{n} followed": "{n}件フォロー中",
  "{n} found": "{n}件見つかりました",
  "{n} images in that pack could not be loaded.":
    "そのパック内の{n}枚の画像を読み込めませんでした。",
  "{n} seconds": "{n}秒",
  "{n}x card width": "カード幅の{n}倍",
  "{trigger}. Sends to {channels}.": "{trigger}。{channels}に送信します。",
  "Player controls in Big Picture": "ビッグピクチャーのプレーヤーコントロール",
  Desktop: "デスクトップ",
  "Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.":
    "視聴中、一時停止中でも、トレント全体をバックグラウンドでHarborのストリームキャッシュにダウンロードするので、大きなリミックスも先読みされます。P2Pのみ：デブリッドなどのHTTPSストリームはメモリ内に留まり、ディスクには書き込まれません。ディスク容量と帯域をより多く使い、切り替えまたは終了時に消去されます。",
  "Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.":
    "このコンピューターのメモリからキャッシュサイズを決めます。RAMの約1/16で、256 MBから1 GBの間、先読み75%・後方25%に分けます。ほとんどの接続におすすめです。",
  "Maximum memory used for buffered video, ahead and behind.":
    "先読みと後方のバッファ済み動画に使うメモリの最大量です。",
  "Capped to {size} to protect memory.": "メモリを保護するため{size}に制限されています。",
  "Sign out of Nuvio": "Nuvioからサインアウト",
  "Sign in to Nuvio": "Nuvioにサインイン",
  "Sign in to Nuvio to open your profile.":
    "プロフィールを開くには、Nuvioにサインインしてください。",
  "Paused on PublicMetaDB": "PublicMetaDBで一時停止中",
  "Airing soon": "まもなく放送",
  "in {days}d {hours}h": "{days}日{hours}時間後",
  "in {hours}h {minutes}m": "{hours}時間{minutes}分後",
  "in {minutes}m": "{minutes}分後",
  "Browse by Country": "国別に探す",
  "The canon": "名作",
  "Layout Style": "レイアウトスタイル",
  "In {n} days": "{n}日後",
  "In {d}d {h}h {m}m": "{d}日{h}時間{m}分後",
  "In {h}h {m}m": "{h}時間{m}分後",
  "In {n} min": "{n}分後",
  "My Groups": "マイグループ",
  "Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below.":
    "ブラウザでHarborを承認してから、ここに戻ってください。Harborが自動で開かない場合は、確認ページの「Harborを開く」を使うか、下のコードを貼り付けてください。",
  Nuvio: "Nuvio",
  "Waiting in browser...": "ブラウザで待機中...",
  "Sign in with Nuvio": "Nuvioでサインイン",
  "Opens nuvio.tv/link in your browser. Enter code or approve online.":
    "ブラウザでnuvio.tv/linkを開きます。コードを入力するか、オンラインで承認してください。",
  "Show chapter marks on seekbar": "シークバーにチャプターマークを表示",
  "Remove profile PIN": "プロフィールのPINを削除",
  "Confirm your current PIN to remove protection.":
    "保護を解除するには、現在のPINを確認してください。",
  "Enter PIN to delete": "削除するにはPINを入力",
  "Nuvio account": "Nuvioアカウント",
  "Use primary addons": "プライマリのアドオンを使用",
  "Inherit installed addons and providers configured by the primary profile.":
    "プライマリプロフィールで設定されたインストール済みのアドオンとプロバイダーを引き継ぎます。",
  "Use separate addons": "個別のアドオンを使用",
  "Install and configure independent addons and providers for this profile.":
    "このプロフィール専用に、独立したアドオンとプロバイダーをインストールして設定します。",
  "Pick a 4-digit PIN to lock this profile.":
    "このプロフィールをロックする4桁のPINを選んでください。",
  "Enter the 4-digit PIN to edit this profile.":
    "このプロフィールを編集するには、4桁のPINを入力してください。",
  "Set up Live TV to watch these events.":
    "これらのイベントを視聴するには、ライブTVを設定してください。",
  "mpv could not start": "mpvを起動できませんでした",
  "Playing in your mpv": "お使いのmpvで再生中",
  "Harbor keeps your progress in sync while it plays. Close mpv to come back here.":
    "再生中はHarborが進捗を同期し続けます。ここに戻るには、mpvを閉じてください。",
  "Bringing your Nuvio library?": "Nuvioのライブラリを引き継ぎますか？",
  "Connect Nuvio to sync your profiles, watchlist, and addons.":
    "Nuvioを接続して、プロフィール、ウォッチリスト、アドオンを同期します。",
  "Open Nuvio settings": "Nuvioの設定を開く",
  "Backdrop mosaic": "背景モザイク",
  "Backdrop zoom": "背景ズーム",
  "Snapshot {date}": "スナップショット {date}",
  "Inducted {year}": "{year}年に殿堂入り",
  Credits: "クレジット",
  "Essay by {name}": "{name}によるエッセイ",
  "Essay from the Library": "ライブラリからのエッセイ",
  "Showing {shown} of {total} from the last snapshot.":
    "最新のスナップショットから{total}件中{shown}件を表示しています。",
  "Spine {n}": "スパイン{n}",
  "Film Registry": "フィルム・レジストリ",
  "One other screen version": "ほかの映像化作品が1件",
  "{n} other screen versions": "ほかの映像化作品が{n}件",
  Television: "テレビ",
  Private: "非公開",
  "Remove {title} from {list} on PMDB": "PMDBの{list}から{title}を削除",
  "Add {title} to {list} on PMDB": "PMDBの{list}に{title}を追加",
  "In PMDB": "PMDBに登録済み",
  "Add to PMDB": "PMDBに追加",
  "No Season": "シーズンなし",
  "One episode · Apple Podcasts": "1エピソード · Apple Podcasts",
  "{n} episodes · Apple Podcasts": "{n}エピソード · Apple Podcasts",
  "Based on": "原作・元ネタ",
  Soundtrack: "サウンドトラック",
  "Discussed on": "議論されている場所",
  "Cinema release": "劇場公開",
  "Digital release": "デジタル配信",
  "Remove from {list} on PMDB": "PMDBの{list}から削除",
  "Add to {list} on PMDB": "PMDBの{list}に追加",
  ShotOnWhat: "ShotOnWhat",
  Digital: "デジタル",
  "Shot on": "撮影機材",
  Camera: "カメラ",
  Cameras: "カメラ",
  Lens: "レンズ",
  Lenses: "レンズ",
  "Film stock": "フィルム",
  Finish: "仕上げ",
  "Shares crew with 1 other film": "ほかの1作品とスタッフが共通",
  "Shares crew with {n} other films": "ほかの{n}作品とスタッフが共通",
  "Shares crew with": "スタッフが共通する作品",
  "Three or more of the same crew": "同じスタッフが3人以上",
  "Same source": "同じソース",
  "Shares {n} crew": "スタッフ{n}人が共通",
  "Synced to Nuvio Cloud": "Nuvioクラウドに同期済み",
  Setting: "舞台",
  Period: "時代",
  "The series that carried {name} beyond its own borders": "{name}の枠を超えて広まったシリーズ",
  "The films that carried {name} beyond its own borders": "{name}の枠を超えて広まった映画",
  "1 title from {name}": "{name}の1作品",
  "{n} titles from {name}": "{name}の{n}作品",
  "The country's biggest names, ranked across their whole careers":
    "その国を代表する顔ぶれを、キャリア全体でランキング",
  "The directors from {name}, ranked across their whole careers":
    "{name}出身の監督を、キャリア全体でランキング",
  "Top ten films of {year}": "{year}年のトップテン映画",
  "Classic layout": "クラシックレイアウト",
  "Grid layout": "グリッドレイアウト",
  "Sign in to your Nuvio account to sync continue watching and watch history.":
    "Nuvioアカウントにサインインして、「続きを見る」と視聴履歴を同期します。",
  "Back to My Groups": "マイグループに戻る",
  "Edit group": "グループを編集",
  "Add to Home": "ホームに追加",
  "Delete this group? The original lists on MDBList and Trakt will not be changed.":
    "このグループを削除しますか？MDBListとTraktの元のリストは変更されません。",
  "Enter an MDBList or Trakt list URL.": "MDBListまたはTraktのリストURLを入力してください。",
  "This list is already in this group.": "このリストはすでにこのグループに含まれています。",
  "MDBList or Trakt list URL": "MDBListまたはTraktのリストURL",
  "Add an MDBList or Trakt list to start filling this group.":
    "MDBListまたはTraktのリストを追加して、このグループを埋めていきましょう。",
  "Edit list": "リストを編集",
  "Choose a PNG, JPEG, or WebP image under 10 MB.":
    "10 MB未満のPNG、JPEG、WebP画像を選んでください。",
  "Could not read this image.": "この画像を読み取れませんでした。",
  "This image is too large. Choose a smaller image.":
    "この画像は大きすぎます。もっと小さい画像を選んでください。",
  "New group": "新しいグループ",
  "Use an HTTPS image URL or upload an image.":
    "HTTPSの画像URLを使うか、画像をアップロードしてください。",
  "Group name": "グループ名",
  "Group artwork": "グループのアートワーク",
  "Group artwork preview": "グループのアートワークのプレビュー",
  "Leave the image empty to use the Harbor logo.": "画像を空にすると、Harborのロゴが使われます。",
  "Could not load this list.": "このリストを読み込めませんでした。",
  "Back to group": "グループに戻る",
  "This list is empty.": "このリストは空です。",
  "Added 1 new title from your folders": "フォルダから新しい作品を1件追加しました",
  "Added {n} new titles from your folders": "フォルダから新しい作品を{n}件追加しました",
  "Create a group, choose its artwork, and organize MDBList and Trakt lists inside it.":
    "グループを作成し、アートワークを選んで、その中でMDBListとTraktのリストを整理します。",
  "{n} lists": "{n}件のリスト",
  "Unavailable list": "利用できないリスト",
  "PublicMetaDB list": "PublicMetaDBのリスト",
  "Default list": "デフォルトのリスト",
  "Set as default": "デフォルトに設定",
  "Refresh PublicMetaDB lists": "PublicMetaDBのリストを更新",
  "Your default PublicMetaDB list is unavailable. Select a list and set it as default.":
    "デフォルトのPublicMetaDBリストは利用できません。リストを選んでデフォルトに設定してください。",
  '"Add to PMDB" saves to your default list. Browsing another list does not change it.':
    "「PMDBに追加」はデフォルトのリストに保存されます。ほかのリストを閲覧しても変わりません。",
  'Your first "Add to PMDB" will create a private watchlist.':
    "最初の「PMDBに追加」で、非公開のウォッチリストが作成されます。",
  "This PublicMetaDB list is empty.": "このPublicMetaDBのリストは空です。",
  "{n} in your Nuvio library": "Nuvioライブラリに{n}件",
  "Release to place": "離すと配置",
  "Born today": "今日が誕生日",
  "Seen all {total} films": "全{total}本を視聴済み",
  "Seen {n} of {total} films": "{total}本中{n}本を視聴済み",
  Editing: "編集",
  "Production Design": "美術",
  "Costume Design": "衣装デザイン",
  "Searching streams": "ストリームを検索中",
  "Sources unavailable": "ソースを利用できません",
  "The service refused the request, so there was nothing for the plugin to return.":
    "サービスがリクエストを拒否したため、プラグインが返せるものがありませんでした。",
  "No synopsis yet.": "あらすじはまだありません。",
  "Return to playback": "再生に戻る",
  "You just finished": "視聴を終えたところです",
  "Closing in {n}s": "{n}秒後に閉じます",
  "Arrange the plugin tab": "プラグインタブを整理",
  "This arranges the All plugins page. A single plugin still lists its own rows as it reports them.":
    "「すべてのプラグイン」ページを整理します。単一のプラグインでは、報告された行がそのまま表示されます。",
  "No plugin has any rows to arrange.": "整理できる行を持つプラグインはありません。",
  "All plugins": "すべてのプラグイン",
  "Filter plugins...": "プラグインを絞り込み...",
  "Results for {q}": "{q}の検索結果",
  "Search the plugins for a title": "プラグインでタイトルを検索",
  "No plugin has anything for that title.":
    "そのタイトルに該当するものを持つプラグインはありません。",
  "Every row is hidden. Use Arrange to bring one back.":
    "すべての行が非表示です。「整理」を使って戻してください。",
  "No plugin catalogs yet": "プラグインのカタログはまだありません",
  "Install a plugin that offers rows of its own and they show up here as poster rails.":
    "独自の行を提供するプラグインをインストールすると、ポスターのレールとしてここに表示されます。",
  "Manage plugins": "プラグインを管理",
  Anyone: "だれでも",
  Selected: "選択中",
  "Account Provider": "アカウントプロバイダー",
  "Choose which streaming service powers your active identity, profiles, watch progress, and addons.":
    "アクティブなID、プロフィール、視聴の進捗、アドオンを提供するストリーミングサービスを選びます。",
  "Connected as {email}": "{email}で接続中",
  "Use Stremio's cloud backend. Your library, installed streaming addons, and official watch history stay synced with your Stremio account.":
    "Stremioのクラウドバックエンドを使用します。ライブラリ、インストール済みのストリーミングアドオン、公式の視聴履歴がStremioアカウントと同期されます。",
  "Single cloud account": "単一のクラウドアカウント",
  "Stremio Addon Protocol": "Stremioアドオンプロトコル",
  "Harbor local profiles": "Harborのローカルプロフィール",
  "Connect Stremio": "Stremioに接続",
  "Select Stremio": "Stremioを選択",
  "Use Nuvio's cloud backend. Sync up to 6 cloud profiles, server-side PIN locks, per-profile continue watching, and inherited primary addons.":
    "Nuvioのクラウドバックエンドを使用します。最大6つのクラウドプロフィール、サーバー側のPINロック、プロフィールごとの「続きを見る」、引き継がれるプライマリのアドオンを同期できます。",
  "6 cloud profiles": "6つのクラウドプロフィール",
  "Cloud PIN protection": "クラウドPIN保護",
  "Isolated continue watching": "分離された「続きを見る」",
  "Connect Nuvio": "Nuvioに接続",
  "Select Nuvio": "Nuvioを選択",
  "How Account Provider works:": "アカウントプロバイダーの仕組み：",
  "Selecting a provider shifts your profiles, watch history, and addons into that provider's ecosystem. Both accounts remain authenticated so you can switch between them at any time without losing data.":
    "プロバイダーを選ぶと、プロフィール、視聴履歴、アドオンがそのプロバイダーのエコシステムに移ります。どちらのアカウントも認証済みのままなので、データを失うことなくいつでも切り替えられます。",
  "Profile name is synced directly with your Nuvio account.":
    "プロフィール名はNuvioアカウントと直接同期されます。",
  "Reset to Nuvio avatar": "Nuvioのアバターにリセット",
  "Sign in or link via nuvio.tv/link to sync profiles, watchlist, and addons.":
    "nuvio.tv/linkでサインインまたはリンクして、プロフィール、ウォッチリスト、アドオンを同期します。",
  "Connected to Nuvio": "Nuvioに接続済み",
  "Nuvio Account ID": "NuvioアカウントID",
  "Unique identifier for your Nuvio cloud account.": "Nuvioクラウドアカウントの一意の識別子です。",
  "Stops syncing with your Nuvio account on this device.":
    "このデバイスでのNuvioアカウントとの同期を停止します。",
  "Sync with Nuvio Profile": "Nuvioプロフィールと同期",
  "Link this Harbor profile ({name}) to a specific Nuvio cloud profile slot. Watch progress and Continue Watching will remain isolated to this profile.":
    "このHarborプロフィール（{name}）を、特定のNuvioクラウドプロフィールのスロットにリンクします。視聴の進捗と「続きを見る」はこのプロフィール内に分離されたままです。",
  "Nuvio supports up to 6 cloud profiles with isolated continue watching, synced addons, and PIN locks.":
    "Nuvioは、分離された「続きを見る」、同期されるアドオン、PINロックを備えた最大6つのクラウドプロフィールに対応しています。",
  "Connect Nuvio account": "Nuvioアカウントに接続",
  "Choose a profile to switch. You can edit your own profile's details and settings.":
    "切り替えるプロフィールを選びます。自分のプロフィールの詳細と設定は編集できます。",
  "Sync profiles now": "今すぐプロフィールを同期",
  "Syncing...": "同期中...",
  "Nuvio collection": "Nuvioコレクション",
  "Connect your Nuvio account first. Your installed addons sync from there.":
    "先にNuvioアカウントを接続してください。インストール済みのアドオンはそこから同期されます。",
  "Pulled from your Nuvio account.": "Nuvioアカウントから取得しました。",
  "Addon collection mode": "アドオンコレクションモード",
  "Choose whether Nuvio operates with its own isolated addons or merges with your Stremio library.":
    "Nuvioが独立したアドオンで動作するか、Stremioライブラリと統合されるかを選びます。",
  "Maintain separate addons": "アドオンを別々に管理",
  Isolated: "分離",
  "Maintain an independent addon roster for Nuvio. Stremio addons are kept separate and will not leach into Nuvio pages or playback stream sources.":
    "Nuvio用に独立したアドオン一覧を維持します。Stremioのアドオンは別に保たれ、Nuvioのページや再生のストリームソースに混ざることはありません。",
  "Display combined addons": "アドオンを統合して表示",
  "With tags": "タグ付き",
  "Show both Nuvio and Stremio addons together in your library, with [Nuvio] and [Stremio] origin tags across the Addons manager and streaming sources.":
    "NuvioとStremioの両方のアドオンをライブラリにまとめて表示し、アドオン管理とストリーミングソースで[Nuvio]と[Stremio]の由来タグを付けます。",
  "Privileges for secondary profiles": "セカンダリプロフィールの権限",
  "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.":
    "デフォルトでは、セカンダリプロフィールは自分のプロフィールと設定のみカスタマイズできます。以下の管理操作を行う権限を、セカンダリプロフィールに付与できます。",
  "Allow adding new profiles": "新しいプロフィールの追加を許可",
  "Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.":
    "セカンダリプロフィールの設定と「視聴する人」に「+ プロフィールを追加」ボタンを表示します。",
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    "このファイルはOneDriveにあります。「ファイル オンデマンド」がオンの場合、ダウンロードされるまでクラウドのプレースホルダーです。Finderでコントロールキーを押しながらクリックして選択してください",
  "Allow configuring the profile prompt": "プロフィールのプロンプトの設定を許可",
  "Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.":
    "Harborが誰が視聴しているかを尋ねるタイミングと、プロフィールのサウンドを鳴らすかどうかを、セカンダリプロフィールが変更できるようにします。",
  "Allow switching account provider": "アカウントプロバイダーの切り替えを許可",
  "Allows secondary profiles to access the Account Provider tab and switch between Stremio and Nuvio modes.":
    "セカンダリプロフィールが「アカウントプロバイダー」タブにアクセスし、StremioモードとNuvioモードを切り替えられるようにします。",
  "Allow managing Harbor account": "Harborアカウントの管理を許可",
  "Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.":
    "セカンダリプロフィールが「Harborアカウント」タブにアクセスし、同期状況の確認とクラウド認証情報の管理ができるようにします。",
  "Allow managing Stremio & Nuvio account": "StremioとNuvioアカウントの管理を許可",
  "Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.":
    "セカンダリプロフィールがStremioまたはNuvioのアカウントタブにアクセスし、認証情報、プロフィールのマッピング、インストールリンク、同期されたアドオンを確認できるようにします。",
  "Allow signing out of Stremio & Nuvio from menu":
    "メニューからStremioとNuvioのサインアウトを許可",
  "Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.":
    "セカンダリプロフィールが、右上のプロフィールドロップダウンから、ルートのStremioまたはNuvioアカウントの接続解除やログアウトを行えるようにします。",
  "Account provider": "アカウントプロバイダー",
  "Accessible for primary profile": "プライマリプロフィールでアクセス可能",
  "Account provider settings allow switching between Stremio and Nuvio. This action is restricted to the primary profile.":
    "アカウントプロバイダーの設定では、StremioとNuvioを切り替えられます。この操作はプライマリプロフィールに限定されています。",
  "Harbor master cloud account management is restricted to the primary profile.":
    "Harborマスタークラウドアカウントの管理は、プライマリプロフィールに限定されています。",
  "Nuvio account credentials, profile slot mapping, and cloud addons are restricted to the primary profile.":
    "Nuvioアカウントの認証情報、プロフィールスロットのマッピング、クラウドアドオンは、プライマリプロフィールに限定されています。",
  "Stremio account credentials, install links, and synced addons are restricted to the primary profile.":
    "Stremioアカウントの認証情報、インストールリンク、同期されたアドオンは、プライマリプロフィールに限定されています。",
  "To access administrative account settings, switch to the primary profile or have the primary profile enable permissions in Settings > Profiles > Privileges for secondary profiles.":
    "管理用のアカウント設定にアクセスするには、プライマリプロフィールに切り替えるか、プライマリプロフィールで「設定 > プロフィール > セカンダリプロフィールの権限」から権限を有効にしてもらってください。",
  "Connect your Nuvio account to sync watch progress, profile slots, and addons.":
    "Nuvioアカウントを接続して、視聴の進捗、プロフィールスロット、アドオンを同期します。",
  "Harbor pulls addons configured in your Nuvio profile.":
    "HarborはNuvioプロフィールに設定されたアドオンを取り込みます。",
  "Smoothed frame rate": "スムージング後のフレームレート",
  "Doubling is the cleanest: a 24fps film becomes an exact 48, so every frame is evenly spaced. Fixed 60 divides 24 unevenly and is the usual cause of shimmering or torn motion.":
    "2倍化が最もきれいです。24fpsの映画はちょうど48になり、すべてのフレームが均等に並びます。60固定は24で割り切れないため、ちらつきや映像の乱れの主な原因になります。",
  "Turn on SVP above to choose the frame rate.":
    "フレームレートを選ぶには、上でSVPをオンにしてください。",
  "48 fps": "48 fps",
  "60 fps": "60 fps",
  "Match display": "ディスプレイに合わせる",
  "Autoplay trailer resolution": "予告編の自動再生の解像度",
  "Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start.":
    "ホームと詳細ページで自動再生される予告編の解像度です。解像度が高いほど、開始に時間がかかる場合があります。",
  "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.":
    "カード、ピッカー、Discordのプレゼンスに表示されるアニメ作品の優先言語です。",
  "Nuvio library": "Nuvioライブラリ",
  "Your own Nuvio account progress. The primary source for almost everyone.":
    "あなた自身のNuvioアカウントの進捗です。ほとんどの人にとって主要なソースです。",
  "PublicMetaDB progress": "PublicMetaDBの進捗",
  "Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account.":
    "PublicMetaDBで途中まで視聴した作品を、PublicMetaDBのロゴ付きで行に取り込みます。PublicMetaDBアカウントの接続が必要です。",
  "Keep folders up to date": "フォルダを最新に保つ",
  "Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.":
    "ライブラリを開いたときに、すでにライブラリにあるフォルダを確認し、新しく見つかったものを追加します。すでにある作品はそのままで、「識別」で修正したものも含まれます。",
  "mpv window": "mpvウィンドウ",
  "External player": "外部プレーヤー",
  "Play in my own mpv": "自分のmpvで再生",
  "Opens videos in your installed mpv with your own mpv.conf, scripts and keys. Harbor follows it to save your progress and mark episodes watched.":
    "インストール済みのmpvで、あなた自身のmpv.conf、スクリプト、キー設定を使って動画を開きます。Harborはそれに追従して、進捗を保存しエピソードを視聴済みにします。",
  "mpv location": "mpvの場所",
  "The mpv program to open. Leave empty to use mpv from your PATH.":
    "開くmpvプログラムです。空のままにすると、PATHにあるmpvを使います。",
  "mpv options": "mpvオプション",
  "Extra command line options passed to mpv. Optional.":
    "mpvに渡す追加のコマンドラインオプションです。任意です。",
  "Picture in picture": "ピクチャ・イン・ピクチャ",
  "Picture in picture style": "ピクチャ・イン・ピクチャのスタイル",
  "Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays.":
    "「サイズ変更」はHarborのウィンドウ自体を縮小するため、アプリも一緒に小さくなります。「分離」は動画を専用のフローティングウィンドウに移し、Harborを自由に使えるようにするので、再生しながら閲覧を続けられます。",
  Resize: "サイズ変更",
  Detached: "分離",
  "Harbor could not start the runtime that Android extensions need. Reinstall Harbor, or install Java 17 or newer, then try again.":
    "HarborがAndroid拡張機能に必要なランタイムを起動できませんでした。Harborを再インストールするか、Java 17以降をインストールしてから、もう一度お試しください。",
  "Plugins are disabled for this installation.":
    "このインストールではプラグインが無効になっています。",
  "This does not look like a plugin repository. Harbor reads its own plugin manifests, provider-script manifests and Android extension repositories.":
    "プラグインリポジトリではないようです。Harborは、独自のプラグインマニフェスト、プロバイダースクリプトのマニフェスト、Android拡張機能のリポジトリを読み取ります。",
  "That is an app link, not a web address. Open the repository in a browser and paste the https link to its JSON file.":
    "これはWebアドレスではなく、アプリのリンクです。ブラウザでリポジトリを開き、そのJSONファイルへのhttpsリンクを貼り付けてください。",
  "This kind of extension can only be installed in the desktop app.":
    "この種類の拡張機能は、デスクトップアプリでのみインストールできます。",
  "Could not install: {error}": "インストールできませんでした：{error}",
  "Stopped after {n} failures.": "{n}回失敗して停止しました。",
  "Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose.":
    "プラグインは、Harborが知らないサイトでストリームを探します。ここにあるものはすべて、あなたが選んだリポジトリからあなたがインストールしたものです。",
  "Pause or resume every plugin at once, without removing anything. The switch below decides where they are asked.":
    "何も削除せずに、すべてのプラグインを一括で一時停止または再開します。下のスイッチで、どこで呼び出すかを決めます。",
  "Use plugins outside the Plugins page": "プラグインページ以外でもプラグインを使用",
  "Let Android extensions, which stand up rows of their own, be asked from Home, Discover, Catalogs, search and the Play button too. A plugin with no rows of its own has nowhere else to be found, so it is asked either way.":
    "独自の行を持つAndroid拡張機能を、ホーム、見つける、カタログ、検索、再生ボタンからも呼び出せるようにします。独自の行を持たないプラグインはほかに見つかる場所がないため、どちらの設定でも呼び出されます。",
  "Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.":
    "自動ダウンロードと次のエピソードの先読みでもプラグインを呼び出します。オフにすると、バックグラウンド処理にプラグインを使いません。",
  "Show languages on plugin posters": "プラグインのポスターに言語を表示",
  "Some plugins name a listing after everything it carries, so its languages are in the title. Harbor reads them back out and badges the poster. Shown only when the plugin provides it.":
    "一部のプラグインは、含まれるすべてを一覧の名前に並べるため、言語がタイトルに含まれています。Harborはそこから言語を読み出してポスターにバッジを付けます。プラグインが提供している場合のみ表示されます。",
  "Show quality on plugin posters": "プラグインのポスターに画質を表示",
  "Badge the resolutions a plugin's listing names, best first, and count the rest. Shown only when the plugin provides it.":
    "プラグインの一覧に記載された解像度を、高い順にバッジ表示し、残りは件数で示します。プラグインが提供している場合のみ表示されます。",
  "Refresh all": "すべて更新",
  "Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.":
    "Harborが停止させたプラグインをすべて実行します。応答したものは復帰し、それ以外は一時停止のままです。",
  Android: "Android",
  "Paste the manifest link of a repository you trust. Harbor reads its own plugin repositories, provider-script repositories and Android extension repositories as they are, and installs nothing until you choose to.":
    "信頼できるリポジトリのマニフェストリンクを貼り付けてください。Harborは、独自のプラグインリポジトリ、プロバイダースクリプトのリポジトリ、Android拡張機能のリポジトリをそのまま読み取り、あなたが選ぶまで何もインストールしません。",
  "Reopen playing broadcasts after changing this setting.":
    "この設定を変更したら、再生中の放送を開き直してください。",
  "Please enter your PublicMetaDB API key": "PublicMetaDBのAPIキーを入力してください",
  "Invalid API key or unable to reach PublicMetaDB":
    "APIキーが無効か、PublicMetaDBに接続できません",
  "Connection failed. Check your network or API key":
    "接続に失敗しました。ネットワークまたはAPIキーを確認してください",
  "Connection verified": "接続を確認しました",
  "Connection failed": "接続に失敗しました",
  "Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.":
    "視聴履歴を記録し、再生の再開位置をPublicMetaDBと同期します。接続するには、PublicMetaDBのプロフィール設定でAPIキーを生成してください。",
  "Username (optional)": "ユーザー名（任意）",
  "e.g. username": "例：username",
  "API Key": "APIキー",
  "Hide key": "キーを隠す",
  "Show key": "キーを表示",
  "Connect PublicMetaDB": "PublicMetaDBに接続",
  "Get an API key": "APIキーを取得",
  "Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.":
    "Harborは再生の進捗をスクロブルし、視聴履歴をPublicMetaDBと同期します。",
  "Tracking & Scrobble": "トラッキングとスクロブル",
  "Scrobble playback progress": "再生の進捗をスクロブル",
  "Automatically save resume points and mark completed items in PublicMetaDB as you watch.":
    "視聴中に、再開位置を自動で保存し、完了した作品をPublicMetaDBでマークします。",
  "Show in Continue Watching": "「続きを見る」に表示",
  "Include PublicMetaDB resume points on Harbor's Home Continue Watching rail.":
    "PublicMetaDBの再開位置を、ホームの「続きを見る」のレールに含めます。",
  "Account & Connection": "アカウントと接続",
  "PublicMetaDB username": "PublicMetaDBのユーザー名",
  "Profile linked to publicmetadb.com/u/{username}":
    "プロフィールは publicmetadb.com/u/{username} にリンクされています",
  "Set your username to link directly to your public profile.":
    "ユーザー名を設定すると、公開プロフィールに直接リンクできます。",
  "Set username": "ユーザー名を設定",
  "Verify connection": "接続を確認",
  "Test that your stored API key is still valid and reachable.":
    "保存したAPIキーが有効で、接続できることを確認します。",
  "Testing...": "テスト中...",
  "Test Connection": "接続をテスト",
  "Disconnect PublicMetaDB?": "PublicMetaDBの接続を解除しますか？",
  "Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile.":
    "このプロフィールでは、PublicMetaDBとの再生スクロブルと再開位置の同期が停止します。",
  "Choose trailer playback quality.": "予告編の再生画質を選びます。",
  Seconds: "秒",
  sec: "秒",
  "More like this at the end": "終了時の「こちらもおすすめ」",
  "Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it.":
    "映画、シリーズの最終話、アニメ映画の終了時におすすめを表示します。終了時にはカードが画面いっぱいに広がり、終了前は映画が隅に縮小され、その背後で再生が続きます。",
  "Custom lead time": "カスタムのリード時間",
  "Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes.":
    "最大30分までの正確な時間を入力します。分だけの場合は秒を00、秒だけの場合は分を0として扱います。",
  Countdown: "カウントダウン",
  "Act automatically if nothing is chosen before time runs out.":
    "時間切れまでに何も選ばれなかった場合、自動で実行します。",
  "Countdown length": "カウントダウンの長さ",
  "How long Harbor waits before acting on the countdown.":
    "Harborがカウントダウンの後に実行するまで待つ時間です。",
  "{n}s": "{n}秒",
  "When the countdown ends": "カウントダウン終了時",
  "Close the player, or start whichever recommendation is focused.":
    "プレーヤーを閉じるか、フォーカスされているおすすめを再生します。",
  "Play focused": "フォーカス中のものを再生",
  "Episode and season metadata": "エピソードとシーズンのメタデータ",
  "Cached episode lists, season details and artwork references. Rebuilds as you browse.":
    "キャッシュ済みのエピソード一覧、シーズンの詳細、アートワークの参照情報です。閲覧しながら再構築されます。",
  "{n} entries": "{n}件のエントリ",
  "{n} cache hits": "{n}件のキャッシュヒット",
  "{n} cache misses": "{n}件のキャッシュミス",
  "Poster thumbnails": "ポスターのサムネイル",
  "Episode thumbnails and posters, kept up to 30 days within a 2 GB limit. Rebuilds as you browse.":
    "エピソードのサムネイルとポスターを、2 GBの上限内で最大30日間保持します。閲覧しながら再構築されます。",
  "{size} across {n} files": "{n}ファイルで{size}",
  "How often Harbor re-reads this library automatically.":
    "Harborがこのライブラリを自動的に再読み込みする頻度です。",
  "If you were going to send something, send it to Stremio above, or to one of the charities below. They all do more good with it.":
    "何かを送るなら、上のStremioか、下のチャリティのいずれかに送ってください。どれもそのお金を有効に使ってくれます。",
  "Support Stremio, or give to any charity below, and the badge lands on your profile.":
    "Stremioを支援するか、下のいずれかのチャリティに寄付すると、プロフィールにバッジが贈られます。",
  Halloween: "ハロウィン",
  "Temporary seasonal settings for Spooktober.": "Spooktober向けの期間限定の設定です。",
  "Spooktober banner": "Spooktoberバナー",
  "Hide the banner, keep it small in the top-right corner of the hero, or show the full banner below the hero.":
    "バナーを非表示にするか、ヒーローの右上に小さく表示するか、ヒーローの下に全体を表示するかを選びます。",
  "Small - Top Right": "小 - 右上",
  "Below hero": "ヒーローの下",
  "Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode.":
    "行の見出し、ポスターカード下のタイトル、プレーヤーのタイトルを個別にサイズ変更できます。プレーヤーのタイトルを、エピソードではなくシリーズ名から始めることもできます。",
  "Card title size": "カードタイトルのサイズ",
  "Movie and TV show titles beneath poster cards.":
    "ポスターカードの下に表示される映画とテレビ番組のタイトルです。",
  "Card title preview": "カードタイトルのプレビュー",
  "The Lord of the Rings: The Fellowship of the Ring": "ロード・オブ・ザ・リング／旅の仲間",
  "Sign in to Nuvio first so Harbor knows which watchlist to sync.":
    "Harborがどのウォッチリストを同期するかを判断できるよう、先にNuvioにサインインしてください。",
  "Prize pool": "賞金総額",
  "Match list only; bracket structure is not available for this title.":
    "試合一覧のみです。この作品ではトーナメント表の構成は利用できません。",
  "Race time": "レースタイム",
  "Average speed (mph)": "平均速度（mph）",
  Leader: "リーダー",
  "Full score": "フルスコア",
  "Removed on this device. Some provider playback progress could not be cleared.":
    "このデバイスでは削除しました。一部のプロバイダーの再生進捗は消去できませんでした。",
  "Also clear provider playback progress": "プロバイダーの再生進捗も消去",
  "When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.":
    "「続きを見る」のカードを非表示にしたとき、接続されているすべてのプロバイダーからも保存済みの再生位置を削除します。視聴履歴、評価、ウォッチリストのステータスは変わりません。",
  "No guide source for this playlist. Add an EPG URL to see program listings.":
    "このプレイリストにはガイドソースがありません。番組表を表示するには、EPGのURLを追加してください。",
  "Guide unavailable. Check the EPG source or refresh the playlist.":
    "ガイドを利用できません。EPGソースを確認するか、プレイリストを更新してください。",
  "Move subtitles above player controls": "字幕をプレーヤーコントロールの上に移動",
  "Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.":
    "プレーヤーコントロールの表示中は字幕を持ち上げ、コントロールが字幕を覆わないようにします。すでに高い位置に設定した字幕はそのままです。",
  "Seekr · preview thumbnails": "Seekr · プレビューサムネイル",
  "sk_live_…": "sk_live_…",
  "Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only.":
    "任意。無料のSeekr APIキーを貼り付けると、Seekrのプレビューサムネイルを優先して表示し、Seekrに一致するものがない場合はローカルのFFmpegトリックプレイにフォールバックします。空のままにすると、ローカルのプレビューのみを使います。",
  "Get a key at seekr.tv": "seekr.tvでキーを取得",
  "Seekr preview thumbnails": "Seekrのプレビューサムネイル",
  '"{title}" will be removed from Continue Watching and marked Dropped on connected trackers that support it.':
    "「{title}」は「続きを見る」から削除され、対応している接続済みのトラッカーで「視聴中止」としてマークされます。",
  "Allow playing unreleased episodes": "未公開エピソードの再生を許可",
  "Also remove hardcoded styling": "ハードコードされたスタイルも削除",
  "Auto pre-download next episode": "次のエピソードを自動で先にダウンロード",
  "Automatic (audio track)": "自動（音声トラック）",
  "Automatic (Silero → Moonshine)": "自動（Silero → Moonshine）",
  "Automatic next-episode downloads turned off": "次のエピソードの自動ダウンロードをオフにしました",
  "Automatic next-episode downloads turned on": "次のエピソードの自動ダウンロードをオンにしました",
  "Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests.":
    "自動はまずSileroを使用し、必要に応じてMoonshineを使います。Moonshine直接は、再生テストからの同期でSileroのタイミング照合をスキップします。",
  "Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata.":
    "自動は現在選択中の音声トラックを使用します。字幕から推測したり、承認なしにモデルをダウンロードしたりすることはありません。音声トラックの言語メタデータが正しくない場合は、これを上書きしてください。",
  "Award badge": "アワードバッジ",
  "Award display mode": "アワード表示モード",
  "Award tabs": "アワードタブ",
  "Cached pages": "キャッシュ済みページ",
  "Catalogs only": "カタログのみ",
  "Checking Moonshine…": "Moonshineを確認中…",
  "Checking speech model…": "音声認識モデルを確認中…",
  "Choose external subtitle for Auto sync": "自動同期用の外部字幕を選択",
  "Choose how award wins appear on cards. TV award tabs are always shown at the top.":
    "カードにアワード受賞をどう表示するかを選びます。TVのアワードタブは常に上部に表示されます。",
  "Choose how award wins appear on cards. You can position award tabs below.":
    "カードにアワード受賞をどう表示するかを選びます。アワードタブの位置は下で指定できます。",
  "Connecting to model server…": "モデルサーバーに接続中…",
  "Could not find a source for the next episode.": "次のエピソードのソースが見つかりませんでした。",
  "Could not prepare the next-episode download.":
    "次のエピソードのダウンロードを準備できませんでした。",
  "Could not start the next-episode download.":
    "次のエピソードのダウンロードを開始できませんでした。",
  "Couldn't prepare this download. Try another source.":
    "このダウンロードを準備できませんでした。別のソースをお試しください。",
  "Couldn't start this download. Try another source.":
    "このダウンロードを開始できませんでした。別のソースをお試しください。",
  "Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.":
    "ここでセクションを作成し、グループの編集時にホームのセクションを選びます。行の並べ替えには「ホームをカスタマイズ」を使います。",
  "Done selecting": "選択を完了",
  "Download {language} model": "{language}モデルをダウンロード",
  "Download a Moonshine language model?": "Moonshineの言語モデルをダウンロードしますか？",
  "Download completed": "ダウンロード完了",
  "Download language model": "言語モデルをダウンロード",
  "Download model": "モデルをダウンロード",
  "Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models.":
    "必要な言語だけをダウンロードしてください。モデルは再生セッションをまたいで保持され、言語を切り替えてもダウンロードは発生しません。SileroはMoonshineモデルなしでも動作します。",
  "Download preparation timed out. Choose another source.":
    "ダウンロードの準備がタイムアウトしました。別のソースを選んでください。",
  "Download queued · {pct}%": "ダウンロード待機中 · {pct}%",
  "Downloading model": "モデルをダウンロード中",
  "Drop show": "番組の視聴を中止",
  "Drop show?": "番組の視聴を中止しますか？",
  "Dropped {title}": "{title}の視聴を中止しました",
  "Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.":
    "埋め込み字幕のサイズが作品ごとに変わったり、空の四角が表示されたりしますか？「自分のスタイルを使用」を選んでください。それでもテキストが独自のフォントや色のままの場合は、「ハードコードされたスタイルも削除」をオンにします。四角が出る場合は、フォントでアラビア語も選んでください。",
  "Estimated timing applied": "推定タイミングを適用しました",
  "Failed to transfer primary profile.": "プライマリプロフィールを移行できませんでした。",
  "Failed to transfer primary profile. Please check credentials and try again.":
    "プライマリプロフィールを移行できませんでした。認証情報を確認してもう一度お試しください。",
  Fast: "高速",
  Feed: "フィード",
  "Find external subtitles for Auto sync": "自動同期用の外部字幕を探す",
  "Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes.":
    "スタイル付き字幕に、あなたのサイズ、フォント、色を強制適用して、すべてのファイルの見た目をそろえます。アラビア語や、字幕に四角が表示される場合に最適です。",
  "Hide advanced": "詳細設定を隠す",
  "Hide group title on Home": "ホームでグループのタイトルを非表示",
  "Home section": "ホームのセクション",
  "Home sections": "ホームのセクション",
  "Install Moonshine test runtime": "Moonshineテスト用ランタイムをインストール",
  "Installed locally. The model is used for difficult subtitle sync attempts.":
    "ローカルにインストール済みです。このモデルは、難しい字幕の同期の試行に使用されます。",
  "Installed size": "インストールサイズ",
  "Keep the file's look": "ファイルの見た目を維持",
  "Language model installed": "言語モデルはインストール済みです",
  "Language model not installed": "言語モデルはインストールされていません",
  "Language model to manage": "管理する言語モデル",
  "Listening to playback": "再生を聞き取り中",
  "Manage Moonshine models": "Moonshineモデルを管理",
  "Manually stopped for this episode": "このエピソードでは手動で停止しました",
  "Match my size": "自分のサイズに合わせる",
  "Matched embedded subtitles": "埋め込み字幕と一致しました",
  "Matching source": "一致するソース",
  "Moonshine direct (testing)": "Moonshine直接（テスト中）",
  "Moonshine language": "Moonshineの言語",
  "Moonshine language selection": "Moonshineの言語選択",
  "Moonshine operation failed": "Moonshineの操作に失敗しました",
  "Moonshine's manual language override is set to":
    "Moonshineの手動言語の上書きは次に設定されています：",
  "New Home section": "新しいホームセクション",
  "Next episode downloaded": "次のエピソードをダウンロードしました",
  "Next episode: no matching source found": "次のエピソード：一致するソースが見つかりません",
  "No award": "アワードなし",
  "No downloadable next-episode source is available.":
    "ダウンロード可能な次のエピソードのソースがありません。",
  "No matching release found for the next episode.":
    "次のエピソードに一致するリリースが見つかりませんでした。",
  "No matching source": "一致するソースなし",
  "Not available while only the font changes.": "フォントのみを変更する場合は利用できません。",
  "On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.":
    "デフォルトでオン：「続きを見る」では、公開日がまだ先のエピソードでも次のエピソードを再生できます。オフにすると、放送されるまで再生をブロックします。カウントダウンと「公開予定」ラベルは、どちらの設定でも表示されます。",
  "On still-airing series": "放送中のシリーズで",
  "On the TV": "テレビ上",
  "Optional one-time download. Speech recognition runs on your device; the model is kept between app updates.":
    "任意の1回限りのダウンロードです。音声認識はお使いのデバイス上で実行され、モデルはアプリの更新後も保持されます。",
  "Pre-download notifications": "先行ダウンロードの通知",
  "Pre-download skipped to protect the currently playing torrent.":
    "再生中のトレントを保護するため、先行ダウンロードをスキップしました。",
  "Pre-downloading {episode}": "{episode}を先行ダウンロード中",
  "Preparing in the background": "バックグラウンドで準備中",
  "Primary profile PIN": "プライマリプロフィールのPIN",
  "Processing Moonshine request…": "Moonshineのリクエストを処理中…",
  "PublicMetaDB will mark this show as Dropped, remove it from your PMDB watchlist if present, and clear saved resume progress. Watched episode history is kept.":
    "PublicMetaDBはこの番組を「視聴中止」としてマークし、PMDBのウォッチリストにあれば削除し、保存済みの再開位置を消去します。視聴済みエピソードの履歴は保持されます。",
  "Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it.":
    "参照字幕からずれが示唆されていますが、動画の音声による検証は利用できませんでした。適用前にタイミングを確認してください。",
  "Remove model": "モデルを削除",
  "Remove section": "セクションを削除",
  "Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke.":
    "字幕が行ごとに固定しているタグ（独自のフォントや色など）を削除します。「自分のスタイルを使用」でテキストが変わらない場合に必要です。看板文字やカラオケ表示が崩れます。",
  "Removing a section moves its groups back to My Groups. Your groups and lists are kept.":
    "セクションを削除すると、そのグループはマイグループに戻ります。グループとリストは保持されます。",
  "Searching in the background": "バックグラウンドで検索中",
  "Section name": "セクション名",
  "Select best available source automatically": "利用可能な最適なソースを自動で選択",
  "Select downloads for {title}": "{title}のダウンロードを選択",
  "Select multiple": "複数選択",
  "Selected downloads": "選択したダウンロード",
  "Show in": "表示先",
  "Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode.":
    "公開済みの最新エピソードの後に「こちらもおすすめ」を表示します。今後のエピソードが一覧にある場合も同様です。公開済みの最新エピソードより前には表示されません。",
  "Show the movie or show logo instead of its name at the top of the player when artwork is available.":
    "アートワークがある場合は、プレーヤー上部に作品名の代わりに映画や番組のロゴを表示します。",
  "Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings.":
    "Sileroは、これがなくても同期できます。このモデルは、あなたが承認した場合にのみダウンロードされます。音声の言語が違う場合は、設定でMoonshineの上書きを変更してください。",
  "Speech engine": "音声認識エンジン",
  "Speech engine (testing)": "音声認識エンジン（テスト中）",
  "Speech model operation failed": "音声認識モデルの操作に失敗しました",
  "Sync from playback": "再生からの同期",
  "Target profile PIN": "移行先プロフィールのPIN",
  "The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build.":
    "試験的ランタイムにはPython 3が必要です。このビルドでは、ネイティブランタイムの同梱はまだ利用できません。",
  "The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below.":
    "「新着」「劇場公開中」「再放送」。すっきりしたグリッドにするにはオフにします。スコアタグは下で別に設定します。",
  "The next-episode source is not downloadable.":
    "次のエピソードのソースはダウンロードできません。",
  "The selected audio track is labeled": "選択中の音声トラックのラベル：",
  "The show could not be dropped.": "番組の視聴を中止できませんでした。",
  "This estimate matches subtitles embedded in the video. They may also be mistimed against speech.":
    "この推定は、動画に埋め込まれた字幕と照合したものです。それらも音声とずれている可能性があります。",
  "This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing.":
    "このオフセットは、現在のシーン付近の埋め込みダイアログと照らして測定されました。適用すると字幕トラック全体がずれます。ほかのシーンでは別のタイミングが必要な場合があります。",
  "This source opens a website and cannot be downloaded. Choose another source.":
    "このソースはWebサイトを開くもので、ダウンロードできません。別のソースを選んでください。",
  "This torrent is already playing. Choose another source to avoid interrupting playback.":
    "このトレントはすでに再生中です。再生を中断しないよう、別のソースを選んでください。",
  "to a template to switch between landscape and poster.":
    "をテンプレートに追加すると、横長とポスターを切り替えられます。",
  "Toggle off and on to retry": "オフにしてからオンに戻すと再試行します",
  "Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one.":
    "短い音声サンプルをデバイス上で文字起こしし、難しい字幕を同期します。Harborは音声トラックに合ったインストール済みのモデルを使用し、ない場合はダウンロード前に確認します。",
  "Transferring...": "移行中...",
  "Turn off pre-download notifications": "先行ダウンロードの通知をオフにする",
  "Turn on pre-download notifications": "先行ダウンロードの通知をオンにする",
  "TV cards use 16:9 art when the service supports it; add":
    "TVカードは、サービスが対応していれば16:9のアートを使用します。",
  "Use same release as current playback": "現在の再生と同じリリースを使用",
  "Use title artwork in the player": "プレーヤーで作品のアートワークを使用",
  "Using remembered online source": "記憶したオンラインソースを使用中",
  "Video type": "動画の種類",
  "When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review.":
    "言語が異なる場合、Harborは同じリリースの字幕をタイミングの基準にできます。音声認識を有効にしてモデルをインストールすると、自動同期と再生からの同期で、音声と無音も比較し、確認用のタイミングのずれを提案できます。",
  "Whisper is not included in this build. Install a Windows Harbor build with Whisper support.":
    "このビルドにはWhisperが含まれていません。Whisper対応のWindows版Harborをインストールしてください。",
  "Whisper model download progress": "Whisperモデルのダウンロード進捗",
  "Whisper Tiny speech model": "Whisper Tiny音声認識モデル",
  "You can add up to {count} catalogs. Remove one first.":
    "カタログは最大{count}件まで追加できます。先にどれかを削除してください。",
  "Sync watch progress with AniList": "AniListと視聴の進捗を同期",
  "Sync watch progress with MyAnimeList": "MyAnimeListと視聴の進捗を同期",
  "Offset badge position": "バッジの位置をオフセット",
  "Offset badge size": "バッジのサイズをオフセット",
  "Sync badge position": "バッジの位置を同期",
  "Your library is empty": "ライブラリは空です",
  "Titles you save show up here. What you have watched is under History.":
    "保存した作品がここに表示されます。視聴したものは「履歴」にあります。",
  "End of film": "映画の終わり",
  "The filled part of the timeline. White unless you pick a color.":
    "タイムラインの塗りつぶし部分です。色を選ばない限り白です。",
  "Default (white)": "デフォルト（白）",
  "Image subtitles": "画像字幕",
  "Drawn as pictures: only their position and size can be changed.":
    "画像として描画されるため、位置とサイズのみ変更できます。",
  "Picture and aspect ratio": "映像とアスペクト比",
  "Anime4K and shaders": "Anime4Kとシェーダー",
  "Unknown quality": "画質不明",
  "Signed in as {name}.": "{name}としてサインイン中です。",
  "Not signed in. You can sign in from Settings.":
    "サインインしていません。設定からサインインできます。",
  "No streaming source yet. Harbor will ask for one the first time you press Play.":
    "ストリーミングソースがまだありません。初めて再生を押したときに、Harborが確認します。",
  "One streaming source is ready.": "ストリーミングソースが1つ準備できています。",
  "{n} streaming sources are ready.": "ストリーミングソースが{n}つ準備できています。",
  "Subtitle languages, streaming services and the TMDB key are in Settings.":
    "字幕の言語、ストリーミングサービス、TMDBキーは設定にあります。",
  "For Harbor's menus and labels. You can change it in Settings.":
    "Harborのメニューとラベルの言語です。設定で変更できます。",
  "Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings.":
    "ライブラリ、「続きを見る」、アドオンを引き継ぎます。スキップして、あとで設定からサインインすることもできます。",
  "{name} was added, but it does not find streams. Add one that does.":
    "{name}を追加しましたが、ストリームは見つかりません。ストリームを見つけられるものを追加してください。",
  "Add a streaming source": "ストリーミングソースを追加",
  "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.":
    "Harborは映画や番組を一覧表示しますが、動画そのものは持っていません。ストリーミングソースとは、それを見つけるアドオンのことです。",
  "These are ready:": "準備できているもの：",
  "You need one to play {title}.": "{title}を再生するには、1つ必要です。",
  "You need one to play anything.": "何かを再生するには、1つ必要です。",
  "Looking for your addons…": "アドオンを探しています…",
  "Addon link": "アドオンのリンク",
  "Adding…": "追加中…",
  "Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.":
    "Stremioアカウントには、まだストリーミングソースがありません。アドオンのページからリンクを貼り付けてください。stremio://リンクも使えます。",
  "Paste the link from an addon's page; a stremio:// link works too.":
    "アドオンのページからリンクを貼り付けてください。stremio://リンクも使えます。",
  "Customize pages": "ページをカスタマイズ",
  "Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished.":
    "ページの行を並べ替え、非表示にし、名前を変更します。ページは編集できる状態で開きます。終わったら「編集を完了」を選んでください。",
  "Show all settings": "すべての設定を表示",
  "More settings": "設定をさらに表示",
  "Fewer settings": "設定を減らす",
  "On the wide card": "ワイドカードで",
  "Show release filenames in the Condensed picker.":
    "コンパクトピッカーにリリースのファイル名を表示します。",
  "Show complete addon descriptions in the Stremio picker and downloads.":
    "Stremioピッカーとダウンロードで、アドオンの説明をすべて表示します。",
  "Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes.":
    "Harborのランキングは、スコアの高いソースを先頭に並べます。アドオン順は、Stremioと同じく、各アドオンが返した順序のまま結果を保ちます。どちらのモードでも、下のストリーム優先度でどのアドオンを先頭にするかが決まります。",
  "Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.":
    "Stremioと同じく、各アドオンが返した順序で結果を表示し、アドオンの一覧でグループ化します。",
  "Move focus with the arrow keys and Return.": "矢印キーとReturnキーでフォーカスを移動します。",
  "Keyboard navigation": "キーボード操作",
  "Keyboard navigation in the player": "プレーヤーでのキーボード操作",
  "Turn on keyboard navigation above to use it in the player.":
    "プレーヤーで使うには、上でキーボード操作をオンにしてください。",
  "During playback": "再生中",
  "Title pages": "タイトルページ",
  "Keep unwatched episode details hidden.": "未視聴エピソードの詳細を隠したままにします。",
  "Card previews": "カードのプレビュー",
  "Play previews on cards": "カードでプレビューを再生",
  "Rest the pointer on a card and it opens sideways to play the trailer, with Play beside it. Off: cards stay as they are.":
    "カードにポインターを置くと、カードが横に開いて予告編が再生され、横に「再生」が表示されます。オフの場合、カードはそのままです。",
  "All films": "すべての映画",
  "Choose where videos are saved, and how their folders are organized.":
    "動画の保存先と、フォルダの整理方法を選びます。",
  "The icon in the Dock updates right away.": "Dockのアイコンはすぐに更新されます。",
  "Re-apply to the Dock now": "今すぐDockに再適用",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "画面全体に広がりますが、タイトルバー、メニューバー、Dockは残ります。",
  "Same coverage, but still a window, so switching apps stays instant.":
    "同じ範囲を覆いつつウィンドウのままなので、アプリの切り替えは瞬時に行えます。",
  "Covers everything. The menu bar and the Dock are hidden.":
    "すべてを覆います。メニューバーとDockは非表示になります。",
  "HTML5 plays everything the system's web view supports. mpv handles TrueHD, DTS-HD, AV1, weird containers, and HDR. Auto picks based on the source.":
    "HTML5は、システムのWebビューが対応するものをすべて再生します。mpvは、TrueHD、DTS-HD、AV1、特殊なコンテナ、HDRを扱います。自動はソースに応じて選びます。",
  "Video downloads are managed on the Downloads page.":
    "動画のダウンロードは、ダウンロードページで管理します。",
  "Stop playback when you minimize Harbor to the Dock.":
    "HarborをDockに最小化したとき、再生を停止します。",
  "API keys": "APIキー",
  "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.":
    "設定に入力したキーとトークン：TMDB、デブリッドサービス、字幕などです。",
  "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.":
    "保存済みのTrakt、Simkl、MAL、AniList、Letterboxd、Nuvio、Last.fm、メディアサーバーのログイン、およびHarborアカウントです。",
  "Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost.":
    "サインインとキーは、パスフレーズでファイル内に封印されます。復元には同じパスフレーズが必要で、紛失した場合は誰にも復元できません。",
  Passphrase: "パスフレーズ",
  "Passphrase again": "パスフレーズをもう一度",
  "The two passphrases are not the same.": "2つのパスフレーズが一致しません。",
  "Use at least {n} characters.": "{n}文字以上にしてください。",
  "Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.":
    "サインインとキーはパスフレーズで封印されています。入力してこれらも復元するか、これらを除いてそれ以外をすべて復元してください。",
  "That passphrase does not open this backup's sign-ins.":
    "そのパスフレーズでは、このバックアップのサインインを開けません。",
  "Restore without sign-ins": "サインインを除いて復元",
  "Restore with sign-ins": "サインインも含めて復元",
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.":
    "一部の履歴または設定が大きすぎて同期できません。収まるものは同期され、残りはこのコンピューターに保存されたままです。",
  "Request log": "リクエストログ",
  "If titles, artwork or episode images load slowly, this log shows which requests were slow.":
    "作品、アートワーク、エピソード画像の読み込みが遅い場合、このログでどのリクエストが遅かったかを確認できます。",
  "Request timing log": "リクエストの所要時間ログ",
  "How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out.":
    "最近のリクエストにかかった時間を、遅い順に表示します。誰かに送るまでこのデバイスに留まり、キーやアカウントの詳細が含まれないようアドレスは短縮されます。",
  "Copy request log": "リクエストログをコピー",
  "Save request log…": "リクエストログを保存…",
  "Request log copied.": "リクエストログをコピーしました。",
  "Request log saved.": "リクエストログを保存しました。",
  "Could not copy the request log.": "リクエストログをコピーできませんでした。",
  "{award} Winner": "{award}受賞",
  "{award} Nominee": "{award}ノミネート",
  MT: "MT",
  "Press Enter or Space to type": "EnterまたはSpaceキーで入力",
  "Text mode — Esc to exit": "テキストモード — Escで終了",
  "Saudi Pro League": "サウジ・プロフェッショナルリーグ",
  "Saudi King's Cup": "サウジ・キングスカップ",
  "Arabian Gulf Cup": "アラビアン・ガルフカップ",
  "AFC Asian Cup": "AFCアジアカップ",
  "AFC Champions League Elite": "AFCチャンピオンズリーグ・エリート",
  "AFC Champions League Two": "AFCチャンピオンズリーグ・ツー",
  "AFC Champions League Qualifying": "AFCチャンピオンズリーグ予選",
  "CAF Champions League": "CAFチャンピオンズリーグ",
  "CAF Confederation Cup": "CAFコンフェデレーションカップ",
  "Africa Cup of Nations": "アフリカ・ネーションズカップ",
  "Brasileirao Serie A": "ブラジレイロン セリエA",
  "Brasileirao Serie B": "ブラジレイロン セリエB",
  "Copa do Brasil": "コパ・ド・ブラジル",
  "Campeonato Paulista": "カンピオナート・パウリスタ",
  "Campeonato Carioca": "カンピオナート・カリオカ",
  "Campeonato Mineiro": "カンピオナート・ミネイロ",
  "Campeonato Gaucho": "カンピオナート・ガウーショ",
  "Copa Libertadores": "コパ・リベルタドーレス",
  "Copa Sudamericana": "コパ・スダメリカーナ",
  "Copa America": "コパ・アメリカ",
  "World Cup Qualifying: CONMEBOL": "ワールドカップ予選：CONMEBOL",
  "World Cup Qualifying: CAF": "ワールドカップ予選：CAF",
  "World Cup Qualifying: AFC": "ワールドカップ予選：AFC",
  "Supercopa Rei": "スーペルコパ・レイ",
  "AFC Women's Asian Cup": "AFC女子アジアカップ",
  "Women's Africa Cup of Nations": "女子アフリカ・ネーションズカップ",
  "Africa Cup of Nations Qualifying": "アフリカ・ネーションズカップ予選",
  "Brasileirão Série C": "ブラジレイロン セリエC",
  "Brasileirão Série D": "ブラジレイロン セリエD",
  "Brasileirão Feminino": "ブラジレイロン・フェミニーノ",
  "Copa do Nordeste": "コパ・ド・ノルデステ",
  "Copa Verde": "コパ・ヴェルデ",
  "Campeonato Baiano": "カンピオナート・バイアーノ",
  "Egyptian Premier League": "エジプト・プレミアリーグ",
  "Botola Pro": "ボトラ・プロ",
  "Algerian Ligue 1": "アルジェリア・リーグ・アン",
  "Tunisian Ligue 1": "チュニジア・リーグ・アン",
  "UAE Pro League": "UAEプロリーグ",
  "Qatar Stars League": "カタール・スターズリーグ",
  "Saudi First Division": "サウジ・ファーストディビジョン",
  "Saudi Super Cup": "サウジ・スーパーカップ",
  "Iraq Stars League": "イラク・スターズリーグ",
  "Jordanian Pro League": "ヨルダン・プロリーグ",
  " through ": "～",
  "Bottom center": "下中央",
  "its name": "その名前",
  "TV Short": "TV短編",
};

export default newStrings;
