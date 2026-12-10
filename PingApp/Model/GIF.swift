import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Limits for GIFs, applied both when adding one and to whatever arrives from the network.
enum GIF {
    static let maxBytes = 5 * 1024 * 1024
    static let maxDimension = 2048
    static let maxFrames = 600

    enum Problem: LocalizedError, Equatable {
        case notAGIF, tooBig, tooLarge

        var errorDescription: String? {
            switch self {
            case .notAGIF: "That isn't a GIF."
            case .tooBig: "GIFs can be up to \(GIF.maxBytes / 1024 / 1024) MB."
            case .tooLarge: "That GIF has too many pixels or frames."
            }
        }
    }

    /// `nil` when the data is a GIF that is safe to show.
    static func problem(with data: Data) -> Problem? {
        guard data.count <= maxBytes else { return .tooBig }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(source) as String? == UTType.gif.identifier,
            let size = pixelSize(of: source)
        else { return .notAGIF }
        guard max(size.width, size.height) <= CGFloat(maxDimension),
            CGImageSourceGetCount(source) <= maxFrames
        else { return .tooLarge }
        return nil
    }

    static func pixelSize(of data: Data) -> CGSize? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(pixelSize(of:))
    }

    private static func pixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { return nil }
        return CGSize(width: width, height: height)
    }
}
