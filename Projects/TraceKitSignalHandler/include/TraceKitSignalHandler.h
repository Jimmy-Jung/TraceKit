#ifndef TRACEKIT_SIGNAL_HANDLER_H
#define TRACEKIT_SIGNAL_HANDLER_H

#include <stdint.h>

/// Installs fatal-signal handlers that write a crash marker before preserving
/// the process's native signal termination.
int32_t tracekit_install_fatal_signal_handlers(const char *marker_path);

#endif
