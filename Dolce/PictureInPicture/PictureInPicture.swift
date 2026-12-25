import AVKit
import SwiftUI

/// Shows the Mac in a small window while the person uses other apps.
@MainActor
@Observable
final class PictureInPicture: NSObject {
    private static let frameInterval: Duration = .milliseconds(66)
    private static let startAttempts = 30

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    private(set) var isActive = false
    var failure: String?
    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored var desktop: () -> (any Desktop)? = { nil }
    @ObservationIgnored var onStop: () -> Void = {}
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var frames: Task<Void, Never>?

    func start() {
        guard !isActive else { return }
        failure = nil
        do { try SoundSession.begin() } catch { return failure = error.localizedDescription }
        isActive = true
        GraphicsAccess.beginSmallPicture()
        layer.videoGravity = .resizeAspect
        let controller = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
        controller.delegate = self
        controller.requiresLinearPlayback = true
        self.controller = controller
        frames = Task { [weak self] in
            var shown = -1.0
            var attempts = 0
            while !Task.isCancelled {
                guard let self else { return }
                if let desktop = desktop(), desktop.arrival != shown {
                    shown = desktop.arrival
                    if let picture = await Self.picture(of: desktop), !Task.isCancelled { show(picture) }
                }
                if !controller.isPictureInPictureActive, attempts <= Self.startAttempts {
                    attempts += 1
                    if controller.isPictureInPicturePossible {
                        attempts = .max
                        controller.startPictureInPicture()
                    } else if attempts > Self.startAttempts {
                        return fail()
                    }
                }
                try? await Task.sleep(for: Self.frameInterval)
            }
        }
    }

    func stop() {
        guard isActive else { return }
        if let controller, controller.isPictureInPictureActive { controller.stopPictureInPicture() } else { end() }
    }

    private struct Picture: @unchecked Sendable { let buffer: CVPixelBuffer }

    @concurrent
    private static func picture(of desktop: any Desktop) async -> Picture? { desktop.smallPicture().map(Picture.init) }

    private func show(_ picture: Picture) {
        var format: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: picture.buffer, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: picture.buffer, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample
        )
        guard let sample else { return }
        sample.sampleAttachments[0][.displayImmediately] = true
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(sample)
    }

    private func fail() {
        failure = String(localized: "iOS did not open the small window. Close other small windows and try again.")
        end()
    }

    private func end() {
        guard isActive else { return }
        isActive = false
        frames?.cancel()
        frames = nil
        controller = nil
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        GraphicsAccess.endSmallPicture()
        SoundSession.end()
        onStop()
    }
}

extension PictureInPicture: @MainActor AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { end() }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) {
        fail()
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

/// The picture is live. Thus, a person can only stop it.
extension PictureInPicture: @MainActor AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
        if !playing { stop() }
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(
        _ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

/// iOS opens the small window only from a layer that is on the screen. The Mac picture covers this layer.
struct PictureInPictureSource: UIViewRepresentable {
    final class View: UIView {
        let picture: AVSampleBufferDisplayLayer

        init(_ picture: AVSampleBufferDisplayLayer) {
            self.picture = picture
            super.init(frame: .zero)
            layer.addSublayer(picture)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Storyboards are not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            picture.frame = bounds
        }
    }

    let picture: PictureInPicture

    func makeUIView(context: Context) -> View { View(picture.layer) }
    func updateUIView(_ view: View, context: Context) {}
}
