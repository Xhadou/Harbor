//! Tells a click in Windows' media panel from a media key. Both reach Harbor as the same event.

/// The programs that show the panel: in the volume display, the quick settings and on the
/// lock screen, by version of Windows.
const PANEL_PROGRAMS: &[&str] = &[
    "shellexperiencehost.exe",
    "shellhost.exe",
    "explorer.exe",
    "lockapp.exe",
];
/// Windows of the same programs that hold no panel: the desktop, taskbars and folders.
const OTHER_WINDOWS: &[&str] = &[
    "Progman",
    "WorkerW",
    "Shell_TrayWnd",
    "Shell_SecondaryTrayWnd",
    "CabinetWClass",
    "ExploreWClass",
];

fn is_panel(program: &str, class: &str) -> bool {
    let file = program.rsplit(['\\', '/']).next().unwrap_or_default();
    PANEL_PROGRAMS
        .iter()
        .any(|panel| file.eq_ignore_ascii_case(panel))
        && !OTHER_WINDOWS.contains(&class)
}

/// Whether the event being handled came from the panel. Unsure counts as a key, so a paused
/// film is never started by surprise.
#[cfg(windows)]
pub(crate) fn is_clicked() -> bool {
    use windows::Win32::Foundation::POINT;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, VK_MEDIA_NEXT_TRACK, VK_MEDIA_PLAY_PAUSE, VK_MEDIA_PREV_TRACK,
        VK_MEDIA_STOP,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetAncestor, GetCursorPos, GetForegroundWindow, WindowFromPoint, GA_ROOT,
    };

    let keys = [
        VK_MEDIA_PLAY_PAUSE,
        VK_MEDIA_NEXT_TRACK,
        VK_MEDIA_PREV_TRACK,
        VK_MEDIA_STOP,
    ];
    if keys
        .iter()
        .any(|key| unsafe { GetAsyncKeyState(i32::from(key.0)) } < 0)
    {
        return false;
    }
    if shows_panel(unsafe { GetForegroundWindow() }) {
        return true;
    }
    // The volume display takes clicks without coming to the front.
    let mut at = POINT::default();
    if unsafe { GetCursorPos(&mut at) }.is_err() {
        return false;
    }
    shows_panel(unsafe { GetAncestor(WindowFromPoint(at), GA_ROOT) })
}

#[cfg(windows)]
fn shows_panel(hwnd: windows::Win32::Foundation::HWND) -> bool {
    use windows::core::PWSTR;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetClassNameW, GetWindowThreadProcessId};

    if hwnd.is_invalid() {
        return false;
    }
    let mut class = [0_u16; 128];
    let length = unsafe { GetClassNameW(hwnd, &mut class) }.max(0) as usize;
    let class = String::from_utf16_lossy(&class[..length]);
    let mut pid = 0;
    unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
    let Ok(process) = (unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) })
    else {
        return false;
    };
    let mut path = [0_u16; 1024];
    let mut length = path.len() as u32;
    let named = unsafe {
        QueryFullProcessImageNameW(
            process,
            PROCESS_NAME_WIN32,
            PWSTR(path.as_mut_ptr()),
            &mut length,
        )
    };
    let _ = unsafe { CloseHandle(process) };
    named.is_ok() && is_panel(&String::from_utf16_lossy(&path[..length as usize]), &class)
}

#[cfg(test)]
mod tests {
    use super::is_panel;

    #[test]
    fn the_panel_is_known_by_its_program() {
        for (program, class) in [
            (
                r"C:\Windows\SystemApps\ShellExperienceHost_x\ShellExperienceHost.exe",
                "Windows.UI.Core.CoreWindow",
            ),
            (r"C:\Windows\System32\ShellHost.exe", "ControlCenterWindow"),
            (r"C:\WINDOWS\explorer.exe", "NativeHWNDHost"),
        ] {
            assert!(is_panel(program, class), "{program}");
        }
    }

    #[test]
    fn the_desktop_the_taskbar_and_other_programs_are_not_the_panel() {
        for (program, class) in [
            (r"C:\Windows\explorer.exe", "Progman"),
            (r"C:\Windows\explorer.exe", "Shell_TrayWnd"),
            (r"C:\Windows\explorer.exe", "CabinetWClass"),
            (r"C:\Games\notexplorer.exe", "Game"),
            ("", ""),
        ] {
            assert!(!is_panel(program, class), "{program} {class}");
        }
    }
}
