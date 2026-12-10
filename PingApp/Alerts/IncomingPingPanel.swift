import AppKit
import SwiftUI

/// Borderless panels can't become key by default, which makes buttons feel unresponsive.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A floating card in the top-right corner that shows incoming pings until clicked.
/// It never activates the app, so it doesn't steal focus from what you're typing.
@MainActor
final class IncomingPingPanelController: PingPresenting {
    private let panel: KeyablePanel
    private var resizeObserver: NSObjectProtocol?

    init(model: AppModel) {
        let hosting = NSHostingController(rootView: IncomingPingView().environment(model))
        hosting.sizingOptions = [.preferredContentSize]

        panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true)
        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false

        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if !panel.isVisible { reposition() }
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    private func reposition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(
            NSPoint(x: frame.maxX - size.width - 16, y: frame.maxY - size.height - 16))
    }
}

struct IncomingPingView: View {
    @Environment(AppModel.self) private var model
    private let maxVisible = 4

    var body: some View {
        VStack(spacing: 12) {
            let visible = Array(model.ringing.suffix(maxVisible).reversed())
            // Only the newest GIFs play, so a burst of them can't push the card off screen.
            let playing = visible.filter { $0.gif != nil || $0.gifURL != nil }.prefix(2).map(\.id)
            ForEach(visible) { ping in
                PingCard(ping: ping, showsGIF: playing.contains(ping.id))
                    .contentShape(Rectangle())
                    .onTapGesture { model.acknowledge(ping) }
                    .help(ping.message == nil ? "Click to dismiss" : "Click to dismiss. The message isn't kept.")
            }
            if model.ringing.count > maxVisible {
                Text("+\(model.ringing.count - maxVisible) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.acknowledgeRinging(shown: Set(visible.map(\.id)))
            } label: {
                Text("Got it 👍")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    // Explicit fill: the panel never becomes the active window, so a
                    // system prominent button would render grey.
                    .background(Color.accentColor, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
        .frame(width: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.primary.opacity(0.08)))
        .padding(1)
    }
}

private struct PingCard: View {
    let ping: Ping
    let showsGIF: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            header
            if let message = ping.message {
                Text(message)
                    .font(.body)
                    .lineLimit(10)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showsGIF, let gif = ping.gif {
                GIFView(data: gif, maxWidth: 288, maxHeight: 160)
            } else if showsGIF, let url = ping.gifURL {
                RemoteGIFView(url: url, width: 288, height: 160)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSummary)
        .accessibilityAddTraits(.isButton)
    }

    private var spokenSummary: String {
        if let message = ping.message { return "\(ping.fromName) says: \(message)" }
        return "\(ping.fromName) pinged you with \(ping.gif == nil && ping.gifURL == nil ? ping.emoji : "a GIF")"
    }

    private var header: some View {
        HStack(spacing: 14) {
            emoji
            VStack(alignment: .leading, spacing: 2) {
                Text(ping.fromName)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(ping.message == nil ? "pinged" : "messaged") you \(ping.receivedAt, style: .relative) ago")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var emoji: some View {
        let text = Text(ping.emoji).font(.system(size: 44))
        if reduceMotion {
            text
        } else {
            text.phaseAnimator([-10.0, 10.0]) { content, angle in
                content.rotationEffect(.degrees(angle), anchor: .bottom)
            } animation: { _ in
                .easeInOut(duration: 0.18)
            }
        }
    }
}
