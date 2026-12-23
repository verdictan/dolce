import Foundation

enum RFBError: LocalizedError {
    case unreachable(String)
    case timedOut
    case disconnected
    case notScreenSharing
    case refused(String)
    case unsupportedLogin([UInt8])
    case usernameRequired
    case loginFailed(String)
    case corruptData(String)
    case desktopTooLarge
    case highPerformanceUnsupported
    case highPerformanceInUse
    case videoRefused(UInt32, UInt32)
    case noVideo
    case videoUndecodable(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unreachable(let reason): "Cannot connect to the Mac. \(reason)"
        case .timedOut: "The Mac did not answer. Make sure that the Mac is on, is not in sleep, and is on the same network."
        case .disconnected: "The Mac stopped the connection."
        case .notScreenSharing: "The device at this address does not have Screen Sharing."
        case .refused(let reason): "The Mac refused the connection. \(reason)"
        case .unsupportedLogin(let types): "Dolce cannot use the login methods of this Mac (\(types.map(String.init).joined(separator: ", ")))."
        case .usernameRequired: "Type the user name of an account on the Mac."
        case .loginFailed(let reason): "The Mac did not accept the login. Make sure that the user name and the password are correct. \(reason)"
        case .corruptData(let detail): "The Mac sent data that Dolce cannot read (\(detail))."
        case .desktopTooLarge: "The Mac desktop is too large for this device."
        case .highPerformanceUnsupported: "This Mac does not have High Performance mode. Edit the Mac and select Standard mode."
        case .highPerformanceInUse: "A different device uses High Performance mode with this Mac."
        case .videoRefused(let type, let code): "The Mac could not start the video (\(type), \(code))."
        case .noVideo: "The video from the Mac does not arrive. Make sure that a firewall or a VPN does not block UDP ports 5900 and 5901."
        case .videoUndecodable(let status): "This device cannot decode the video from the Mac (\(status))."
        }
    }
}
