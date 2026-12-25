import UIKit

/// The external screen shows the picture of the newest session. Without a session, iOS mirrors this device.
@MainActor
final class ExternalDisplay {
    static let shared = ExternalDisplay()

    private struct Source { weak var display: RemoteDisplayView? }

    private(set) var view: ExternalDisplayView?
    private var sources: [Source] = []
    private var current: RemoteDisplayView? { sources.last { $0.display != nil }?.display }

    func connect(_ view: ExternalDisplayView) {
        self.view = view
        changed()
    }

    func disconnect() {
        view = nil
        changed()
    }

    func add(_ display: RemoteDisplayView) {
        sources.append(Source(display: display))
        changed()
    }

    func remove(_ display: RemoteDisplayView) {
        sources.removeAll { $0.display == nil || $0.display === display }
        changed()
    }

    func view(for display: RemoteDisplayView) -> ExternalDisplayView? { current === display ? view : nil }

    func changed() {
        view?.session = current?.session
        view?.window?.isHidden = current == nil
        for source in sources { source.display?.setNeedsLayout() }
    }
}

final class ExternalDisplayView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private static let idleFramesBeforePause = 30

    weak var session: RemoteSession? {
        didSet {
            guard session !== oldValue else { return }
            desktopChanged()
            cursorChanged()
        }
    }
    private let renderer = DesktopRenderer()
    private var viewport = Viewport()
    private var displayLink: CADisplayLink?
    private var needsRender = true
    private var idleFrames = 0
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// The size of the screen in pixels.
    private(set) var pixels = CGSize.zero
    var scale: CGFloat { viewport.scale }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        metalLayer.device = Graphics.shared.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Storyboards are not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = window?.windowScene?.screen.displayLink(withTarget: self, selector: #selector(renderIfNeeded))
        displayLink?.add(to: .main, forMode: .common)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let density = traitCollection.displayScale
        contentScaleFactor = density
        let size = CGSize(width: (bounds.width * density).rounded(), height: (bounds.height * density).rounded())
        guard size.width > 0, size.height > 0 else { return }
        metalLayer.drawableSize = size
        viewport.area = CGRect(origin: .zero, size: size)
        setNeedsRender()
        guard size != pixels else { return }
        pixels = size
        ExternalDisplay.shared.changed()
    }

    func desktopChanged() {
        guard let desktop = session?.desktop else { return }
        viewport.desktop = CGSize(width: desktop.width, height: desktop.height)
        viewport.reset()
        setNeedsRender()
    }

    func cursorChanged() {
        if let shape = session?.cursorShape { renderer.setCursor(shape) }
        setNeedsRender()
    }

    func setNeedsRender() {
        needsRender = true
        idleFrames = 0
        displayLink?.isPaused = false
    }

    @objc private func renderIfNeeded() {
        if needsRender, let session, let desktop = session.desktop {
            needsRender = !renderer.draw(desktop, viewport: viewport, pointer: session.pointer, on: metalLayer)
        } else {
            idleFrames += 1
            if idleFrames > Self.idleFramesBeforePause { displayLink?.isPaused = true }
        }
    }
}

final class ExternalSceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        let view = ExternalDisplayView(frame: window.bounds)
        controller.view = view
        window.rootViewController = controller
        self.window = window
        window.isHidden = false
        ExternalDisplay.shared.connect(view)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        ExternalDisplay.shared.disconnect()
    }
}
