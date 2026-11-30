import AppKit
@preconcurrency import CryptoTokenKit
import DistantoKit
import Network
import Security

/// The anonymous diagnostic information of the saved log (`DiagnosticReport`): what helps to find a
/// problem, without names, addresses, the card's holder or certificates.
extension AppModel {
    func diagnosticReport(at date: Date = .now) -> DiagnosticReport {
        DiagnosticReport(sections: [
            appSection(at: date), Self.macSection(), Self.displaysSection(),
            cardSection(
                readers: TKSmartCardSlotManager.default?.slotNames.sorted().joined(separator: "; ") ?? "?",
                signature: Self.signature(ofModuleAt:checked:), key: Self.keyDescription),
            connectionSection(),
            settingsSection(), .init("Updates", updateStatus?() ?? [("Updates", "?")]), lastConnectionSection(),
            networkSection(),
        ])
    }

    private func appSection(at date: Date) -> DiagnosticReport.Section {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return .init(
            "Distanto",
            [
                ("Version", "\(version) (build \(build))"),
                ("Language", Bundle.main.preferredLocalizations.first ?? "?"),
                ("Created", DiagnosticReport.time(date)),
            ])
    }

    private static func macSection() -> DiagnosticReport.Section {
        let memory = ProcessInfo.processInfo.physicalMemory / 1_073_741_824
        return .init(
            "Mac",
            [
                ("macOS", ProcessInfo.processInfo.operatingSystemVersionString),
                ("Model", sysctl("hw.model") ?? "?"),
                ("Chip", sysctl("machdep.cpu.brand_string") ?? "?"),
                ("Memory", "\(memory) GB"),
            ])
    }

    private static func displaysSection() -> DiagnosticReport.Section {
        let main = NSScreen.main
        let items = NSScreen.screens.enumerated().map { index, screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            let size = screen.frame.size
            let scale = screen.backingScaleFactor
            var parts = [
                screen.localizedName,
                number.map { CGDisplayIsBuiltin($0) != 0 } == true ? "built-in" : "external",
                "\(Int(size.width))×\(Int(size.height)) points",
                "scale \(scale.formatted())",
                "\(Int(size.width * scale))×\(Int(size.height * scale)) pixels",
            ]
            if screen.safeAreaInsets.top > 0 { parts.append("notch") }
            if screen == main { parts.append("main") }
            return ("Display \(index + 1)", parts.joined(separator: ", "))
        }
        return .init("Displays", items.isEmpty ? [("Displays", "none")] : items)
    }

    private func networkSection() -> DiagnosticReport.Section {
        guard let path = (networkWatch as? MacNetworkWatch)?.monitor.currentPath else {
            return .init("Network", [("Status", "?")])
        }
        let names: [(NWInterface.InterfaceType, String)] = [
            (.wifi, "Wi-Fi"), (.wiredEthernet, "wired"), (.cellular, "cellular"), (.other, "other (e.g. VPN)"),
        ]
        let types = names.filter { path.usesInterfaceType($0.0) }.map(\.1)
        return .init(
            "Network",
            [
                ("Status", "\(path.status)"),
                ("In use", types.isEmpty ? "-" : types.joined(separator: ", ")),
                (
                    "IPv4 / IPv6",
                    "\(DiagnosticReport.yesNo(path.supportsIPv4)) / \(DiagnosticReport.yesNo(path.supportsIPv6))"
                ),
            ])
    }

    // MARK: - Helpers

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return String(bytes: value.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, encoding: .utf8)
    }

    /// "RSA 2048", "EC 256": the type and size of the certificate's key.
    private static func keyDescription(_ certificate: CardCertificate) -> String? {
        guard let der = certificate.der, let parsed = SecCertificateCreateWithData(nil, der as CFData),
            let key = SecCertificateCopyKey(parsed),
            let attributes = SecKeyCopyAttributes(key) as? [CFString: Any]
        else { return nil }
        let type = attributes[kSecAttrKeyType] as? String
        let name =
            type == (kSecAttrKeyTypeRSA as String)
            ? "RSA" : type == (kSecAttrKeyTypeECSECPrimeRandom as String) ? "EC" : "other key"
        return [name, (attributes[kSecAttrKeySizeInBits] as? Int).map(String.init)].compactMap(\.self).joined(
            separator: " ")
    }

    /// "Developer ID: Example Corp (TEAMID)": the result of the check before loading (not checked
    /// again: it reads the whole file) and the signer's name, read without validating.
    private static func signature(ofModuleAt path: String, checked: ModuleSignature?) -> String {
        let kind = signatureKind(checked)
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(filePath: path) as CFURL, [], &code) == errSecSuccess, let code,
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
                == errSecSuccess,
            let certificates = (information as? [String: Any])?[kSecCodeInfoCertificates as String]
                as? [SecCertificate],
            let leaf = certificates.first,
            let summary = SecCertificateCopySubjectSummary(leaf) as String?
        else { return kind }
        return "\(kind): \(summary)"
    }
}
