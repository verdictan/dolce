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

    var errorDescription: String? {
        switch self {
        case .unreachable(let reason): "Cannot reach the Mac. \(reason)"
        case .timedOut: "The Mac did not answer. Check that it is awake and on the same network."
        case .disconnected: "The Mac closed the connection."
        case .notScreenSharing: "The device at this address is not a Screen Sharing server."
        case .refused(let reason): "The Mac refused the connection. \(reason)"
        case .unsupportedLogin(let types): "The Mac offers no login method that Dolce supports (offered: \(types.map(String.init).joined(separator: ", ")))."
        case .usernameRequired: "Enter the user name of an account on the Mac."
        case .loginFailed(let reason): "Login failed. Check the user name and password. \(reason)"
        case .corruptData(let detail): "The Mac sent data that Dolce cannot read (\(detail))."
        case .desktopTooLarge: "The Mac desktop is too large for this device."
        }
    }
}
