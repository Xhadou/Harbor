import AppKit
import HarborKit
import SwiftUI

/// Everyone's pointer on the page they share, over the window (together-cursors.tsx). Drawn on
/// layers of its own: a room of moving pointers draws nothing of the page again.
struct PartyPointers: View {
    let model: AppModel

    var body: some View {
        let party = model.extras.party
        if party.available, party.joined, party.settings.pointers, !model.covered {
            PointerSurface(party: party, page: model.sharedPage, people: party.room.people, rtl: model.language == "ar", reduceMotion: model.reduceMotion)
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

private struct PointerSurface: NSViewRepresentable {
    let party: Party
    let page: String
    let people: [RoomPerson]
    let rtl: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> PointerView { PointerView(party) }
    func updateNSView(_ v: PointerView, context: Context) {
        v.rtl = rtl
        v.still = reduceMotion
        v.show(page, people)
    }
    static func dismantleNSView(_ v: PointerView, coordinator: ()) { v.stop() }
}

@MainActor
private final class PointerView: NSView {
    private let party: Party
    private var page = ""
    private var people: [RoomPerson] = []
    private var pace = PointerPace()
    private var last = RoomPoint(x: 0, y: 0)
    private var place: NSPoint?
    private var marks: [String: PointerMark] = [:]
    private var monitor: Any?
    private var watches: [any NSObjectProtocol] = []
    private var resting: Task<Void, Never>?
    private weak var scroller: NSScrollView?
    private var looked = false
    private var lookedAt = 0.0
    var rtl = false
    var still = false

    init(_ party: Party) {
        self.party = party
        super.init(frame: .zero)
        wantsLayer = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in
            MainActor.assumeIsolated { if let self, e.window === self.window { self.moved(e.locationInWindow) } }
            return e
        }
        for name in [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification] {
            watches.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } })
        }
        watches.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: nil, queue: .main) { [weak self] n in
            let what = n.object as? NSClipView
            MainActor.assumeIsolated { if let self, let what, what === self.scroller?.contentView { self.scrolled() } }
        })
        party.pointed = { [weak self] in self?.draw() }
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseExited(with event: NSEvent) { hide() }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        resting?.cancel()
        party.pointed = nil
        party.client?.point(RoomPoint(x: 0, y: 0), visible: false, page: page)
    }

    func show(_ page: String, _ people: [RoomPerson]) {
        self.people = people
        if page != self.page {
            self.page = page
            looked = false
            _ = pace.leaves()
            party.client?.point(last, visible: false, page: page)
        }
        draw()
    }

    // MARK: One's own

    private var now: Double { ProcessInfo.processInfo.systemUptime * 1000 }

    private func moved(_ p: NSPoint) {
        place = p
        guard pace.moves(now: now), let at = part(of: p) else { return }
        last = at
        party.client?.point(at, visible: true, page: page)
        rest()
    }

    private func hide() {
        if pace.leaves() { party.client?.point(last, visible: false, page: page) }
    }

    /// Looks now and then whether the pointer still moves, only while the others see it.
    private func rest() {
        guard resting == nil else { return }
        resting = Task { [weak self] in
            while let self, !Task.isCancelled, !self.pace.hidden {
                try? await Task.sleep(for: .milliseconds(PointerPace.look))
                if !Task.isCancelled, self.pace.rests(now: self.now) { self.party.client?.point(self.last, visible: false, page: self.page) }
            }
            self?.resting = nil
        }
    }

    private func scrolled() {
        draw(moving: false)
        if !pace.hidden, let place { moved(place) }
    }

    // MARK: The page

    /// Where the page stands beside the sidebar, how long it is and how far it is scrolled.
    private var sheet: (rect: CGRect, length: CGFloat, off: CGFloat) {
        let inset = Chrome.shared.inset, w = max(bounds.width - inset, 1)
        var rect = CGRect(x: rtl ? 0 : inset, y: 0, width: w, height: max(bounds.height, 1))
        find()
        guard let s = scroller, let doc = s.documentView else { return (rect, rect.height, 0) }
        let r = convert(s.bounds, from: s)
        rect.origin.y = r.minY
        rect.size.height = max(r.height, 1)
        let b = s.contentView.bounds
        return (rect, max(doc.frame.height, rect.height), doc.isFlipped || s.contentView.isFlipped ? b.minY : doc.frame.height - b.maxY)
    }

    /// The scrolling part of the page on top: what lies under the middle of it. Looked for once a page, and
    /// again while there is none, as a page may still be on its way in.
    private func find() {
        if looked, scroller?.window != nil || now - lookedAt < 700 { return }
        looked = true
        lookedAt = now
        scroller = nil
        guard let top = window?.contentView else { return }
        let inset = Chrome.shared.inset, x = (bounds.width - inset) / 2 + (rtl ? 0 : inset)
        var v = top.hitTest(convert(NSPoint(x: x, y: bounds.height * 0.6), to: top.superview))
        while let at = v {
            // The outermost: a row of cards scrolls too, and stands in it.
            if let s = at as? NSScrollView, s.bounds.height > bounds.height * 0.4 { scroller = s }
            v = at.superview
        }
        scroller?.contentView.postsBoundsChangedNotifications = true
    }

    private func part(of p: NSPoint) -> RoomPoint? {
        let at = convert(p, from: nil), s = sheet
        guard s.rect.contains(at) else { return nil }
        return RoomPoint(x: (at.x - s.rect.minX) / s.rect.width, y: min(max((at.y - s.rect.minY + s.off) / s.length, 0), 1))
    }

    // MARK: The others'

    override func layout() { super.layout(); draw(moving: false) }

    private func draw(moving: Bool = true) {
        let shown = party.pointers.shown(on: page, except: party.id)
        if shown.isEmpty, marks.isEmpty { return }
        let s = sheet, scale = window?.backingScaleFactor ?? 2
        var gone = marks
        for p in shown {
            let y = p.at.y * s.length - s.off
            guard y >= -28, y <= s.rect.height + 28 else { continue }
            gone[p.from] = nil
            let color = people.first { $0.id == p.from }?.color
            let mark = marks[p.from] ?? {
                let m = PointerMark()
                layer?.addSublayer(m.layer)
                marks[p.from] = m
                return m
            }()
            mark.dress(p.name, NSColor(PersonFace.tint(color, name: p.name)), scale)
            mark.go(to: CGPoint(x: s.rect.minX + p.at.x * s.rect.width, y: s.rect.minY + y), moving: moving && !still)
        }
        for (id, m) in gone { m.leave(); marks[id] = nil }
    }
}

