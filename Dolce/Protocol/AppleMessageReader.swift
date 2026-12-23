import Foundation

/// Reads the messages that the two client types have in common. Read the message type byte before you call it.
struct AppleMessageReader {
    let reader: any ByteReader
    let send: (Data) -> Void
    let onEvent: (RFBEvent) -> Void
    private let fileReceiver = FileReceiver()

    init(reader: any ByteReader, send: @escaping (Data) -> Void, onEvent: @escaping (RFBEvent) -> Void) {
        self.reader = reader
        self.send = send
        self.onEvent = onEvent
    }

    func readStatus() throws {
        _ = try reader.readUInt8()
        let body = try reader.readBytes(Int(try reader.readUInt16()))
        guard body.count >= 4 else { return }
        if body.bigEndian(at: 2, as: UInt16.self) == AppleMessage.pasteboardChangedStatus {
            send(AppleMessage.fetchPasteboard)
        }
    }

    func readPasteboard() throws {
        try reader.skip(7)
        let size = Int(try reader.readUInt32())
        let compressedSize = Int(try reader.readUInt32())
        guard size <= PasteboardArchive.maximumSize, compressedSize <= PasteboardArchive.maximumSize else {
            throw RFBError.corruptData("clipboard size \(size)")
        }
        let archive = try Inflater.inflate(try reader.read(compressedSize), size: size)
        let clipboard = PasteboardArchive.decode(archive)
        if !clipboard.isEmpty { onEvent(.clipboard(clipboard)) }
    }

    func readFileCopy() throws {
        try reader.skip(1)
        let size = Int(try reader.readUInt32())
        guard size <= FileCopy.maximumMessageSize else { throw RFBError.corruptData("file message size \(size)") }
        if let (transfer, update) = fileReceiver.handle(try reader.read(size)) { onEvent(.fileTransfer(transfer, update)) }
    }

    func skipDrag() throws {
        try reader.skip(11)
        let size = Int(try reader.readUInt32())
        guard size <= PasteboardArchive.maximumSize else { throw RFBError.corruptData("drag size \(size)") }
        try reader.skip(size)
    }
}
