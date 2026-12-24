import AppKit
import HarborKit
import SwiftUI

/// The sidebar's search field: over the places it searches everything, over Settings' pages Settings.
struct SearchWell<Field: View>: View {
    let filled: Bool
    let clear: () -> Void
    @ViewBuilder let field: Field

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted)
            field
            if filled {
                Button(action: clear) { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(tr("Clear"))
            }
        }
        .padding(.horizontal, 10)
    }
}

struct GlobalSearch: View {
    let model: AppModel
    @Bindable var search: SearchModel

    var body: some View {
        SearchWell(filled: !search.text.isEmpty) { search.text = ""; model.openSearch() } field: {
            KeenField(text: $search.text, hint: tr("Search"), rightToLeft: model.language == "ar", wants: model.searching,
                      began: { if !model.searching { model.openSearch() } }, submit: submit,
                      cancel: { search.escape(model, field: true) })
        }
        .frame(height: Chrome.button)
    }

    /// Return opens the best match, or the person whose name was typed.
    private func submit() {
        guard !search.isEmpty, let ai = model.browse?.ai else { return }
        if search.links.link != nil { search.links.play(); return }
        // With Shift, or while it is on already, the words are for the model.
        if ai.on || NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? []).contains(.shift) { withAnimation(Motion.quick) { ai.on = true }; ai.ask(); return }
        // What is looked at closer is already there: the keys go to it.
        if !search.panes.isEmpty { model.searching = false; return }
        search.remember()
        let q = search.text.trimmingCharacters(in: .whitespaces)
        let named = search.people.first { $0.name.caseInsensitiveCompare(q) == .orderedSame }
        if let p = search.person ?? named, search.person != nil || search.top?.name.caseInsensitiveCompare(q) != .orderedSame { search.show(.person(PersonModel(p))) } else if let t = search.top ?? search.groups.first?.items.first { model.open(t) }
    }
}

/// Opens the search page as soon as something is typed, and empties the field once it has gone.
struct SearchFollows: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        if model.active?.kid == false, let search = model.browse?.search {
            content
                .onChange(of: search.text) { _, t in if !t.isEmpty, model.pages.last?.page != .search { model.openSearch() } }
                .onChange(of: model.pages.contains { $0.page == .search }) { _, open in if !open { search.shut(); model.searching = false } }
        } else { content }
    }
}

/// A line to type in that has the keyboard whenever it is wanted there. AppKit's own field, asked
/// directly: SwiftUI's focus goes to whichever view asked last, and the page beneath asks as well.
struct KeenField: NSViewRepresentable {
    @Binding var text: String
    let hint: String
    let rightToLeft: Bool
    let wants: Bool
    /// It was clicked, or come to by Tab.
    let began: () -> Void
    let submit: () -> Void
    let cancel: () -> Void

    @MainActor final class Keeper: NSObject, NSTextFieldDelegate {
        var parent: KeenField
        private var asking: Task<Void, Never>?
        private var wanted = false

        init(_ parent: KeenField) { self.parent = parent }

        func follow(_ field: NSTextField) {
            guard parent.wants != wanted else { return }
            wanted = parent.wants
            asking?.cancel()
            if wanted { asking = Task { [weak self, weak field] in
                // What is on its way out gives the keyboard up a moment later, to nobody: asked for until it stays.
                for wait in [0, 30, 60, 120, 200, 300, 400] {
                    guard (try? await Task.sleep(for: .milliseconds(wait))) != nil, let self, let field, self.wanted else { return }
                    if field.currentEditor() == nil { Self.take(field) }
                }
            } } else { asking = Task { [weak self, weak field] in
                // Not in the middle of SwiftUI's update: the page closing in it would never finish leaving.
                await Task.yield()
                guard !Task.isCancelled, let self, let field, !self.wanted, field.currentEditor() != nil else { return }
                field.window?.makeFirstResponder(nil)
            } }
        }

        private static func take(_ field: NSTextField) {
            guard field.window?.makeFirstResponder(field) == true, let editor = field.currentEditor() else { return }
            editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }

        func controlTextDidChange(_ note: Notification) {
            if let f = note.object as? NSTextField, f.stringValue != parent.text { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)): parent.submit()
            case #selector(NSResponder.cancelOperation(_:)): parent.cancel()
            default: return false
            }
            return true
        }
    }

    final class Field: NSTextField {
        var began: () -> Void = {}
        /// A window hands its keyboard to the first field it finds when a page lets go of it. Only a
        /// click, Tab, or the app itself brings anyone here.
        var asked = false
        override var acceptsFirstResponder: Bool {
            guard !asked, let e = NSApp.currentEvent else { return asked }
            return e.type == .leftMouseDown || (e.type == .keyDown && e.keyCode == 48)
        }
        override func becomeFirstResponder() -> Bool {
            let mine = super.becomeFirstResponder()
            if mine {
                (currentEditor() as? NSTextView)?.insertionPointColor = .white
                Task { [began] in began() }
            }
            return mine
        }
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height) }
    }

    func makeCoordinator() -> Keeper { Keeper(self) }

    func makeNSView(context: Context) -> Field {
        let f = Field()
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 13); f.textColor = NSColor(Theme.ink)
        f.usesSingleLineMode = true; f.lineBreakMode = .byTruncatingTail; f.cell?.isScrollable = true
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.delegate = context.coordinator
        return f
    }

    func updateNSView(_ f: Field, context: Context) {
        context.coordinator.parent = self
        f.began = began; f.asked = wants
        if f.stringValue != text { f.stringValue = text }
        if f.placeholderAttributedString?.string != hint {
            f.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.foregroundColor: NSColor(Theme.inkSubtle), .font: NSFont.systemFont(ofSize: 13)])
        }
        f.setAccessibilityLabel(hint)
        f.alignment = rightToLeft ? .right : .left
        f.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
        context.coordinator.follow(f)
    }
}
