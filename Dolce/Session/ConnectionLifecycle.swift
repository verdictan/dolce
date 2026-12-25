/// The connection to one Mac: its state, and each change that the state permits.
struct ConnectionLifecycle: Equatable {
    enum Phase: Equatable {
        case connecting
        case connected
        /// The last picture stays on the screen.
        case reconnecting
        case failed(String)

        var isConnecting: Bool { self == .connecting || self == .reconnecting }
        var isFailed: Bool { if case .failed = self { true } else { false } }
        var showsDesktop: Bool { self == .connected || self == .reconnecting }
    }

    /// The reason that the picture is not there yet.
    enum Wait: Equatable {
        case mac
        /// The Mac needs a few seconds to close a previous session.
        case busyMac
        /// After the device wakes, its network needs a few seconds.
        case network
        case standardMode
        case sleepingMac
    }

    /// What the session does after its connection ends.
    enum Recovery: Equatable { case close, reconnect, retryLater, connect, fail }

    private static let maximumBusyRetries = 8
    private static let maximumReconnectRetries = 5
    private static let maximumWakeRetries = 2

    private(set) var phase = Phase.connecting
    private(set) var wait = Wait.mac
    private(set) var usesHighPerformance: Bool
    private(set) var isSuspended = false
    /// The connection can be lost while the app is in the background, and iOS does not always tell.
    private(set) var isWaitingForPicture = false
    private var busyRetries = 0
    private var reconnectRetries = 0
    private var wakeRetries = 0
    /// If Dolce was never connected, the address can be incorrect.
    private var isKnownMac: Bool

    init(usesHighPerformance: Bool, isKnownMac: Bool = false) {
        self.usesHighPerformance = usesHighPerformance
        self.isKnownMac = isKnownMac
    }

    var isSilent: Bool { isWaitingForPicture && !isSuspended }

    mutating func open() {
        if phase != .reconnecting { phase = .connecting }
    }

    mutating func close() { isWaitingForPicture = false }

    /// The result is false if the app was already in the background.
    mutating func suspend() -> Bool {
        guard !isSuspended else { return false }
        isSuspended = true
        return true
    }

    /// The result is false if the app was not in the background.
    mutating func resume() -> Bool {
        guard isSuspended else { return false }
        isSuspended = false
        reconnectRetries = 0
        return true
    }

    mutating func reconnect() {
        if phase == .connected { phase = .reconnecting }
    }

    mutating func waitForPicture() { isWaitingForPicture = true }

    mutating func pictureArrived() {
        phase = .connected
        wait = .mac
        busyRetries = 0
        reconnectRetries = 0
        wakeRetries = 0
        isKnownMac = true
    }

    mutating func frameArrived() { isWaitingForPicture = false }

    mutating func end(with error: any Error) -> Recovery {
        let failure = error as? RFBError
        if isSuspended { return .close }
        if let failure, failure.isInterruption, phase == .connected {
            wait = .network
            return .reconnect
        }
        if let failure, isWaitingForPicture, failure.isNetworkFailure { return .reconnect }
        if case RFBError.highPerformanceInUse = error, busyRetries < Self.maximumBusyRetries {
            busyRetries += 1
            wait = .busyMac
            return .retryLater
        }
        if let failure, phase == .reconnecting, failure.isNetworkFailure, reconnectRetries < Self.maximumReconnectRetries {
            reconnectRetries += 1
            wait = .network
            return .retryLater
        }
        if let failure, phase == .connecting, isKnownMac, failure.isSilence, wakeRetries < Self.maximumWakeRetries {
            wakeRetries += 1
            wait = .sleepingMac
            return .retryLater
        }
        if let failure, phase.isConnecting, usesHighPerformance, failure.isHighPerformanceUnavailable {
            busyRetries = 0
            usesHighPerformance = false
            wait = .standardMode
            return .connect
        }
        busyRetries = 0
        wakeRetries = 0
        wait = .mac
        phase = .failed(error.localizedDescription)
        return .fail
    }
}
