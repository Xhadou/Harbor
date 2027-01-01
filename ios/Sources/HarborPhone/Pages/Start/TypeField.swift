import SwiftUI

/// What a step is typed into. The system's own field: the keyboard goes straight from one step's to the next one's,
/// where SwiftUI's lets go of it when Return is pressed and when its step leaves.
struct TypeField: UIViewRepresentable {
    enum Kind { case username, password, newPassword, key }

    let label: String
    @Binding var text: String
    let kind: Kind
    let hidden: Bool
    /// Return sends it.
    let last: Bool
    /// What it held, and what was made of that: how it is to stand here.
    var shape: ((String, String) -> String)?
    let me: GatePage
    /// Whose field has the keyboard, or is to have it.
    @Binding var typing: GatePage?
    let go: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Box {
        let box = Box(), f = box.field
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        f.accessibilityLabel = label
        f.adjustsFontForContentSizeCategory = true
        f.textColor = UIColor(Theme.ink)
        f.tintColor = UIColor(Theme.ink)
        f.keyboardAppearance = .dark
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.smartDashesType = .no
        f.smartQuotesType = .no
        f.autocapitalizationType = kind == .key ? .allCharacters : .none
        f.returnKeyType = last ? .go : .next
        switch kind {
        case .username: f.textContentType = .username; f.keyboardType = .asciiCapable
        case .password: f.textContentType = .password
        case .newPassword: f.textContentType = .newPassword
        case .key: f.keyboardType = .asciiCapable
        }
        f.text = text
        context.coordinator.said = [text]
        f.isSecureTextEntry = hidden
        return box
    }

    func updateUIView(_ box: Box, context: Context) {
        context.coordinator.of = self
        let f = box.field, keyed = kind == .key && !text.isEmpty, right = context.environment.layoutDirection == .rightToLeft && !keyed
        // The page may be some letters behind: only what was never said here comes from elsewhere.
        let c = context.coordinator
        if let i = c.said.lastIndex(of: text) { c.said.removeFirst(i) } else { c.said = [text]; c.put(text, in: f) }
        if f.isSecureTextEntry != hidden {
            f.isSecureTextEntry = hidden
            // Covered again, the next letter would take the place of all that is there.
            if hidden, f.isFirstResponder, let now = f.text, !now.isEmpty { f.text = nil; f.insertText(now) }
        }
        let body = UIFont.preferredFont(forTextStyle: .body)
        f.font = keyed ? UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: 16, weight: .regular)) : body
        f.semanticContentAttribute = right ? .forceRightToLeft : .forceLeftToRight
        f.textAlignment = right ? .right : .left
        f.attributedPlaceholder = NSAttributedString(string: label, attributes: [.foregroundColor: UIColor(Theme.inkMuted), .font: body])
        box.wants = typing == me && !context.environment.isCovered
        if box.wants { box.take() } else if typing == nil, f.isFirstResponder { f.resignFirstResponder() }
    }

    func sizeThatFits(_ size: ProposedViewSize, uiView: Box, context: Context) -> CGSize? {
        CGSize(width: size.replacingUnspecifiedDimensions().width, height: max(44, uiView.field.intrinsicContentSize.height))
    }

    /// Not the field itself, which would let go of the keyboard as soon as its step is out of use.
    final class Box: UIView {
        let field = UITextField()
        var wants = false

        override init(frame: CGRect) { super.init(frame: frame); addSubview(field) }
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() { super.layoutSubviews(); field.frame = bounds; take() }

        /// Takes the keyboard over, once there is a place to type at.
        func take() { if wants, window != nil, !bounds.isEmpty, !field.isFirstResponder { field.becomeFirstResponder() } }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var of: TypeField
        /// What the page was told, from what it last came back with on.
        var said: [String] = []
        init(_ of: TypeField) { self.of = of }

        @objc func changed(_ f: UITextField) {
            var now = f.text ?? ""
            if let shaped = of.shape?(said.last ?? "", now), shaped != now { now = shaped; put(now, in: f) }
            guard now != said.last else { return }
            said.append(now)
            of.text = now
        }
        /// The cursor would stay where it was, before the last letter.
        func put(_ text: String, in f: UITextField) {
            f.text = text
            f.selectedTextRange = f.textRange(from: f.endOfDocument, to: f.endOfDocument)
        }
        func textFieldShouldReturn(_ f: UITextField) -> Bool { of.go(); return false }
        func textFieldDidBeginEditing(_ f: UITextField) { if of.typing != of.me { of.typing = of.me } }
        func textFieldDidEndEditing(_ f: UITextField) {
            (f.superview as? Box)?.wants = false
            if of.typing == of.me { of.typing = nil }
        }
    }
}

/// The other half of a sign-in, unseen beside the field that is asked for: AutoFill pairs a name with a password, and
/// what it puts here is kept for its own step.
struct PairedField: UIViewRepresentable {
    @Binding var text: String
    let kind: UITextContentType

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.textContentType = kind
        f.isSecureTextEntry = kind == .password
        // Never the user's to type in; AutoFill still reads and writes it.
        f.isUserInteractionEnabled = false
        f.isAccessibilityElement = false
        f.alpha = 0.02
        f.textColor = .clear
        f.addTarget(context.coordinator, action: #selector(Coordinator.filled), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.of = self
        if f.text != text { f.text = text }
    }

    final class Coordinator: NSObject {
        var of: PairedField
        init(_ of: PairedField) { self.of = of }
        @objc func filled(_ f: UITextField) { if let now = f.text, !now.isEmpty { of.text = now } }
    }
}
