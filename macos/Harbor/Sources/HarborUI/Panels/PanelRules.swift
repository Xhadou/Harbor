import CoreGraphics
import Foundation

/// Where one of Harbor's own panels stands in its window, and the corner it grows out of. Measured
/// from the window's top left, in Arabic too.
struct PanelPlace: Equatable {
    var frame: CGRect
    /// 0 or 1 each way: left or right, top or bottom.
    var corner: CGPoint

    enum From: Equatable {
        /// Under what was pressed, or over it where there is no room.
        case under(CGRect)
        /// Beside it: a day of the calendar keeps its week in view.
        case beside(CGRect)
        /// In front of the page beside the sidebar, near its foot: the profile's.
        case pane(CGRect)
        /// At the pointer.
        case point(CGPoint)
    }

    static let gap: CGFloat = 6, edge: CGFloat = 8
    /// Less than this above and below, and it stands over what was pressed instead.
    static let least: CGFloat = 150

    /// `kept`: the corner of a panel that is up already. It stays on its side when a menu inside it is longer.
    static func find(_ from: From, size: CGSize, in room: CGSize, rtl: Bool, kept: CGPoint? = nil) -> PanelPlace {
        let w = min(size.width, max(room.width - edge * 2, 0)), whole = max(room.height - edge * 2, 0)
        switch from {
        case .under(let a):
            let below = room.height - a.maxY - gap - edge, above = a.minY - gap - edge
            let up = kept.map { $0.y == 1 } ?? (size.height > below && above > below), space = max(up ? above : below, 0)
            let start = rtl ? a.maxX - w : a.minX, end = rtl ? a.minX : a.maxX - w
            let x = pick(start, end, w, room.width)
            guard space >= min(size.height, least) else {
                let h = min(size.height, whole)
                return PanelPlace(frame: CGRect(x: x, y: fit(a.midY - h / 2, h, room.height), width: w, height: h), corner: CGPoint(x: near(a.midX, x, w), y: a.midY < room.height / 2 ? 0 : 1))
            }
            let h = min(size.height, space, whole)
            return PanelPlace(frame: CGRect(x: x, y: fit(up ? a.minY - gap - h : a.maxY + gap, h, room.height), width: w, height: h), corner: CGPoint(x: near(a.midX, x, w), y: up ? 1 : 0))
        case .beside(let a):
            let h = min(size.height, whole), after = a.maxX + gap, before = a.minX - gap - w
            let x = pick(rtl ? before : after, rtl ? after : before, w, room.width), y = fit(a.minY, h, room.height)
            return PanelPlace(frame: CGRect(x: x, y: y, width: w, height: h), corner: CGPoint(x: near(a.midX, x, w), y: near(a.midY, y, h)))
        case .pane(let a):
            let h = min(size.height, whole), y = fit(a.maxY - 10 - h, h, room.height)
            return PanelPlace(frame: CGRect(x: fit(rtl ? a.minX - 8 - w : a.maxX + 8, w, room.width), y: y, width: w, height: h), corner: CGPoint(x: rtl ? 1 : 0, y: 1))
        case .point(let p):
            let h = min(size.height, whole)
            if let kept {
                return PanelPlace(frame: CGRect(x: fit(kept.x == 0 ? p.x : p.x - w, w, room.width), y: fit(kept.y == 0 ? p.y : p.y - h, h, room.height), width: w, height: h), corner: kept)
            }
            let x = pick(rtl ? p.x - w : p.x, rtl ? p.x : p.x - w, w, room.width)
            let y = fit(p.y + h > room.height - edge && p.y - h >= edge ? p.y - h : p.y, h, room.height)
            return PanelPlace(frame: CGRect(x: x, y: y, width: w, height: h), corner: CGPoint(x: near(p.x, x, w), y: near(p.y, y, h)))
        }
    }

    /// The first of two places that is inside, or the first pushed in.
    private static func pick(_ one: CGFloat, _ other: CGFloat, _ w: CGFloat, _ room: CGFloat) -> CGFloat {
        for x in [one, other] where x >= edge && x + w <= room - edge { return x }
        return fit(one, w, room)
    }

    private static func fit(_ x: CGFloat, _ w: CGFloat, _ room: CGFloat) -> CGFloat { max(edge, min(x, room - edge - w)) }
    private static func near(_ at: CGFloat, _ x: CGFloat, _ w: CGFloat) -> CGFloat { at <= x + w / 2 ? 0 : 1 }
}

/// What the keyboard does in an open menu.
enum PanelStep: Equatable {
    case move(Int), first, last, press, into, back, close, letter(String)

    static func read(code: UInt16, characters: String?, shift: Bool, rtl: Bool) -> PanelStep? {
        switch code {
        case 125: return .move(1)
        case 126: return .move(-1)
        case 48: return .move(shift ? -1 : 1)
        case 123: return rtl ? .into : .back
        case 124: return rtl ? .back : .into
        case 115, 116: return .first
        case 119, 121: return .last
        case 36, 76, 49: return .press
        case 53: return .close
        default:
            guard let c = characters, let u = c.unicodeScalars.first, CharacterSet.alphanumerics.contains(u) else { return nil }
            return .letter(c)
        }
    }

    /// The line `by` further on, round the ends as a menu does; without one yet, the first or the last.
    static func next(_ now: Int?, _ by: Int, of count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let now else { return by > 0 ? 0 : count - 1 }
        return ((now + by) % count + count) % count
    }

    /// The line that begins with what was typed. One letter again and again goes through all that begin with it.
    static func find(_ typed: String, in titles: [String], after now: Int?) -> Int? {
        guard !titles.isEmpty, let first = typed.first else { return nil }
        let same = typed.allSatisfy { $0 == first }, word = same ? String(first) : typed
        // While a word is being typed, the line it is on may still be the one.
        let start = same ? (now ?? -1) + 1 : now ?? 0
        return (0..<titles.count).map { (start + $0) % titles.count }.first {
            titles[$0].range(of: word, options: [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
        }
    }
}
