#include "TraceKitSignalHandler.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <string.h>
#include <unistd.h>

static const int kFatalSignals[] = {
    SIGABRT, SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP
};
static const size_t kFatalSignalCount = sizeof(kFatalSignals) / sizeof(kFatalSignals[0]);
static const char kCrashMarker[] = "CRASH\n";

static struct sigaction gPreviousActions[6];
static int gMarkerFileDescriptor = -1;
static volatile sig_atomic_t gIsHandlingSignal = 0;

static int tracekit_signal_index(int signal_number) {
    for (size_t index = 0; index < kFatalSignalCount; index++) {
        if (kFatalSignals[index] == signal_number) {
            return (int)index;
        }
    }
    return -1;
}

static void tracekit_terminate_with_signal(int signal_number) {
    struct sigaction default_action;
    memset(&default_action, 0, sizeof(default_action));
    default_action.sa_handler = SIG_DFL;
    sigemptyset(&default_action.sa_mask);
    sigaction(signal_number, &default_action, NULL);

    sigset_t unblocked_signal;
    sigemptyset(&unblocked_signal);
    sigaddset(&unblocked_signal, signal_number);
    sigprocmask(SIG_UNBLOCK, &unblocked_signal, NULL);

    kill(getpid(), signal_number);
    _exit(128 + signal_number);
}

static void tracekit_fatal_signal_handler(
    int signal_number,
    siginfo_t *signal_info,
    void *context
) {
    if (gIsHandlingSignal) {
        tracekit_terminate_with_signal(signal_number);
    }
    gIsHandlingSignal = 1;

    if (gMarkerFileDescriptor >= 0) {
        (void)pwrite(
            gMarkerFileDescriptor,
            kCrashMarker,
            sizeof(kCrashMarker) - 1,
            0
        );
        (void)fsync(gMarkerFileDescriptor);
    }

    int signal_index = tracekit_signal_index(signal_number);
    if (signal_index >= 0) {
        struct sigaction previous_action = gPreviousActions[signal_index];
        (void)sigaction(signal_number, &previous_action, NULL);

        if (previous_action.sa_handler != SIG_DFL
            && previous_action.sa_handler != SIG_IGN) {
            if ((previous_action.sa_flags & SA_SIGINFO) != 0) {
                previous_action.sa_sigaction(signal_number, signal_info, context);
            } else {
                previous_action.sa_handler(signal_number);
            }
        }
    }

    tracekit_terminate_with_signal(signal_number);
}

int32_t tracekit_install_fatal_signal_handlers(const char *marker_path) {
    if (marker_path == NULL) {
        return EINVAL;
    }
    if (gMarkerFileDescriptor >= 0) {
        return 0;
    }

    int marker_file_descriptor = open(marker_path, O_WRONLY | O_CREAT, S_IRUSR | S_IWUSR);
    if (marker_file_descriptor < 0) {
        return errno;
    }

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = tracekit_fatal_signal_handler;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    for (size_t index = 0; index < kFatalSignalCount; index++) {
        sigaddset(&action.sa_mask, kFatalSignals[index]);
    }

    for (size_t index = 0; index < kFatalSignalCount; index++) {
        if (sigaction(kFatalSignals[index], &action, &gPreviousActions[index]) != 0) {
            int installation_error = errno;
            for (size_t rollback_index = 0; rollback_index < index; rollback_index++) {
                (void)sigaction(
                    kFatalSignals[rollback_index],
                    &gPreviousActions[rollback_index],
                    NULL
                );
            }
            close(marker_file_descriptor);
            return installation_error;
        }
    }

    gMarkerFileDescriptor = marker_file_descriptor;
    return 0;
}
