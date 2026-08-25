#include "TraceKitSignalHandler.h"

#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int gPreviousMarkerFileDescriptor = -1;

static void previous_signal_handler(
    int signal_number,
    siginfo_t *signal_info,
    void *context
) {
    (void)signal_number;
    (void)signal_info;
    (void)context;
    static const char marker[] = "PREVIOUS\n";
    (void)pwrite(
        gPreviousMarkerFileDescriptor,
        marker,
        sizeof(marker) - 1,
        0
    );
    (void)fsync(gPreviousMarkerFileDescriptor);
}

int main(int argc, char *argv[]) {
    if (argc != 3) {
        return 2;
    }

    gPreviousMarkerFileDescriptor = open(argv[2], O_WRONLY);
    if (gPreviousMarkerFileDescriptor < 0) {
        return 3;
    }

    struct sigaction previous_action;
    memset(&previous_action, 0, sizeof(previous_action));
    previous_action.sa_sigaction = previous_signal_handler;
    previous_action.sa_flags = SA_SIGINFO;
    sigemptyset(&previous_action.sa_mask);
    if (sigaction(SIGABRT, &previous_action, NULL) != 0) {
        return 4;
    }

    if (tracekit_install_fatal_signal_handlers(argv[1]) != 0) {
        return 5;
    }
    raise(SIGABRT);
    return 6;
}
