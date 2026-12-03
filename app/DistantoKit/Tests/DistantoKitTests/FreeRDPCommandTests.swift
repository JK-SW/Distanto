import DistantoKit
import Foundation
import Testing

struct FreeRDPCommandTests {
    let client = URL(filePath: "/Applications/Distanto.app/Contents")
        .appending(path: FreeRDPCommand.bundledClientPath)
    let module = "/usr/local/lib/middleware/pkcs11.dylib"
    let config = FreeRDPClientConfig(
        directory: URL(filePath: "/Users/test/Library/Application Support/Distanto/FreeRDP"))

    func profile(
        gateway: String? = "rdg.example.com",
        display: DisplaySettings = .init(mode: .window),
        redirection: RedirectionSettings = .init()
    ) throws -> ConnectionProfile {
        ConnectionProfile(
            name: "Office",
            computer: try HostAddress(parsing: "pc01.corp.example"),
            gateway: try gateway.map { try HostAddress(parsing: $0) },
            display: display,
            redirection: redirection)
    }

    func command(_ profile: ConnectionProfile, module: String? = nil) throws -> FreeRDPCommand {
        try FreeRDPCommand(executable: client, profile: profile, pkcs11Module: module ?? self.module, config: config)
    }

    @Test func buildsGatewaySmartCardCommand() throws {
        let command = try command(profile())
        #expect(command.executable == client)
        #expect(
            // The window's class on Linux: `desktopWindowBelongsToDistanto`.
            command.arguments.filter { !$0.hasPrefix("/wm-class:") } == [
                "/v:pc01.corp.example",
                "/title:Office – Distanto",
                "/gateway:g:rdg.example.com,type:http,usage-method:direct,auth:smartcard",
                "/smartcard-logon",
                "/kerberos:pkcs11-module:\(module)",
                "/auth-pkg-list:!ntlm,!u2u",
                "/sec:rdp",
                "/cert:tofu",
                "/dynamic-resolution",
                "+clipboard",
                FreeRDPCommand.soundArgument,
                "-sdl-connection-dialog",
                "+sdl-allow-screensaver",
                "/log-level:INFO",
                "/log-filters:com.freerdp.client.sdl.disp:DEBUG,com.freerdp.channels.disp.client:DEBUG,"
                    + "com.freerdp.utils.smartcard.ops:DEBUG,"
                    + "com.freerdp.utils.smartcard.call:TRACE,com.freerdp.core.nego:DEBUG",
            ])
        #expect(
            command.environment == [
                "XDG_CONFIG_HOME": "/Users/test/Library/Application Support/Distanto/FreeRDP",
                "KRB5_CONFIG": "/Users/test/Library/Application Support/Distanto/FreeRDP/krb5.conf",
                "KRB5CCNAME": "MEMORY:distanto",
                "SDL_MAC_BACKGROUND_APP": "1",
            ])
    }

    @Test func appSettingsForEveryConnection() throws {
        let question = DisconnectQuestion(title: "Disconnect?", detail: "Detail", disconnect: "Yes", cancel: "No")
        let asking = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            options: SessionOptions(keepConnection: false, preventSleep: true, disconnectQuestion: question))
        #expect(!asking.arguments.contains { $0.contains("auto-reconnect") })
        #expect(asking.environment["FREERDP_GATEWAY_KEEPALIVE"] == nil)
        let keeping = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            options: SessionOptions(keepConnection: true, preventSleep: false, disconnectQuestion: nil))
        #expect(keeping.arguments.suffix(4).prefix(2) == ["+auto-reconnect", "/auto-reconnect-max-retries:10"])
        #expect(keeping.environment["FREERDP_GATEWAY_KEEPALIVE"] == "60")
        #expect(keeping.reconnects && !asking.reconnects)
        #expect(keeping.environment["FREERDP_CONFIRM_DISCONNECT"] == nil)
        #expect(asking.environment["FREERDP_CONFIRM_DISCONNECT"] == "Disconnect?")
        #expect(asking.environment["FREERDP_CONFIRM_DISCONNECT_DETAIL"] == "Detail")
        #expect(asking.environment["FREERDP_CONFIRM_DISCONNECT_BUTTON"] == "Yes")
        #expect(asking.environment["FREERDP_CONFIRM_DISCONNECT_CANCEL"] == "No")
        // The client gets them although they are not inherited from the app.
        #expect(asking.processEnvironment(inheriting: [:])["FREERDP_CONFIRM_DISCONNECT"] == "Disconnect?")
        // The display may always turn off; keeping the Mac awake is Distanto's job.
        #expect(asking.arguments.contains("+sdl-allow-screensaver"))
    }

    @Test(.usesPreferences) func savedSettingsAreOnUntilTurnedOff() throws {
        let (defaults, domain) = try TestDefaults.make()
        defer { TestDefaults.remove(domain) }
        let question = DisconnectQuestion(title: "Q", detail: "", disconnect: "D", cancel: "C")
        #expect(
            SessionOptions(defaults: defaults, question: question)
                == SessionOptions(keepConnection: true, preventSleep: true, disconnectQuestion: question))
        defaults.set(false, forKey: SessionOptions.Key.keepConnection)
        defaults.set(false, forKey: SessionOptions.Key.preventSleep)
        defaults.set(false, forKey: SessionOptions.Key.confirmDisconnect)
        #expect(
            SessionOptions(defaults: defaults, question: question)
                == SessionOptions(keepConnection: false, preventSleep: false, disconnectQuestion: nil))
    }

    /// Keeping an idle session active is offered only after the hidden setting is turned on.
    @Test(.usesPreferences) func keepSessionActiveIsHiddenUntilAllowed() throws {
        let (defaults, domain) = try TestDefaults.make()
        defer { TestDefaults.remove(domain) }
        let question = DisconnectQuestion(title: "Q", detail: "", disconnect: "D", cancel: "C")
        #expect(!SessionOptions(defaults: defaults, question: question).keepSessionActiveAvailable)
        defaults.set(true, forKey: SessionOptions.Key.allowKeepSessionActive)
        #expect(SessionOptions(defaults: defaults, question: question).keepSessionActiveAvailable)
        #expect(SessionOptions.keepSessionActiveAvailable(in: defaults))
    }

    @Test func namesTheWindowAfterTheConnection() throws {
        var unnamed = try profile()
        unnamed.name = "  "
        #expect(try command(unnamed).arguments.contains("/title:pc01.corp.example – Distanto"))
    }

    @Test func redirectsOnlyTheReaderWithTheCard() throws {
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            smartCardReader: "Example USB Reader")
        #expect(
            command.arguments.filter { $0.hasPrefix("/smartcard") } == [
                "/smartcard:Example USB Reader", "/smartcard-logon",
            ])
        #expect(command.smartCardReader == "Example USB Reader")

        for unusable in ["", "Reader, 2", "Reader\n2"] {
            let all = try FreeRDPCommand(
                executable: client, profile: profile(), pkcs11Module: module, config: config, smartCardReader: unusable)
            #expect(all.arguments.filter { $0.hasPrefix("/smartcard") } == ["/smartcard-logon"])
            #expect(all.smartCardReader == nil)
        }
    }

    /// NTLM would get the PIN as the password: NLA never falls back to it, whatever the security.
    @Test func neverOffersNTLM() throws {
        for choice in ConnectionSecurity.allCases {
            let plan = try #require(
                SecurityPlan.make(choice, remembered: nil, nlaFailed: false, kerberos: .ready, at: Date()))
            let arguments = try FreeRDPCommand(
                executable: client, profile: profile(), pkcs11Module: module, config: config, security: plan
            ).arguments
            #expect(arguments.filter { $0.hasPrefix("/auth-pkg-list") } == ["/auth-pkg-list:!ntlm,!u2u"])
        }
    }

    /// The smart card data dumps contain the PIN the remote computer sends to the card.
    @Test func neverLogsSmartCardData() throws {
        let command = try FreeRDPCommand(executable: client, profile: profile(), pkcs11Module: module, config: config)
        let filters = try #require(command.arguments.first { $0.hasPrefix("/log-filters:") })
        #expect(!filters.contains("scard.pack"))
        #expect(!filters.contains("*"))
        #expect(command.arguments.contains("/log-level:INFO"))
    }

    /// Without a gateway nothing but RDP's own encryption would protect the PIN and the session.
    @Test func refusesDirectConnections() throws {
        let direct = try profile(gateway: nil)
        #expect(throws: FreeRDPCommand.BuildError.gatewayRequired) { try command(direct) }
    }

    @Test func keepsGatewayPort() throws {
        let args = try command(profile(gateway: "rdg.example.com:8443")).arguments
        #expect(args.contains("/gateway:g:rdg.example.com:8443,type:http,usage-method:direct,auth:smartcard"))
    }

    @Test func windowWithInitialSize() throws {
        let display = DisplaySettings(mode: .window, windowSize: .init(width: 1920, height: 1080))
        let args = try command(profile(display: display)).arguments
        #expect(args.contains("/dynamic-resolution"))
        #expect(args.contains("/size:1920x1080"))
        #expect(!args.contains("/f"))
    }

    @Test func windowSizeIsConvertedToPixels() throws {
        let retina = ScreenMetrics(visibleSize: .init(width: 2560, height: 1415), scale: 2)
        let display = DisplaySettings(mode: .window, windowSize: .init(width: 1920, height: 1080))
        let args = try FreeRDPCommand(
            executable: client, profile: profile(display: display), pkcs11Module: module, config: config,
            screen: retina
        ).arguments
        #expect(args.contains("/size:3840x2160"))
    }

    @Test func automaticSizeIsEightyPercentOfTheScreen() throws {
        let retina = ScreenMetrics(visibleSize: .init(width: 2560, height: 1415), scale: 2)
        #expect(retina.defaultWindowSize == WindowSize(width: 2048, height: 1132))
        let args = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, screen: retina
        ).arguments
        #expect(args.contains("/size:4096x2264"))
    }

    @Test func screenFit() {
        let screen = ScreenMetrics(visibleSize: .init(width: 1440, height: 875), scale: 2)
        #expect(screen.fits(.init(width: 1280, height: 800)))
        #expect(!screen.fits(.init(width: 1440, height: 900)))
        #expect(ScreenMetrics(visibleSize: .init(width: 100, height: 100), scale: 0).scale == 1)
    }

    @Test func ignoresInvalidWindowSize() throws {
        let display = DisplaySettings(mode: .window, windowSize: .init(width: 10, height: 10))
        let args = try command(profile(display: display)).arguments
        #expect(!args.contains { $0.hasPrefix("/size") })
    }

    @Test func fullScreenModes() throws {
        let full = try command(profile(display: .init(mode: .fullScreen))).arguments
        #expect(full.contains("/f"))
        #expect(!full.contains { $0.hasPrefix("/multimon") })

        let all = try command(profile(display: .init(mode: .allDisplays))).arguments
        #expect(all.contains("/f"))
        #expect(all.contains("/multimon:force"), "RDP security: the server never announces multi monitor support")
    }

    /// The remote desktop follows the scale of the display while connected (another display, full
    /// screen toggled) in every mode, not only in a window.
    @Test(arguments: DisplaySettings.Mode.allCases)
    func followsTheDisplayInEveryMode(_ mode: DisplaySettings.Mode) throws {
        let args = try command(profile(display: .init(mode: mode))).arguments
        #expect(args.contains("/dynamic-resolution"))
        #expect(!args.contains { $0.hasPrefix("/scale-desktop") })
    }

    @Test func chosenScale() throws {
        let args = try command(profile(display: .init(mode: .fullScreen, scale: 150))).arguments
        #expect(args.contains("/scale-desktop:150"))
    }

    @Test(arguments: [0, 99, 501])
    func ignoresInvalidScale(_ scale: Int) throws {
        #expect(DisplaySettings(scale: scale).validScale == nil)
        let args = try command(profile(display: .init(scale: scale))).arguments
        #expect(!args.contains { $0.hasPrefix("/scale-desktop") })
    }

    @Test(arguments: [100, 150, 500])
    func acceptsScalesOfRDP(_ scale: Int) {
        #expect(DisplaySettings(scale: scale).validScale == scale)
    }

    @Test func redirectionOff() throws {
        let args = try command(profile(redirection: .init(clipboard: false, audio: false))).arguments
        #expect(args.contains("-clipboard"))
        #expect(!args.contains { $0.hasPrefix("/sound") })
    }

    @Test(arguments: ["relative/module.dylib", "/path/with,comma.dylib", "/path/with\nnewline"])
    func rejectsUnsafeModulePaths(_ path: String) throws {
        let profile = try profile()
        #expect(throws: FreeRDPCommand.BuildError.invalidModulePath) {
            try command(profile, module: path)
        }
    }

    @Test func passesChosenCertificate() throws {
        let sha = String(repeating: "AB", count: 20)
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, certificateSHA1: sha)
        #expect(command.environment["FREERDP_SMARTCARD_CERT_SHA1"] == sha.lowercased())
        let bad = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, certificateSHA1: "x;rm")
        #expect(bad.environment["FREERDP_SMARTCARD_CERT_SHA1"] == nil)
    }

    /// The changed computer certificate the user trusts, by fingerprint (patch 0016).
    @Test func passesConfirmedCertificate() throws {
        let fingerprint = Array(repeating: "0f", count: 32).joined(separator: ":")
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            confirmedCertificate: fingerprint)
        #expect(command.environment[FreeRDPCommand.confirmedCertificateVariable] == fingerprint)
        let bad = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, confirmedCertificate: "x")
        #expect(bad.environment[FreeRDPCommand.confirmedCertificateVariable] == nil)
        let none = try FreeRDPCommand(executable: client, profile: profile(), pkcs11Module: module, config: config)
        #expect(none.environment[FreeRDPCommand.confirmedCertificateVariable] == nil)
    }

    /// With the card (default) Windows gets the card; nothing is set for patch 0019.
    @Test func signsInToWindowsWithTheCard() throws {
        let command = try command(profile())
        #expect(command.environment[FreeRDPCommand.windowsSignInVariable] == nil)
        #expect(command.arguments.contains("/smartcard-logon"))
    }

    /// Password sign-in to Windows (patch 0019): the card still signs in to the gateway and NLA.
    @Test func signsInToWindowsWithAPassword() throws {
        var profile = try profile()
        profile.windowsSignIn = .password
        let command = try command(profile)
        #expect(command.environment[FreeRDPCommand.windowsSignInVariable] == "password")
        #expect(command.arguments.contains("/smartcard-logon"))
        #expect(command.arguments.contains { $0.hasPrefix("/gateway:") && $0.hasSuffix(",auth:smartcard") })
    }

    /// Only with the hidden setting on and the connection asking for it.
    @Test func keepsTheSessionActiveOnlyWhereAllowed() throws {
        var keeping = try profile()
        keeping.keepSessionActive = true
        func arguments(_ profile: ConnectionProfile, available: Bool) throws -> [String] {
            let options = SessionOptions(
                keepConnection: true, preventSleep: true, disconnectQuestion: nil,
                keepSessionActiveAvailable: available)
            return try FreeRDPCommand(
                executable: client, profile: profile, pkcs11Module: module, config: config, options: options
            ).arguments
        }
        #expect(try arguments(keeping, available: true).contains("/prevent-session-lock:30"))
        #expect(try !arguments(keeping, available: false).contains { $0.hasPrefix("/prevent-session-lock") })
        #expect(try !arguments(profile(), available: true).contains { $0.hasPrefix("/prevent-session-lock") })
    }

    /// The client gets only the variables it needs: WinPR log settings could log the PIN, OpenSSL
    /// would trust other certificates and dyld would load other libraries.
    @Test func passesOnlyAllowedEnvironment() throws {
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            askPass: AskPassCommand(executable: URL(filePath: "/x/Distanto"), arguments: ["--askpass"]))
        let environment = command.processEnvironment(inheriting: [
            "HOME": "/Users/test", "LANG": "cs_CZ.UTF-8", "LC_CTYPE": "UTF-8", "PATH": "/usr/bin:/bin",
            "WLOG_FILTER": "com.freerdp.core:DEBUG", "WLOG_LEVEL": "TRACE", "WLOG_APPENDER": "udp",
            "SSL_CERT_FILE": "/tmp/ca.pem", "SSL_CERT_DIR": "/tmp/certs",
            "DYLD_INSERT_LIBRARIES": "/tmp/x.dylib", "XDG_CONFIG_HOME": "/tmp/other",
            "FREERDP_SMARTCARD_CERT_SHA1": "00", "https_proxy": "http://proxy.example.com:3128",
            "KRB5_CONFIG": "/etc/krb5.conf", "KRB5CCNAME": "FILE:/tmp/krb5cc_501", "KRB5_TRACE": "/tmp/trace",
            "NO_PROXY": "intranet.example.com",
        ])
        #expect(environment["https_proxy"] == "http://proxy.example.com:3128", "the gateway may need a proxy")
        #expect(environment["NO_PROXY"] == "intranet.example.com")
        #expect(environment["HOME"] == "/Users/test")
        #expect(environment["LANG"] == "cs_CZ.UTF-8")
        #expect(environment["LC_CTYPE"] == "UTF-8")
        #expect(environment["PATH"] == "/usr/bin:/bin")
        #expect(!environment.keys.contains { $0.hasPrefix("WLOG_") || $0.hasPrefix("SSL_") || $0.hasPrefix("DYLD_") })
        #expect(environment["FREERDP_SMARTCARD_CERT_SHA1"] == nil, "only Distanto chooses the certificate")
        #expect(environment["XDG_CONFIG_HOME"] == config.directory.path(percentEncoded: false))
        #expect(environment["KRB5_CONFIG"] == config.kerberosConfigURL.path(percentEncoded: false))
        #expect(environment["KRB5CCNAME"] == "MEMORY:distanto", "tickets never in the Mac's ticket cache")
        #expect(environment["KRB5_TRACE"] == nil)
        #expect(environment["FREERDP_ASKPASS"] == command.environment["FREERDP_ASKPASS"])
        #expect(environment["SDL_MAC_BACKGROUND_APP"] == "1")
    }

    @Test func neverContainsSecrets() throws {
        let args = try command(profile()).arguments
        #expect(!args.contains { $0.hasPrefix("/p:") || $0.hasPrefix("/gp:") || $0.contains("pin") })
    }
}

