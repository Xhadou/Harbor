// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    "Ten plik znajduje się w OneDrive. Jeśli funkcja „Pliki na żądanie” jest włączona, plik pozostaje symbolem zastępczym w chmurze, dopóki nie zostanie pobrany. Kliknij go prawym przyciskiem myszy w Eksploratorze plików i wybierz",
  "The icon in the taskbar updates right away.": "Ikona na pasku zadań aktualizuje się od razu.",
  "Re-apply to the taskbar now": "Zastosuj ponownie do paska zadań",
  "Fills the screen, but the taskbar stays.": "Wypełnia ekran, ale zachowuje pasek zadań.",
  "Covers everything. The taskbar is hidden.": "Zasłania wszystko. Pasek zadań jest ukryty.",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "Na tym komputerze nic się nie synchronizuje. Zaloguj się ponownie, a synchronizacja ruszy dalej.",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "Harbor wymaga teraz konta. Twoje profile i ustawienia z tego komputera zostaną do niego przeniesione.",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "Spowoduje to usunięcie konta {username}, jego strony publicznej, znajomych i wszystkiego, co było z nim zsynchronizowane. Tego nie można cofnąć. Profile tego konta zostaną usunięte z tego komputera, a pozostałe urządzenia zostaną wylogowane. Pobrane filmy zostaną w swoim folderze. Dane w Stremio i innych usługach pozostaną bez zmian.",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "Warunki rozpowszechniania aplikacji dla Windows, ponieważ zawiera ona mpv, FFmpeg i inne oprogramowanie na licencji GPL.",
  "Move focus with the arrow keys and Enter.": "Przesuwaj fokus klawiszami strzałek i Enter.",
  "Show sidebar": "Pokaż pasek boczny",
  "Hide sidebar": "Ukryj pasek boczny",
  "Show or hide the sidebar": "Pokaż lub ukryj pasek boczny",
  "This one can't be changed.": "Tego skrótu nie można zmienić.",
  "Harbor links": "Linki Harbor",
  "Open harbor:// links in this app": "Otwieraj linki harbor:// w tej aplikacji",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "Z tych linków korzystają zaproszenia oraz udostępnione tytuły i listy. Po wyłączeniu znów będzie je otwierać aplikacja, która robiła to wcześniej.",
};

export default windows;
