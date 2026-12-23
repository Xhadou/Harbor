#include "harbor_crash.h"

#include <execinfo.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// Everything the handler touches is set aside before a crash: in it nothing may be allocated.
static char *file, *head;
static char note[2048];
static void *calls[128];
static char stack[64 * 1024];
static atomic_flag written = ATOMIC_FLAG_INIT;
static const int watched[] = {SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGBUS, SIGSEGV};

static void put(int to, const char *text) { (void)!write(to, text, strlen(text)); }

static void number(int to, int n) {
    char out[12];
    int i = sizeof out;
    do { out[--i] = '0' + n % 10; n /= 10; } while (n > 0);
    (void)!write(to, out + i, sizeof out - i);
}

static void harbor_crash_write(int signal, siginfo_t *info, void *context) {
    (void)context;
    for (unsigned i = 0; i < sizeof watched / sizeof *watched; i++) sigaction(watched[i], &(struct sigaction){.sa_handler = SIG_DFL}, NULL);
    if (!atomic_flag_test_and_set(&written)) {
        // Naming the calls may wait for a lock the crash left closed: then the run ends all the same.
        sigaction(SIGALRM, &(struct sigaction){.sa_handler = SIG_DFL}, NULL);
        alarm(5);
        int to = open(file, O_WRONLY | O_CREAT | O_TRUNC, 0600);
        if (to >= 0) {
            put(to, head);
            put(to, "signal: ");
            number(to, signal);
            put(to, "\n");
            if (note[0]) { put(to, "exception: "); put(to, note); put(to, "\n"); }
            backtrace_symbols_fd(calls, backtrace(calls, sizeof calls / sizeof *calls), to);
            close(to);
        }
        alarm(0);
    }
    // What went wrong goes wrong again on the way back, now with nobody watching; a signal somebody sent does not.
    if (info == NULL || info->si_code == SI_USER || info->si_code == 0 || signal == SIGABRT) raise(signal);
}

void harbor_crash_note(const char *text) {
    strlcpy(note, text, sizeof note);
    for (char *c = note; *c; c++) if (*c == '\n' || *c == '\r') *c = ' ';
}

void harbor_crash_watch(const char *path, const char *text) {
    if (file != NULL) return;
    head = strdup(text);
    file = strdup(path);
    // The first call loads what later ones need.
    backtrace(calls, 1);
    // A stack that ran over has no room left for the handler (the main thread's).
    sigaltstack(&(stack_t){.ss_sp = stack, .ss_size = sizeof stack}, NULL);
    struct sigaction action = {.sa_sigaction = harbor_crash_write, .sa_flags = SA_SIGINFO | SA_ONSTACK};
    sigemptyset(&action.sa_mask);
    for (unsigned i = 0; i < sizeof watched / sizeof *watched; i++) sigaction(watched[i], &action, NULL);
}
