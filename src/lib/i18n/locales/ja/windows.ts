// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    "このファイルはOneDriveにあります。「ファイル オンデマンド」がオンの場合、ダウンロードされるまではクラウド上のプレースホルダーです。エクスプローラーで右クリックし、次を選択してください",
  "The icon in the taskbar updates right away.": "タスクバーのアイコンはすぐに更新されます。",
  "Re-apply to the taskbar now": "今すぐタスクバーに再適用",
  "Fills the screen, but the taskbar stays.":
    "画面いっぱいに広げ、タスクバーは表示したままにします。",
  "Covers everything. The taskbar is hidden.": "すべてを覆います。タスクバーは非表示になります。",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "この PC では何も同期されていません。もう一度サインインすると再開します。",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "Harborの利用にはアカウントが必要になりました。このPCのプロフィールと設定はアカウントに引き継がれます。",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "{username}と、その公開ページ、フレンド、同期されたすべてのデータを削除します。この操作は取り消せません。プロフィールはこのPCから削除され、ほかのデバイスはサインアウトされます。ダウンロードした動画はフォルダに残ります。Stremioやほかのサービスのデータはそのまま残ります。",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "Windows版アプリの配布条件です。mpv、FFmpegなどのGPLソフトウェアを含むためです。",
  "Move focus with the arrow keys and Enter.": "矢印キーとEnterキーでフォーカスを移動します。",
  "Show sidebar": "サイドバーを表示",
  "Hide sidebar": "サイドバーを隠す",
  "Show or hide the sidebar": "サイドバーの表示／非表示",
  "This one can't be changed.": "このショートカットは変更できません。",
  "Harbor links": "Harborのリンク",
  "Open harbor:// links in this app": "harbor:// リンクをこのアプリで開く",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "招待や、共有された作品とリストはこのリンクを使います。オフにすると、以前このリンクを開いていたアプリで再び開きます。",
};

export default windows;
