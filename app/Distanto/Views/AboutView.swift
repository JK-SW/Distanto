import DistantoKit
import SwiftUI

/// About window: version, author, license and the third-party notices.
struct AboutView: View {
    @State private var showsNotices = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Distanto")
                    .font(.title.weight(.semibold))
                Text(shared: AboutDistanto.version(version))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text(shared: AboutDistanto.summary)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(spacing: 4) {
                Text(shared: AboutDistanto.authorLine)
                Text(shared: AboutDistanto.license)
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            HStack(spacing: 16) {
                Link(destination: ProjectLinks.sourceCode) { Text(shared: AboutDistanto.sourceCode) }
                Link(destination: ProjectLinks.donation) { Text(shared: AboutDistanto.supportAuthor) }
                Button(shared: AboutDistanto.componentLicenses) { showsNotices = true }
                    .buttonStyle(.link)
            }
            .font(.callout)
        }
        .padding(28)
        .frame(width: 380)
        .sheet(isPresented: $showsNotices) { NoticesView() }
    }
}

private struct NoticesView: View {
    @Environment(\.dismiss) private var dismiss

    private var text: String {
        guard let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return AboutDistanto.licensesMissing.translated() }
        return text
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            Divider()
            HStack {
                Spacer()
                Button(shared: AboutDistanto.close) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 640, height: 520)
    }
}
