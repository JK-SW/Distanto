internal import CAdw
import DistantoKit
import Foundation

/// The PIN dialog when FreeRDP needs the PIN of the smart card (as the macOS app's `PINPrompt`).
///
/// FreeRDP runs `distanto --askpass --module <pkcs11> '<prompt>'` (`FREERDP_ASKPASS`) and reads the
/// PIN from standard output. The PIN is never stored, logged or passed on a command line.
///
/// Every PIN the card rejects counts towards locking it, so the dialog guards against accidental
/// input (`PINEntryGuard`: typing and Enter meant for another app right when it appears), only
/// PINs of the length the card accepts can be sent, and the remaining attempts reported by the
/// card are shown. Messages to the app go over D-Bus (`LinuxPINMessages`).
@MainActor
final class PINWindow {
    static let moduleArgument = "--module"
    /// Without a PIN for this long the dialog gives up (the gateway closes idle connections).
    static let timeout: Duration = .seconds(120)

    private let host: String?
    private let module: String?
    private let session = PINDialogMessages.sessionID(in: ProcessInfo.processInfo.environment)
    /// The client that asked for the PIN, read first thing (`run`): once it is gone the parent changes.
    private let client: pid_t
    /// Where the PIN goes (`ReservedOutput`).
    private let output: FileHandle
    private var policy = PINPolicy.unknown
    private var entryGuard = PINEntryGuard()
    /// `entryGuard` accepts Enter (the Sign In button is enabled again when it does).
    private var armed = false
    private var dialog: UnsafeMutablePointer<AdwDialog>?
    private var entry: Widget?
    private var notice: Widget?
    private var icon: Widget?
    private var signIn: Widget?
    private var finished = false

    init(host: String?, module: String?, client: pid_t, output: FileHandle) {
        self.host = host
        self.module = module
        self.client = client
        self.output = output
    }

    /// - Parameter arguments: the arguments after `--askpass`.
    static func run(arguments: [String]) -> Never {
        let client = getppid()  // before anything else: the client may end while GTK starts
        // The user's own configuration (GTK, dconf: text size, contrast), not the client's folder.
        if let original = getenv(FreeRDPCommand.userConfigHomeVariable).map({ String(cString: $0) }) {
            if original.isEmpty { unsetenv("XDG_CONFIG_HOME") } else { setenv("XDG_CONFIG_HOME", original, 1) }
            unsetenv(FreeRDPCommand.userConfigHomeVariable)
        }
        // The client takes the first line as the PIN: nothing GTK or the card's module write may get there.
        let output = ReservedOutput.reserve()
        var arguments = arguments
        var module: String?
        if arguments.first == moduleArgument, arguments.count >= 2 {
            module = arguments[1]
            arguments.removeFirst(2)
        }
        let prompt = arguments.prefix { !$0.hasPrefix("-") }.joined(separator: " ")
        #if DEBUG
            // A smoke test with the stored PIN of a test token (`SmokePIN`): no dialog.
            if SmokePIN.isAsked(ProcessInfo.processInfo.environment) {
                answerWithStoredPIN(module: module, output: output)
            }
        #endif
        MainLoop.attachMainQueue()
        // Its own instance: the app's (with the same ID) is running and would take the activation.
        nameAsTheApp()
        let application = adw_application_new(LinuxPaths.applicationID, G_APPLICATION_NON_UNIQUE)
        g_signal_connect_data(
            application, "activate", unsafeBitCast(activatePIN, to: GCallback.self),
            Unmanaged.passRetained(
                PINRequest(
                    host: AskPassCommand.host(fromPrompt: prompt), module: module, client: client, output: output)
            )
            .toOpaque(),
            nil, GConnectFlags(rawValue: 0))
        g_application_run(cast(application), 0, nil)
        quit(1)
    }

    #if DEBUG
        /// Sends the PIN stored for the client's certificate, once, if the card is safe to try it on
        /// (`SmokePIN`); otherwise cancels like the dialog would.
        private static func answerWithStoredPIN(module: String?, output: FileHandle) -> Never {
            _ = distanto_disable_core_dumps()  // it will hold the PIN
            let session = PINDialogMessages.sessionID(in: ProcessInfo.processInfo.environment)
            LinuxPINMessages.post(.shown, session: session)  // as the dialog: shown first, then answered or cancelled
            let answer = SmokePIN.answer(
                environment: ProcessInfo.processInfo.environment, test: SmokeTest.current(),
                policy: { certificate in
                    module.flatMap { PKCS11Probe.pinPolicy(module: $0, certificateSHA1: certificate) }
                },
                lookup: { SmokePINStore.pin(certificate: $0) })
            guard case .success(let pin) = answer else {
                LinuxPINMessages.post(.cancelled, session: session)
                quit(1)
            }
            LinuxPINMessages.post(.submitted, session: session)
            try? output.write(contentsOf: Data((pin + "\n").utf8))
            quit(0)
        }
    #endif

