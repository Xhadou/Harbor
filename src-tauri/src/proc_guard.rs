use tokio::process::{Child, Command};

pub fn init() {
    #[cfg(windows)]
    win::init();
}

pub fn configure_command(cmd: &mut Command) {
    let _ = cmd;
}

pub fn adopt(child: &Child) {
    #[cfg(windows)]
    if let Some(handle) = child.raw_handle() {
        win::assign(handle as isize);
    }
    #[cfg(not(windows))]
    let _ = child;
}

/// Windows needs none of this: the job in `init` ends the helpers even after a crash.
pub fn reap_orphans() {
    #[cfg(not(windows))]
    reap_platform();
}

#[cfg(not(windows))]
fn reap_platform() {
    for signature in ["harbor-thumbs-"] {
        let _ = std::process::Command::new("pkill")
            .args(["-9", "-f", signature])
            .output();
    }
}

#[cfg(windows)]
mod win {
    use std::sync::OnceLock;
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::System::JobObjects::{
        AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
        SetInformationJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
    };

    /// Windows ends every process in the job when its last handle closes, which it does for us
    /// however Harbor ends.
    pub struct Job(HANDLE);
    unsafe impl Send for Job {}
    unsafe impl Sync for Job {}

    impl Drop for Job {
        fn drop(&mut self) {
            let _ = unsafe { CloseHandle(self.0) };
        }
    }

    static JOB: OnceLock<Option<Job>> = OnceLock::new();

    pub fn init() {
        JOB.get_or_init(Job::new);
    }

    impl Job {
        pub fn new() -> Option<Self> {
            unsafe {
                let job = Self(CreateJobObjectW(None, PCWSTR::null()).ok()?);
                let mut info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
                info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                SetInformationJobObject(
                    job.0,
                    JobObjectExtendedLimitInformation,
                    &info as *const _ as *const core::ffi::c_void,
                    core::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
                )
                .ok()?;
                Some(job)
            }
        }

        pub fn assign(&self, raw: isize) {
            let process = HANDLE(raw as *mut core::ffi::c_void);
            if let Err(error) = unsafe { AssignProcessToJobObject(self.0, process) } {
                eprintln!("[harbor::proc] a helper may outlive Harbor: {error}");
            }
        }
    }

    pub fn assign(raw: isize) {
        if let Some(Some(job)) = JOB.get() {
            job.assign(raw);
        }
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::win::Job;
    use std::time::Duration;

    #[tokio::test]
    async fn an_adopted_child_ends_when_the_guard_drops() {
        let mut child = tokio::process::Command::new("ping")
            .args(["-n", "60", "127.0.0.1"])
            .creation_flags(0x0800_0000)
            .stdout(std::process::Stdio::null())
            .spawn()
            .unwrap();
        let job = Job::new().unwrap();
        job.assign(child.raw_handle().unwrap() as isize);
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert!(child.try_wait().unwrap().is_none(), "ended too early");
        drop(job);
        tokio::time::timeout(Duration::from_secs(10), child.wait())
            .await
            .expect("still running after the guard was dropped")
            .unwrap();
    }
}
