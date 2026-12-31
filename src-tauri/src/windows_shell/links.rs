//! `harbor://` and `stremio://` in the Windows registry, by the rules in `link_rules.rs`. The
//! installer registers only `harbor-mac://`, where MyAnimeList's sign-in returns, and `loaf://`,
//! since it overwrites whatever is there. What another program had is kept beside our own settings and
//! put back when the links are given back or Loaf is uninstalled (installer/hooks.nsh).

use std::path::{Path, PathBuf};

use windows_registry::{Key, Result, CURRENT_USER, LOCAL_MACHINE};

use crate::link_rules::{at_start, holder, Choice, Holder, Step};

/// The text Tauri's installer writes too. It tells our own entry from another program's.
const LABEL: &str = "URL:app.harbor.windows protocol";
const RETURNS_TO_US: &str = "harbor-mac";
const OURS: &str = "loaf";

struct Links {
    /// Where Windows looks a handler up, under the current user.
    classes: String,
    /// Our own key: a value per kind with what the person chose, a key per kind with what
    /// another program had there.
    own: String,
    exe: PathBuf,
}

fn is_gone(exe: &Path) -> bool {
    let drive_is_there = exe.ancestors().last().is_some_and(Path::is_dir);
    exe.is_absolute() && drive_is_there && matches!(exe.try_exists(), Ok(false))
}

fn copy(from: &Key, to: &Key) -> Result<()> {
    for (name, value) in from.values()? {
        to.set_value(name, &value)?;
    }
    for name in from.keys()? {
        copy(&from.open(&name)?, &to.create(&name)?)?;
    }
    Ok(())
}

impl Links {
    fn installed() -> std::io::Result<Self> {
        let exe = std::env::current_exe()?;
        Ok(Self {
            classes: r"Software\Classes".into(),
            own: r"Software\Harbor for Windows\Links".into(),
            exe: dunce::simplified(&exe).to_path_buf(),
        })
    }

    fn handler(&self, scheme: &str) -> String {
        format!(r"{}\{scheme}", self.classes)
    }

    fn kept(&self, scheme: &str) -> String {
        format!(r"{}\{scheme}", self.own)
    }

    fn holder(&self, scheme: &str) -> Holder {
        let read = |root: &Key, handler: String| {
            root.open(format!(r"{handler}\shell\open\command"))
                .and_then(|key| key.get_string(""))
                .ok()
        };
        // The user's own entry wins over the one for the whole computer.
        let command = read(CURRENT_USER, self.handler(scheme))
            .or_else(|| read(LOCAL_MACHINE, format!(r"Software\Classes\{scheme}")));
        holder(command.as_deref(), &self.exe, is_gone)
    }

    fn claim(&self, scheme: &str) -> Result<()> {
        let handler = self.handler(scheme);
        if let Ok(there) = CURRENT_USER.open(&handler) {
            let ours = there.get_string("").ok().as_deref() == Some(LABEL);
            if !ours && scheme != RETURNS_TO_US && scheme != OURS {
                let kept = self.kept(scheme);
                let _ = CURRENT_USER.remove_tree(&kept);
                copy(&there, &CURRENT_USER.create(&kept)?)?;
            }
            drop(there);
            CURRENT_USER.remove_tree(&handler)?;
        }
        let exe = self.exe.display();
        let key = CURRENT_USER.create(&handler)?;
        key.set_string("", LABEL)?;
        key.set_string("URL Protocol", "")?;
        key.create("DefaultIcon")?
            .set_string("", format!("\"{exe}\",0"))?;
        key.create(r"shell\open\command")?
            .set_string("", format!("\"{exe}\" \"%1\""))
    }

    fn give_back(&self, scheme: &str) -> Result<()> {
        if self.holder(scheme) != Holder::Us {
            return Ok(());
        }
        let handler = self.handler(scheme);
        CURRENT_USER.remove_tree(&handler)?;
        let kept = self.kept(scheme);
        if let Ok(theirs) = CURRENT_USER.open(&kept) {
            copy(&theirs, &CURRENT_USER.create(&handler)?)?;
            drop(theirs);
            CURRENT_USER.remove_tree(&kept)?;
        }
        Ok(())
    }

    fn take(&self, scheme: &str, step: Step) -> Result<bool> {
        match step {
            Step::Nothing => return Ok(false),
            Step::Claim => self.claim(scheme)?,
            Step::GiveBack => self.give_back(scheme)?,
        }
        Ok(true)
    }

    fn start(&self, scheme: &str) -> Result<bool> {
        let saved = CURRENT_USER
            .open(&self.own)
            .and_then(|key| key.get_string(scheme))
            .ok();
        let choice = Choice::read(scheme, saved.as_deref());
        self.take(scheme, at_start(choice, self.holder(scheme)))
    }

