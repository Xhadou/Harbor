#[cfg(windows)]
mod win {
    use crate::awake::Awake;
    use std::sync::mpsc::{channel, Sender};
    use std::sync::{Mutex, OnceLock};
    use windows::Win32::System::Power::{
        SetThreadExecutionState, ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED,
    };

    static AWAKE: OnceLock<Mutex<(Awake, Sender<bool>)>> = OnceLock::new();

    /// Windows ties the request to a thread and drops it when that ends, also in a crash. So
    /// one thread of its own holds it.
    fn hold() -> Sender<bool> {
        let (tx, rx) = channel::<bool>();
        let started = std::thread::Builder::new()
            .name("harbor-power".into())
            .spawn(move || {
                let mut held = false;
                while let Ok(on) = rx.recv() {
                    if on == held {
                        continue;
                    }
                    let flags = if on {
                        ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
                    } else {
                        ES_CONTINUOUS
                    };
                    if unsafe { SetThreadExecutionState(flags) }.0 == 0 {
                        eprintln!("[harbor::power] Windows did not take the request ({on})");
                    }
                    held = on;
                }
            });
        if let Err(error) = started {
            eprintln!("[harbor::power] the screen may turn off during a film: {error}");
        }
        tx
    }

    /// Does not wait for anything but the moment another caller takes.
    pub fn change(what: impl FnOnce(&mut Awake)) {
        let state = AWAKE.get_or_init(|| Mutex::new((Awake::default(), hold())));
        let mut state = state.lock().unwrap_or_else(|e| e.into_inner());
        what(&mut state.0);
        let needed = state.0.needed();
        let _ = state.1.send(needed);
    }
}

#[cfg(windows)]
pub(crate) fn page_says(playing: bool) {
    win::change(|awake| awake.page_says(playing));
}

#[cfg(windows)]
pub(crate) fn mpv_says(run: crate::awake::Run, moving: bool) {
    win::change(|awake| awake.mpv_says(run, moving));
}

#[cfg(windows)]
pub(crate) fn mpv_ended(run: crate::awake::Run) {
    win::change(|awake| awake.mpv_ended(run));
}

#[cfg(target_os = "macos")]
mod mac {
    use objc2::msg_send;
    use objc2::rc::Retained;
    use objc2::runtime::{AnyClass, AnyObject};
    use objc2_foundation::NSString;

    const IDLE_DISPLAY_SLEEP_DISABLED: u64 = 1 << 40;
    const IDLE_SYSTEM_SLEEP_DISABLED: u64 = 1 << 20;

    pub struct Token(Retained<AnyObject>);
    unsafe impl Send for Token {}

    pub fn begin() -> Option<Token> {
        let cls = AnyClass::get(c"NSProcessInfo")?;
        unsafe {
            let info: *mut AnyObject = msg_send![cls, processInfo];
            let info = info.as_ref()?;
            let reason = NSString::from_str("Harbor playback");
            let opts: u64 = IDLE_DISPLAY_SLEEP_DISABLED | IDLE_SYSTEM_SLEEP_DISABLED;
            let token: Retained<AnyObject> =
                msg_send![info, beginActivityWithOptions: opts, reason: &*reason];
            Some(Token(token))
        }
    }

    pub fn end(token: Token) {
        let Some(cls) = AnyClass::get(c"NSProcessInfo") else {
            return;
        };
        unsafe {
            let info: *mut AnyObject = msg_send![cls, processInfo];
            let Some(info) = info.as_ref() else { return };
            let _: () = msg_send![info, endActivity: &*token.0];
        }
    }
}

#[cfg(target_os = "macos")]
static TOKEN: std::sync::Mutex<Option<mac::Token>> = std::sync::Mutex::new(None);

#[tauri::command]
pub async fn power_inhibit(on: bool) {
    #[cfg(target_os = "macos")]
    {
        let mut guard = TOKEN.lock().unwrap();
        match (on, guard.take()) {
            (true, None) => *guard = mac::begin(),
            (true, Some(t)) => *guard = Some(t),
            (false, Some(t)) => mac::end(t),
            (false, None) => {}
        }
    }
    #[cfg(windows)]
    page_says(on);
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        let _ = on;
    }
}
