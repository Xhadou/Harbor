#pragma once

/// Writes `head` and the calls that led there into `path` when the app crashes, then lets macOS go on
/// with the crash as usual. `head` ends with a newline. Nothing is opened or written before that.
void harbor_crash_watch(const char *path, const char *head);

/// What an uncaught exception said, for the report of the abort that follows it.
void harbor_crash_note(const char *text);