    fn choose(&self, scheme: &str, on: bool) -> Result<bool> {
        CURRENT_USER
            .create(&self.own)?
            .set_string(scheme, if on { "on" } else { "off" })?;
        let choice = if on { Choice::Take } else { Choice::Leave };
        self.take(scheme, at_start(choice, self.holder(scheme)))
    }
}

/// Explorer and browsers keep what they know about handlers until told.
fn tell_windows() {
    use windows::Win32::UI::Shell::{SHChangeNotify, SHCNE_ASSOCCHANGED, SHCNF_IDLIST};
    unsafe { SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, None, None) };
}

/// The installer reads the schemes in tauri.windows.conf.json and would take them all. The
/// running app must still know the others when Windows starts it with one.
pub(crate) fn know_all_schemes(config: &mut tauri::Config) {
    if let Some(plugin) = config.plugins.0.get_mut("deep-link") {
        plugin["desktop"]["schemes"] =
            serde_json::json!([OURS, "harbor", RETURNS_TO_US, "stremio"]);
    }
}

/// Runs at every start, as the original Harbor may have come, gone or taken the links since.
pub(crate) fn settle() {
    // A build that isn't installed must not point the person's links at itself.
    if cfg!(any(debug_assertions, feature = "context-review")) {
        return;
    }
    std::thread::spawn(|| {
        let links = match Links::installed() {
            Ok(links) => links,
            Err(error) => return eprintln!("[harbor::links] no path of our own: {error}"),
        };
        let mut changed = false;
        for scheme in [RETURNS_TO_US, OURS, "harbor", "stremio"] {
            match links.start(scheme) {
                Ok(step) => changed |= step,
                Err(error) => eprintln!("[harbor::links] {scheme}:// left as it was: {error}"),
            }
        }
        if changed {
            tell_windows();
        }
    });
}

type Answer<T> = std::result::Result<T, String>;

fn choose(scheme: &str, on: bool) -> Answer<()> {
    let changed = Links::installed()
        .map_err(|e| e.to_string())?
        .choose(scheme, on)
        .map_err(|e| format!("{scheme}://: {e}"))?;
    if changed {
        tell_windows();
    }
    Ok(())
}

fn is_ours(scheme: &str) -> Answer<bool> {
    let links = Links::installed().map_err(|e| e.to_string())?;
    Ok(links.holder(scheme) == Holder::Us)
}

#[tauri::command]
pub async fn deeplink_set_harbor(enabled: bool) -> Answer<()> {
    choose("harbor", enabled)
}

#[tauri::command]
pub async fn deeplink_is_harbor_registered() -> Answer<bool> {
    is_ours("harbor")
}

#[tauri::command]
pub async fn deeplink_set_stremio(enabled: bool) -> Answer<()> {
    choose("stremio", enabled)
}

