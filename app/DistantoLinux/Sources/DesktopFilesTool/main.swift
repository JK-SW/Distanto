import DistantoKit
import Foundation

// Writes what a Linux package installs for the desktop (`DesktopFiles`) into a `share` directory:
// the menu entry, the software centre's description, the type of `.rdp` files and the icon. Not installed itself
// (scripts/stage-linux.sh runs it).
// Usage: distanto-desktop-files CATALOG ICON.svg SHARE [VERSION DATE]

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 3 || arguments.count == 5 else {
    FileHandle.standardError.write(Data("usage: distanto-desktop-files CATALOG ICON.svg SHARE [VERSION DATE]\n".utf8))
    exit(2)
}
let share = URL(filePath: arguments[2], directoryHint: .isDirectory)
do {
    let files = DesktopFiles(
        catalog: try StringCatalog(contentsOf: URL(filePath: arguments[0])),
        release: arguments.count == 5 ? (arguments[3], arguments[4]) : nil)
    let manager = FileManager.default
    let places = [
        ("applications", files.desktopEntryName, Data(files.desktopEntry.utf8)),
        ("metainfo", files.metainfoName, Data(files.metainfo.utf8)),
        ("mime/packages", files.mimeTypesName, Data(files.mimeTypes.utf8)),
        ("icons/hicolor/scalable/apps", files.iconName, try Data(contentsOf: URL(filePath: arguments[1]))),
    ]
    for (directory, name, data) in places {
        let folder = share.appending(path: directory, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: name))
    }
} catch {
    FileHandle.standardError.write(Data("distanto-desktop-files: \(error)\n".utf8))
    exit(1)
}
