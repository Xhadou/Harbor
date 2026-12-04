// Draws the picture behind the installer window: a dusk sky over pale water, with a wake
// pointing from the app to Applications. scripts/mac-dmg.sh runs it as
//   swift scripts/mac-dmg/background.swift <output folder>
// Finder writes the icon names in black over a background picture, in dark mode too, so
// everything under the names has to stay pale.
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])

// The window is 660x400 pt, but it can be resized and Finder pins the picture to the top left,
// so the sky and water run far enough right and down to fill a full screen.
let W: CGFloat = 1920, H: CGFloat = 1200
let horizon: CGFloat = 214

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
  CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: a)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
  CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}
// A fixed seed keeps the stars and ripples the same on every render.
var seed: UInt64 = 7
func rnd(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
  seed = seed &* 6364136223846793005 &+ 1442695040888963407
  return lo + (hi - lo) * CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
}

func glow(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ hex: UInt32, _ a: CGFloat) {
  c.saveGState()
  c.translateBy(x: x, y: y); c.scaleBy(x: 1, y: ry / rx)
  c.drawRadialGradient(gradient([(0, color(hex, a)), (0.55, color(hex, a * 0.4)), (1, color(hex, 0))]),
    startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rx, options: [])
  c.restoreGState()
}

func draw(_ c: CGContext) {
  // Sky
  c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: W, height: horizon))
  c.drawLinearGradient(gradient([(0, color(0x080C16)), (0.38, color(0x152139)), (0.70, color(0x34507A)),
    (0.90, color(0x8EA8C8)), (1, color(0xE9DFD6))]), start: .zero, end: CGPoint(x: 0, y: horizon), options: [])
  for _ in 0..<210 {
    let x = rnd(0, W), y = rnd(4, 112), r = rnd(0.35, 0.95)
    c.setFillColor(color(0xFFFFFF, rnd(0.18, 0.75) * (1 - y / 140)))
    c.fillEllipse(in: CGRect(x: x, y: y, width: r * 2, height: r * 2))
  }
  // Light behind each icon so the navy app tile stands off the sky.
  glow(c, 165, 178, 120, 104, 0x9DBBE6, 0.42)
  glow(c, 495, 178, 120, 104, 0x9DBBE6, 0.30)
  glow(c, 330, horizon, 300, 46, 0xFFE9D2, 0.85)
  c.restoreGState()

  // Water: pale enough for Finder's black names.
  c.saveGState(); c.clip(to: CGRect(x: 0, y: horizon, width: W, height: H - horizon))
  c.drawLinearGradient(gradient([(0, color(0xF4EEE8)), (0.18, color(0xDCE6F1)), (1, color(0xB4C7DF))]),
    start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: 420), options: [.drawsAfterEndLocation])
  // Ripples widen and spread apart with nearness.
  var y = horizon + 5
  var gap: CGFloat = 5
  while y < H {
    let depth = min(1, (y - horizon) / 206)
    var x = rnd(-40, 20)
    while x < W {
      let len = rnd(14, 46) * (0.5 + depth)
      let underName = abs(y - 262) < 16 && (abs(x + len / 2 - 165) < 80 || abs(x + len / 2 - 495) < 80)
      if !underName {
        let centre = max(0, 1 - abs(x + len / 2 - 330) / 240)
        c.setFillColor(rnd(0, 1) < 0.55 + 0.3 * centre ? color(0xFFFFFF, 0.55 + 0.35 * centre) : color(0x6F8DB5, 0.22))
        // A lens shape tapers to a point at both ends, unlike a dash.
        let long = len * 1.5, thick = 1.1 + 1.5 * depth
        c.move(to: CGPoint(x: x, y: y))
        c.addQuadCurve(to: CGPoint(x: x + long, y: y), control: CGPoint(x: x + long / 2, y: y - thick))
        c.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x + long / 2, y: y + thick))
        c.fillPath()
      }
      x += len * 1.5 + rnd(14, 70)
    }
    y += gap; gap = min(26, gap * 1.13)
  }
  c.restoreGState()

  // Wake from the app to Applications, brightening as it goes.
  let dots = 9
  for i in 0..<dots {
    let t = CGFloat(i) / CGFloat(dots - 1)
    let r = 1.5 + 1.2 * t
    c.setFillColor(color(0xFFFFFF, 0.30 + 0.60 * t))
    c.fillEllipse(in: CGRect(x: 258 + 124 * t - r, y: 185 - r, width: r * 2, height: r * 2))
  }
  c.setStrokeColor(color(0xFFFFFF, 0.95)); c.setLineWidth(3); c.setLineCap(.round); c.setLineJoin(.round)
  c.move(to: CGPoint(x: 394, y: 176)); c.addLine(to: CGPoint(x: 404, y: 185)); c.addLine(to: CGPoint(x: 394, y: 194))
  c.strokePath()
}

for (scale, name) in [(1, "background.png"), (2, "background@2x.png")] {
  let c = CGContext(data: nil, width: Int(W) * scale, height: Int(H) * scale, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  c.translateBy(x: 0, y: H * CGFloat(scale)); c.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
  draw(c)
  let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
  rep.size = NSSize(width: W, height: H)
  try! rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(name))
}
