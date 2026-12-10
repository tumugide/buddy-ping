import AppKit
import SwiftUI

/// An animated GIF scaled to fit the given box. SwiftUI's `Image` only draws the first
/// frame, so this wraps `NSImageView`. Holds still when Reduce Motion is on.
struct GIFView: View {
    let data: Data
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = fittedSize
        AnimatedImage(data: data, animates: !reduceMotion)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var fittedSize: CGSize {
        guard let pixels = GIF.pixelSize(of: data) else {
            return CGSize(width: maxWidth, height: maxHeight)
        }
        let scale = min(maxWidth / pixels.width, maxHeight / pixels.height)
        return CGSize(width: pixels.width * scale, height: pixels.height * scale)
    }
}

private struct AnimatedImage: NSViewRepresentable {
    let data: Data
    let animates: Bool

    /// Lets clicks and drags fall through to the SwiftUI button or card underneath.
    private final class PassthroughImageView: NSImageView {
        var data: Data?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSImageView {
        let view = PassthroughImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        guard let view = view as? PassthroughImageView else { return }
        // Reassigning the same image would restart the animation.
        if view.data != data {
            view.data = data
            view.image = NSImage(data: data)
        }
        view.animates = animates
    }

    /// Take the size SwiftUI offers, not the image's own pixel size.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
