import AppKit
import HarborKit
import SwiftUI

// What the steps of the sign-in page are made of.

/// Which step of the page is up, and what the keyboard is in.
enum GatePage: Hashable {
    case ask(GateDesk.Place), checking, code(String), key(KeyDesk.At)
}

enum StepLook {
    /// As wide as a field and what stands under it.
    static let column: CGFloat = 400
    static let field: CGFloat = 54
}

/// A step's question, large, and a line or two under it.
struct StepHead: View {
    let title: String
    var text: String?

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 37, weight: .bold)).tracking(-0.6).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader).stepPart(0)
            if let text { StepText(text).stepPart(1) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

struct StepText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 15)).lineSpacing(3).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 500)
    }
}

/// The one thing to type, with the arrow that carries on. Return does the same.
struct StepField: View {
    enum Kind { case username, password, newPassword, key }

    let label: String
    @Binding var text: String
    let kind: Kind
    let me: GatePage
    var focus: FocusState<GatePage?>.Binding
    /// What is typed will do.
    let lit: Bool
    var busy = false
    let go: () -> Void
    /// Has come in, and says what it is for: the system's offer of passwords stays where the field was as it was asked for.
    @State private var stands = false
    @State private var shown = false
    @State private var over = false
    @State private var overEye = false

    private static let picked = NSColor(white: 1, alpha: 0.25)
    private var secret: Bool { kind == .password || kind == .newPassword }

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if secret, !shown { SecureField("", text: $text, prompt: prompt) } else { TextField("", text: $text, prompt: prompt) }
            }
            .textFieldStyle(.plain).fieldSide().autocorrectionDisabled().tint(Theme.ink)
            .font(kind == .key && !text.isEmpty ? .system(size: 16, design: .monospaced) : .system(size: 17)).foregroundStyle(Theme.ink)
            .textContentType(stands ? type : nil)
            .environment(\.layoutDirection, kind == .key && !text.isEmpty ? .leftToRight : direction)
            .focused(focus, equals: me).onSubmit(go).accessibilityLabel(label)
            // A password's caret and selection don't take the tint.
            .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { n in
                guard let t = n.object as? NSTextView, t.delegate is NSSecureTextField, t.insertionPointColor != .white || t.selectedTextAttributes[.backgroundColor] as? NSColor != Self.picked else { return }
                t.insertionPointColor = .white
                t.selectedTextAttributes = [.backgroundColor: Self.picked]
            }
            if secret { eye }
            arrow
        }
        .padding(.leading, 20).padding(.trailing, 9).frame(height: StepLook.field)
        .background(Theme.ink.opacity(focus.wrappedValue == me ? 0.11 : 0.075), in: .rect(cornerRadius: 17, style: .continuous))
        .contentShape(.rect(cornerRadius: 17)).onTapGesture { focus.wrappedValue = me }
        .animation(.easeOut(duration: 0.2), value: focus.wrappedValue == me)
        .task { await stand() }
    }

    @Environment(\.layoutDirection) private var direction
    private func stand() async {
        guard (try? await Task.sleep(for: .milliseconds(620))) != nil else { return }
        stands = true
        try? await Task.sleep(for: .milliseconds(40))
        // The offer is only made to a field that takes the keyboard; not in the middle of typing.
        guard type != nil, text.isEmpty, focus.wrappedValue == me, let t = NSApp.keyWindow?.firstResponder as? NSTextView, let f = t.delegate as? NSTextField, let w = f.window else { return }
        w.makeFirstResponder(nil)
        w.makeFirstResponder(f)
    }

    private var type: NSTextContentType? {
        switch kind {
        case .username: .username
        case .password: .password
        case .newPassword: .newPassword
        case .key: nil
        }
    }
    private var prompt: Text { Text(label).foregroundStyle(Theme.inkSubtle) }

    private var arrow: some View {
        Button(action: go) {
            ZStack {
                Circle().fill(Theme.ink.opacity(busy ? 0 : lit ? over ? 0.86 : 1 : 0.1))
                Image(systemName: "arrow.forward").font(.system(size: 15, weight: .semibold)).foregroundStyle(lit ? Theme.canvas : Theme.inkSubtle).opacity(busy ? 0 : 1)
                if busy { ProgressView().controlSize(.small).transition(.opacity) }
            }
            .frame(width: 36, height: 36).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(text.isEmpty).allowsHitTesting(!busy).onHover { over = $0 }
        .animation(.easeOut(duration: 0.2), value: lit).animation(.easeOut(duration: 0.2), value: busy).animation(.easeOut(duration: 0.15), value: over)
        .help(tr("Continue")).accessibilityLabel(busy ? tr("Checking…") : tr("Continue"))
    }

    private var eye: some View {
        Button {
            let typing = focus.wrappedValue == me
            shown.toggle()
            // The other kind of field is another view: it takes the keyboard over.
            if typing { Task { focus.wrappedValue = me } }
        } label: {
            (shown ? LineIcon.unseen : .seen).image.foregroundStyle(overEye ? Theme.ink : Theme.inkSubtle).frame(width: 32, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { overEye = $0 }.animation(.easeOut(duration: 0.15), value: overEye)
        .help(shown ? tr("Hide password") : tr("Show password")).accessibilityLabel(shown ? tr("Hide password") : tr("Show password"))
    }
}

/// The recovery key, put into its blocks while it grows; taking a letter off leaves the rest alone.
struct StepKeyField: View {
    @Binding var key: RecoveryKeyBlocks
    let me: GatePage
    var focus: FocusState<GatePage?>.Binding
    var busy = false
    let go: () -> Void
    @State private var typed: String

    init(key: Binding<RecoveryKeyBlocks>, me: GatePage, focus: FocusState<GatePage?>.Binding, busy: Bool, go: @escaping () -> Void) {
        _key = key
        self.me = me
        self.focus = focus
        self.busy = busy
        self.go = go
        _typed = State(initialValue: Self.shown(key.wrappedValue))
    }

    var body: some View {
        StepField(label: tr("Recovery key"), text: $typed, kind: .key, me: me, focus: focus, lit: key.isWhole, busy: busy, go: go)
            .onChange(of: typed) { old, new in
                var blocks = RecoveryKeyBlocks()
                _ = blocks.paste(new)
                if blocks != key { key = blocks }
                let tidy = Self.shown(blocks)
                if new.count > old.count, new.hasPrefix(old) || new.count > old.count + 1, tidy != new { typed = tidy }
            }
            // Put in by the button under it, or gone with the form.
            .onChange(of: key) { _, new in
                var mine = RecoveryKeyBlocks()
                _ = mine.paste(typed)
                if mine != new { typed = Self.shown(new) }
            }
    }

    private static func shown(_ k: RecoveryKeyBlocks) -> String { k.blocks.filter { !$0.isEmpty }.joined(separator: "-") }
}

/// The rule for what is typed, and in its place what is wrong with it. One line is kept free, so that nothing under it moves.
struct StepWord: View {
    var rule: String?
    var trouble: String?

    var body: some View {
        ZStack(alignment: .top) {
            if let trouble { words(trouble).foregroundStyle(Theme.danger).id(trouble).transition(.opacity) } else if let rule { words(rule).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
        }
        .frame(maxWidth: 480, minHeight: 18, alignment: .top)
        .animation(Motion.quick, value: trouble)
        .onChange(of: trouble) { _, new in if let new { AccessibilityNotification.Announcement(new).post() } }
    }

    private func words(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).lineSpacing(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

/// The quiet words under a field.
struct StepLinkStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .medium)).foregroundStyle(over && enabled ? Theme.ink : Theme.inkMuted)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .padding(.horizontal, 12).frame(minHeight: 32).contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

/// The one thing to press on a step where nothing is typed.
struct StepButton: View {
    let title: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(busy ? 0 : 1)
                if busy { ProgressView().controlSize(.small).environment(\.colorScheme, .light).transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.2), value: busy)
        }
        .buttonStyle(StepButtonStyle()).keyboardShortcut(.defaultAction).allowsHitTesting(!busy)
        .accessibilityLabel(busy ? tr("Checking…") : title)
    }
}

