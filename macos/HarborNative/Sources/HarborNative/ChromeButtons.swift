import AppKit

/// The two floating glass buttons outside the sidebar: Back, and the sidebar
/// toggle while the sidebar is hidden. They are plain subviews of the content
/// view, not a system toolbar: a toolbar swallows every click across the top
/// of the window, and Harbor's own buttons live up there too.
@MainActor
final class ChromeButtons: NSObject {
    static let size: CGFloat = 36
    /// Distance from the window's top edge, lining up with the traffic lights.
    static let top: CGFloat = 12
    /// Left edge when the sidebar is hidden: just past the traffic lights.
    static let afterTrafficLights: CGFloat = 92
    static let gap: CGFloat = 8

    private let emit: (String, any Encodable) -> Void
    private let back = GlassButton(symbol: "chevron.backward", label: "Back")
    private let toggle = GlassButton(symbol: "sidebar.left", label: "Show Sidebar")
    private var backMount: GlassMount!
    private var toggleMount: GlassMount!
    private var backLeadingConstraint: NSLayoutConstraint?
    private var backLeadingValue: CGFloat = 0
    /// The two buttons' top constraints; a remount replaces its button's.
    private var tops: [ObjectIdentifier: NSLayoutConstraint] = [:]
    private var barInset: CGFloat = 0
    private var chromeVisible = true
    private var canGoBack = false
    private var sidebarShown = false
    private var sidebarWanted = false

    var isBackShown: Bool { backMount.isMounted }
    var isFloatingToggleShown: Bool { toggleMount.isMounted }
    var backLeading: CGFloat { backLeadingValue }

    init(window: NSWindow, emit: @escaping (String, any Encodable) -> Void) {
        self.emit = emit
        super.init()
        back.button.target = self
        back.button.action = #selector(goBack(_:))
        toggle.button.target = self
        toggle.button.action = #selector(toggleSidebar(_:))

        func square(_ view: NSView, _ content: NSView) -> [NSLayoutConstraint] {
            let top = view.topAnchor.constraint(
                equalTo: content.topAnchor, constant: Self.top + barInset)
            tops[ObjectIdentifier(view)] = top
            return [
                top,
                view.widthAnchor.constraint(equalToConstant: Self.size),
                view.heightAnchor.constraint(equalToConstant: Self.size),
            ]
        }
        toggleMount = GlassMount(toggle, in: window.contentView) { view, content in
            square(view, content) + [
                view.leadingAnchor.constraint(
                    equalTo: content.leadingAnchor, constant: Self.afterTrafficLights)
            ]
        }
        backMount = GlassMount(back, in: window.contentView) { [weak self] view, content in
            let leading = view.leadingAnchor.constraint(
                equalTo: content.leadingAnchor, constant: self?.backLeadingValue ?? 0)
            self?.backLeadingConstraint = leading
            return square(view, content) + [leading]
        }
        refresh()
    }

    /// Moves both buttons down out from under the full screen title bar while it shows.
    func setFullScreenBar(_ height: CGFloat) {
        guard height != barInset else { return }
        barInset = height
        NSAnimationContext.runAnimationGroup { context in
            context.duration = FullScreenBar.slideDuration
            context.allowsImplicitAnimation = true
            for top in tops.values { top.animator().constant = Self.top + height }
        }
    }

    func apply(_ payload: ToolbarPayload) {
        chromeVisible = payload.visible
        canGoBack = payload.canGoBack
        refresh()
    }

    /// `wanted`: the web app wants a sidebar on this view. `shown`: it is on screen.
    /// `slideMs`: how long the pane takes to slide to that state; 0 when it changed at once.
    func sidebarChanged(wanted: Bool, shown: Bool, slideMs: Double = 0) {
        sidebarWanted = wanted
        sidebarShown = shown
        refresh(slideMs: slideMs)
    }

