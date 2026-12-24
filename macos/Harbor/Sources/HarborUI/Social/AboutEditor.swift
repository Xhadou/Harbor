import HarborKit
import SwiftUI

/// The words about oneself, with buttons for their marks and a look at how they come out (about-editor.tsx).
struct AboutEditor: View {
    let model: AppModel
    @Binding var text: String
    var field: FocusState<EditProfileScreen.Field?>.Binding
    let most: Int
    let escape: () -> Void
    @State private var picked: TextSelection?
    @State private var preview = false
    @State private var asking: AboutMark?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            tools
            if let a = asking, let ask = a.ask {
                AddressPrompt(mark: a, ask: ask, field: field, insert: insert) { withAnimation(Motion.quick) { asking = nil }; field.wrappedValue = .about }
                    .id(a).transition(.opacity.combined(with: .move(edge: .top)))
            }
            ZStack(alignment: .topLeading) {
                if preview { shown.transition(.opacity) } else { editor.transition(.opacity) }
            }
        }
        .padding(8)
        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
    }

    private var tools: some View {
        HStack(alignment: .top, spacing: 8) {
            FlowLine(spacing: 2) {
                ForEach(AboutMark.allCases, id: \.self) { m in
                    Button { press(m) } label: { Image(systemName: Self.sign(m)).font(.system(size: 13.5, weight: .medium)) }
                        .buttonStyle(ToolButton()).help(tr(m.label)).accessibilityLabel(tr(m.label))
                        .disabled(preview && !m.asks)
                }
            }
            Spacer(minLength: 0)
            Button(preview ? tr("Edit") : tr("Preview"), systemImage: preview ? "pencil" : "eye") {
                withAnimation(Motion.quick) { preview.toggle(); asking = nil }
                field.wrappedValue = preview ? nil : .about
            }
            .buttonStyle(PillButton()).fixedSize()
        }
    }

    private var editor: some View {
        TextEditor(text: $text, selection: $picked).font(.system(size: 14)).foregroundStyle(Theme.ink).scrollContentBackground(.hidden).focused(field, equals: .about)
            .frame(height: 150)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(tr("Show off. [b]bold[/b], [color=gold]color[/color], [youtube]link[/youtube], [img]https://...[/img] and more."))
                        .font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 5).allowsHitTesting(false)
                }
            }
            .onChange(of: text) { _, s in if s.count > most { text = String(s.prefix(most)) } }
            .onExitCommand(perform: escape)
            .accessibilityLabel(tr("About"))
    }

    private var shown: some View {
        let words = MarkedText(text)
        return Group {
            if words.isEmpty { Text(tr("Nothing to preview yet.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkSubtle) } else { AboutText(model: model, words: words, still: true) }
        }
        .padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
    }

    // MARK: Putting marks in

    /// What is selected, or where the caret stands: the end of the text when it was never in it.
    private var range: Range<String.Index> {
        if case .selection(let r)? = picked?.indices, r.upperBound <= text.endIndex { return r }
        return text.endIndex..<text.endIndex
    }

    private func press(_ m: AboutMark) {
        if m.asks { withAnimation(Motion.quick) { preview = false; asking = asking == m ? nil : m }; return }
        put(m.put(into: text, range, stand: m.stand.map { tr($0) } ?? "", most: most))
    }

    private func insert(_ built: String) { put(AboutMark.insert(built, into: text, at: range.lowerBound, most: most)) }

    private func put(_ new: (text: String, caret: String.Index)) {
        text = new.text
        field.wrappedValue = .about
        // The field has the new words first.
        model.nextFrame { picked = TextSelection(insertionPoint: new.caret) }
    }

    private static func sign(_ m: AboutMark) -> String {
        switch m {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .strike: "strikethrough"
        case .quote: "text.quote"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .list: "list.bullet"
        case .link: "link"
        case .picture: "photo"
        case .youtube: "play.rectangle"
        case .spotify: "music.note"
        }
    }
}

private struct ToolButton: ButtonStyle {
    @State private var over = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(over && enabled ? Theme.ink : Theme.inkMuted).opacity(enabled ? 1 : 0.4)
            .frame(width: 30, height: 30).background(Theme.ink.opacity(configuration.isPressed ? 0.17 : over && enabled ? 0.1 : 0), in: .rect(cornerRadius: 7))
            .contentShape(Rectangle()).onHover { over = $0 }.animation(Motion.quick, value: over)
    }
}

/// Asks for the address of what is put in (embed-prompt.tsx).
private struct AddressPrompt: View {
    let mark: AboutMark
    let ask: AboutMark.Ask
    var field: FocusState<EditProfileScreen.Field?>.Binding
    let insert: (String) -> Void
    let close: () -> Void
    @State private var address = ""
    @State private var tried = false

    var body: some View {
        let built = mark.built(address), bad = tried && !address.trimmingCharacters(in: .whitespaces).isEmpty && built == nil
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr(ask.title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }.buttonStyle(ToolButton()).help(tr("Cancel")).accessibilityLabel(tr("Cancel"))
            }
            HStack(spacing: 8) {
                TextField(ask.placeholder, text: $address).textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(.system(size: 14)).focused(field, equals: .address)
                    .onSubmit(commit).onExitCommand(perform: close)
                    .padding(.horizontal, 12).frame(height: 36).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                    .accessibilityLabel(tr(ask.title))
                Button(tr("Insert"), systemImage: "checkmark", action: commit).buttonStyle(PillButton(on: true, large: true)).disabled(built == nil).opacity(built == nil ? 0.4 : 1)
            }
            Text(bad ? tr(ask.bad) : tr(ask.hint)).font(Typeface.small).foregroundStyle(bad ? Theme.danger : Theme.inkSubtle)
        }
        .padding(10).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
        .animation(Motion.quick, value: bad)
        .task { field.wrappedValue = .address }
        .onChange(of: field.wrappedValue) { old, _ in if old == .address { tried = true } }
    }

    private func commit() {
        tried = true
        guard let built = mark.built(address) else { return }
        close()
        insert(built)
    }
}
