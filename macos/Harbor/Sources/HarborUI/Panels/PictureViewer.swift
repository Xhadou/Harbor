import HarborKit
import SwiftUI

/// Pictures one at a time, large (critics-pick/lightbox.tsx).
struct PictureViewer: View {
    let model: AppModel
    let title: String
    let pictures: [String]
    let close: () -> Void
    @State private var at: Int
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, title: String, pictures: [String], at: Int, close: @escaping () -> Void) {
        self.model = model; self.title = title; self.pictures = pictures; self.close = close
        _at = State(initialValue: at)
    }

    var body: some View {
        let height = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView?.bounds.height ?? 800, width = min(windowWidth - 120, 1280, (height - 190) * 16 / 9)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Text(verbatim: title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: "\(at + 1)/\(pictures.count)").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
                Spacer(minLength: 0)
                if pictures.count > 1 {
                    round("chevron.backward", tr("Previous")) { turn(-1) }
                    round("chevron.forward", tr("Next")) { turn(1) }
                }
                round("xmark", tr("Close"), close)
            }
            ZStack {
                RemoteImage(PictureActions.large(pictures[at]), width: width, height: width * 9 / 16, contentMode: .fit).id(at).transition(.opacity)
            }
            .frame(width: width, height: (width * 9 / 16).rounded())
            .background(Theme.elevated).clipShape(.rect(cornerRadius: 14))
            .panelMenu { PictureMenuItems(model: model, picture: pictures[at], name: title) }
        }
        .frame(width: width)
        .focusable().focusEffectDisabled().focused($focused)
        .onSideKeys { turn($0); return .handled }
        .task { await claimKeys($focused) }
    }

    private func turn(_ by: Int) { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { at = (at + by + pictures.count) % pictures.count } }

    private func round(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.fill, in: .circle).contentShape(Circle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.ink).help(label).accessibilityLabel(label)
    }
}

/// A critic's whole review, or a film's story where nobody reviewed it (critics-pick/overview-modal.tsx).
struct WholeReview: View {
    let model: AppModel
    let title: TitleRef
    let facts: CriticFacts
    let close: () -> Void
    @State private var at: Int
    @FocusState private var focused: Bool

    init(model: AppModel, title: TitleRef, facts: CriticFacts, at: Int, close: @escaping () -> Void) {
        self.model = model; self.title = title; self.facts = facts; self.close = close
        _at = State(initialValue: at)
    }

    var body: some View {
        let review = facts.reviews.indices.contains(at) ? facts.reviews[at] : nil
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title.name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if let r = review {
                        Text(verbatim: [r.author, r.rating.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))/10" }].compactMap { $0 }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                    } else if let line = facts.tagline { Text(verbatim: line).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                }
                Spacer(minLength: 0)
                if facts.reviews.count > 1 {
                    Button { turn(-1) } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(tr("Previous review"))
                    Button { turn(1) } label: { Image(systemName: "chevron.forward") }.accessibilityLabel(tr("Next review"))
                }
                Button(action: close) { Image(systemName: "xmark") }.help(tr("Close")).accessibilityLabel(tr("Close"))
            }
            ScrollView {
                Self.text(CriticWords(review?.text ?? facts.overview ?? "", people: []))
                    .font(.system(size: 15)).lineSpacing(4).foregroundStyle(Theme.ink.opacity(0.9)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(at).transition(.opacity)
            .frame(maxHeight: 460)
            .fixedSize(horizontal: false, vertical: true)
            if let url = review?.url.flatMap(URL.init(string:)), url.scheme == "https" {
                Button { NSWorkspace.shared.open(url) } label: { Label(tr("Open review source"), systemImage: "arrow.up.forward.square") }
            }
        }
        .buttonStyle(PillButton())
        .frame(width: 600)
        .focusable().focusEffectDisabled().focused($focused)
        .onSideKeys { turn($0); return .handled }
        .task { await claimKeys($focused) }
    }

    private func turn(_ by: Int) { let n = facts.reviews.count; if n > 1 { withAnimation(Motion.quick) { at = (at + by + n) % n } } }

    private static func text(_ w: CriticWords) -> Text {
        w.parts.reduce(Text(verbatim: "")) { all, p in
            var t = Text(verbatim: p.text)
            if p.slanted { t = t.italic() }
            if p.bold { t = t.fontWeight(.semibold) }
            return Text("\(all)\(t)")
        }
    }
}
