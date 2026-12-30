import HarborKit
import SwiftUI

// What the steps of the sign-in page are made of.

/// A step's question, large, and what stands under it.
struct StepHead<Under: View>: View {
    let title: String
    @ViewBuilder let under: Under
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 30

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                words(1, " ")
                // Rather a little smaller than on a second line, and as high all the same.
                ViewThatFits(in: .horizontal) {
                    words(1, title).lineLimit(1)
                    words(0.93, title).lineLimit(1)
                    words(0.86, title).lineLimit(1)
                    words(1, title)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isHeader).stepPart(0)
            under.stepPart(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func words(_ scale: CGFloat, _ text: String) -> some View {
        Text(verbatim: text).font(.system(size: min(size, 46) * scale, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct StepText: View {
    let text: String
    let tone: Color
    init(_ text: String, _ tone: Color = Theme.inkMuted) { self.text = text; self.tone = tone }
    var body: some View {
        Text(text).font(.subheadline).lineSpacing(2).foregroundStyle(tone).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

/// The one thing to type, with the arrow that carries on. Return does the same.
struct StepField: View {
    let label: String
    @Binding var text: String
    let kind: TypeField.Kind
    let me: GatePage
    @Binding var typing: GatePage?
    /// Nothing is asked for after it.
    var last = false
    var shape: ((String, String) -> String)?
    /// What is typed will do.
    let lit: Bool
    var busy = false
    let go: () -> Void
    @State private var shown = false

    var body: some View {
        let here = typing == me, secret = kind == .password || kind == .newPassword
        HStack(spacing: 2) {
            TypeField(label: label, text: $text, kind: kind, hidden: secret && !shown, last: last, shape: shape, me: me, typing: $typing, go: go)
                // Out of use it would let go of the keyboard before the next step's takes it.
                .environment(\.isEnabled, true)
            if secret { eye }
            arrow
        }
        .padding(.leading, 20).padding(.trailing, 5).padding(.vertical, 5).frame(minHeight: 54)
        .background(Theme.ink.opacity(here ? 0.145 : 0.11), in: .rect(cornerRadius: 17, style: .continuous))
        .contentShape(.rect(cornerRadius: 17)).onTapGesture { typing = me }
        .animation(.easeOut(duration: 0.2), value: here)
    }

    private var arrow: some View {
        Button(action: go) {
            ZStack {
                Circle().fill(Theme.ink.opacity(busy ? 0 : lit ? 1 : 0.1))
                Image(systemName: "arrow.forward").font(.system(size: 15, weight: .semibold)).foregroundStyle(lit ? Theme.canvas : Theme.inkSubtle).opacity(busy ? 0 : 1)
                if busy { ProgressView().transition(.opacity) }
            }
            .frame(width: 36, height: 36).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.sinks).disabled(text.isEmpty).allowsHitTesting(!busy)
        .animation(.easeOut(duration: 0.2), value: lit).animation(.easeOut(duration: 0.2), value: busy)
        .accessibilityLabel(busy ? tr("Checking…") : tr("Continue"))
    }

    private var eye: some View {
        Button { shown.toggle() } label: {
            Image(systemName: shown ? "eye.slash" : "eye").font(.subheadline).foregroundStyle(Theme.inkMuted).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(shown ? tr("Hide password") : tr("Show password"))
    }
}

/// The recovery key, put into its blocks while it grows; taking a letter off leaves the rest alone.
struct StepKeyField: View {
    @Binding var key: RecoveryKeyBlocks
    let me: GatePage
    @Binding var typing: GatePage?
    var busy = false
    let go: () -> Void
    @State private var typed: String

    init(key: Binding<RecoveryKeyBlocks>, me: GatePage, typing: Binding<GatePage?>, busy: Bool, go: @escaping () -> Void) {
        _key = key
        self.me = me
        _typing = typing
        self.busy = busy
        self.go = go
        _typed = State(initialValue: key.wrappedValue.shown)
    }

    var body: some View {
        StepField(label: tr("Recovery key"), text: Binding { typed } set: { typed = $0; key = RecoveryKeyBlocks(typed: $0) }, kind: .key, me: me, typing: $typing,
                  shape: RecoveryKeyBlocks.tidy, lit: key.isWhole, busy: busy, go: go)
            // Put in by the button under it, or gone with the form.
            .onChange(of: key) { _, new in if RecoveryKeyBlocks(typed: typed) != new { typed = new.shown } }
    }
}

/// The rule for what is typed, and in its place what is wrong with it. One line is kept free, so that nothing under it moves.
struct StepWord: View {
    var rule: String?
    var trouble: String?

    var body: some View {
        ZStack(alignment: .top) {
            Text(verbatim: " ").font(.footnote).accessibilityHidden(true)
            if let trouble { words(trouble).foregroundStyle(Theme.danger).id(trouble).transition(.opacity) } else if let rule { words(rule).foregroundStyle(Theme.inkMuted).transition(.opacity) }
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.quick, value: trouble)
        .onChange(of: trouble) { _, new in if let new { System.announce(new) } }
    }

    private func words(_ s: String) -> some View {
        Text(s).font(.footnote).lineSpacing(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

/// The quiet words under a field.
struct StepLinkStyle: ButtonStyle {
    /// As high as its words: the room for a finger is its own affair.
    var low = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted).opacity(configuration.isPressed ? 0.5 : 1)
            .padding(.horizontal, low ? 0 : 12).frame(minHeight: low ? 0 : 44).contentShape(.rect)
    }
}

/// The one thing to press on a step where nothing is typed.
struct StepButton: View {
    let title: String
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).multilineTextAlignment(.center).opacity(busy ? 0 : 1).overlay { if busy { ProgressView().tint(Theme.canvas).transition(.opacity) } }
                .font(.headline).foregroundStyle(enabled ? Theme.canvas : Theme.inkSubtle)
                .padding(.horizontal, 30).padding(.vertical, 6).frame(minWidth: 240, minHeight: 50)
                .background(Theme.ink.opacity(enabled ? 1 : 0.1), in: .capsule).contentShape(.capsule)
                .animation(.easeOut(duration: 0.2), value: busy).animation(.easeOut(duration: 0.2), value: enabled)
        }
        .buttonStyle(.sinks).allowsHitTesting(!busy)
        .accessibilityLabel(busy ? tr("Checking…") : title)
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
    /// Copied by its button alone: what is picked out by hand goes to the owner's other devices too.
    var secret = false

    var body: some View {
        ZStack { if secret { words } else { words.textSelection(.enabled) } }.environment(\.layoutDirection, .leftToRight)
    }

    private var words: some View {
        Text(code).font(.title3.weight(.semibold).monospaced()).tracking(0.8).foregroundStyle(Theme.ink).minimumScaleFactor(0.6).multilineTextAlignment(.center)
    }
}
