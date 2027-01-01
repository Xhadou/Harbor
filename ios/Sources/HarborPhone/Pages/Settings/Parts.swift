import HarborKit
import SwiftUI

/// A line's name with a quiet one under it.
struct Line: View {
    let title: String
    var text: String?
    var danger = false
    init(_ title: String, _ text: String? = nil, danger: Bool = false) { self.title = title; self.text = text; self.danger = danger }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(danger ? Theme.danger : Theme.ink)
            if let text, !text.isEmpty { Text(text).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        // The line between two rows begins under the names, not under a picture's letter.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// What stands under a group of lines.
struct Foot: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(Theme.inkMuted) }
}

/// What a line stands at, before the arrow that leads on: under its name where there is no room beside it.
struct Standing: View {
    let title: String
    let now: String?
    init(_ title: String, _ now: String?) { self.title = title; self.now = now }
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if type.isAccessibilitySize { Line(title, now) } else {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if let now { Text(now).foregroundStyle(Theme.inkMuted).lineLimit(1).contentTransition(.opacity) }
            }
        }
    }
}

/// A page on the web, outside Loaf.
struct WebRow: View {
    let title: String
    var text: String?
    let page: String

    var body: some View {
        Button { if let u = URL(string: page) { System.open(u) } } label: {
            HStack { Line(title, text); NavigationMark(symbol: "arrow.up.forward", size: 20).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSubtle).accessibilityHidden(true) }
        }
        .accessibilityAddTraits(.isLink)
    }
}

/// A row that asks for a short word of its own while it works.
struct WorkRow: View {
    let title: String
    var text: String?
    var danger = false
    let go: () async -> Void
    @State private var busy = false

    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Task { await go(); busy = false }
        } label: { HStack { Line(title, text, danger: danger); if busy { ProgressView() } } }
    }
}

/// A picker's words with its value beside them: next to more than a few the system puts the value under them, further in.
private struct Beside<Menu: View>: View {
    let title: String
    let text: String?
    /// What it stands at, where that can take more than a line: under large words the system's own row cuts it off.
    let value: String?
    let menu: Menu
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if !type.isAccessibilitySize { HStack(spacing: 8) { Line(title, text); menu.labelsHidden().fixedSize() } } else if let value {
            SwiftUI.Menu { menu.pickerStyle(.inline).labelsHidden() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Line(title, text)
                    HStack(spacing: 8) { Text(value); Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .foregroundStyle(Theme.ink).accessibilityLabel(title).accessibilityValue(value)
        } else { menu }
    }
}

/// A search without results, in the app's language: the system's own page has the phone's.
struct Unfound: View {
    let query: String
    var body: some View { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": query])) }
}

/// How one of a profile's things stands: its own, or the primary's.
struct WhosePicker: View {
    let own: Bool
    let title: String
    let pick: (Bool) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        if let main = app.primary, !app.isMain {
            Picker(title, selection: Binding { own } set: { if $0 != own { pick($0) } }) {
                Text(tr("Use {name}'s", ["name": main.name])).tag(false)
                Text(tr("Use my own")).tag(true)
            }
        }
    }
}

/// Text fields take the side they start from off the phone's language, not the app's: here it is said outright.
private struct FieldSide: ViewModifier {
    @Environment(\.layoutDirection) private var way
    func body(content: Content) -> some View { content.multilineTextAlignment(way == .rightToLeft ? .trailing : .leading).environment(\.layoutDirection, .leftToRight) }
}

extension View {
    func fieldSide() -> some View { modifier(FieldSide()) }

    func beside(_ title: String, _ text: String? = nil, at value: String? = nil) -> some View { Beside(title: title, text: text, value: value, menu: self) }

    /// The system's grouped list, as every page of Settings has it.
    func settingsList() -> some View { listStyle(.insetGrouped).toggleStyle(.ink).pickerStyle(.menu).navigationBarTitleDisplayMode(.inline) }

    /// What Settings says went wrong, or right, over the foot of a sheet.
    func tells(_ app: AppModel) -> some View {
        overlay(alignment: .bottom) {
            if let n = app.center.note {
                Text(n.text).font(.subheadline.weight(.medium)).foregroundStyle(n.bad ? Theme.danger : Theme.ink).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: .rect(cornerRadius: 22)).padding(.horizontal, Theme.inset).padding(.bottom, 12)
                    .transition(.opacity.combined(with: .offset(y: 12))).task(id: n.text) { System.announce(n.text) }
            }
        }
    }
}