    /// Its instance is not registered on D-Bus, so GTK names its window by the program (Wayland
    /// app_id, X11 class): with the app's ID the desktop shows it as Distanto, with its icon (else
    /// as an unknown app, "distanto"). The application's name (screen readers) is then "Distanto",
    /// not that ID GLib would take from the program. Before GTK starts.
    static func nameAsTheApp() {
        g_set_prgname(LinuxPaths.applicationID)
        g_set_application_name("Distanto")
    }

    /// Ends the dialog process at once (`_exit`): the cleanup of the libraries while the card's PIN
    /// limits may still be read on another thread could crash the module, and the RDP client would
    /// take the crash for a cancelled dialog. The PIN is already written (unbuffered).
    static func quit(_ code: Int32) -> Never {
        _exit(code)
    }

    fileprivate func present(in application: UnsafeMutablePointer<GApplication>?) {
        g_application_hold(application)  // the dialog's own window does not count as the app's
        // The client went away (disconnect, crash): nobody would get a PIN.
        askingClient = client
        if client <= 1 || getppid() != client { Self.quit(1) }
        g_timeout_add(500, watchClient, nil)
        if let session {
            LinuxPINMessages.onClose(session: session) { [weak self] in self?.finish(nil) }
        }

        AppStyle.install()  // its icon
        let dialog = adw_dialog_new()
        self.dialog = dialog
        adw_dialog_set_title(dialog, "Distanto")
        adw_dialog_set_content_width(dialog, 340)
        adw_dialog_set_follows_content_size(dialog, 1)
        adw_dialog_set_child(dialog, content())
        on(dialog, "closed") { [weak self] in self?.finish(nil) }  // Escape or the window closed
        adw_dialog_present(dialog, nil)
        // No core dump from here on (it would hold the PIN). Not earlier: the desktop portal refuses a
        // process without them, and libadwaita has read the light or dark style from it by now.
        _ = distanto_disable_core_dumps()
        gtk_widget_grab_focus(entry)
        #if DEBUG
            Screenshot.scheduleIfAsked(
                of: widget(gtk_widget_get_root(cast(dialog))), model: nil, variable: "DISTANTO_PIN_SCREENSHOT")
        #endif
        LinuxPINMessages.post(.shown, session: session)
        start()
    }

    private func content() -> Widget? {
        let icon = DistantoLinux.icon("distanto-pin-symbolic", size: 48, "accent")
        self.icon = icon
        var lines = [label(PINDialog.title.translated(), "title-3", xalign: 0.5, wraps: true)]
        // Several connections may be open: which one the PIN is for.
        if let connection = PINDialogMessages.connection(in: ProcessInfo.processInfo.environment, host: host) {
            lines.append(label(connection, "heading", xalign: 0.5, wraps: true))
        }
        if let host {
            lines.append(label(PINDialog.signingIn(to: host).translated(), "dim-label", xalign: 0.5, wraps: true))
        }

        let entry = gtk_password_entry_new()
        self.entry = entry
        setPlaceholder(entry, PINDialog.field.translated())
        on(entry, "changed") { [weak self] in self?.typed() }
        on(entry, "activate") { [weak self] in self?.submit() }

        let notice = label("", wraps: true)
        self.notice = notice
        gtk_label_set_justify(cast(notice), GTK_JUSTIFY_CENTER)
        gtk_label_set_xalign(cast(notice), 0.5)
        gtk_widget_add_css_class(notice, "caption")

        let cancel = gtk_button_new_with_label(PINDialog.cancel.translated())
        on(cancel, "clicked") { [weak self] in self?.finish(nil) }
        let signIn = styled(gtk_button_new_with_label(PINDialog.signIn.translated()), "suggested-action")
        self.signIn = signIn
        on(signIn, "clicked") { [weak self] in self?.submit() }
        let buttons = box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [cancel, signIn])
        gtk_box_set_homogeneous(cast(buttons), 1)

