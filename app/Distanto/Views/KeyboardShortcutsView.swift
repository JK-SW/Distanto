import DistantoKit
import SwiftUI

/// Keyboard shortcuts of the remote desktop window (`ClientShortcut`).
struct KeyboardShortcutsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(shared: ClientShortcut.title)
                .font(.title2.weight(.semibold))
            Text(shared: ClientShortcut.intro)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                ForEach(ClientShortcut.allCases) { shortcut in
                    GridRow {
                        Text(verbatim: shortcut.combination)
                            .font(.system(.body, design: .monospaced).weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                        Text(shared: shortcut.action)
                            .fixedSize(horizontal: false, vertical: true)
                            // The rest of the window's width (the grid gave the column only the text's ideal width).
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text(shared: ClientShortcut.others)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 460)
    }
}