/// An arrow in someone's colour with their name beside it.
@MainActor
private final class PointerMark {
    let layer = CALayer()
    private let arrow = CAShapeLayer(), pill = CALayer(), words = CATextLayer()
    private var worn: (String, NSColor)?
    private var fresh = true

    init() {
        let p = CGMutablePath(), k = 22.0 / 24
        p.move(to: .init(x: 5.5, y: 4.2))
        p.addLine(to: .init(x: 18.6, y: 10.4))
        p.addQuadCurve(to: .init(x: 18.6, y: 11.5), control: .init(x: 19.6, y: 10.9))
        p.addLine(to: .init(x: 13, y: 13.4))
        p.addQuadCurve(to: .init(x: 12.2, y: 14.2), control: .init(x: 12.4, y: 13.6))
        p.addLine(to: .init(x: 10.4, y: 19.8))
        p.addQuadCurve(to: .init(x: 9.2, y: 19.8), control: .init(x: 9.9, y: 21))
        p.addLine(to: .init(x: 4.6, y: 5.6))
        p.addQuadCurve(to: .init(x: 5.5, y: 4.2), control: .init(x: 4.1, y: 4))
        p.closeSubpath()
        var scaled = CGAffineTransform(scaleX: k, y: k)
        arrow.path = p.copy(using: &scaled)
        arrow.strokeColor = .white
        arrow.lineWidth = 1.4 * k
        arrow.lineJoin = .round
        arrow.shadowOpacity = 0.35; arrow.shadowRadius = 2; arrow.shadowOffset = CGSize(width: 0, height: 2)
        pill.shadowOpacity = 0.35; pill.shadowRadius = 4; pill.shadowOffset = CGSize(width: 0, height: 2)
        words.truncationMode = .end
        words.foregroundColor = .white
        pill.addSublayer(words)
        layer.addSublayer(arrow)
        layer.addSublayer(pill)
        layer.opacity = 0
    }

