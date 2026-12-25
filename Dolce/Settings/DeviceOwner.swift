import LocalAuthentication

/// Face ID, Touch ID or the passcode of the device.
@MainActor
struct DeviceOwner {
    var canConfirm: @MainActor () -> Bool
    var confirm: @MainActor (_ reason: String) async -> Bool
}

extension DeviceOwner {
    static let system = DeviceOwner(
        canConfirm: { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) },
        confirm: { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: $0)) ?? false }
    )
}
