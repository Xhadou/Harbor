use tokio::process::Command;

pub fn configure_command(cmd: &mut Command) {
    #[cfg(target_os = "linux")]
    unsafe {
        cmd.pre_exec(|| {
            unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) };
            Ok(())
        });
    }
    #[cfg(not(target_os = "linux"))]
    let _ = cmd;
}

pub fn reap_orphans() {
    reap_platform();
}

fn reap_platform() {
    for signature in ["harbor-thumbs-", "harbor-mv-"] {
        let _ = std::process::Command::new("pkill")
            .args(["-9", "-f", signature])
            .output();
    }
}

