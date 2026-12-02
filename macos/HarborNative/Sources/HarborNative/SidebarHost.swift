import AppKit
import QuartzCore
import SwiftUI

/// The floating Liquid Glass sidebar: a full-height pane above the web view.
/// From the top it holds the traffic lights' zone with the sidebar toggle,
/// the search field, the grouped navigation, and the account foot.
@MainActor
final class SidebarHost: NSObject {
    static let width: CGFloat = 240
    /// Gap between the pane and the window's left, top and bottom edges.
    static let margin: CGFloat = 8
    /// Height at the top of the pane kept for the traffic lights and toggle.
    static let headerHeight: CGFloat = 44
    /// How far down from the window's top edge floating controls reach.
    static let topZone: CGFloat = margin + headerHeight
    /// How long the pane takes to slide in or out when the person shows or hides it.
    static let slideDuration: TimeInterval = 0.34
    /// It moves off without a pause and takes most of its time to settle. The page's
    /// content follows on the same curve (`SIDEBAR_SLIDE_EASE` in native-layout.ts).
    static let slideCurve = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
    /// Rows that come and go (the Settings pages for the app's, More settings, search
    /// results) fade and move on the pane's own time and curve.
    private static let rowAnimation = Animation.timingCurve(0.3, 0, 0.1, 1, duration: slideDuration)
    /// The pane's leading edge when it is out of the window.
    private static let awayLeading: CGFloat = -(width + margin)

    let model = SidebarModel()
    let search: SearchFieldController
    private let glass = NSGlassEffectView()
    private var mount: GlassMount!
    private weak var window: NSWindow?
    private var leading: NSLayoutConstraint?
    private var top: NSLayoutConstraint?
    private var barInset: CGFloat = 0
    private weak var foot: NSView?
    /// Counts the changes of state, so a slide that was overtaken does not finish the old one.
    private var slideCount = 0
    private let onToggle: () -> Void
    private let layoutChanged: () -> Void

    var isShown: Bool { model.isShown }
    var isWanted: Bool { model.isWanted }
    /// How long the last change of state takes on screen, in milliseconds; 0 when it was at once.
    private(set) var motionMs: Double = 0

