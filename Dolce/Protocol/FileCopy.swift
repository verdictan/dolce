import Foundation

/// The messages that move files. The Mac and this device use the same format.
/// Finder dates, flags and fork sizes follow the catalog information of the Mac file system.
enum FileCopy {
    enum Command: UInt16 {
        case fetch = 1
        case store = 2
        case stop = 5
        case summary = 100
        case item = 101
        case content = 102
        case compressedContent = 103
        case end = 104
    }

    enum Kind: UInt8 {
        case file = 1
        case folder = 2
        case link = 3
    }

    struct Item: Equatable {
        var kind: Kind
        var name: String
        /// The copied file or folder has level 0. The content of a folder is one level deeper.
        var level: Int
        var size: Int
        var created = Date(timeIntervalSince1970: 0)
        var modified = Date(timeIntervalSince1970: 0)
    }

    static let headerSize = 8
    static let maximumMessageSize = 1 << 20
    static let maximumContentSize = 0xF000

    private static let version: UInt16 = 1
    private static let secondsFrom1904To1970 = 2_082_844_800.0

    static func fetch(_ path: String, transfer: UInt32) -> Data { request(.fetch, flags: 1, path: path, transfer: transfer) }

    static func store(in folder: String, transfer: UInt32) -> Data {
        request(.store, flags: 0, path: folder, transfer: transfer)
    }

    static func stop(transfer: UInt32) -> Data { message(.stop, transfer: transfer, body: Data()) }

    static func summary(of items: [Item], transfer: UInt32) -> Data {
        let files = items.filter { $0.kind == .file }
        let size = UInt64(files.reduce(0) { $0 + $1.size })
        let allocationSize: UInt32 = 4096
        var body = Data()
        body.append(bigEndian: UInt32(items.first?.kind == .folder ? 0 : 1))
        body.append(bigEndian: UInt32(0))
        for value in [size, size, UInt64(files.count), UInt64(files.count), UInt64(items.count - files.count)] {
            body.append(bigEndian: value)
        }
        body.append(bigEndian: allocationSize)
        return message(.summary, transfer: transfer, body: body)
    }

    static func item(_ item: Item, transfer: UInt32) -> Data {
        let isFolder = item.kind == .folder
        let (finderInfoSize, resourceSize) = (32, UInt64(0))
        let (folderFlag, folderMode, fileMode): (UInt16, UInt16, UInt16) = (0x10, 0o040755, 0o100644)
        let name = Data(item.name.utf8)
        var body = Data([item.kind.rawValue, 0]) + Data(count: finderInfoSize)
        body.append(bigEndian: resourceSize)
        body.append(bigEndian: UInt64(item.size))
        for date in [item.created, item.modified, item.modified, item.modified, Date.distantPast] {
            body.append(bigEndian: catalogDate(date))
        }
        body.append(bigEndian: isFolder ? folderFlag : 0)
        body.append(bigEndian: UInt16(item.level))
        body.append(bigEndian: isFolder ? folderMode : fileMode)
        body.append(bigEndian: UInt32(0))
        body.append(bigEndian: UInt16(name.count))
        body.append(bigEndian: UInt16(0))
        return message(.item, transfer: transfer, body: body + name + [0])
    }

    static func content(_ bytes: Data, transfer: UInt32) -> Data {
        var body = Data()
        body.append(bigEndian: UInt32(bytes.count))
        return message(.content, transfer: transfer, body: body + bytes)
    }

    static func end(transfer: UInt32) -> Data { message(.end, transfer: transfer, body: Data(count: 4)) }

    private static func request(_ command: Command, flags: UInt32, path: String, transfer: UInt32) -> Data {
        let path = Data(path.utf8)
        var body = Data()
        body.append(bigEndian: flags)
        body.append(bigEndian: UInt32(0))
        body.append(bigEndian: UInt16(path.count))
        return message(command, transfer: transfer, body: body + path + [0])
    }

    private static func message(_ command: Command, transfer: UInt32, body: Data) -> Data {
        var data = Data([AppleMessage.fileCopy, 0])
        data.append(bigEndian: UInt32(headerSize + body.count))
        data.append(bigEndian: version)
        data.append(bigEndian: command.rawValue)
        data.append(bigEndian: transfer)
        return data + body
    }

    /// 48 bits of seconds and 16 bits of fraction.
    private static func catalogDate(_ date: Date) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970 + secondsFrom1904To1970)) << 16
    }
}
