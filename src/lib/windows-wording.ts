/**
 * What Windows says where a text names something only a Mac has. Keyed by the text the app
 * asks for, so the places that say it are written once; translated in each language's
 * `windows.ts`. A text naming the Mac that is not here must not be shown on Windows
 * (`tests/windows-wording.test.ts`).
 */
export const WINDOWS_WORDING: Readonly<Record<string, string>> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Control-click it in Finder and pick':
    'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick',
  "The icon in the Dock updates right away.": "The icon in the taskbar updates right away.",
  "Re-apply to the Dock now": "Re-apply to the taskbar now",
  "Fills the screen, but the title bar, the menu bar and the Dock stay.":
    "Fills the screen, but the taskbar stays.",
  "Covers everything. The menu bar and the Dock are hidden.":
    "Covers everything. The taskbar is hidden.",
  "Nothing on this Mac is syncing. Sign in again and it carries on.":
    "Nothing on this PC is syncing. Sign in again and it carries on.",
  "Harbor now needs an account. Your profiles and settings on this Mac move into it.":
    "Harbor now needs an account. Your profiles and settings on this PC move into it.",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this Mac, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.",
  "The terms the Mac app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.",
  "Move focus with the arrow keys and Return.": "Move focus with the arrow keys and Enter.",
};
