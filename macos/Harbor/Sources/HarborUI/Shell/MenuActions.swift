import HarborKit

/// What the menu bar's Go menu does.
extension AppModel {
    /// Settings has its pages in the sidebar, and keeps it.
    public func toggleSidebar() { if !center.isOpen { Chrome.shared.toggle() } }
    /// The sidebar's places in the released app's order: its five keep their numbers.
    public var menuPlaces: [Place] {
        let has = places
        return ([.home, .discover, .movies, .shows, .library, .anime, .collections, .downloads, .calendar, .kids] as [Place]).filter(has.contains).prefix(9).map { $0 }
    }

    public var canGoBack: Bool { center.isOpen || !pages.isEmpty }

    public func goBack() {
        guard center.isOpen else { return back() }
        if !center.back() { closeSettings() }
    }

    /// Out of Settings first when it is open, a moment apart: two moves in one turn lose the second.
    public func goTo(_ place: Place) {
        guard center.isOpen else { return backToPlace(place) }
        closeSettings()
        nextFrame { self.backToPlace(place) }
    }

    public func cyclePlace(_ step: Int) {
        let all = places
        guard !all.isEmpty else { return }
        let next = all.firstIndex(of: place).map { ($0 + step + all.count) % all.count } ?? 0
        goTo(all[next])
    }
}