    private func refresh(slideMs: Double = 0) {
        // Only offered where the user hid the sidebar, not where the view has none.
        let showToggle = chromeVisible && sidebarWanted && !sidebarShown
        if sidebarShown {
            backLeadingValue = SidebarHost.margin + SidebarHost.width + 12
        } else if showToggle {
            backLeadingValue = Self.afterTrafficLights + Self.size + Self.gap
        } else {
            backLeadingValue = Self.afterTrafficLights
        }
        toggleMount.setMounted(showToggle, fading: true)
        let backWasMounted = backMount.isMounted
        backMount.setMounted(chromeVisible && canGoBack, fading: true)
        guard slideMs > 0, backWasMounted, backMount.isMounted, let leading = backLeadingConstraint
        else {
            backLeadingConstraint?.constant = backLeadingValue
            return
        }
        // Back sits beside the pane, so it moves with the pane while the pane slides.
        let target = backLeadingValue
        NSAnimationContext.runAnimationGroup { context in
            context.duration = slideMs / 1000
            context.timingFunction = SidebarHost.slideCurve
            context.allowsImplicitAnimation = true
            leading.animator().constant = target
            back.superview?.layoutSubtreeIfNeeded()
        }
    }

    @objc func goBack(_ sender: Any?) {
        emit("toolbar-back", EmptyPayload())
    }

    @objc func toggleSidebar(_ sender: Any?) {
        emit("toolbar-toggle-sidebar", EmptyPayload())
    }
}

/// A round Liquid Glass button with one SF Symbol.
@MainActor
final class GlassButton: NSGlassEffectView {
    let button: NSButton

    init(symbol: String, label: String) {
        let image =
            NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        button = NSButton(image: image, target: nil, action: nil)
        super.init(frame: .zero)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.symbolConfiguration = .init(pointSize: 14, weight: .semibold)
        button.contentTintColor = .labelColor
        button.toolTip = label
        button.setAccessibilityLabel(label)
        cornerRadius = ChromeButtons.size / 2
        contentView = button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

/// Puts a glass view into the window's content view only while it should be
/// seen. A hidden `NSGlassEffectView` can still leave a faint outline of its
/// shape (seen when rendering off-screen), which must never sit over a video,
/// so the view is taken out of the hierarchy instead of being hidden.
@MainActor
final class GlassMount {
    let view: NSGlassEffectView
    private weak var container: NSView?
    private let constraints: (NSView, NSView) -> [NSLayoutConstraint]

    var isMounted: Bool { view.superview != nil }

    /// `constraints` receives the glass view and the container it was added to.
    init(
        _ view: NSGlassEffectView, in container: NSView?,
        constraints: @escaping (NSView, NSView) -> [NSLayoutConstraint]
    ) {
        self.view = view
        self.container = container
        self.constraints = constraints
        view.translatesAutoresizingMaskIntoConstraints = false
    }

    /// What was last asked for. While a fade out runs the view is still mounted, and
    /// asking for it again keeps it.
    private var wanted = false

    /// How long a control takes to fade in or out (`fading`).
    static let fadeIn: TimeInterval = 0.26
    static let fadeOut: TimeInterval = 0.2

    /// `fading`: the view fades in when it comes and out before it goes, instead of
    /// appearing or vanishing in one frame. Off for the sidebar, which slides.
    func setMounted(_ mounted: Bool, fading: Bool = false) {
        guard let container else { return }
        let wasWanted = wanted
        wanted = mounted
        let fades = fading && Self.canFade(container.window)
        if mounted {
            if !isMounted {
                container.addSubview(view, positioned: .above, relativeTo: nil)
                NSLayoutConstraint.activate(constraints(view, container))
                view.alphaValue = fades ? 0 : 1
            } else if !fades {
                view.alphaValue = 1
            }
            guard fades, !wasWanted || view.alphaValue < 1 else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeIn
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0, 0, 0.2, 1)
                view.animator().alphaValue = 1
            }
        } else {
            guard isMounted else { return }
            guard fades else {
                view.removeFromSuperview()
                view.alphaValue = 1
                return
            }
            guard wasWanted else { return }
            NSAnimationContext.runAnimationGroup(
                { context in
                    context.duration = Self.fadeOut
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 1, 1)
                    view.animator().alphaValue = 0
                },
                completionHandler: {
                    MainActor.assumeIsolated { [weak self] in
                        guard let self, !self.wanted else { return }
                        self.view.removeFromSuperview()
                        self.view.alphaValue = 1
                    }
                })
        }
    }

    /// Nothing fades in a window nobody can see, or for someone who asked for less motion.
    private static func canFade(_ window: NSWindow?) -> Bool {
        guard let window, window.isVisible, window.occlusionState.contains(.visible) else {
            return false
        }
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
