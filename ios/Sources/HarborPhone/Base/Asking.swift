import HarborKit
import SwiftUI

/// A question or a word over whatever is open, as the system's own alert.
struct Question: Identifiable {
    let id = UUID()
    var title: String
    var text: String
    /// Nil: only a word, with nothing to choose.
    var action: String?
    var danger = false
    var dismiss: String?
    var go: () async -> Void = {}
}

/// What the app asks over any page (HarborUI/HomeServers/HomeDesk.swift on the Mac).
@MainActor
@Observable
final class HomeDesk {
    var question: Question?
    /// The copies of a film there are, for whoever plays it to pick one.
    var copies: CopyQuestion?

    func tell(_ title: String, _ text: String) { question = Question(title: title, text: text) }
    func close() { question = nil; copies = nil; leaving?.cancel(); undo = nil }

    /// What was just removed, for a few seconds.
    private(set) var undo: UndoOffer?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    func offer(_ words: String, _ symbol: String, action: String = tr("Undo"), _ back: @escaping () -> Void) {
        leaving?.cancel()
        withAnimation(Motion.open) { undo = UndoOffer(words: words, symbol: symbol, action: action, back: back) }
        AccessibilityNotification.Announcement(words).post()
        // With VoiceOver on, finding the button takes longer than seeing it.
        leaving = Task {
            guard (try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 20 : 6))) != nil else { return }
            withAnimation(Motion.close) { undo = nil }
        }
    }

    func takeBack() {
        guard let u = undo else { return }
        leaving?.cancel()
        withAnimation(Motion.close) { undo = nil }
        u.back()
    }
    /// Gone at once, where the player opens over it.
    func drop() { close() }
}

struct CopyQuestion: Identifiable {
    let id = UUID()
    let request: SourcesRequest
    let copies: [HeldCopy]
    var saving = false
    var online: (@MainActor () -> Void)?
}

/// Held by Settings' center for what is asked there.
struct SettingsDialog {
    var question: Question
    var letsGo = true
}

extension SettingsCenter {
    func confirm(_ title: String, _ text: String, _ action: String, danger: Bool = true, dismiss: String? = nil, _ go: @escaping () async -> Void) {
        dialog = SettingsDialog(question: Question(title: title, text: text, action: action, danger: danger, dismiss: dismiss, go: go))
    }

    func closeDialog() { dialog = nil }
}

extension View {
    /// Draws a question; put once, on the app's outermost view and on every sheet that may ask.
    func asks(_ q: Binding<Question?>) -> some View {
        alert(q.wrappedValue?.title ?? "", isPresented: Binding { q.wrappedValue != nil } set: { if !$0 { q.wrappedValue = nil } }, presenting: q.wrappedValue) { it in
            if let action = it.action {
                Button(action, role: it.danger ? .destructive : nil) { Task { await it.go() } }
                Button(it.dismiss ?? tr("common.cancel"), role: .cancel) {}
            } else { Button(tr("OK"), role: .cancel) {} }
        } message: { Text($0.text) }
    }
}
