import HarborKit
import Observation
import SwiftUI

/// What stands over the picture besides the bars: the open panel, the short confirmations, the
/// console and the rest. One panel at a time; Escape closes whatever is on top.
@MainActor
@Observable
final class PlayerTools {
    enum Panel: Hashable { case audio, subtitles, speed, seekBack, seekForward, chapters, picture, shaders, sources, more, cast, party }
    enum Bar: Hashable { case look, sync }

    private(set) var panel: Panel?
    /// The button a panel opened from: a panel out of More stands over More.
    private(set) var origin = PlayerLayout.Control.more
    var episodes = false
    var bar: Bar?
    var stats = false
    var shortcuts = false
    var console = false
    var editing = false
    /// What the editor makes believe is on, and how its buttons look then.
    var scene = PlayerLayout.Scene.film { didSet { if scene != oldValue { poses = [:]; editedControl = nil; editedPanel = nil } } }
    var poses: [PlayerLayout.Control: String] = [:]
    /// The editor was closed with something not saved.
    var askUnsaved = false
    @ObservationIgnored var unsaved: () -> Bool = { false }
    @ObservationIgnored var endEditing: () -> Void = {}
    /// The control picked in the layout editor.
    var editedControl: PlayerLayout.Control? { didSet { if editedControl != nil { editedPanel = nil } } }
    /// Or what floats over the film.
    var editedPanel: PlayerLayout.Panel? { didSet { if editedPanel != nil { editedControl = nil } } }
    var locked = false
    var askLeave = false
    /// Whether to save the last half minute with its subtitles.
    var clip = false
    /// The sheet about the title, the view on top last; what leaving the player for a page waits on.
    var about: [AboutPage] = []
    var aboutLeave: (() -> Void)?
    /// Over the film in a watch party: a message being written, the row of reactions, the chat kept open.
    var writing = false
    /// A subtitle look is being given a name.
    var namingLook = false
    var lookOptions = false
    var reacting = false
    var history = false
    /// The hand draws on the picture; the bars make room for it.
    private(set) var drawing = false

    /// "PLAYBACK · Paused": what a key just did.
    struct Flash: Equatable {
        var icon: String
        var title: String
        var value: String
    }
    /// The speed a held button or Space plays at; said for as long as it is held.
    var held: Double?
    private(set) var flash: Flash?
    private(set) var volumeShown = false
    private(set) var delayShown = false
    private(set) var toast: String?
    /// What the line is about was saved, and can be shown in Finder.
    private(set) var toastFile: URL?

    @ObservationIgnored private var hiding: [String: Task<Void, Never>] = [:]

    /// The bars stay while someone is using what belongs to them.
    var holdsControls: Bool { panel != nil || editing || writing || reacting || !about.isEmpty }
    /// Nothing over the film: a click pauses it.
    var clear: Bool { panel == nil && !episodes && !editing && !askLeave && !clip && about.isEmpty && bar == nil }

    func toggle(_ p: Panel, from: PlayerLayout.Control) {
        withAnimation(Motion.quick) {
            // A panel reached through More closes with More's own button.
            panel = panel == p || (panel != nil && origin == from) ? nil : p
            origin = from
            if panel != nil { episodes = false; bar = nil }
        }
    }

    func draw(_ on: Bool) {
        withAnimation(Motion.quick) {
            drawing = on
            if on { panel = nil; episodes = false; bar = nil; reacting = false; writing = false }
        }
    }

    /// One panel in place of another, from where the first one stood.
    func swap(_ p: Panel) { withAnimation(Motion.quick) { panel = p } }

    func closePanel() { withAnimation(Motion.quick) { panel = nil } }

    func set(_ change: () -> Void) { withAnimation(Motion.quick, change) }

    /// Closes the topmost thing; false when only the film is left.
    func closeTop() -> Bool {
        var closed = true
        withAnimation(Motion.quick) {
            if aboutLeave != nil { aboutLeave = nil }
            else if askLeave { askLeave = false }
            else if !about.isEmpty { about.removeLast() }
            else if clip { clip = false }
            else if writing { writing = false }
            else if reacting { reacting = false }
            else if drawing, panel == nil { drawing = false }
            else if panel != nil { panel = nil }
            else if episodes { episodes = false }
            else if shortcuts { shortcuts = false }
            else if console { console = false }
            else if editing { closeEditor() }
            else if lookOptions { lookOptions = false }
            else if namingLook { namingLook = false }
            else if bar != nil { bar = nil }
            else if history { history = false }
            else { closed = false }
        }
        return closed
    }

    /// Asks first where something would be lost.
    func closeEditor() {
        if askUnsaved { askUnsaved = false } else if unsaved() { askUnsaved = true } else { endEditing() }
    }

    func say(_ icon: String, _ title: String, _ value: String) {
        withAnimation(Motion.quick) { flash = Flash(icon: icon, title: title, value: value); volumeShown = false }
        hide("card", after: 1.2) { $0.flash = nil }
    }

    func sayVolume() {
        withAnimation(Motion.quick) { flash = nil; volumeShown = true }
        hide("card", after: 1.2) { $0.volumeShown = false }
    }

    func sayDelay() {
        withAnimation(Motion.quick) { delayShown = true }
        hide("delay", after: 1.8) { $0.delayShown = false }
    }

    func tell(_ text: String, for seconds: Double = 5.2, file: URL? = nil) {
        withAnimation(Motion.quick) { toast = text; toastFile = file }
        hide("toast", after: seconds) { $0.toast = nil }
    }

    private func hide(_ what: String, after seconds: Double, _ change: @escaping @MainActor (PlayerTools) -> Void) {
        hiding[what]?.cancel()
        hiding[what] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.3)) { change(self) }
        }
    }
}

/// Seconds as the player writes them: 4:05, 1:02:09.
func clockText(_ seconds: Double) -> String {
    let s = Int(max(seconds, 0))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// "+0.10s", "-1.50s", "0s".
func delayText(_ seconds: Double) -> String {
    let r = (seconds * 100).rounded() / 100
    return r == 0 ? "0s" : (r > 0 ? "+" : "") + String(format: abs(r * 10 - (r * 10).rounded()) < 0.001 ? "%.1fs" : "%.2fs", r)
}

func speedText(_ s: Double) -> String { "\(((s * 100).rounded() / 100).formatted(.number.locale(Locale(identifier: "en"))))×" }

/// A language in the words of the app's own language.
func spokenLanguage(_ code: String?) -> String {
    let key = langKey(code)
    return key == "und" ? tr("Unknown") : langName(key, in: Locale(identifier: Words.current.language))
}
