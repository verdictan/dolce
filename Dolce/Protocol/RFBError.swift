import Foundation

enum RFBError: LocalizedError {
    case unreachable(String)
    case screenSharingOff
    case remoteLoginOff
    case remoteLoginNotFound
    case remoteLoginRefused
    case identityChanged
    case timedOut
    case noAnswer
    case disconnected
    case networkLost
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

    var isHighPerformanceUnavailable: Bool {
        switch self {
        case .highPerformanceUnsupported, .videoRefused, .noVideo, .videoUndecodable: true
        default: false
        }
    }

    /// The Mac probably still runs the session, but its data does not arrive.
    var isInterruption: Bool {
        switch self {
        case .networkLost, .noVideo: true
        default: false
        }
    }

    /// A Mac in sleep needs some time to wake.
    var isSilence: Bool {
        switch self {
        case .unreachable, .timedOut, .remoteLoginNotFound: true
        default: false
        }
    }

    var isNetworkFailure: Bool {
        switch self {
        case .unreachable, .screenSharingOff, .remoteLoginOff, .remoteLoginNotFound, .timedOut, .noAnswer, .disconnected, .networkLost: true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .unreachable(let reason): String(localized: "Cannot connect to the Mac. \(reason)")
        case .screenSharingOff: String(localized: "Cannot connect to the Mac. Turn on Screen Sharing in System Settings > General > Sharing.")
        case .remoteLoginOff: String(localized: "Cannot connect through SSH. On the Mac, open System Settings > General > Sharing. Then turn on Remote Login.")
        case .remoteLoginNotFound: String(localized: "Dolce cannot find Remote Login on the Mac. Make sure that the Mac is on, and that Remote Login is on in System Settings > General > Sharing.")
        case .remoteLoginRefused: String(localized: "Remote Login did not accept the login. Type the account name, not the full name. On the Mac, make sure that Remote Login allows access for this user.")
        case .identityChanged: String(localized: "The SSH key of the Mac is not the same as before. This is normal after a new installation of macOS. If you did not change the Mac, do not connect.")
        case .timedOut: String(localized: "The Mac did not answer. Make sure that the Mac is on, is not in sleep, and is on the same network.")
        case .noAnswer: String(localized: "The Mac accepted the connection, but it does not answer. On the Mac, open System Settings > General > Sharing. Then turn Screen Sharing off and on again.")
        case .disconnected: String(localized: "The Mac stopped the connection.")
        case .networkLost: String(localized: "This device lost its network connection.")
        case .notScreenSharing: String(localized: "The device at this address does not have Screen Sharing.")
        case .refused(let reason): String(localized: "The Mac refused the connection. \(reason)")
        case .unsupportedLogin(let types): String(localized: "Dolce cannot use the login methods of this Mac (\(types.map(String.init).formatted(.list(type: .and)))).")
        case .usernameRequired: String(localized: "Type the user name of an account on the Mac.")
        case .loginFailed(let reason): String(localized: "The Mac did not accept the login. Make sure that the user name and the password are correct. \(reason)")
        case .corruptData(let detail): String(localized: "The Mac sent data that Dolce cannot read (\(detail)).")
        case .desktopTooLarge: String(localized: "The Mac desktop is too large for this device.")
        case .highPerformanceUnsupported: String(localized: "This Mac does not have High Performance mode.")
        case .highPerformanceInUse: String(localized: "A different device uses High Performance mode with this Mac.")
        case .videoRefused(let type, let code): String(localized: "The Mac could not start the video (\(String(type)), \(String(code))).")
        case .noVideo: String(localized: "The video from the Mac does not arrive. Make sure that a firewall or a VPN does not block UDP ports 5900 and 5901. You can also edit the Mac and select Standard.")
        case .videoUndecodable(let status): String(localized: "This device cannot decode the video from the Mac (\(String(status))).")
        }
    }
}
