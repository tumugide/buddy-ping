import AppKit
import Intents

enum FocusAvailability: Sendable, Equatable {
    case unknown
    case authorized
    case denied
    case unavailable

    var description: String {
        switch self {
        case .unknown: "Not requested yet"
        case .authorized: "On: follows your Mac's Focus"
        case .denied: "Access denied. Use the Do Not Disturb toggle instead."
        case .unavailable: "Not available in this build. Use the Do Not Disturb toggle instead."
        }
    }
}

@MainActor
protocol FocusMonitoring: AnyObject {
    /// Called with (isFocused, availability) whenever either changes.
    var onUpdate: ((Bool, FocusAvailability) -> Void)? { get set }
    func start()
    func requestAuthorization()
}

/// Reads the system Focus state through `INFocusStatusCenter`.
/// macOS has no change notification for it, so it polls.
@MainActor
final class FocusMonitor: FocusMonitoring {
    var onUpdate: ((Bool, FocusAvailability) -> Void)?

    private(set) var isFocused = false
    private(set) var availability: FocusAvailability = .unknown
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func start() {
        guard timer == nil else { return }
        if INFocusStatusCenter.default.authorizationStatus == .notDetermined {
            requestAuthorization()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        poll(force: true)
    }

    func requestAuthorization() {
        INFocusStatusCenter.default.requestAuthorization { [weak self] _ in
            Task { @MainActor in self?.poll(force: true) }
        }
    }

    private func poll(force: Bool = false) {
        let center = INFocusStatusCenter.default
        let newAvailability: FocusAvailability =
            switch center.authorizationStatus {
            case .authorized: .authorized
            case .denied: .denied
            case .restricted: .unavailable
            case .notDetermined: .unknown
            @unknown default: .unavailable
            }
        let focused = newAvailability == .authorized ? (center.focusStatus.isFocused ?? false) : false
        guard force || focused != isFocused || newAvailability != availability else { return }
        isFocused = focused
        availability = newAvailability
        onUpdate?(focused, newAvailability)
    }
}
