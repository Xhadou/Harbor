import HarborKit
import SwiftUI

// Heads, fields and codes of the pages that ask for something: Settings, a forgotten PIN, a child's time.

struct GateHead: View {
    var symbol: String?
    let title: String
    var text: String?

    var body: some View {
        VStack(spacing: 12) {
            if let symbol { NavigationMark(symbol: symbol, size: 36).font(.largeTitle).foregroundStyle(Theme.inkMuted).padding(.bottom, 4).accessibilityHidden(true) } else { HarborMark().padding(.bottom, 8) }
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader).contentTransition(.opacity)
            if let text { Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).contentTransition(.opacity) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

/// A field to type in, with what is wrong with it under it.
struct GateBox<Field: View>: View {
    var wrong: String?
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            field.font(.body).fieldSide().padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 54).background(Theme.elevated, in: .rect(cornerRadius: 16))
            if let wrong { Text(wrong).font(.footnote).foregroundStyle(Theme.danger).padding(.horizontal, 18).transition(.opacity) }
        }
        .animation(Motion.quick, value: wrong)
    }
}

struct GateWhy: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(Theme.danger).multilineTextAlignment(.center).frame(maxWidth: .infinity).transition(.opacity) }
}

/// A code to read off, or to copy.
struct GateCodeBox: View {
    let code: String
    /// Copied by its button alone: what is picked out by hand goes to the owner's other devices too.
    var secret = false
    var body: some View {
        ZStack { if secret { words } else { words.textSelection(.enabled) } }
            .environment(\.layoutDirection, .leftToRight).padding(18).frame(maxWidth: .infinity).background(Theme.elevated, in: .rect(cornerRadius: 16))
    }

    private var words: some View { Text(code).font(.title3.weight(.semibold).monospaced()).minimumScaleFactor(0.6).multilineTextAlignment(.center) }
}

/// Covers what is under it once the app isn't in front: the phone keeps a picture of it for its list of open apps.
private struct HiddenAway: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View { content.overlay { if phase != .active { Theme.canvas.ignoresSafeArea() } } }
}
extension View { func hiddenAway() -> some View { modifier(HiddenAway()) } }

struct CopyButton: View {
    let text: String
    var words = tr("Copy code")
    var secret = false
    @State private var copied = 0
    var body: some View {
        Button(copied > 0 ? tr("Copied") : words, systemImage: copied > 0 ? "checkmark" : "doc.on.doc") { if secret { System.copy(secret: text, seconds: 120) } else { System.copy(text) }; copied += 1 }
            .contentTransition(.symbolEffect(.replace)).animation(Motion.quick, value: copied > 0)
            .task(id: copied) { if copied > 0, (try? await Task.sleep(for: .seconds(1.5))) != nil { copied = 0 } }
    }
}
