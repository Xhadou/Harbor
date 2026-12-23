import HarborKit
import SwiftUI

// What the sign-in page's panel is made of: the account menu's look (panel-kit.ts, fields.tsx).

enum GateFocus: Hashable { case username, password, again, block(Int) }

/// Puts the keyboard in the first thing still to be typed. Again after the screen before has gone:
/// until then it still has the keyboard.
struct FirstField: ViewModifier {
    var field: FocusState<GateFocus?>.Binding
    let first: () -> GateFocus

    func body(content: Content) -> some View {
        content.task {
            for wait in [0, 60, 400] {
                guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
                if field.wrappedValue == nil { field.wrappedValue = first() }
            }
        }
    }
}

struct GateRule: View {
    var body: some View { Rectangle().fill(PanelLook.edgeSoft).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 6).accessibilityHidden(true) }
}

/// The panel's title and what it is for.
struct PanelHead: View {
    var icon: LineIcon?
    let title: String
    var text: String?
    var padded = true

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let icon { icon.image.foregroundStyle(Theme.ink).frame(width: 36, height: 36).background(Theme.ink.opacity(0.07), in: .circle) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if let text { Text(text).modifier(GateSmall()) }
            }
            .frame(maxWidth: .infinity, minHeight: icon == nil ? nil : 36, alignment: text == nil ? .leading : .topLeading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, padded ? 10 : 0).padding(.top, padded ? 8 : 0).padding(.bottom, padded ? 10 : 0)
    }
}

struct GateSmall: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 11.5)).lineSpacing(2).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GateLabel: View {
    let text: String
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .bold)).textCase(.uppercase).tracking(direction == .rightToLeft ? 0 : 1.7).foregroundStyle(Theme.inkSubtle)
    }
}

struct GateNote: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.danger.opacity(0.1), in: .rect(cornerRadius: 8)).transition(.opacity)
    }
}

struct GateCode: View {
    let code: String
    var body: some View {
        Text(code).font(.system(size: 15, weight: .semibold, design: .monospaced)).tracking(1.4).foregroundStyle(Theme.ink).textSelection(.enabled)
            .multilineTextAlignment(.center).environment(\.layoutDirection, .leftToRight)
    }
}

/// The soft ground a field stands on; brighter while it is typed in.
struct GateWell: ViewModifier {
    let lit: Bool
    var inset: CGFloat = 12

    func body(content: Content) -> some View {
        content.padding(.horizontal, inset).frame(height: 36).frame(maxWidth: .infinity)
            .background(Theme.ink.opacity(lit ? 0.08 : 0.05), in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(lit ? Theme.ink.opacity(0.32) : PanelLook.edgeSoft, lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: lit)
    }
}

/// A field with its name above it; a password has an eye that shows it.
struct GateField: View {
    enum Kind { case plain, username, password, newPassword }

    let label: String
    @Binding var text: String
    var placeholder = ""
    let kind: Kind
    let me: GateFocus
    var focus: FocusState<GateFocus?>.Binding
    /// What is wrong with it.
    var wrong: String?
    let submit: () -> Void
    @State private var shown = false
    @State private var over = false

    private var secret: Bool { kind == .password || kind == .newPassword }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GateLabel(text: label)
            HStack(spacing: 0) {
                Group { if secret, !shown { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) } }
                    .textFieldStyle(.plain).fieldSide().autocorrectionDisabled().tint(Theme.ink).font(.system(size: 13.5))
                    .textContentType(kind == .username ? .username : kind == .password ? .password : kind == .newPassword ? .newPassword : nil)
                    .focused(focus, equals: me).onSubmit(submit).accessibilityLabel(label)
                if secret { eye }
            }
            .modifier(GateWell(lit: focus.wrappedValue == me))
            if let wrong { Text(wrong).font(.system(size: 11.5)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
        }
    }

    private var eye: some View {
        Button {
            let typing = focus.wrappedValue == me
            shown.toggle()
            // The other kind of field is another view: it takes the keyboard over.
            if typing { Task { focus.wrappedValue = me } }
        } label: {
            (shown ? LineIcon.unseen : .seen).image.foregroundStyle(over ? Theme.ink : Theme.inkSubtle).frame(width: 28, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.trailing, -8).onHover { over = $0 }
        .help(shown ? tr("Hide password") : tr("Show password")).accessibilityLabel(shown ? tr("Hide password") : tr("Show password"))
    }
}

/// The panel's two sides; the ground glides from one to the other.
struct GateSwitch<Value: Hashable>: View {
    let options: [(Value, String)]
    let picked: Value
    let pick: (Value) -> Void
    @Namespace private var space

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { value, label in
                let on = value == picked
                Button { pick(value) } label: {
                    Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.inkSubtle).lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 28)
                        .background { if on { RoundedRectangle(cornerRadius: 6).fill(Theme.ink.opacity(0.13)).shadow(color: .black.opacity(0.3), radius: 1, y: 1).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 8))
    }
}

/// The one thing the panel asks for.
struct GateAction: View {
    let title: String
    var icon: LineIcon?
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.mini) } else if let icon { icon.image.resizable().frame(width: 15, height: 15).flipsForRightToLeftLayoutDirection(true) }
                Text(title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GateActionStyle()).keyboardShortcut(.defaultAction).allowsHitTesting(!busy)
    }
}

private struct GateActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).frame(minHeight: 36)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.16 : over && enabled ? 0.12 : 0.07), in: .rect(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.4).contentShape(Rectangle()).onHover { over = $0 }
            .animation(.easeOut(duration: 0.15), value: over).animation(.easeOut(duration: 0.15), value: enabled)
    }
}

/// A quiet companion to it: no ground until the pointer is over it.
struct GateQuietStyle: ButtonStyle {
    var wide = false
    /// The small one in the panel's corner.
    var corner = false
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13.5, weight: .medium)).foregroundStyle(over ? Theme.ink : corner ? Theme.inkSubtle : Theme.inkMuted)
            .padding(.horizontal, corner ? 0 : 10).frame(maxWidth: wide ? .infinity : nil, minHeight: corner ? 28 : 32)
            .background(Theme.raised.opacity(over ? configuration.isPressed ? 0.7 : 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

struct GateLinkStyle: ButtonStyle {
    var small = false
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: small ? 11.5 : 12, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.inkSubtle)
            .padding(.horizontal, 4).frame(minHeight: small ? 16 : 28).contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}