struct AskPassCommandTests {
    @Test func quotesForTheShell() {
        let command = AskPassCommand(
            executable: URL(filePath: "/Users/o'brien/Apps/Card Gate.app/Contents/MacOS/Distanto"),
            arguments: ["--askpass"])
        #expect(command.shellCommand == #"'/Users/o'\''brien/Apps/Card Gate.app/Contents/MacOS/Distanto' '--askpass'"#)
    }

    @Test func isPassedInTheEnvironment() throws {
        let askPass = AskPassCommand(
            executable: URL(filePath: "/Applications/Distanto.app/Contents/MacOS/Distanto"),
            arguments: ["--askpass"])
        let command = try FreeRDPCommand(
            executable: URL(filePath: "/x/sdl-freerdp"),
            profile: ConnectionProfile(
                name: "x", computer: HostAddress(parsing: "pc.example.com"),
                gateway: HostAddress(parsing: "rdg.example.com")),
            pkcs11Module: "/m.dylib", config: FreeRDPClientConfig(directory: URL(filePath: "/tmp/c")),
            askPass: askPass)
        #expect(command.environment["FREERDP_ASKPASS"] == askPass.shellCommand)
        #expect(!command.arguments.contains { $0.contains("askpass") })
    }

    @Test func extractsHostFromPrompt() {
        #expect(
            AskPassCommand.host(fromPrompt: "FreeRDP authentication\nCredentials required for rdg.example.com")
                == "rdg.example.com")
        #expect(AskPassCommand.host(fromPrompt: "FreeRDP authentication\nCredentials required for (null)") == nil)
        #expect(AskPassCommand.host(fromPrompt: "something else") == nil)
    }
}

