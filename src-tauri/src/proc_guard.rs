use std::future::Future;
use std::io;
use std::process::{ExitStatus, Output};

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

pub fn adopt_std(child: &std::process::Child) {
    #[cfg(windows)]
    win::assign(std::os::windows::io::AsRawHandle::as_raw_handle(child) as isize);
    #[cfg(not(windows))]
    let _ = child;
}

/// For a child whose handle somebody else holds, which keeps its id from being given again.
pub fn adopt_id(id: u32) {
    #[cfg(windows)]
    win::assign_id(id);
    #[cfg(not(windows))]
    let _ = id;
}

/// `cmd.output()` for a helper that must not outlive Harbor: on Windows one that still runs
/// keeps its .exe locked, and an update can't replace it.
pub fn output(cmd: &mut Command) -> impl Future<Output = io::Result<Output>> {
    #[cfg(not(windows))]
    return cmd.output();
    #[cfg(windows)]
    {
        cmd.stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped());
        let child = cmd.spawn().inspect(adopt);
        async { child?.wait_with_output().await }
    }
}

/// `cmd.status()` for a helper that must not outlive Harbor.
pub fn status(cmd: &mut Command) -> impl Future<Output = io::Result<ExitStatus>> {
    #[cfg(not(windows))]
    return cmd.status();
    #[cfg(windows)]
    {
        let child = cmd.spawn().inspect(adopt);
        async {
            let mut child = child?;
            // As Tokio does: a child that waits for a pipe of ours would never end.
            drop((child.stdin.take(), child.stdout.take(), child.stderr.take()));
            child.wait().await
        }
    }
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
    use windows::Win32::System::Threading::{OpenProcess, PROCESS_SET_QUOTA, PROCESS_TERMINATE};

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

        pub fn assign_id(&self, id: u32) {
            let rights = PROCESS_SET_QUOTA | PROCESS_TERMINATE;
            match unsafe { OpenProcess(rights, false, id) } {
                Ok(process) => {
                    self.assign(process.0 as isize);
                    let _ = unsafe { CloseHandle(process) };
                }
                // It has ended already.
                Err(error) => eprintln!("[harbor::proc] no helper {id}: {error}"),
            }
        }
    }

    pub fn assign(raw: isize) {
        if let Some(Some(job)) = JOB.get() {
            job.assign(raw);
        }
    }

    pub fn assign_id(id: u32) {
        if let Some(Some(job)) = JOB.get() {
            job.assign_id(id);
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

    #[tokio::test]
    async fn a_child_known_by_its_id_ends_as_well() {
        let mut child = std::process::Command::new("ping")
            .args(["-n", "60", "127.0.0.1"])
            .stdout(std::process::Stdio::null())
            .spawn()
            .unwrap();
        let job = Job::new().unwrap();
        job.assign_id(child.id());
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert!(child.try_wait().unwrap().is_none(), "ended too early");
        drop(job);
        let ended = async {
            while child.try_wait().unwrap().is_none() {
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        };
        tokio::time::timeout(Duration::from_secs(10), ended)
            .await
            .expect("still running after the guard was dropped");
    }

    #[tokio::test]
    async fn a_guarded_command_answers_like_any_other() {
        super::init();
        let command = |line: &str| {
            let mut cmd = tokio::process::Command::new("cmd");
            cmd.args(["/C", line]);
            cmd
        };
        let output = super::output(&mut command("echo out& echo err>&2& exit 3"))
            .await
            .unwrap();
        assert_eq!(output.status.code(), Some(3));
        assert_eq!(String::from_utf8_lossy(&output.stdout).trim(), "out");
        assert_eq!(String::from_utf8_lossy(&output.stderr).trim(), "err");
        let status = super::status(&mut command("exit 4")).await.unwrap();
        assert_eq!(status.code(), Some(4));
        let missing = &mut tokio::process::Command::new("no-such-program-of-harbor");
        assert!(super::output(missing).await.is_err());
    }
}