    init(
        window: NSWindow,
        emit: @escaping (String, any Encodable) -> Void,
        onToggle: @escaping () -> Void,
        layoutChanged: @escaping () -> Void
    ) {
        self.onToggle = onToggle
        self.layoutChanged = layoutChanged
        self.window = window
        search = SearchFieldController(window: window, emit: emit)
        super.init()
        model.onSelect = { [weak self, search] id in
            let from = id == self?.model.settings?.id ? self?.gearRect() : nil
            emit("sidebar-select", SidebarSelectPayload(id: id, from: from))
            // The list took the keyboard with the click. Hand it back, or the
            // arrow keys would walk the sidebar instead of the page.
            DispatchQueue.main.async { search.focusWebContent() }
        }
        model.onAccount = { emit("sidebar-account", EmptyPayload()) }

        let header = WindowDragView()
        let toggle = NSButton(
            image: NSImage(
                systemSymbolName: "sidebar.left", accessibilityDescription: "Hide Sidebar")
                ?? NSImage(),
            target: self, action: #selector(toggleClicked(_:)))
        toggle.isBordered = false
        toggle.contentTintColor = .secondaryLabelColor
        toggle.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        toggle.toolTip = "Hide Sidebar"

        let list = NSHostingView(rootView: SidebarList(model: model))
        let foot = NSHostingView(rootView: SidebarFoot(model: model))
        self.foot = foot
        let pane = NSView()
        for view in [header, toggle, search.field, list, foot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            pane.addSubview(view)
        }
        // With the field hidden the list moves up to the header.
        let listUnderField = list.topAnchor.constraint(
            equalTo: search.field.bottomAnchor, constant: 6)
        listUnderField.priority = .defaultHigh
        let listUnderHeader = list.topAnchor.constraint(
            greaterThanOrEqualTo: header.bottomAnchor)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: pane.topAnchor),
            header.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            toggle.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -12),
            toggle.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            search.field.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 2),
            search.field.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 12),
            search.field.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -12),
            listUnderField, listUnderHeader,
            list.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: foot.topAnchor),
            foot.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            foot.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
        ])

        glass.contentView = pane
        glass.cornerRadius = 18
        mount = GlassMount(glass, in: window.contentView) { [weak self] glass, content in
            let leading = glass.leadingAnchor.constraint(
                equalTo: content.leadingAnchor, constant: Self.margin)
            self?.leading = leading
            let top = glass.topAnchor.constraint(
                equalTo: content.topAnchor, constant: Self.margin + (self?.barInset ?? 0))
            self?.top = top
            return [
                top,
                leading,
                glass.bottomAnchor.constraint(
                    equalTo: content.bottomAnchor, constant: -Self.margin),
                glass.widthAnchor.constraint(equalToConstant: Self.width),
            ]
        }
    }

    /// In full screen the title bar slides in over the top of the window; the pane moves
    /// down out from under it (see `FullScreenBar`), on the bar's own timing.
    func setFullScreenBar(_ height: CGFloat) {
        guard height != barInset else { return }
        barInset = height
        guard let top else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = FullScreenBar.slideDuration
            context.allowsImplicitAnimation = true
            top.animator().constant = Self.margin + height
        }
    }

    func apply(_ payload: SidebarPayload) {
        let wasWanted = model.isWanted
        let wasShown = model.isShown
        applyRows(payload, animated: wasShown && payload.visible && !payload.collapsed)
        model.applyRest(payload)
        // The pane slides when the person shows or hides it on a view that has a sidebar,
        // and when a change of page says so. Anything else without one (the player) takes
        // it away, and gives it back, at once.
        let slides =
            wasShown != model.isShown
            && ((wasWanted && model.isWanted) || payload.slide == true)
            && Self.canSlide(in: window)
        // Only on a change: a payload that repeats the state (new items, a new badge) must
        // not end a slide that is still under way.
        if wasShown != model.isShown { setShown(model.isShown, sliding: slides) }
        motionMs = slides ? Self.slideDuration * 1000 : 0
        layoutChanged()
        motionMs = 0
    }

    /// Rows waiting for the list to finish fading out; the newest payload wins.
    private var swapRows: SidebarPayload?

    /// A change of rows in a pane already on screen animates; one sliding in arrives with
    /// its rows in place. Rows that come and go among others that stay fade and move.
    /// When every row changes (the app's pages for the Settings pages and back) the two
    /// lists would slide through each other, so the old one fades out and the new one in.
    private func applyRows(_ payload: SidebarPayload, animated: Bool) {
        if swapRows != nil {
            swapRows = payload
            return
        }
        guard animated, Self.canSlide(in: window),
            SidebarModel(payload: payload).rowIDs != model.rowIDs
        else {
            model.applyRows(payload)
            return
        }
        let current = model.itemIDs
        guard current.isEmpty || current.isDisjoint(with: SidebarModel.itemIDs(payload)) else {
            withAnimation(Self.rowAnimation) { model.applyRows(payload) }
            return
        }
        swapRows = payload
        withAnimation(.timingCurve(0.4, 0, 1, 1, duration: Self.swapOut)) {
            model.listOpacity = 0
        } completion: { [weak self] in
            guard let self, let rows = self.swapRows else { return }
            self.swapRows = nil
            self.model.applyRows(rows)
            withAnimation(.timingCurve(0, 0, 0.2, 1, duration: Self.swapIn)) {
                self.model.listOpacity = 1
            }
        }
    }

    /// The old list's fade out and the new one's fade in, together the pane's slide time.
    private static let swapOut: TimeInterval = 0.14
    private static let swapIn: TimeInterval = 0.24

    /// Nothing slides in a window nobody can see, or for someone who asked for less motion.
    private static func canSlide(in window: NSWindow?) -> Bool {
        guard let window, window.isVisible, window.occlusionState.contains(.visible) else {
            return false
        }
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func setShown(_ shown: Bool, sliding: Bool) {
        slideCount += 1
        let count = slideCount
        guard sliding else {
            mount.setMounted(shown)
            leading?.constant = Self.margin
            return
        }
        if shown {
            // A pane still on its way out turns round from where it is.
            if !mount.isMounted {
                mount.setMounted(true)
                leading?.constant = Self.awayLeading
                glass.superview?.layoutSubtreeIfNeeded()
            }
            slide(to: Self.margin) {}
        } else {
            guard mount.isMounted else { return }
            slide(to: Self.awayLeading) { [weak self] in
                guard let self, self.slideCount == count else { return }
                self.mount.setMounted(false)
            }
        }
    }

    private func slide(to constant: CGFloat, then finish: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = Self.slideDuration
                context.timingFunction = Self.slideCurve
                context.allowsImplicitAnimation = true
                leading?.animator().constant = constant
                glass.superview?.layoutSubtreeIfNeeded()
            },
            completionHandler: { MainActor.assumeIsolated { finish() } })
    }

    /// The gear in the window, for Settings to open out of.
    private func gearRect() -> OriginRect? {
        guard let foot, foot.window != nil, let frame = model.gearFrame else { return nil }
        let inWindow = foot.convert(frame, to: nil)
        return OriginRect(
            left: inWindow.minX, bottom: inWindow.minY, width: inWindow.width,
            height: inWindow.height)
    }

    @objc private func toggleClicked(_ sender: Any?) {
        onToggle()
    }
}

/// Empty area that behaves like the title bar it sits under: drag it to move
/// the window, double-click it for the user's title-bar action.
///
/// `mouseDownCanMoveWindow` is not enough here: it only moves windows that are
/// movable by their background, which Harbor's is not.
final class WindowDragView: NSView {
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.clickCount == 2 {
            TitleBarDoubleClick.current.perform(on: window)
        } else {
            window.performDrag(with: event)
        }
    }
}

/// What double-clicking a title bar does, from System Settings › Desktop & Dock.
enum TitleBarDoubleClick: Equatable {
    case zoom, minimize, none

    init(setting: String?) {
        switch setting {
        case "Minimize": self = .minimize
        case "None": self = .none
        default: self = .zoom
        }
    }

    static var current: TitleBarDoubleClick {
        TitleBarDoubleClick(setting: UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick"))
    }

    @MainActor
    func perform(on window: NSWindow) {
        switch self {
        case .zoom: window.zoom(nil)
        case .minimize: window.miniaturize(nil)
        case .none: break
        }
    }
}
