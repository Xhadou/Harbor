import HarborKit
import SwiftUI

/// The search field of the app's own, a pill, with the way out beside it while it is written.
struct SearchField: View {
    @Binding var text: String
    var writes: FocusState<Bool>.Binding
    let prompt: String
    let done: () -> Void
    /// Whether the way out stands beside it. Changed with an animation, as it moves the field's end.
    let open: Bool
    var cancel: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkMuted).accessibilityHidden(true)
                TextField(prompt, text: $text).focused(writes).submitLabel(.search).onSubmit(done)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).foregroundStyle(Theme.ink)
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkMuted).frame(minWidth: 32, minHeight: 44) }
                        .buttonStyle(.plain).accessibilityLabel(tr("Clear"))
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Color.white.opacity(0.11), in: .capsule).overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .contentShape(.capsule).onTapGesture { writes.wrappedValue = true }
            if open {
                Button(tr("common.cancel")) { text = ""; writes.wrappedValue = false; cancel() }
                    .font(.subheadline).foregroundStyle(Theme.ink).frame(minHeight: 44).buttonStyle(.plain)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Theme.inset)
    }
}

/// A first page's large name and who is watching, drawn as part of the page so that it can leave with an animation.
struct SearchHead: View {
    var body: some View {
        HStack {
            Text(tr("Search")).font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            // The button keeps room for the system's bar, which isn't here.
            MeButton().padding(.trailing, -(PageNames.beyond - 10))
        }
        .frame(minHeight: 44).padding(.horizontal, Theme.inset)
    }
}

/// What the page is narrowed to, side by side.
struct ScopePills: View {
    let scopes: [SearchScope]
    @Binding var on: SearchScope

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(scopes) { s in
                    Button { withAnimation(Motion.quick) { on = s } } label: { ChipLabel(words: s.name, on: on == s) }
                        .buttonStyle(.sinks).accessibilityAddTraits(on == s ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, Theme.inset, for: .scrollContent).scrollIndicators(.hidden)
    }
}

/// One of a few words to press: white when it is the one.
struct ChipLabel: View {
    let words: String
    var on = false
    var symbol: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).foregroundStyle(on ? .black : Theme.inkSubtle).accessibilityHidden(true) }
            Text(verbatim: words).lineLimit(1).foregroundStyle(on ? .black : Theme.ink)
        }
        .font(.subheadline).padding(.horizontal, 15).frame(minHeight: 36)
        .background(on ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.surface), in: .capsule)
        .frame(minHeight: 44).contentShape(.rect)
    }
}

/// The profile's colour at the top of the page, as on the first page of Settings.
struct SearchGlow: View {
    let colour: String?

    var body: some View {
        RadialGradient(colors: [Color(css: colour ?? "#60a5fa").opacity(0.45), .clear], center: .top, startRadius: 0, endRadius: 320)
            .frame(height: 380).allowsHitTesting(false).accessibilityHidden(true)
    }
}
