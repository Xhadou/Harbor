// Writes AppIcon.icns, for the places that know one icon only (the menu bar, Finder on a disk image):
//   swift macos/icon/build-icns.swift
// The white cat, with the small sizes drawn for themselves (docs/identity/v2/icon). The Dock takes AppIcon.icon.
import AppKit

let here = URL(filePath: #filePath).deletingLastPathComponent()
let art = here.appending(path: "../../docs/identity/v2/icon").standardized
let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ pixels: Int) throws -> Data {
    let name = pixels <= 16 ? "white-16" : pixels <= 32 ? "white-32" : "white"
    guard let picture = NSImage(contentsOf: art.appending(path: name + ".svg")),
          let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
              .retagging(with: .sRGB) else { throw CocoaError(.fileReadCorruptFile) }
    let side = Double(pixels)
    // The system's grid: 824 of 1024, and hardly any margin where every pixel counts.
    let margin = pixels <= 32 ? (side / 16).rounded() : side * 100 / 1024
    let box = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: margin, dy: margin)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
    NSGraphicsContext.current?.imageInterpolation = .high
    NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225).addClip()
    picture.draw(in: box)
    NSGraphicsContext.restoreGraphicsState()
    return map.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", here.appending(path: "AppIcon.icns").path]
try pack.run()
pack.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(pack.terminationStatus)