#[tauri::command]
pub async fn deeplink_is_stremio_registered() -> Answer<bool> {
    is_ours("stremio")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Links in a corner of the registry of the test's own, gone when it ends.
    struct Corner(String, Links);

    impl Corner {
        fn new(name: &str) -> Self {
            let root = format!(r"Software\Harbor link tests\{name}-{}", std::process::id());
            let links = Links {
                classes: format!(r"{root}\Classes"),
                own: format!(r"{root}\Own"),
                exe: r"C:\Users\Zoë\Harbor for Windows\harbor-windows.exe".into(),
            };
            Self(root, links)
        }

        fn theirs(&self, scheme: &str, exe: &str) {
            let key = CURRENT_USER.create(self.1.handler(scheme)).unwrap();
            key.set_string("", "URL:app.harbor protocol").unwrap();
            key.set_string("URL Protocol", "").unwrap();
            key.set_u32("EditFlags", 2).unwrap();
            key.create(r"shell\open\command")
                .unwrap()
                .set_string("", format!("\"{exe}\" \"%1\""))
                .unwrap();
        }

        fn dump(&self, scheme: &str) -> Vec<String> {
            fn walk(key: &Key, path: &str, out: &mut Vec<String>) {
                for (name, value) in key.values().unwrap() {
                    out.push(format!("{path}|{name}={value:?}"));
                }
                for name in key.keys().unwrap() {
                    walk(&key.open(&name).unwrap(), &format!(r"{path}\{name}"), out);
                }
            }
            let mut out = Vec::new();
            if let Ok(key) = CURRENT_USER.open(self.1.handler(scheme)) {
                walk(&key, "", &mut out);
            }
            out.sort();
            out
        }
    }

    impl Drop for Corner {
        fn drop(&mut self) {
            let _ = CURRENT_USER.remove_tree(&self.0);
        }
    }

    /// A program that is surely there.
    fn present() -> String {
        std::env::current_exe().unwrap().display().to_string()
    }

    #[test]
    fn free_links_are_taken_once() {
        let corner = Corner::new("free");
        for scheme in ["harbor", "harbor-mac"] {
            assert!(corner.1.start(scheme).unwrap());
            assert_eq!(corner.1.holder(scheme), Holder::Us);
            assert!(
                !corner.1.start(scheme).unwrap(),
                "a second start writes again"
            );
        }
    }

    #[test]
    fn stremio_links_are_taken_when_switched_on_and_not_before() {
        let corner = Corner::new("asked");
        assert!(!corner.1.start("stremio").unwrap());
        assert!(corner.dump("stremio").is_empty());
        assert!(corner.1.choose("stremio", true).unwrap());
        assert_eq!(corner.1.holder("stremio"), Holder::Us);
        assert!(corner.1.choose("stremio", false).unwrap());
        assert!(corner.dump("stremio").is_empty());
    }

    #[test]
    fn stremio_keeps_its_links_through_every_start_and_when_the_switch_goes_off() {
        let corner = Corner::new("stremio");
        corner.theirs("stremio", &present());
        let before = corner.dump("stremio");
        assert!(!corner.1.start("stremio").unwrap());
        corner.1.give_back("stremio").unwrap();
        assert_eq!(corner.dump("stremio"), before);
        assert!(!corner.1.choose("stremio", false).unwrap());
        assert_eq!(corner.dump("stremio"), before);
    }

    #[test]
    fn an_entry_an_earlier_folder_of_ours_left_is_replaced_and_not_kept() {
        let corner = Corner::new("stale");
        let mut old = Links {
            classes: corner.1.classes.clone(),
            own: corner.1.own.clone(),
            exe: r"C:\no such folder\harbor-windows.exe".into(),
        };
        old.claim("harbor").unwrap();
        assert!(corner.1.start("harbor").unwrap());
        assert_eq!(corner.1.holder("harbor"), Holder::Us);
        assert!(CURRENT_USER.open(corner.1.kept("harbor")).is_err());
        old.exe = corner.1.exe.clone();
        assert_eq!(old.holder("harbor"), Holder::Us);
    }

    #[test]
    fn another_harbor_keeps_its_links_until_it_is_gone() {
        let corner = Corner::new("other");
        corner.theirs("harbor", &present());
        let before = corner.dump("harbor");
        assert!(!corner.1.start("harbor").unwrap());
        assert_eq!(corner.dump("harbor"), before);

        corner.theirs("harbor", r"C:\no such folder\harbor.exe");
        assert!(corner.1.start("harbor").unwrap());
        assert_eq!(corner.1.holder("harbor"), Holder::Us);
    }

    #[test]
    fn links_taken_over_go_back_exactly_as_they_were() {
        let corner = Corner::new("back");
        corner.theirs("harbor", &present());
        let before = corner.dump("harbor");
        corner.1.choose("harbor", true).unwrap();
        assert_eq!(corner.1.holder("harbor"), Holder::Us);

        // The other one starts and takes them; ours takes them again at its next start.
        CURRENT_USER
            .remove_tree(corner.1.handler("harbor"))
            .unwrap();
        corner.theirs("harbor", &present());
        assert!(corner.1.start("harbor").unwrap());

        corner.1.choose("harbor", false).unwrap();
        assert_eq!(corner.dump("harbor"), before);
        assert!(!corner.1.start("harbor").unwrap());
        assert!(CURRENT_USER.open(corner.1.kept("harbor")).is_err());
    }

    #[test]
    fn switched_off_harbor_leaves_even_free_links_alone() {
        let corner = Corner::new("off");
        assert!(corner.1.start("harbor").unwrap());
        corner.1.choose("harbor", false).unwrap();
        assert!(corner.dump("harbor").is_empty());
        assert!(!corner.1.start("harbor").unwrap());
    }

    #[test]
    fn the_running_app_knows_every_scheme() {
        let mut config: tauri::Config = serde_json::from_value(serde_json::json!({
            "identifier": "app.harbor.windows",
            "plugins": { "deep-link": { "desktop": { "schemes": ["harbor-mac", "loaf"] } } }
        }))
        .unwrap();
        know_all_schemes(&mut config);
        assert_eq!(
            config.plugins.0["deep-link"]["desktop"]["schemes"],
            serde_json::json!(["loaf", "harbor", "harbor-mac", "stremio"])
        );
    }
}
