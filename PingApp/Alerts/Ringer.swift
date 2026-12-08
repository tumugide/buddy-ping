import AVFoundation
import Foundation

@MainActor
protocol Ringing: AnyObject {
    var isRinging: Bool { get }
    func start(sound: String)
    func stop()
}

/// Plays a system sound on a ring-like cadence until stopped.
@MainActor
final class Ringer: Ringing {
    static let soundsDirectory = URL(fileURLWithPath: "/System/Library/Sounds")
    static let defaultSound = "Glass"

    /// Stops the sound (but not the alert) if nobody answers, so an unattended Mac
    /// doesn't ring all night.
    static let maxRingDuration: TimeInterval = 10 * 60
    static let interval: TimeInterval = 1.6

    static var availableSounds: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: soundsDirectory, includingPropertiesForKeys: nil)) ?? []
        let names = files
            .filter { ["aiff", "aif", "caf", "wav"].contains($0.pathExtension.lowercased()) }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
        return names.isEmpty ? [defaultSound] : names
    }

    private(set) var isRinging = false
    private var player: AVAudioPlayer?
    private var previewPlayer: AVAudioPlayer?
    private var timer: Timer?
    private var startedAt: Date?

    func start(sound: String) {
        guard !isRinging else { return }
        isRinging = true
        startedAt = .now
        player = Self.makePlayer(sound)
        ring()
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        startedAt = nil
        isRinging = false
    }

    func preview(sound: String) {
        previewPlayer = Self.makePlayer(sound)
        previewPlayer?.play()
    }

    private func tick() {
        if let startedAt, Date.now.timeIntervalSince(startedAt) > Self.maxRingDuration {
            timer?.invalidate()
            timer = nil
            player?.stop()
            return
        }
        ring()
    }

    private func ring() {
        player?.currentTime = 0
        player?.play()
    }

    private static func makePlayer(_ sound: String) -> AVAudioPlayer? {
        let candidates = ["aiff", "aif", "caf", "wav"].map {
            soundsDirectory.appendingPathComponent(sound).appendingPathExtension($0)
        } + [soundsDirectory.appendingPathComponent(defaultSound).appendingPathExtension("aiff")]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                return player
            }
        }
        return nil
    }
}
