// Renders the app and menu bar icons from the SVGs in assets/. Run from the repo root
// after changing a logo:  swift scripts/make-icons.swift
import AppKit

func render(_ svg: String, pixels: Int, to path: String) throws {
    guard let image = NSImage(contentsOfFile: svg),
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileReadCorruptFile) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func write(_ json: [String: Any], to path: String) throws {
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        .write(to: URL(fileURLWithPath: path))
}

let catalog = "PingApp/Resources/Assets.xcassets"
let info: [String: Any] = ["author": "xcode", "version": 1]
try write(["info": info], to: "\(catalog)/Contents.json")

var appImages: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-\(size)@\(scale)x.png"
        try render("assets/logo.svg", pixels: size * scale, to: "\(catalog)/AppIcon.appiconset/\(name)")
        appImages.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
try write(["images": appImages, "info": info], to: "\(catalog)/AppIcon.appiconset/Contents.json")

var barImages: [[String: String]] = []
for scale in [1, 2] {
    let name = "menubar@\(scale)x.png"
    try render("assets/menubar.svg", pixels: 18 * scale, to: "\(catalog)/MenuBarIcon.imageset/\(name)")
    barImages.append(["idiom": "mac", "scale": "\(scale)x", "filename": name])
}
try write(
    ["images": barImages, "info": info, "properties": ["template-rendering-intent": "template"]],
    to: "\(catalog)/MenuBarIcon.imageset/Contents.json")

try render("assets/logo.svg", pixels: 512, to: "docs/icon.png")
