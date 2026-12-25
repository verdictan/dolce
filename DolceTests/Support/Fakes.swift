import Network
import UIKit
import XCTest
import Synchronization
@testable import Dolce

final class FakeClient: RemoteClient, @unchecked Sendable {
    let request: ClientRequest
    private(set) var starts = 0
    private(set) var stops = 0
    private let sent = Mutex<[Data]>([])
    var messages: [Data] { sent.withLock { $0 } }
    private(set) var displays: [VirtualDisplay] = []
    private(set) var displayRequests = 0
    private(set) var selectedDisplays: [MacDisplay.ID?] = []

    init(_ request: ClientRequest) { self.request = request }

    func start() { starts += 1 }
    func stop() { stops += 1 }
    func send(_ message: Data) { sent.withLock { $0.append(message) } }
    func deliver(_ message: Data) async { send(message) }
    func setPictureScale(_ scale: Double) {}
    func setDisplay(_ display: VirtualDisplay) { displays.append(display) }
    func requestDisplays() { displayRequests += 1 }
    func selectDisplay(_ id: MacDisplay.ID?) { selectedDisplays.append(id) }
    func sendPointer(x: Int, y: Int, buttons: PointerButtons) { send(ClientMessage.pointer(x: x, y: y, buttons: buttons)) }

    var interface: NWInterface.InterfaceType? { nil }

    func take() -> [Data] {
        sent.withLock { messages in
            defer { messages = [] }
            return messages
        }
    }
}

final class FakeServiceBrowser: ServiceBrowser {
    var stateUpdateHandler: (@Sendable (NWBrowser.State) -> Void)?
    var browseResultsChangedHandler: (@Sendable (Set<NWBrowser.Result>, Set<NWBrowser.Result.Change>) -> Void)?
    private(set) var (starts, cancels) = (0, 0)

    func start(queue: DispatchQueue) { starts += 1 }
    func cancel() { cancels += 1 }
}

/// A test sends the words itself.
actor FakeListener: SpeechListener {
    private let (words, input) = AsyncThrowingStream.makeStream(of: SpokenText.self)
    private(set) var isFinished = false

    func listen(onReady: @escaping @Sendable () async -> Void, onText: @escaping @Sendable (SpokenText) async -> Void) async throws {
        await onReady()
        for try await word in words { await onText(word) }
    }

    func finish() {
        isFinished = true
        input.finish()
    }

    nonisolated func hear(_ text: String, isFinal: Bool) { input.yield(SpokenText(text: text, isFinal: isFinal)) }
    nonisolated func fail(_ error: any Error) { input.finish(throwing: error) }
}

/// A session with a manual clock, its own storage and clients that send nothing.
@MainActor
final class SessionFixture {
    let timing = ManualTiming()
    let storage = Storage()
    let pasteboard = UIPasteboard.withUniqueName()
    let session: RemoteSession
    let listener = FakeListener()
    let inbox: SharedInbox
    private let clientBox: Box

    private final class Box {
        var clients: [FakeClient] = []
        var hasHardwareKeyboard = true
    }

    /// Without a hardware keyboard, the Dolce keyboard opens at the start.
    var hasHardwareKeyboard: Bool {
        get { clientBox.hasHardwareKeyboard }
        set { clientBox.hasHardwareKeyboard = newValue }
    }

    var allClients: [FakeClient] { clientBox.clients }
    var client: FakeClient { clientBox.clients.last! }

    init(usesHighPerformance: Bool = false, hasHardwareKeyboard: Bool = true) {
        let box = Box()
        box.hasHardwareKeyboard = hasHardwareKeyboard
        clientBox = box
        inbox = SharedInbox(directory: storage.directory.appending(path: "Shared", directoryHint: .isDirectory))
        let mac = SavedMac(
            id: UUID(), name: "Studio", address: .host("127.0.0.1", port: 5900), username: "ada",
            usesHighPerformance: usesHighPerformance
        )
        session = RemoteSession(
            mac: mac, password: "secret", pictures: storage.pictures, defaults: storage.defaults, pasteboard: pasteboard,
            timing: timing.timing,
            makeClient: { request in
                let client = FakeClient(request)
                box.clients.append(client)
                return client
            },
            hasHardwareKeyboard: { box.hasHardwareKeyboard }, inbox: inbox, makeListener: { [listener] in listener }
        )
    }

    func close() {
        session.disconnect()
        timing.wake()
        UIPasteboard.remove(withName: pasteboard.name)
        storage.delete()
    }

    func post(_ events: RFBEvent...) {
        events.forEach(client.request.onEvent)
        client.request.onEvent(.clipboard(Clipboard(text: marker)))
        waitUntil { pasteboard.string == marker }
        pasteboard.items = []
    }

    private let marker = "all events are handled"

    func connect(width: Int = 100, height: Int = 60) throws {
        post(.connected(name: "Studio", try FrameStore(width: width, height: height)))
        _ = client.take()
    }
}

final class FakeCloud: CloudStore {
    private(set) var dictionaryRepresentation: [String: Any] = [:]
    func set(_ value: Any?, forKey key: String) { dictionaryRepresentation[key] = value }
    func removeObject(forKey key: String) { dictionaryRepresentation[key] = nil }
    func synchronize() -> Bool { true }
}

/// Settings, passwords and pictures that belong to one test.
@MainActor
final class Storage {
    final class Vault {
        var passwords: [UUID: String] = [:]
        var failure: (any Error)?
        func check() throws { if let failure { throw failure } }
    }

    private let name = "dolce.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let directory: URL
    let pictures: MacPictures
    let vault = Vault()
    let cloud = FakeCloud()

    init() {
        defaults = UserDefaults(suiteName: name)!
        directory = URL.temporaryDirectory.appending(path: name, directoryHint: .isDirectory)
        pictures = MacPictures(directory: directory)
    }

    func delete() {
        defaults.deleteSuite(named: name)
        try? FileManager.default.removeItem(at: directory)
    }

    func makeStore() -> MacStore {
        MacStore(
            defaults: defaults,
            vault: PasswordVault(
                save: { [vault] password, id in
                    try vault.check()
                    vault.passwords[id] = password
                },
                password: { [vault] in vault.passwords[$0] },
                delete: { [vault] id in
                    try vault.check()
                    vault.passwords[id] = nil
                },
                deleteAll: { [vault] in
                    try vault.check()
                    vault.passwords = [:]
                }
            ),
            pictures: pictures, cloud: cloud
        )
    }
}

extension UserDefaults {
    /// The settings service of the simulator fails if too many files stay.
    func deleteSuite(named name: String) {
        removePersistentDomain(forName: name)
        CFPreferencesAppSynchronize(name as CFString)
        try? FileManager.default.removeItem(at: .libraryDirectory.appending(path: "Preferences/\(name).plist"))
    }
}

func makeImage(width: Int = 8, height: Int = 4) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}
