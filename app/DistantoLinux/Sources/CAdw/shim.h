// libadwaita (with GTK 4) and GLib's Unix sources (the main queue of Swift runs in GLib's loop).
#include <adwaita.h>
#include <glib-unix.h>
#include <sys/prctl.h>

// No core dump of this process (Swift cannot call the variadic prctl): a helper that holds the PIN or
// has the card's module loaded never ends up in a crash report (Ubuntu's apport skips it, /var/crash).
// The process's /proc entry then belongs to root, so the desktop portal refuses its requests.
static inline int distanto_disable_core_dumps(void) { return prctl(PR_SET_DUMPABLE, 0, 0, 0, 0); }
