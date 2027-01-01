public import Foundation

/// Builds the command line and environment for the bundled `sdl-freerdp` client.
///
/// Secrets (the PIN) are never part of the command line; the client asks for them itself.
public struct FreeRDPCommand: Equatable, Sendable {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]

    /// The client reconnects on its own after an outage (Distanto → Settings).
    public var reconnects: Bool { arguments.contains("+auto-reconnect") }

    /// The reader redirected to the computer (FreeRDP redirects readers whose name contains it);
    /// `nil` when all are.
    public var smartCardReader: String? {
        arguments.first { $0.hasPrefix("/smartcard:") }.map { String($0.dropFirst("/smartcard:".count)) }
    }

    /// Where the client is in the app bundle (relative to `Contents`) and in the assembled helper
    /// (`build/helper`). It is wrapped in a small agent app (`LSUIElement`), so the Dock and the
    /// app switcher show only Distanto; Distanto brings the session window forward itself.
    public static let bundledClientPath = bundledClientApp + "/Contents/MacOS/sdl-freerdp"
    /// The agent app around the client, relative to `Contents` (its bundle identifier finds clients
    /// left running).
    public static let bundledClientApp = "Helpers/DistantoSession.app"

    /// The client's agent app inside the app bundle `app` (`Distanto.app`).
    public static func clientApp(in app: URL) -> URL {
        app.appending(path: "Contents").appending(path: bundledClientApp)
    }

    /// The client executable inside the app bundle `app`.
    public static func client(in app: URL) -> URL {
        app.appending(path: "Contents").appending(path: bundledClientPath)
    }

    /// The Kerberos plugins (PKINIT, TLS) inside the app bundle `app` (`scripts/assemble-helper.sh`).
    public static func kerberosPlugins(in app: URL) -> URL {
        app.appending(path: "Contents/PlugIns/krb5")
    }

    /// The client of the Linux app: its helper directory (`scripts/assemble-helper-linux.sh`; checked
    /// by `scripts/test-linux.sh`) holds the executable and the Kerberos plugins.
    public enum LinuxHelper {
        public static let clientPath = "bin/sdl-freerdp"
        public static let kerberosPluginsPath = "lib/krb5/plugins"

        public static func client(in helper: URL) -> URL {
            helper.appending(path: clientPath)
        }

        public static func kerberosPlugins(in helper: URL) -> URL {
            helper.appending(path: kerberosPluginsPath, directoryHint: .isDirectory)
        }
    }

    public enum BuildError: Error, Equatable, Sendable {
        /// The PKCS#11 module path cannot be passed safely as a FreeRDP sub-option.
        case invalidModulePath
        /// Distanto connects only through an RD Gateway: without it the PIN and the session would
        /// travel to the computer protected by nothing but RDP's own encryption.
        case gatewayRequired
    }

    /// - Parameters:
    ///   - askPass: program FreeRDP runs to ask for the PIN (it prints the PIN to stdout).
    ///     `nil` keeps FreeRDP's own dialog.
    ///   - screen: the display the window opens on; window sizes are given in its points.
    ///   - certificateSHA1: card certificate to sign in with (when the card holds several).
    ///   - smartCardReader: the reader with the card; only it is redirected to the remote computer.
    ///   - options: the app settings for every connection.
    ///   - security: how the connection to the computer is secured (`SecurityPlan.make`).
    ///   - confirmedCertificate: the changed computer certificate the user trusts
    ///     (`SessionLogParser.changedCertificateFingerprint`): it replaces the one trusted before, no other does.
    ///   - displays: the connected displays, to find the one the profile chose for full screen.
    ///   - titleBar: texts of the controls in the remote desktop window's title bar; without them
    ///     the client shows none.
    public init(
        executable: URL, profile: ConnectionProfile, pkcs11Module: String, config: FreeRDPClientConfig,
        askPass: AskPassCommand? = nil, screen: ScreenMetrics? = nil, certificateSHA1: String? = nil,
        smartCardReader: String? = nil, options: SessionOptions = .off, security: SecurityPlan = .rdpOnly,
        confirmedCertificate: String? = nil, displays: [ConnectedDisplay] = [], titleBar: TitleBarControls? = nil
    ) throws(BuildError) {
        guard profile.gateway != nil else { throw .gatewayRequired }
        guard Self.isUsableModulePath(pkcs11Module) else { throw .invalidModulePath }
        self.executable = executable
        self.arguments = Self.arguments(
            profile: profile, pkcs11Module: pkcs11Module, screen: screen, keepConnection: options.keepConnection,
            security: security,
            keepSessionActive: profile.keepSessionActive && options.keepSessionActiveAvailable)
        if let reader = smartCardReader, Self.isUsableReaderFilter(reader) {
            // Without it every reader of the Mac is redirected; Windows sign-in then may look at an
            // empty one (e.g. a reader built into the keyboard) and ask to insert the card.
            let position = arguments.firstIndex(of: "/smartcard-logon") ?? arguments.endIndex
            arguments.insert("/smartcard:\(reader)", at: position)
        }
        self.environment = [
            "XDG_CONFIG_HOME": config.directory.path(percentEncoded: false),
            // Kerberos (network level authentication): Distanto's configuration only, tickets in
            // memory only (never in a file of the Mac's ticket cache).
            "KRB5_CONFIG": config.kerberosConfigURL.path(percentEncoded: false),
            "KRB5CCNAME": "MEMORY:distanto",
            Self.pinGuardVariable: config.pinGuardURL.path(percentEncoded: false),
            // SDL would otherwise make the client a regular app with its own Dock icon.
            "SDL_MAC_BACKGROUND_APP": "1",
        ]
        if let askPass {
            environment["FREERDP_ASKPASS"] = askPass.shellCommand
        }
        if options.keepConnection {
            environment["FREERDP_GATEWAY_KEEPALIVE"] = String(SessionOptions.keepAliveSeconds)  // patch 0001
        }
        if let question = options.disconnectQuestion {
            environment.merge(question.environment) { _, new in new }  // patch 0011
        }
        // The PIN dialog says which connection it is for (it inherits the client's environment).
        environment[PINDialogMessages.connectionVariable] = Self.windowName(of: profile)
        environment[PINDialogMessages.computerVariable] = profile.computer.description
        // Patches 0023, 0030, 0037.
        environment.merge(titleBar?.environment(name: Self.windowName(of: profile)) ?? [:]) { _, new in new }
        // Certificate chosen by Distanto when the card holds several (patched FreeRDP).
        if let certificateSHA1, CardCertificate.isFingerprint(certificateSHA1) {
            environment[Self.certificateVariable] = certificateSHA1.lowercased()
        }
        if let confirmedCertificate, CertificateFingerprint.isValid(confirmedCertificate) {
            environment[Self.confirmedCertificateVariable] = confirmedCertificate  // patch 0016
        }
        if profile.windowsSignIn == .password {
            // Windows gets no PIN and asks for the password (patch 0019).
            environment[Self.windowsSignInVariable] = "password"
        }
        environment[Self.displayVariable] = Self.display(for: profile.display, screen: screen, among: displays)
    }

    /// The display the client opens on (`displayVariable`), `nil` for the main display (patch 0022).
    static func display(for display: DisplaySettings, screen: ScreenMetrics?, among displays: [ConnectedDisplay])
        -> String?
    {
        switch display.mode {
        case .fullScreen:
            // The chosen display while it is connected.
            return ConnectedDisplay.display(for: display.fullScreenDisplay, among: displays)?.id
        case .window:
            // The display the window's size was computed for (where Distanto's window is): a window
            // sized for one display did not fit another.
            return screen?.displayID.flatMap { $0.isEmpty ? nil : $0 }
        case .allDisplays:
            return nil
        }
    }

    /// The display to open on, full screen or the window (`ConnectedDisplay.id`, patch 0022).
    public static let displayVariable = "FREERDP_SDL_DISPLAY"

    /// `password`: sign in to Windows with a password typed in Windows, not the card (patch 0019).
    public static let windowsSignInVariable = "FREERDP_WINDOWS_SIGN_IN"

    /// The changed computer certificate the user trusts, by its fingerprint (patch 0016).
    public static let confirmedCertificateVariable = "FREERDP_ACCEPT_CHANGED_CERTIFICATE"

    /// The certificate to sign in with (patched FreeRDP, 0004); the PIN dialog reads it too.
    public static let certificateVariable = "FREERDP_SMARTCARD_CERT_SHA1"

    /// The file the clients share while they offer a PIN to the card (patch 0039).
    public static let pinGuardVariable = "FREERDP_PIN_GUARD"

    /// Variables of the app's environment the client and the PIN dialog it starts still get.
    /// Nothing else is passed on: WinPR reads its log settings from the environment (`WLOG_FILTER`
    /// could turn on the smart card data dumps, which contain the PIN), OpenSSL its trust store
    /// (`SSL_CERT_FILE`), Kerberos its configuration (`KRB5_CONFIG`, Distanto sets its own) and dyld
    /// libraries to load (`DYLD_INSERT_LIBRARIES`, on Linux `LD_PRELOAD`). The proxy variables
    /// stay: FreeRDP connects to the gateway through them (`libfreerdp/core/proxy.c`). On Linux the
    /// desktop session's: without them SDL finds no display (Wayland, X11) and the sound no server,
    /// the PIN dialog no display either; `LANGUAGE` is the language the user chose (glib reads it first);
    /// GTK's data folders (also the user's, with their icon and cursor themes), theme, input method, scale and
    /// the cursor's theme and size.
    public static let inheritedVariables: Set<String> = [
        "HOME", "USER", "LOGNAME", "TMPDIR", "PATH", "SHELL", "LANG", "__CF_USER_TEXT_ENCODING",
        "https_proxy", "HTTPS_PROXY", "no_proxy", "NO_PROXY",
        "LANGUAGE", "XDG_RUNTIME_DIR", "XDG_SESSION_TYPE", "XDG_CURRENT_DESKTOP", "WAYLAND_DISPLAY", "DISPLAY",
        "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS", "XDG_DATA_DIRS", "GTK_IM_MODULE", "XMODIFIERS", "GDK_SCALE",
        "XCURSOR_THEME", "XCURSOR_SIZE", "XDG_DATA_HOME", "GTK_THEME",
    ]

    /// Linux: the user's own `XDG_CONFIG_HOME` (empty when it was not set): the client gets its own
    /// folder there, the PIN dialog puts this one back for GTK and dconf.
    public static let userConfigHomeVariable = "DISTANTO_USER_CONFIG_HOME"

    /// The remote sound: Core Audio on macOS. On Linux without naming the output: the client tries
    /// the ones it is built with (PulseAudio, which PipeWire also provides; `scripts/build-deps.sh`)
    /// and else connects without sound ("fake", with a warning in the log). A named output that
    /// cannot be opened fails the whole connection after the sign-in (ERRCONNECT_POST_CONNECT_FAILED),
    /// e.g. a system without a sound server.
    #if os(macOS)
        public static let soundArgument = "/sound:sys:mac"
    #else
        public static let soundArgument = "/sound"
    #endif

    /// The environment to start the client with: the allowed variables of `inherited` (and the
    /// locale, `LC_*`) and this command's own variables.
    public func processEnvironment(inheriting inherited: [String: String]) -> [String: String] {
        var result =
            inherited
            .filter { Self.inheritedVariables.contains($0.key) || $0.key.hasPrefix("LC_") }
            .merging(environment) { _, own in own }
        #if os(Linux)
            result[Self.userConfigHomeVariable] = inherited["XDG_CONFIG_HOME"] ?? ""
        #endif
        return result
    }

    /// A PKCS#11 module path FreeRDP can take as a sub-option (it splits them at commas).
    public static func isUsableModulePath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.contains(",") && !path.contains(where: \.isNewline)
    }

    /// FreeRDP redirects readers whose name contains this text; it splits its options at commas.
    static func isUsableReaderFilter(_ reader: String) -> Bool {
        !reader.isEmpty && !reader.contains(",") && !reader.contains(where: \.isNewline)
    }

    static func arguments(
        profile: ConnectionProfile, pkcs11Module: String, screen: ScreenMetrics?, keepConnection: Bool,
        security: SecurityPlan = .rdpOnly, keepSessionActive: Bool = false
    ) -> [String] {
        var args = [
            "/v:\(profile.computer)",
            // The window is named after the connection, not "FreeRDP: <address>".
            "/title:\(windowName(of: profile)) – Distanto",
        ]
        if let gateway = profile.gateway {
            // auth:smartcard = smart card authentication to the RD Gateway (patched FreeRDP).
            args.append("/gateway:g:\(gateway),type:http,usage-method:direct,auth:smartcard")
        }
        args += [
            // Log on with the card: the PKCS#11 module provides the certificate for the gateway
            // and for Kerberos (NLA); otherwise Windows signs in with the card redirected into the
            // session.
            "/smartcard-logon",
            "/kerberos:pkcs11-module:\(pkcs11Module)",
            // NLA only with Kerberos: the client gives NTLM the PIN as the password, and an NTLM
            // response (sent when Kerberos fails or the computer asks for NTLM) reveals it offline.
            // Without user-to-user Kerberos (not used by remote desktop): Negotiate gets a ticket
            // with the card for each mechanism, ~17 s each with a slow card module.
            "/auth-pkg-list:!ntlm,!u2u",
        ]
        args += security.arguments
        // The computer's certificate (TLS, NLA) is trusted on first use and must not change then;
        // the gateway's must be trusted by the system CAs, never asked about (patch 0016).
        args.append("/cert:tofu")

        // The remote desktop follows the size and scale of the window or display while connected
        // (moved to another display, full screen toggled, displays added or removed). When
        // connecting the client sends the scale of the display it opens on (FreeRDP); patch 0009
        // adds the scale of each monitor and logs the scale sent.
        args.append("/dynamic-resolution")
        if let scale = profile.display.validScale {
            // Replaces the display's scale, when connecting and while connected.
            args.append("/scale-desktop:\(scale)")
        }
        switch profile.display.mode {
        case .window:
            // FreeRDP takes the window size in pixels; the user chose it in points (what they see).
            let points = profile.display.windowSize ?? screen?.defaultWindowSize
            if let points, let size = screen?.pixels(for: points) ?? Optional(points), size.isValid {
                args.append("/size:\(size.width)x\(size.height)")
            }
        case .fullScreen:
            args.append("/f")
        case .allDisplays:
            // RDP security negotiates nothing, so the server never announces that it takes the
            // displays when connecting; without force FreeRDP sends one rectangle around all of
            // them and parts of the remote desktop lie off screen.
            args += ["/f", "/multimon:force"]
        }

        args.append(profile.redirection.clipboard ? "+clipboard" : "-clipboard")
        if profile.redirection.audio {
            args.append(Self.soundArgument)
        }
        // Distanto shows progress and errors itself; no FreeRDP connection dialog.
        args.append("-sdl-connection-dialog")
        #if os(Linux)
            // The desktop's window as Distanto's (Wayland app_id, X11 WM_CLASS): one icon in the panel
            // and the switcher for both windows, as on macOS; else a generic one of its own.
            args.append("/wm-class:\(DesktopFiles.linuxApplicationID)")
        #endif
        // The display may turn off as set in macOS (Distanto keeps the Mac awake, if set).
        args.append("+sdl-allow-screensaver")
        if keepConnection {
            // Reconnects after an outage with the PIN it already has (no new PIN dialog); a PIN the
            // card rejects is never offered again (patch 0001).
            args += ["+auto-reconnect", "/auto-reconnect-max-retries:\(SessionOptions.reconnectAttempts)"]
        }
        if keepSessionActive {
            // Windows counts it as input: no idle disconnect, no screen lock (patch 0020).
            args.append("/prevent-session-lock:\(SessionOptions.keepSessionActiveSeconds)")
        }
        args.append("/log-level:INFO")
        args.append("/log-filters:" + logFilters.joined(separator: ","))
        return args
    }

    /// The connection's name in the window title and the connection bar: the computer's address
    /// when it has none.
    static func windowName(of profile: ConnectionProfile) -> String {
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? profile.computer.description : name
    }

    /// Extra log detail for support. Only operation names and result codes: the smart card data
    /// channel (`com.freerdp.scard.pack`) is never raised, its dumps would contain the PIN sent to
    /// the card by the remote computer.
    static let logFilters = [
        // Display layout changes, for diagnosing window size issues.
        "com.freerdp.client.sdl.disp:DEBUG",
        // The layout and scale of each monitor sent to the remote computer while connected (the
        // scale sent when connecting is logged by the client itself, at INFO).
        "com.freerdp.channels.disp.client:DEBUG",
        // Smart card redirection: what the remote computer asks the card and what fails.
        "com.freerdp.utils.smartcard.ops:DEBUG",
        "com.freerdp.utils.smartcard.call:TRACE",
        // The security negotiated with the computer ("Negotiated [HYBRID_EX] security"), which
        // automatic security remembers (`SessionLogParser.negotiatedSecurity`).
        "com.freerdp.core.nego:DEBUG",
    ]
}

