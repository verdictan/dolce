import Network
import SwiftUI

struct ConnectionDetails: View {
    let session: RemoteSession
    private var measurements: SessionMeasurements { session.measurements }

    var body: some View {
        List {
            Section {
                row("Mode", mode)
                row("Encryption", encryption)
                if let fingerprint = session.usesHighPerformance ? nil : session.identity?.fingerprint { row("SSH key", fingerprint) }
                row("Network", network)
                if let texture = session.desktop?.texture { row("Picture", "\(texture.width) × \(texture.height)") }
                if let seconds = measurements.secondsToFirstPicture {
                    row("Time to first picture", "\(seconds.formatted(.number.precision(.fractionLength(1)))) s")
                }
                row("Frames per second", measurements.framesPerSecond.formatted(.number.precision(.fractionLength(0))))
                if let delay = measurements.pictureDelay {
                    row("Picture delay", "\((delay * 1000).formatted(.number.precision(.fractionLength(1)))) ms")
                }
                if let typical = measurements.typicalKeyDelay, let slowest = measurements.keyDelays.max() {
                    row("Key to picture", milliseconds(typical))
                    row("Slowest key to picture", milliseconds(slowest))
                }
                row("Reconnections", "\(measurements.reconnections)")
            }
            if let video = measurements.video {
                Section("Video") {
                    row("Rate", "\(video.megabitsPerSecond.formatted(.number.precision(.fractionLength(1)))) Mbit/s")
                    row("Rate limit", "\(video.rateLimitInMegabits.formatted(.number.precision(.fractionLength(1)))) Mbit/s")
                    row("Lost packets", "\(video.lossPercent.formatted(.number.precision(.fractionLength(1))))%")
                    row("Added network delay", "\((video.addedDelay * 1000).formatted(.number.precision(.fractionLength(0)))) ms")
                    row("Picture repairs", "\(measurements.pictureRepairs)")
                }
            }
        }
        .monospacedDigit()
        .contentMargins(.top, 8, for: .scrollContent)
        .task {
            while !Task.isCancelled {
                measurements.update(at: session.timing.now())
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func milliseconds(_ seconds: Double) -> String {
        "\((seconds * 1000).formatted(.number.precision(.fractionLength(0)))) ms"
    }

    private var network: LocalizedStringKey {
        switch measurements.interface {
        case .wifi: "Wi-Fi"
        case .cellular: "Mobile data"
        case .wiredEthernet: "Ethernet"
        case .loopback: "This device"
        case .other: "VPN or other"
        default: "Unknown"
        }
    }

    private var mode: LocalizedStringKey { session.usesHighPerformance ? "High Performance" : "Standard" }

    private var encryption: LocalizedStringKey {
        if session.usesHighPerformance { return "All data" }
        return session.isEncrypted ? "All data, through SSH" : "Only the login"
    }

    private func row(_ title: LocalizedStringKey, _ value: LocalizedStringKey) -> some View {
        LabeledContent(title) { Text(value) }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }
}
