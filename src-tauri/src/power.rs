#[cfg(windows)]
mod win {
    use std::sync::mpsc::{channel, Sender};
    use std::sync::OnceLock;
    use windows::Win32::System::Power::{
        SetThreadExecutionState, ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED,
    };

    static TX: OnceLock<Sender<bool>> = OnceLock::new();

    fn sender() -> &'static Sender<bool> {
        TX.get_or_init(|| {
            let (tx, rx) = channel::<bool>();
            std::thread::Builder::new()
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
                        unsafe { SetThreadExecutionState(flags) };
                        held = on;
                    }
                    unsafe { SetThreadExecutionState(ES_CONTINUOUS) };
                })
                .ok();
            tx
        })
    }

    pub fn set(on: bool) {
        let _ = sender().send(on);
    }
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
    win::set(on);
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        let _ = on;
    }
}
