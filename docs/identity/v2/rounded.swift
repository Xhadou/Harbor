// swift rounded.swift <square.png> <size> <out.png>: the icon with round corners, for launchers that show it as it is.
import AppKit
let a = CommandLine.arguments, n = Int(a[2])!, s = CGFloat(n)
let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.interpolationQuality = .high
c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: s, height: s), cornerWidth: s * 0.224, cornerHeight: s * 0.224, transform: nil))
c.clip()
c.draw(NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!, in: CGRect(x: 0, y: 0, width: s, height: s))
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[3]))