extension FreeRDPCommandTests {
    /// The client shows the controls in its title bar only with their texts (patch 0023).
    @Test func titleBarControls() throws {
        let texts = TitleBarControls(
            scale: "Scale", smaller: "Smaller", larger: "Larger", connectionScale: "When connected", log: "Log")
        let with = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, titleBar: texts)
        let without = try FreeRDPCommand(executable: client, profile: profile(), pkcs11Module: module, config: config)
        #expect(with.environment["FREERDP_TITLEBAR_SCALE"] == "Scale")
        #expect(with.environment["FREERDP_TITLEBAR_SMALLER"] == "Smaller")
        #expect(with.environment["FREERDP_TITLEBAR_LARGER"] == "Larger")
        #expect(with.environment["FREERDP_TITLEBAR_DEFAULT_SCALE"] == "When connected")
        #expect(with.environment["FREERDP_TITLEBAR_LOG"] == "Log")
        // The same scales as the connection settings.
        #expect(with.environment["FREERDP_TITLEBAR_SCALES"] == "100,125,150,175,200,225,250,300")
        #expect(with.environment["FREERDP_TITLEBAR_DISCONNECT"] == nil, "no connection bar without its texts")
        #expect(!without.environment.keys.contains { $0.hasPrefix("FREERDP_TITLEBAR") })
    }

    /// The connection bar (Linux, patch 0030): its labels and the connection's name.
    @Test func connectionBar() throws {
        let texts = TitleBarControls(
            scale: "Scale", smaller: "Smaller", larger: "Larger", connectionScale: "When connected", log: "Log",
            bar: .init(log: "Log", window: "Exit Full Screen", fullScreen: "Full screen", disconnect: "Disconnect"))
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config, titleBar: texts)
        #expect(command.environment["FREERDP_TITLEBAR_NAME"] == "Office")
        #expect(command.environment["FREERDP_TITLEBAR_LOG_SHORT"] == "Log")
        #expect(command.environment["FREERDP_TITLEBAR_WINDOW"] == "Exit Full Screen")
        #expect(command.environment["FREERDP_TITLEBAR_FULLSCREEN"] == "Full screen")
        #expect(command.environment["FREERDP_TITLEBAR_DISCONNECT"] == "Disconnect")
        #expect(command.environment["FREERDP_TITLEBAR_PERCENT"] == "%u%")
        // Without a name the computer's address, as in the window title.
        var unnamed = try profile()
        unnamed.name = "  "
        let address = try FreeRDPCommand(
            executable: client, profile: unnamed, pkcs11Module: module, config: config, titleBar: texts)
        #expect(address.environment["FREERDP_TITLEBAR_NAME"] == unnamed.computer.description)
        #expect(address.arguments.contains("/title:\(unnamed.computer.description) – Distanto"))
        // In the app's language, on Linux only (macOS has them in the title bar).
        let shown = TitleBarControls { $0.key }
        #if os(macOS)
            #expect(shown.bar == nil)
        #else
            #expect(shown.bar?.disconnect == "Disconnect")
        #endif
    }
}