        let column = box(
            GTK_ORIENTATION_VERTICAL, spacing: 14,
            [icon, box(GTK_ORIENTATION_VERTICAL, spacing: 6, lines), entry, notice, buttons])
        showPolicy()
        return margins(column, vertical: 24, horizontal: 28)
    }

    private func start() {
        entryGuard = PINEntryGuard()
        Task { [weak self] in
            try? await Task.sleep(for: PINEntryGuard.blockSubmitFor)
            self?.armed = true
            self?.updateSignIn()
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            guard let self, !finished else { return }
            finished = true
            LinuxPINMessages.post(.timedOut, session: session)
            Self.quit(1)
        }
        guard let module else { return }
        // The client passes the selected certificate on to this dialog (it runs as its child).
        let certificate = ProcessInfo.processInfo.environment[FreeRDPCommand.certificateVariable]
        Task { [weak self] in
            let policy = await Task.detached {
                PKCS11Probe.pinPolicy(module: module, certificateSHA1: certificate)
            }.value
            guard let self, let policy else { return }
            self.policy = policy
            showPolicy()
        }
    }

    private var pin: String {
        String(cString: gtk_editable_get_text(cast(entry)))
    }

    /// Typing faster than anyone can react to the new dialog was meant for another app.
    private func typed() {
        if !pin.isEmpty, !entryGuard.acceptsTyping() {
            gtk_editable_set_text(cast(entry), "")
        }
        updateSignIn()
    }

    private var canSubmit: Bool { armed && entryGuard.acceptsSubmit() && policy.accepts(pin) }

    private func updateSignIn() {
        gtk_widget_set_sensitive(signIn, canSubmit ? 1 : 0)
    }

    private func showPolicy() {
        let notice = policy.notice
        gtk_label_set_text(cast(self.notice), notice.text.translated())
        for style in ["error", "warning", "dim-label", "heading"] { gtk_widget_remove_css_class(self.notice, style) }
        gtk_widget_add_css_class(self.notice, notice.tone.styleClass)
        if notice.isEmphasized { gtk_widget_add_css_class(self.notice, "heading") }
        gtk_widget_set_sensitive(entry, policy.locked ? 0 : 1)
        gtk_image_set_from_icon_name(cast(icon), policy.locked ? "dialog-error-symbolic" : "distanto-pin-symbolic")
        gtk_widget_remove_css_class(icon, policy.locked ? "accent" : "error")
        gtk_widget_add_css_class(icon, policy.locked ? "error" : "accent")
        updateSignIn()
    }

    private func submit() {
        guard canSubmit else { return }
        finish(pin)
    }

    /// With the PIN (written to standard output for the client) or without (cancelled).
    private func finish(_ pin: String?) {
        guard !finished else { return }
        finished = true
        guard let pin, policy.accepts(pin) else {
            LinuxPINMessages.post(.cancelled, session: session)
            Self.quit(1)
        }
        LinuxPINMessages.post(.submitted, session: session)
        // The client may have ended meanwhile: the PIN then goes nowhere (SIGPIPE ignored, main.swift).
        try? output.write(contentsOf: Data((pin + "\n").utf8))
        Self.quit(0)
    }
}

/// What the dialog process was asked (kept until GTK activates it).
private final class PINRequest {
    let host: String?
    let module: String?
    let client: pid_t
    let output: FileHandle

    init(host: String?, module: String?, client: pid_t, output: FileHandle) {
        self.host = host
        self.module = module
        self.client = client
        self.output = output
    }
}

@MainActor private var shownPIN: PINWindow?
/// The client that asked for the PIN, for `watchClient` (set once before the timer starts).
nonisolated(unsafe) private var askingClient: pid_t = 0

/// Ends the dialog once the client is gone (its parent changes): nobody would get the PIN.
private let watchClient: GSourceFunc = { _ in
    if getppid() != askingClient { _exit(1) }
    return 1  // G_SOURCE_CONTINUE
}

private typealias Activate = @convention(c) (UnsafeMutablePointer<AdwApplication>?, gpointer?) -> Void

private let activatePIN: Activate = { application, data in
    let address = Int(bitPattern: data)
    let applicationAddress = Int(bitPattern: application)
    MainActor.assumeIsolated {
        guard shownPIN == nil, let data = UnsafeMutableRawPointer(bitPattern: address) else { return }
        let request = Unmanaged<PINRequest>.fromOpaque(data).takeRetainedValue()
        let window = PINWindow(
            host: request.host, module: request.module, client: request.client, output: request.output)
        shownPIN = window
        window.present(in: UnsafeMutablePointer(bitPattern: applicationAddress))
    }
}

/// A string property of a GObject (`g_object_set` takes variable arguments, which Swift cannot pass).
@MainActor
private func setPlaceholder(_ widget: Widget?, _ text: String) {
    var value = GValue()
    g_value_init(&value, GType(16 << G_TYPE_FUNDAMENTAL_SHIFT))  // G_TYPE_STRING
    g_value_set_string(&value, text)
    g_object_set_property(UnsafeMutablePointer(OpaquePointer(widget)), "placeholder-text", &value)
    g_value_unset(&value)
}
