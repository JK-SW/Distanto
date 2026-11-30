public import Foundation

/// A ZIP archive of a few small files, stored without compression (the Linux app's saved log;
/// macOS uses `ditto`): what any unzip tool and file manager open. Names in UTF-8.
public struct ZipArchive: Sendable {
    private struct Entry {
        let name: [UInt8]
        let data: Data
        let crc: UInt32
    }

    private var entries: [Entry] = []
    private let time: (time: UInt16, date: UInt16)

    /// - Parameter date: the files' time (local, as ZIP keeps it).
    public init(date: Date = .now, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        // ZIP keeps the years 1980 to 2107: a wrong clock gives a wrong date, nothing worse.
        let year = min(max(0, (parts.year ?? 1980) - 1980), 127)
        time = (
            UInt16((parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2),
            UInt16(year << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1))
        )
    }

    public mutating func add(_ name: String, _ data: Data) {
        entries.append(Entry(name: Array(name.utf8), data: data, crc: Self.crc32(data)))
    }

    /// The archive (all of it in memory: for small files only, under 4 GB).
    public var data: Data {
        var archive = Data()
        var central = Data()
        for entry in entries {
            let offset = UInt32(archive.count)
            // Local file header: version 2.0, flags (bit 11: UTF-8 names), stored, time, CRC, sizes.
            archive.append(le32(0x0403_4B50))
            archive.append(header(entry))
            archive.append(contentsOf: entry.name)
            archive.append(entry.data)
            // Central directory entry: the same and where the file is.
            central.append(le32(0x0201_4B50))
            central.append(le16(20))  // made by: version 2.0
            central.append(header(entry))
            central.append(le16(0))  // comment length
            central.append(le16(0))  // disk number
            central.append(le16(0))  // internal attributes
            central.append(le32(0))  // external attributes
            central.append(le32(offset))
            central.append(contentsOf: entry.name)
        }
        let directory = UInt32(archive.count)
        archive.append(central)
        // End of central directory.
        archive.append(le32(0x0605_4B50))
        archive.append(le16(0))
        archive.append(le16(0))
        archive.append(le16(UInt16(entries.count)))
        archive.append(le16(UInt16(entries.count)))
        archive.append(le32(UInt32(central.count)))
        archive.append(le32(directory))
        archive.append(le16(0))
        return archive
    }

    /// From "version needed" to "extra field length" (the same in both headers).
    private func header(_ entry: Entry) -> Data {
        var header = Data()
        header.append(le16(20))  // version needed: 2.0
        header.append(le16(1 << 11))  // UTF-8 names
        header.append(le16(0))  // stored
        header.append(le16(time.time))
        header.append(le16(time.date))
        header.append(le32(entry.crc))
        header.append(le32(UInt32(entry.data.count)))
        header.append(le32(UInt32(entry.data.count)))
        header.append(le16(UInt16(entry.name.count)))
        header.append(le16(0))  // extra field length
        return header
    }

    private func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }

    private static let crcTable: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
    }

    /// CRC-32 as ZIP uses it (IEEE 802.3).
    static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { crc, byte in crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    }
}
