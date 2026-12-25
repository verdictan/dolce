import Foundation

struct Handshake {
    enum Dialect: String {
        case standard = "RFB 003.008\n"
        case apple = "RFB 003.889\n"
    }

    struct Server {
        var width: Int
        var height: Int
        var name: [UInt8]
    }

    private static let maximumNameLength = 1 << 16

    let stream: ByteStream
    let credentials: Credentials
    let dialect: Dialect

    /// Gives the session key from the Apple login. A login with a VNC password has no key.
    func logIn(onBanner: (String) -> Void = { _ in }) throws -> [UInt8]? {
        let banner = String(decoding: try stream.read(12), as: UTF8.self)
        onBanner(banner)
        guard banner.hasPrefix("RFB 003.") else { throw RFBError.notScreenSharing }
        if dialect == .apple, banner != dialect.rawValue { throw RFBError.highPerformanceUnsupported }
        stream.send(Data(dialect.rawValue.utf8))

        let count = Int(try stream.readUInt8())
        guard count > 0 else { throw RFBError.refused(try readText()) }
        let offered = try stream.readBytes(count)
        let method = try Authentication.select(from: offered, credentials: credentials)
        stream.send(Data([method.rawValue]))
        let key = try Authentication.perform(method, credentials: credentials, stream: stream)

        let result: UInt32
        do {
            result = try stream.readUInt32()
        } catch RFBError.disconnected {
            throw RFBError.loginFailed("")
        }
        guard result == 0 else {
            throw RFBError.loginFailed(dialect == .standard ? (try? readText()) ?? "" : "")
        }
        return key
    }

    func openDesktop() throws -> Server {
        let sharedSession: UInt8 = 0x01
        let appleExtensions: UInt8 = 0x80
        stream.send(Data([dialect == .apple ? sharedSession | appleExtensions : sharedSession]))
        let width = Int(try stream.readUInt16())
        let height = Int(try stream.readUInt16())
        try stream.skip(16)
        return Server(width: width, height: height, name: try readCounted())
    }

    private func readText() throws -> String { String(decoding: try readCounted(), as: UTF8.self) }

    private func readCounted() throws -> [UInt8] {
        let length = Int(try stream.readUInt32())
        guard length <= Self.maximumNameLength else { throw RFBError.corruptData("length \(length)") }
        return try stream.readBytes(length)
    }
}