struct FreeRDPLinuxHelperTests {
    /// Where `scripts/assemble-helper-linux.sh` puts them (`scripts/test-linux.sh` checks the helper).
    @Test func theLinuxHelperHoldsTheClientAndTheKerberosPlugins() {
        let helper = URL(filePath: "/usr/lib/distanto", directoryHint: .isDirectory)
        #expect(FreeRDPCommand.LinuxHelper.client(in: helper).path == "/usr/lib/distanto/bin/sdl-freerdp")
        #expect(
            FreeRDPCommand.LinuxHelper.kerberosPlugins(in: helper).path(percentEncoded: false)
                == "/usr/lib/distanto/lib/krb5/plugins/")
    }
}

extension FreeRDPCommandTests {
    /// Linux: the desktop session (the display, its sound and D-Bus) for the client and the PIN dialog
    /// it starts; without it SDL finds no display. Libraries to preload are never passed on.
    @Test func passesTheDesktopSession() throws {
        let command = try FreeRDPCommand(
            executable: client, profile: profile(), pkcs11Module: module, config: config,
            askPass: AskPassCommand(executable: URL(filePath: "/x/distanto"), arguments: ["--askpass"]))
        let session = [
            "XDG_RUNTIME_DIR": "/run/user/1000", "WAYLAND_DISPLAY": "wayland-0", "DISPLAY": ":0",
            "XAUTHORITY": "/run/user/1000/.mutter-Xwaylandauth", "XDG_SESSION_TYPE": "wayland",
            "XDG_CURRENT_DESKTOP": "ubuntu:GNOME", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus",
            "LANGUAGE": "cs:en", "XDG_DATA_DIRS": "/usr/local/share:/usr/share", "GTK_IM_MODULE": "ibus",
            "XMODIFIERS": "@im=ibus", "GDK_SCALE": "2", "XCURSOR_THEME": "Adwaita", "XCURSOR_SIZE": "48",
            "XDG_DATA_HOME": "/home/u/.data", "GTK_THEME": "Adwaita:dark",
        ]
        let environment = command.processEnvironment(
            inheriting: session.merging(["LD_PRELOAD": "/tmp/x.so", "LD_LIBRARY_PATH": "/tmp"]) { $1 })
        for (variable, value) in session { #expect(environment[variable] == value, "\(variable)") }
        // Linux: the PIN dialog puts the user's configuration back (the client has its own folder).
        let custom = command.processEnvironment(inheriting: ["XDG_CONFIG_HOME": "/home/u/.cfg"])
        #expect(custom["XDG_CONFIG_HOME"] == config.directory.path(percentEncoded: false))
        #if os(Linux)
            #expect(environment[FreeRDPCommand.userConfigHomeVariable] == "")
            #expect(custom[FreeRDPCommand.userConfigHomeVariable] == "/home/u/.cfg")
        #else
            #expect(custom[FreeRDPCommand.userConfigHomeVariable] == nil)
        #endif
        #expect(!environment.keys.contains { $0.hasPrefix("LD_") })
    }
}

extension FreeRDPCommandTests {
    /// Core Audio on macOS; on Linux no output named, so the client connects without sound when
    /// PulseAudio cannot be opened.
    @Test func soundGoesToTheSystemsOutput() {
        #if os(macOS)
            #expect(FreeRDPCommand.soundArgument == "/sound:sys:mac")
        #else
            #expect(FreeRDPCommand.soundArgument == "/sound")
        #endif
    }
}

extension FreeRDPCommandTests {
    /// On Linux the remote desktop's window belongs to Distanto (one icon in the panel).
    @Test func desktopWindowBelongsToDistanto() throws {
        let arguments = try command(profile()).arguments
        #if os(Linux)
            #expect(arguments.contains("/wm-class:io.github.jk_sw.Distanto"))
        #else
            #expect(!arguments.contains { $0.hasPrefix("/wm-class") })
        #endif
    }
}
