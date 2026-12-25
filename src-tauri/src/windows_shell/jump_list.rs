//! The menu of Harbor's taskbar button: Continue Watching, Search and Settings, as the Dock
//! icon's menu on a Mac. Windows keeps it while Harbor is quit, so the page only ever sends
//! what may be seen then (no titles for a profile with a PIN).

use std::sync::Mutex;

use serde::Deserialize;
use tauri::{AppHandle, Emitter};
use windows::core::{w, Interface, GUID, HSTRING, PWSTR};
use windows::Win32::Foundation::PROPERTYKEY;
use windows::Win32::System::Com::StructuredStorage::{
    PROPVARIANT, PROPVARIANT_0, PROPVARIANT_0_0, PROPVARIANT_0_0_0,
};
use windows::Win32::System::Com::{
    CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
    COINIT_APARTMENTTHREADED,
};
use windows::Win32::System::Variant::VT_LPWSTR;
use windows::Win32::UI::Shell::Common::{IObjectArray, IObjectCollection};
use windows::Win32::UI::Shell::PropertiesSystem::IPropertyStore;
use windows::Win32::UI::Shell::{
    DestinationList, EnumerableObjectCollection, ICustomDestinationList, IShellLinkW, SHStrDupW,
    SetCurrentProcessExplicitAppUserModelID, ShellLink,
};

use crate::launch_action::LaunchAction;

/// `PKEY_Title`, the name an entry is listed under.
const TITLE: PROPERTYKEY = PROPERTYKEY {
    fmtid: GUID::from_u128(0xf29f85e0_4ff9_1068_ab91_08002b27b3d9),
    pid: 2,
};
/// Windows drops the whole menu when a text is longer than it can show.
const TEXT_LIMIT: usize = 200;

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Payload {
    profile_id: Option<String>,
    #[serde(default)]
    recent_title: String,
    #[serde(default)]
    recent: Vec<Recent>,
    search: Option<String>,
    settings: Option<String>,
}

