use std::io::{self, Read};
use std::process::{Child, Command, ExitStatus, Output, Stdio};
use std::time::Duration;

/// A running child must also be terminated if its owning future is dropped,
/// for example when a cast request or subtitle task is cancelled. Dropping
/// std::process::Child alone does not kill or reap the process.
struct ChildGuard(Option<Child>);

impl ChildGuard {
    fn new(child: Child) -> Self {
        Self(Some(child))
    }

    fn child_mut(&mut self) -> &mut Child {
        self.0.as_mut().expect("child has not been disarmed")
    }

    fn disarm(&mut self) {
        // try_wait already observed and reaped the successful child.
        self.0.take();
    }
}

impl Drop for ChildGuard {
    fn drop(&mut self) {
        if let Some(mut child) = self.0.take() {
            kill_and_reap(&mut child);
        }
    }
}

/// Runs a child process to completion and kills it when `timeout` elapses.
///
/// Rust's Windows child pipes are opened in overlapped mode. Reading them through
/// Tokio's process adapter makes the standard library abort the whole application
/// when a read never completes synchronously (`0xC0000409`,
/// `fatal runtime error: I/O error: operation failed to complete synchronously`).
/// Reading the piped handles with the standard library on a blocking thread avoids
/// that path, while the [`Child`] stays owned here so the timeout can bound the
/// whole lifetime of the process: the pipe reads and the final exit wait share one
/// deadline, and every timeout or task-cancellation path kills and reaps the child.
pub async fn output(mut command: Command, timeout: Duration) -> io::Result<Output> {
    let deadline = tokio::time::Instant::now() + timeout;

    command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = ChildGuard::new(command.spawn()?);
    let stdout = child.child_mut().stdout.take().expect("stdout is piped");
    let stderr = child.child_mut().stderr.take().expect("stderr is piped");

    let collected = tokio::time::timeout_at(deadline, async move {
        let stdout = tokio::task::spawn_blocking(move || read_to_end(stdout));
        let stderr = tokio::task::spawn_blocking(move || read_to_end(stderr));
        let (stdout, stderr) = tokio::join!(stdout, stderr);
        let stdout = stdout.map_err(join_error)??;
        let stderr = stderr.map_err(join_error)??;
        Ok::<_, io::Error>((stdout, stderr))
    })
    .await;

    let (stdout, stderr) = match collected {
        Ok(Ok(buffers)) => buffers,
        Ok(Err(error)) => return Err(error),
        Err(_) => return Err(timed_out()),
    };

    // The reads can finish while the process is still alive: it may close its
    // output handles and keep running. The exit is therefore bounded by the same
    // deadline instead of blocking on `Child::wait`.
    // ChildGuard also handles error paths and cancellation of this future.
    let status = wait_until(child.child_mut(), deadline).await?;
    child.disarm();
    Ok(Output {
        status,
        stdout,
        stderr,
    })
}

/// Polls [`Child::try_wait`] until the child exits or `deadline` passes.
async fn wait_until(child: &mut Child, deadline: tokio::time::Instant) -> io::Result<ExitStatus> {
    loop {
        if let Some(status) = child.try_wait()? {
            return Ok(status);
        }
        if tokio::time::Instant::now() >= deadline {
            return Err(timed_out());
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
}

fn timed_out() -> io::Error {
    io::Error::new(io::ErrorKind::TimedOut, "child process timed out")
}

fn read_to_end(mut pipe: impl Read) -> io::Result<Vec<u8>> {
    let mut buffer = Vec::new();
    pipe.read_to_end(&mut buffer)?;
    Ok(buffer)
}

fn join_error(error: tokio::task::JoinError) -> io::Error {
    io::Error::new(io::ErrorKind::Other, error)
}

fn kill_and_reap(child: &mut Child) {
    let _ = child.kill();
    let _ = child.wait();
}