    func dress(_ name: String, _ color: NSColor, _ scale: CGFloat) {
        guard worn?.0 != name || worn?.1 != color else { return }
        worn = (name, color)
        let font = NSFont.systemFont(ofSize: 10.5, weight: .semibold), size = (name as NSString).size(withAttributes: [.font: font]), w = min(ceil(size.width) + 1, 124)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.fillColor = color.cgColor
        pill.backgroundColor = color.cgColor
        pill.frame = CGRect(x: 18, y: 18, width: w + 16, height: 18)
        pill.cornerRadius = 9
        words.string = name; words.font = font; words.fontSize = 10.5; words.contentsScale = scale
        words.frame = CGRect(x: 8, y: (18 - ceil(size.height)) / 2, width: w, height: ceil(size.height))
        CATransaction.commit()
    }

    func go(to p: CGPoint, moving: Bool) {
        CATransaction.begin()
        if fresh || !moving { CATransaction.setDisableActions(true) } else {
            CATransaction.setAnimationDuration(0.08)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        }
        layer.position = p
        CATransaction.commit()
        guard fresh else { return }
        fresh = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        layer.opacity = 1
        CATransaction.commit()
    }

    func leave() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        CATransaction.setCompletionBlock { [layer] in MainActor.assumeIsolated { layer.removeFromSuperlayer() } }
        layer.opacity = 0
        CATransaction.commit()
    }
}

// MARK: Which page

extension AppModel {
    /// The page on top as the released app names it (view.tsx `frameKey`), so both know when they show the same one.
    var sharedPage: String {
        if center.isOpen { return "settings" }
        guard let page = pages.last?.page else { return place.sharedName }
        return page.sharedName
    }
}

extension Place {
    var sharedName: String {
        switch self {
        case .library: "queue"
        case .collections: "collections-hub"
        case .catalogs: "catalogs"
        default: rawValue
        }
    }
}

extension Page {
    var sharedName: String {
        switch self {
        case .title(let t): "meta:\(t.id)"
        case .sources(let r): "picker:\(r.roomId ?? r.title.id)" + (r.episode.map { ":\($0.season):\($0.episode)" } ?? "")
        case .episode(let e): "episode-detail:\(e.title.id):\(e.video.season):\(e.video.episode)"
        case .search: "search"
        case .list(let l): l.sharedName
        case .person(let p): "person:\(p.number)"
        case .people: "people"
        case .saga(let s): "collection:\(s.id)"
        case .collection(let id): "list::\(id)"
        case .editCollection: "collections-hub"
        case .addonCollection(let t): "addon-collection:\(t.id)"
        case .queue: "discovery-queue"
        case .facts: "facts"
        case .curated(let id): "curated-list:\(id)"
        case .award(let a): (a.isAnime ? "anime-award:" : "award:") + a.type
        case .brands(let k): "brands:\(k.rawValue)"
        case .service(let s): "service:\(s.key)"
        case .stats: "wrapped"
        case .addon(let a): "addon-detail:\(a.id)"
        case .addonOrder: "addon-order"
        case .sports(let s): s.sharedName
        case .group(let id): "group:\(id)"
        case .groupList(_, let name): "grid:\(name)"
        case .folder(let row, let id): "folder-hub:\(row):\(id)"
        case .folderList(let row, let id, let list): "folder-hub:\(row):\(id):\(list)"
        case .profile(let h): "profile:\(h.lowercased())"
        case .editProfile: "edit-profile"
        }
    }
}

extension SportsScreen {
    var sharedName: String {
        switch self {
        case .event(let g, let around): "match-detail:\(g.source ?? "espn"):\(g.league):\(g.eventId):\(around.isEmpty ? "match" : "event")"
        case .league(let l): "sports:league:\(l.key)"
        case .team(let t): "sports:team:\(t.leagueKey):\(t.teamId)"
        case .athlete(let a, let league): "sports:athlete:\(league):\(a.athleteId)"
        case .cup(let c): "sports:cup:\(c.id)"
        }
    }
}

extension ListPage {
    var sharedName: String {
        switch self {
        case .row(_, _, let title), .home(_, let title): return "grid:\(title)"
        case .catalogue(let c, let genre): return "grid:\(c.name)" + (genre.map { ":\($0)" } ?? "")
        case .filter(let f, let kind):
            let (what, value) = switch f {
            case .genre(_, let n): ("genre", n)
            case .year(let y): ("year", String(y))
            case .runtime(let m): ("runtime", String(m))
            case .studio(_, let n): ("studio", n)
            case .network(_, let n): ("network", n)
            case .country(_, let n): ("country", n)
            case .language(_, let n): ("language", n)
            }
            return "filter:\(what):\(kind):\(value)"
        }
    }
}
