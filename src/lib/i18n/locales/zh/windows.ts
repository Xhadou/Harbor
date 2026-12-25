// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    "此文件位于 OneDrive 中。如果已开启“文件按需”，下载前该文件只是云端占位符。请在文件资源管理器中右键点击它，然后选择",
  "The icon in the taskbar updates right away.": "任务栏中的图标会立即更新。",
  "Re-apply to the taskbar now": "立即重新应用到任务栏",
  "Fills the screen, but the taskbar stays.": "填满屏幕，同时保留任务栏。",
  "Covers everything. The taskbar is hidden.": "覆盖所有内容。任务栏会被隐藏。",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "这台电脑 上的内容没有在同步。重新登录即可继续。",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "Harbor 现在需要账户。你在这台电脑 上的个人资料和设置会转入该账户。",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "这将删除 {username}、其公开页面、好友以及同步到该账户的所有内容，且无法撤销。其个人资料会从这台电脑 上移除，你的其他设备将被登出。已下载的视频仍保留在其文件夹中。Stremio 和你的其他服务中的数据不受影响。",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "Windows 应用的分发条款，因为其中包含 mpv、FFmpeg 和其他 GPL 软件。",
  "Move focus with the arrow keys and Enter.": "用方向键和 Enter 键移动焦点。",
  "Show sidebar": "显示侧边栏",
  "Hide sidebar": "隐藏侧边栏",
  "Show or hide the sidebar": "显示或隐藏侧边栏",
  "This one can't be changed.": "此快捷键无法更改。",
  "Harbor links": "Harbor 链接",
  "Open harbor:// links in this app": "在此应用中打开 harbor:// 链接",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "邀请以及分享的影视和片单会使用这些链接。关闭后，将重新由之前打开它们的应用来打开。",
};

export default windows;
