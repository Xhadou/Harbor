import AppKit
import SwiftUI

enum AnimeIcon {
    static let symbolName = "harbor.anime"

    static let image: NSImage? = {
        guard let path = Path(animePath) else { return nil }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / 24, y: rect.height / 24)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(1.7)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(path.cgPath)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
