import Foundation

// What the layout editor shows before it happens (player-layout-panel/), and what it warns of.

extension PlayerLayout {
    /// What is being watched while the layout is looked at.
    public enum Scene: String, CaseIterable, Sendable { case film, live, together }

    /// What of a place stands on the bar in that scene.
    public func shown(_ slot: Slot, in scene: Scene) -> [Control] { self[slot].filter { $0.stands(in: scene) } }

    /// One control as the style has it: its place among the others, its size and Harbor's own picture.
    public mutating func reset(_ c: Control) {
        let usual = Self.standard(style)
        setSize(c, .auto)
        for key in icons.keys where key == c.rawValue || key.hasPrefix(c.rawValue + ":") { drop(icon: key) }
        guard let slot = usual.slot(of: c) else { return move(c, to: nil) }
        let after = usual[slot].drop { $0 != c }.dropFirst()
        move(c, to: slot, before: after.first { self[slot].contains($0) })
    }

    /// Whether anything of it is the viewer's own.
    public func isChanged(_ c: Control) -> Bool {
        var usual = self
        usual.reset(c)
        return usual != self
    }

    /// The control the keys go to from this one: through the places in order, then what is hidden.
    public func next(from c: Control?, by: Int, in scene: Scene) -> Control? {
        let all = Slot.allCases.flatMap { shown($0, in: scene) } + hidden.filter { $0.stands(in: scene) }
        guard !all.isEmpty else { return nil }
        guard let at = c.flatMap(all.firstIndex) else { return by > 0 ? all.first : all.last }
        return all[(at + by + all.count) % all.count]
    }

    /// One further along its place, past what this scene doesn't show.
    public mutating func shift(_ c: Control, by: Int, in scene: Scene) {
        guard let slot = slot(of: c) else { return }
        let peers = shown(slot, in: scene)
        guard let at = peers.firstIndex(of: c), peers.indices.contains(at + by) else { return }
        let to = by < 0 ? at - 1 : at + 2
        move(c, to: slot, before: peers.indices.contains(to) ? peers[to] : nil)
    }

    /// Into the place before or after its own.
    public mutating func carry(_ c: Control, by: Int) {
        guard let slot = slot(of: c), let at = Slot.allCases.firstIndex(of: slot) else { return }
        let n = Slot.allCases.count
        move(c, to: Slot.allCases[(at + by + n) % n])
    }
}

extension PlayerLayout.Slot {
    /// How many stand there before it gets tight in a narrow window (panel-utils.ts).
    public var room: Int {
        switch self {
        case .topLeft: 3
        case .topRight: 4
        case .seekLeading, .seekTrailing: 2
        case .bottomLeft: 5
        case .bottomCenter: 7
        case .bottomRight: 10
        }
    }
}

extension PlayerLayout.Control {
    /// Live television has no length and nothing to skip through.
    public func stands(in scene: PlayerLayout.Scene) -> Bool {
        scene != .live || ![.elapsed, .remaining, .seekBack, .seekForward, .speed, .chapters, .download].contains(self)
    }

    /// What it can be looked at as in the editor; the sound has no picture of one's own.
    public var poses: [String] { self == .volume ? ["sound", "muted"] : states }
}

extension PlayerLayout.TimeFormat {
    public var means: String {
        switch self {
        case .startEnd: trKey("Shows elapsed time and the full duration.")
        case .remaining: trKey("Shows elapsed time and how much is left.")
        case .elapsedOnly: trKey("Shows elapsed time without a second time label.")
        }
    }
}

extension PlayerLayout.VolumeStyle {
    /// As it is here: the slider is always there, and the stepper has a button each way.
    public var means: String {
        switch self {
        case .slider: trKey("A slider beside the speaker.")
        case .vertical: trKey("A compact upright slider that boosts past 100 percent.")
        case .stepper: trKey("One button for louder, one for quieter.")
        case .iconOnly: trKey("Click toggles mute. Wheel scrolls volume.")
        }
    }
}

extension PlayerLayout.Panel {
    /// Faces and the chat are the watch party's, the episodes a show's.
    public func stands(in scene: PlayerLayout.Scene) -> Bool { scene == .together || (scene == .film && self == .episodes) }
}
