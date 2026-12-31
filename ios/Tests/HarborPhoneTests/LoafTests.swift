import HarborKit
import SwiftUI
import Testing
import UIKit
@testable import HarborPhone

/// The cat and the page it is on while a film is on its way.
@MainActor
struct LoafTests {
    /// The keys of everything that moves in a view.
    private func moves(_ v: UIView) -> Set<String> {
        func all(_ l: CALayer) -> [String] { (l.animationKeys() ?? []) + (l.sublayers ?? []).flatMap(all) }
        return Set(all(v.layer))
    }

    private func window(_ v: UIView) -> UIWindow {
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        w.isHidden = false
        v.frame = CGRect(x: 0, y: 0, width: 250, height: 110)
        w.addSubview(v)
        v.layoutIfNeeded()
        return w
    }

    @Test func theCatMovesOnlyWhileItIsSeen() async {
        await LoafClock.prepare()
        let cat = LoafCat.Place(coat: .silver)
        cat.actor.update(coat: .silver, act: .loafing)
        #expect(moves(cat).isEmpty)
        let w = window(cat)
        #expect(moves(cat).contains("transform"))
        cat.removeFromSuperview()
        #expect(moves(cat).isEmpty || cat.window == nil)
        w.addSubview(cat)
        #expect(moves(cat).contains("transform"))
        cat.actor.update(coat: .silver, act: .still)
        #expect(moves(cat).isEmpty)
    }

    /// The phone drops every movement when the app is left; without this the cat would lie there frozen.
    @Test func itMovesAgainWhenTheAppIsBack() async {
        await LoafClock.prepare()
        let cat = LoafCat.Place(coat: .silver), w = window(cat)
        cat.actor.update(coat: .silver, act: .loafing)
        func drop(_ l: CALayer) { l.removeAllAnimations(); l.sublayers?.forEach(drop) }
        drop(cat.layer)
        #expect(moves(cat).isEmpty)
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        #expect(moves(cat).contains("transform"))
        _ = w
    }

    @Test func aHalfLeavesOnceAndComesBack() {
        let half = LoafHalf<EmptyView>.Host(rootView: AnyView(Color.red)), w = window(half.view)
        half.set(CACurrentMediaTime(), 200)
        let ways = (half.view.layer.animation(forKey: "away") as? CAKeyframeAnimation)?.values?.compactMap { ($0 as? NSNumber)?.doubleValue }
        #expect(ways?.first == 0)
        #expect(ways?.last == 200)
        half.set(nil, 200)
        #expect(half.view.layer.animation(forKey: "away") == nil)
        _ = w
    }

    @Test func aFarPictureIsSmallAndKeepsItsColour() throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 960, height: 540)).image { UIColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1).setFill(); $0.fill(CGRect(x: 0, y: 0, width: 960, height: 540)) }
        let far = try #require(FarPicture.make(big.cgImage!))
        #expect(far.width < 490 && abs(Double(far.width) / Double(far.height) - 16 / 9) < 0.05)
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(far, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(px[0] > 180 && px[2] < 90)
    }
}
