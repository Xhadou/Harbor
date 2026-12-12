use tokio::process::Command;

pub fn configure_command(cmd: &mut Command) {
    let _ = cmd;
}

pub fn reap_orphans() {
    reap_platform();
}

fn reap_platform() {
    for signature in ["harbor-thumbs-"] {
        let _ = std::process::Command::new("pkill")
            .args(["-9", "-f", signature])
            .output();
    }
}

