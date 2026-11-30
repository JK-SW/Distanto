import Foundation
import Testing

@testable import DistantoKit

struct ZipArchiveTests {
    @Test func checksumAsZipUsesIt() {
        #expect(ZipArchive.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(ZipArchive.crc32(Data()) == 0)
    }

    /// The files in their folder, as written (names in UTF-8), each with its checksum; also what
    /// unzip says of it where it is installed.
    @Test func readsBackAsWritten() throws {
        var archive = ZipArchive(date: Date(timeIntervalSince1970: 1_700_000_000))
        archive.add("Distanto-log/important.txt", Data("16:38:29  Připojuji…\n".utf8))
        archive.add("Distanto-log/connection.log", Data(repeating: 0x41, count: 100_000))
        let files = try #require(Self.storedFiles(archive.data))
        #expect(files["Distanto-log/important.txt"] == Data("16:38:29  Připojuji…\n".utf8))
        #expect(files["Distanto-log/connection.log"]?.count == 100_000 && files.count == 2)

        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/unzip") else { return }
        let file = FileManager.default.temporaryDirectory.appending(path: "zip-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: file) }
        try archive.data.write(to: file)
        #expect(try Self.unzip(["-t", file.path]).contains("No errors detected"))
    }

    /// A clock far off gives a wrong date in the archive, not a crash.
    @Test func aClockFarOffIsNoProblem() throws {
        let future = try #require(
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2150, month: 1, day: 1)))
        var archive = ZipArchive(date: future)
        archive.add("a.txt", Data("a".utf8))
        #expect(Self.storedFiles(archive.data)?["a.txt"] == Data("a".utf8))
    }

    /// The files of an archive without compression (`ZipArchive`), by their local headers, each
    /// checked against its checksum and sizes; `nil` if it is not such an archive.
    static func storedFiles(_ data: Data) -> [String: Data]? {
        let bytes = [UInt8](data)
        func number(_ offset: Int, _ size: Int) -> Int {
            (0..<size).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        var files: [String: Data] = [:]
        var offset = 0
        while offset + 30 <= bytes.count, number(offset, 4) == 0x0403_4B50 {
            let (method, crc, compressed, size) = (
                number(offset + 8, 2), number(offset + 14, 4), number(offset + 18, 4), number(offset + 22, 4)
            )
            let (nameLength, extraLength) = (number(offset + 26, 2), number(offset + 28, 2))
            let start = offset + 30 + nameLength + extraLength
            guard method == 0, compressed == size, start + size <= bytes.count,
                let name = String(bytes: bytes[(offset + 30)..<(offset + 30 + nameLength)], encoding: .utf8)
            else { return nil }
            let content = Data(bytes[start..<(start + size)])
            guard ZipArchive.crc32(content) == UInt32(crc) else { return nil }
            files[name] = content
            offset = start + size
        }
        return number(offset, 4) == 0x0201_4B50 ? files : nil  // the central directory follows
    }

    /// The files of the saved log's archive, as text: macOS writes it with ditto (compressed; read
    /// by its unzip), Linux with `ZipArchive`.
    static func files(in data: Data) throws -> [String: String] {
        #if os(macOS)
            let file = FileManager.default.temporaryDirectory.appending(path: "zip-\(UUID().uuidString).zip")
            defer { try? FileManager.default.removeItem(at: file) }
            try data.write(to: file)
            let names = try unzip(["-Z1", file.path]).split(separator: "\n").map(String.init)
            return try Dictionary(uniqueKeysWithValues: names.map { ($0, try unzip(["-p", file.path, $0])) })
        #else
            let files = try #require(storedFiles(data))
            return files.mapValues { String(bytes: $0, encoding: .utf8) ?? "" }
        #endif
    }

    static func unzip(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/unzip")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}
