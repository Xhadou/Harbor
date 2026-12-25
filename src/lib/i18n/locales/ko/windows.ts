// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    '이 파일은 OneDrive에 있습니다. "Files On-Demand"가 켜져 있으면 다운로드되기 전까지 클라우드 자리표시자로 유지됩니다. 파일 탐색기에서 파일을 마우스 오른쪽 버튼으로 클릭한 후 다음을 선택하세요',
  "The icon in the taskbar updates right away.": "작업 표시줄의 아이콘이 즉시 업데이트됩니다.",
  "Re-apply to the taskbar now": "지금 작업 표시줄에 다시 적용",
  "Fills the screen, but the taskbar stays.": "화면을 채우되 작업 표시줄은 유지합니다.",
  "Covers everything. The taskbar is hidden.": "모든 것을 덮습니다. 작업 표시줄이 숨겨집니다.",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "이 PC에서는 아무것도 동기화되지 않고 있습니다. 다시 로그인하면 이어집니다.",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "이제 Harbor를 사용하려면 계정이 필요합니다. 이 PC의 프로필과 설정은 계정으로 옮겨집니다.",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "{username} 계정과 공개 페이지, 친구, 동기화된 모든 내용이 삭제됩니다. 이 작업은 되돌릴 수 없습니다. 프로필은 이 PC에서 제거되고 다른 기기에서는 로그아웃됩니다. 다운로드한 동영상은 폴더에 그대로 남습니다. Stremio와 다른 서비스의 데이터는 그대로 유지됩니다.",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "mpv, FFmpeg 및 기타 GPL 소프트웨어를 포함하는 Windows 앱의 배포 조건입니다.",
  "Move focus with the arrow keys and Enter.": "방향키와 Enter 키로 포커스를 이동합니다.",
  "Show sidebar": "사이드바 표시",
  "Hide sidebar": "사이드바 숨기기",
  "Show or hide the sidebar": "사이드바 표시 또는 숨기기",
  "This one can't be changed.": "이 단축키는 변경할 수 없습니다.",
  "Harbor links": "Harbor 링크",
  "Open harbor:// links in this app": "harbor:// 링크를 이 앱에서 열기",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "초대와 공유된 작품 및 목록이 이 링크를 사용합니다. 끄면 이전에 이 링크를 열던 앱이 다시 엽니다.",
};

export default windows;
