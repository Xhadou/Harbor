import AppKit
import HarborKit
import SwiftUI

/// How large the whole window is drawn. This Mac's, not a profile's.
@MainActor
@Observable
final class InterfaceScale {
    static let shared = InterfaceScale()
    static let key = "uiScale"
    private(set) var wanted = ScaleRules.clamped(UserDefaults.standard.object(forKey: key) as? Double ?? 1)
    /// The window's own buttons stand by the pages' first line, and move with it.
    @ObservationIgnored var changed: () -> Void = {}

    func set(_ k: Double) {
        wanted = ScaleRules.clamped(k)
        UserDefaults.standard.set(wanted, forKey: Self.key)
    }
}

/// Lays the pages out in the room there is at the scale they are drawn in, and draws them at it.
/// SwiftUI's own scaling, not a scaled view of AppKit's: it takes no notice of that one for clicks.
struct ScaledPages<Pages: View>: View {
    let pages: Pages

    var body: some View {
        GeometryReader { g in
            let k = CGFloat(ScaleRules.fitting(InterfaceScale.shared.wanted, g.size))
            pages
                .coordinateSpace(.pages)
                .frame(width: g.size.width / k, height: g.size.height / k)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .onChange(of: k, initial: true) {
                    guard Chrome.shared.scale != k else { return }
                    Chrome.shared.set(scale: k)
                    InterfaceScale.shared.changed()
                }
        }
        // The far side first in Arabic would put the scaled pages outside the window.
        .environment(\.layoutDirection, .leftToRight)
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// The window as the pages count it, at the scale they are drawn in.
    static var pages: NamedCoordinateSpace { .named("pages") }
}

extension NSWindow {
    /// The room the pages have.
    var pageSize: CGSize? {
        guard let s = contentView?.bounds.size else { return nil }
        let k = Chrome.shared.scale
        return CGSize(width: s.width / k, height: s.height / k)
    }

    /// A point of the window as the pages count them: from their top left, at the scale they are drawn in.
    func onPage(_ p: NSPoint) -> CGPoint {
        guard let c = contentView else { return p }
        let q = c.convert(p, from: nil), k = Chrome.shared.scale
        return CGPoint(x: q.x / k, y: (c.isFlipped ? q.y : c.bounds.height - q.y) / k)
    }

    func onPage(_ r: NSRect) -> CGRect {
        let a = onPage(NSPoint(x: r.minX, y: r.maxY)), b = onPage(NSPoint(x: r.maxX, y: r.minY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}

extension AppModel {
    /// Command and +, - or 0; over a film it says what it is now, as nothing else there shows it.
    public func scaleInterface(_ step: Int?) {
        InterfaceScale.shared.set(step.map { ScaleRules.stepped(InterfaceScale.shared.wanted, by: $0) } ?? 1)
        if playerCovers { extras.party.player?.tools.say("plus.magnifyingglass", tr("Interface scale"), ScaleRules.text(InterfaceScale.shared.wanted)) }
    }
}