private struct StepButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold)).foregroundStyle(enabled ? Theme.canvas : Theme.inkSubtle)
            .padding(.horizontal, 30).frame(minWidth: 220, minHeight: 48)
            .background(Theme.ink.opacity(!enabled ? 0.1 : configuration.isPressed ? 0.7 : over ? 0.86 : 1), in: .capsule)
            .contentShape(.capsule).onHover { over = $0 }
            .animation(.easeOut(duration: 0.15), value: over).animation(.easeOut(duration: 0.2), value: enabled)
    }
}

/// How far along this is.
struct StepDots: View {
    let count: Int, at: Int

    var body: some View {
        HStack(spacing: 9) {
            ForEach(0..<count, id: \.self) { i in
                Circle().fill(Theme.ink.opacity(i == at ? 0.9 : 0.22)).frame(width: 6, height: 6).transition(.opacity)
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Step {n} of {total}", ["n": at + 1, "total": count]))
    }
}

/// A code to read off.
struct StepCode: View {
    let code: String
    var body: some View {
        Text(code).font(.system(size: 22, weight: .semibold, design: .monospaced)).tracking(1.4).foregroundStyle(Theme.ink).textSelection(.enabled)
            .multilineTextAlignment(.center).environment(\.layoutDirection, .leftToRight)
    }
}

/// What making an account agrees to, with both documents a press away (account-terms.tsx).
struct AccountTerms: View {
    var body: some View {
        Text(words).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.inkSubtle).tint(Theme.inkMuted)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    /// The names go in as links, wherever the language puts them.
    private var words: AttributedString {
        let said = tr("By creating an account you agree to the {terms} and the {privacy}.", ["terms": "{terms}", "privacy": "{privacy}"])
        var out = AttributedString(said)
        for (mark, name, page) in [("{terms}", tr("Terms of Use"), HarborPages.terms), ("{privacy}", tr("Privacy Policy"), HarborPages.privacy)] {
            guard let at = out.range(of: mark) else { continue }
            var link = AttributedString(name)
            link.link = URL(string: page)
            link.underlineStyle = .single
            link.font = .system(size: 13, weight: .medium)
            out.replaceSubrange(at, with: link)
        }
        return out
    }
}
