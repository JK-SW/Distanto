// libadwaita (with GTK 4) and GLib's Unix sources (the main queue of Swift runs in GLib's loop).
#include <adwaita.h>
#include <glib-unix.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>

// A window of another program (or of this one, clicked for in another program) comes forward only
// with what the window system gave the window the user clicked in: a token of xdg_activation on
// Wayland, the time of the click on X11 ("…_TIME<ms>", as the client writes and reads it).

static inline gboolean distanto_is_x11(GtkWidget *widget) {
    return strcmp(G_OBJECT_TYPE_NAME(gtk_widget_get_display(widget)), "GdkX11Display") == 0;
}

// For a window another program brings forward after a click in this one's `widget`. To be freed.
static inline char *distanto_activation_token(GtkWidget *widget) {
    GdkDisplay *display = gtk_widget_get_display(widget);
    if (distanto_is_x11(widget)) {
        // Looked up: GTK may be built without X11.
        guint32 (*user_time)(GdkDisplay *) =
            (guint32 (*)(GdkDisplay *))dlsym(RTLD_DEFAULT, "gdk_x11_display_get_user_time");
        return user_time ? g_strdup_printf("distanto_TIME%u", user_time(display)) : NULL;
    }
    GdkAppLaunchContext *context = gdk_display_get_app_launch_context(display);
    // GLib before 2.82 wants an app to be launched (nothing is).
    GAppInfo *app = g_app_info_create_from_commandline("distanto", "Distanto", G_APP_INFO_CREATE_NONE, NULL);
    char *token =
        app ? g_app_launch_context_get_startup_notify_id(G_APP_LAUNCH_CONTEXT(context), app, NULL) : NULL;
    g_clear_object(&app);
    g_object_unref(context);
    return token;
}

// Brings the window forward with a token another program sent.
static inline void distanto_present(GtkWindow *window, const char *token) {
    const char *time = strstr(token, "_TIME");
    if (distanto_is_x11(GTK_WIDGET(window)) && time) {
        G_GNUC_BEGIN_IGNORE_DEPRECATIONS
        gtk_window_present_with_time(window, (guint32)strtoul(time + 5, NULL, 10));
        G_GNUC_END_IGNORE_DEPRECATIONS
        return;
    }
    if (*token && strcmp(token, "none") != 0) gtk_window_set_startup_id(window, token);
    gtk_window_present(window);
}

// No core dump of this process (Swift cannot call the variadic prctl): a helper that holds the PIN or
// has the card's module loaded never ends up in a crash report (Ubuntu's apport skips it, /var/crash).
// The process's /proc entry then belongs to root, so the desktop portal refuses its requests.
static inline int distanto_disable_core_dumps(void) { return prctl(PR_SET_DUMPABLE, 0, 0, 0, 0); }