/// Program started by FreeRDP to ask for a secret: `<executable> <arguments…> '<prompt>'`.
public struct AskPassCommand: Equatable, Sendable {
    public var executable: URL
    public var arguments: [String]

    public init(executable: URL, arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    /// FreeRDP runs `FREERDP_ASKPASS` through the shell (`popen`), so every word is quoted.
    public var shellCommand: String {
        ([executable.path(percentEncoded: false)] + arguments).map(Self.shellQuoted).joined(separator: " ")
    }

    static func shellQuoted(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// Extracts what FreeRDP asks for from the prompt argument it passes
    /// (`"FreeRDP authentication\nCredentials required for <host>"`): the host name, if any.
    public static func host(fromPrompt prompt: String) -> String? {
        guard let range = prompt.range(of: "Credentials required for ") else { return nil }
        let host = prompt[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return host.isEmpty || host == "(null)" ? nil : host
    }
}

/// Size of the usable area of a display in points and its pixel density.
public struct ScreenMetrics: Equatable, Sendable {
    public var visibleSize: WindowSize
    /// Pixels per point (2 on Retina displays).
    public var scale: Double
    /// The display measured (`ConnectedDisplay.id`): a window opens on it (`nil`: on the main display).
    public var displayID: String?

    public init(visibleSize: WindowSize, scale: Double, displayID: String? = nil) {
        self.visibleSize = visibleSize
        self.scale = max(scale, 1)
        self.displayID = displayID
    }

    /// Share of the usable area a window takes when the user did not choose its size, in percent.
    public static let defaultWindowPercent = 80

    /// Window size used when the user did not choose one (`defaultWindowPercent` of the usable area).
    public var defaultWindowSize: WindowSize {
        WindowSize(
            width: visibleSize.width * Self.defaultWindowPercent / 100,
            height: visibleSize.height * Self.defaultWindowPercent / 100)
    }

    /// Whether a window of this size (in points) fits on the display.
    public func fits(_ size: WindowSize) -> Bool {
        size.width <= visibleSize.width && size.height <= visibleSize.height
    }

    func pixels(for size: WindowSize) -> WindowSize {
        WindowSize(
            width: Int((Double(size.width) * scale).rounded()), height: Int((Double(size.height) * scale).rounded()))
    }
}