#[derive(Debug, Deserialize)]
struct Recent {
    id: String,
    title: String,
    subtitle: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
struct Entry {
    title: String,
    arguments: String,
}

#[derive(Debug, PartialEq)]
struct Plan {
    heading: String,
    recent: Vec<Entry>,
    tasks: Vec<Entry>,
}

fn plan(payload: Payload) -> Plan {
    let profile = payload.profile_id.as_deref();
    let recent = payload.recent.iter().map(|recent| {
        let title = match recent.subtitle.as_deref() {
            Some(subtitle) => format!("{} · {subtitle}", recent.title),
            None => recent.title.clone(),
        };
        Entry {
            title: shortened(&title),
            arguments: LaunchAction::resume(&recent.id, profile).arguments(),
        }
    });
    let task = |action: &str, label: Option<String>| {
        label.map(|label| Entry {
            title: shortened(&label),
            arguments: LaunchAction::plain(action).arguments(),
        })
    };
    Plan {
        heading: shortened(&payload.recent_title),
        recent: recent.collect(),
        tasks: [
            task("search", payload.search),
            task("settings", payload.settings),
        ]
        .into_iter()
        .flatten()
        .collect(),
    }
}

fn shortened(text: &str) -> String {
    if text.chars().count() <= TEXT_LIMIT {
        return text.to_string();
    }
    text.chars().take(TEXT_LIMIT - 1).chain(['…']).collect()
}

/// The name Windows knows Harbor's windows, shortcuts and taskbar menu by. Without it the
/// taskbar guesses one from the program's path and doesn't find the menu.
pub(crate) fn name_process(identifier: &str) {
    // A debug build must not take over the installed app's menu.
    if cfg!(debug_assertions) {
        return;
    }
    let named = unsafe { SetCurrentProcessExplicitAppUserModelID(&HSTRING::from(identifier)) };
    if let Err(error) = named {
        eprintln!("[harbor::windows] no taskbar identity: {error}");
    }
}

/// Takes the payload of the Dock menu that shows while Harbor is quit (`createQuitMenu`).
#[tauri::command(async)]
pub(crate) fn windows_jump_list_set(app: AppHandle, payload: String) -> Result<(), String> {
    let payload: Payload = serde_json::from_str(&payload).map_err(|e| e.to_string())?;
    if cfg!(debug_assertions) {
        return Ok(());
    }
    commit(&app.config().identifier, plan(payload))
}

/// What this Harbor was started for from the taskbar menu. Gives it once, so that reloading
/// the page does not do it again.
#[tauri::command]
pub(crate) fn windows_jump_list_take() -> Option<LaunchAction> {
    static TAKEN: Mutex<bool> = Mutex::new(false);
    let mut taken = TAKEN.lock().unwrap_or_else(|e| e.into_inner());
    if std::mem::replace(&mut *taken, true) {
        return None;
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    LaunchAction::from_args(&args)
}

/// Hands on what a second Harbor was started for, under the name the Dock's choices have.
// Only the shipped app hands over to a running one (lib.rs).
#[cfg_attr(debug_assertions, allow(dead_code))]
pub(crate) fn report(app: &AppHandle, args: &[String]) {
    if let Some(action) = LaunchAction::from_args(args) {
        if let Err(error) = app.emit_to("main", "mac-native://dock", action) {
            eprintln!("[harbor::windows] taskbar choice lost: {error}");
        }
    }
}

fn commit(identifier: &str, plan: Plan) -> Result<(), String> {
    // One at a time: a menu is begun and committed in steps.
    static TURN: Mutex<()> = Mutex::new(());
    let identifier = identifier.to_string();
    // The shell's objects want a thread of their own kind, which Tauri's are not.
    std::thread::spawn(move || {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
            let result = build(&identifier, &plan);
            CoUninitialize();
            result
        }
    })
    .join()
    .map_err(|_| "taskbar menu failed".to_string())?
    .map_err(|e: windows::core::Error| format!("taskbar menu: {e}"))
}

unsafe fn build(identifier: &str, plan: &Plan) -> windows::core::Result<()> {
    let list: ICustomDestinationList =
        CoCreateInstance(&DestinationList, None, CLSCTX_INPROC_SERVER)?;
    list.SetAppID(&HSTRING::from(identifier))?;
    let mut slots = 0u32;
    // What the person removed by hand has to stay out, or Windows refuses the list.
    let removed = removed_arguments(&list.BeginList::<IObjectArray>(&mut slots)?);
    let recent: Vec<&Entry> = plan
        .recent
        .iter()
        .filter(|entry| !removed.contains(&entry.arguments))
        .collect();
    if !recent.is_empty() {
        let entries = collection(&recent)?;
        // Refused when the person has switched recent items off in Windows' settings. Search
        // and Settings are still welcome then.
        if let Err(error) = list.AppendCategory(&HSTRING::from(plan.heading.as_str()), &entries) {
            eprintln!("[harbor::windows] no titles in the taskbar menu: {error}");
        }
    }
    if !plan.tasks.is_empty() {
        let tasks: Vec<&Entry> = plan.tasks.iter().collect();
        list.AddUserTasks(&collection(&tasks)?)?;
    }
    list.CommitList()
}

unsafe fn removed_arguments(removed: &IObjectArray) -> Vec<String> {
    (0..removed.GetCount().unwrap_or(0))
        .filter_map(|i| {
            let link: IShellLinkW = removed.GetAt(i).ok()?;
            let mut text = [0u16; 1024];
            link.GetArguments(&mut text).ok()?;
            let end = text.iter().position(|&c| c == 0).unwrap_or(text.len());
            Some(String::from_utf16_lossy(&text[..end]))
        })
        .collect()
}

unsafe fn collection(entries: &[&Entry]) -> windows::core::Result<IObjectArray> {
    let all: IObjectCollection =
        CoCreateInstance(&EnumerableObjectCollection, None, CLSCTX_INPROC_SERVER)?;
    for entry in entries {
        all.AddObject(&link(entry)?)?;
    }
    all.cast()
}

unsafe fn link(entry: &Entry) -> windows::core::Result<IShellLinkW> {
    let exe = std::env::current_exe().unwrap_or_default();
    let exe = HSTRING::from(exe.as_os_str());
    let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
    link.SetPath(&exe)?;
    link.SetArguments(&HSTRING::from(entry.arguments.as_str()))?;
    link.SetIconLocation(&exe, 0)?;
    link.SetDescription(w!(""))?;
    let store: IPropertyStore = link.cast()?;
    let title = SHStrDupW(&HSTRING::from(entry.title.as_str()))?;
    // Frees the title when it goes.
    store.SetValue(&TITLE, &text_value(title))?;
    store.Commit()?;
    Ok(link)
}

fn text_value(text: PWSTR) -> PROPVARIANT {
    PROPVARIANT {
        Anonymous: PROPVARIANT_0 {
            Anonymous: std::mem::ManuallyDrop::new(PROPVARIANT_0_0 {
                vt: VT_LPWSTR,
                wReserved1: 0,
                wReserved2: 0,
                wReserved3: 0,
                Anonymous: PROPVARIANT_0_0_0 { pwszVal: text },
            }),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn planned(json: &str) -> Plan {
        plan(serde_json::from_str(json).unwrap())
    }

    #[test]
    fn the_dock_payload_becomes_titles_and_two_tasks() {
        let plan = planned(
            r#"{"profileId":"p1","recentTitle":"Continue Watching","search":"Search",
                "settings":"Settings","recent":[
                {"id":"tt1:1:2","title":"Дом","subtitle":"S1 E2"},{"id":"tt2","title":"Film"}]}"#,
        );
        assert_eq!(plan.heading, "Continue Watching");
        assert_eq!(plan.recent[0].title, "Дом · S1 E2");
        assert_eq!(
            LaunchAction::from_args(&plan.recent[0].arguments.split(' ').collect::<Vec<_>>()),
            Some(LaunchAction::resume("tt1:1:2", Some("p1")))
        );
        assert_eq!(plan.recent[1].title, "Film");
        let tasks: Vec<_> = plan.tasks.iter().map(|t| t.arguments.as_str()).collect();
        assert_eq!(
            tasks,
            ["--harbor-action=search", "--harbor-action=settings"]
        );
    }

    #[test]
    fn a_profile_with_a_pin_leaves_only_search_and_settings() {
        let plan = planned(
            r#"{"profileId":"p1","recentTitle":"Continue Watching","recent":[],
                "search":"Search","settings":"Settings"}"#,
        );
        assert!(plan.recent.is_empty());
        assert_eq!(plan.tasks.len(), 2);
    }

    #[test]
    fn long_texts_are_cut() {
        assert_eq!(shortened(&"é".repeat(500)).chars().count(), TEXT_LIMIT);
        assert_eq!(shortened("Search"), "Search");
    }

    #[test]
    fn windows_accepts_the_menu() {
        let identifier = format!("app.harbor.test.{}", std::process::id());
        let entry = |title: &str, action: LaunchAction| Entry {
            title: title.to_string(),
            arguments: action.arguments(),
        };
        let menu = Plan {
            heading: "Continue Watching".to_string(),
            recent: vec![entry("Дом · S1 E2", LaunchAction::resume("tt1", Some("p")))],
            tasks: vec![entry("Search", LaunchAction::plain("search"))],
        };
        commit(&identifier, menu).unwrap();
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().unwrap();
            {
                let list: ICustomDestinationList =
                    CoCreateInstance(&DestinationList, None, CLSCTX_INPROC_SERVER).unwrap();
                list.DeleteList(&HSTRING::from(identifier.as_str()))
                    .unwrap();
            }
            CoUninitialize();
        }
    }
}
