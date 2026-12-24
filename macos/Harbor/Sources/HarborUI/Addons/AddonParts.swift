import HarborKit
import SwiftUI

/// An addon's own picture, or a puzzle piece.
struct AddonMark: View {
    let addon: JSON.Object
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Theme.elevated
            Image(systemName: "puzzlepiece.extension").font(.system(size: size * 0.4)).foregroundStyle(Theme.inkSubtle)
            if let logo = AddonManager.logo(addon) { RemoteImage(logo, width: size, height: size) }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Install, or that it is there.
struct AddonInstallButton: View {
    let desk: AddonDesk
    let addon: DirectoryAddon
    var large = false
    /// Tells it from the same addon elsewhere on the page.
    let place: String

    var body: some View {
        let own = desk.own(addon.manifestId) != nil, busy = desk.busy.contains(addon.id)
        ZStack(alignment: .trailing) {
            if own {
                Label(tr("Installed"), systemImage: "checkmark").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    .padding(.horizontal, 6).frame(height: large ? 36 : 30).transition(.opacity)
            } else {
                Button { desk.install(addon) } label: { Text(busy ? tr("Installing") : tr("Install")) }
                    .buttonStyle(PillButton(on: large, large: large)).disabled(busy).opacity(busy ? 0.6 : 1)
                    .spot("\(place).install", on: !busy, radius: 20) { desk.install(addon) }
                    .transition(.opacity)
            }
        }
        .fixedSize()
        .animation(Motion.quick, value: own)
    }
}

struct StarCount: View {
    let stars: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").font(.system(size: 9.5))
            Text(stars, format: .number).monospacedDigit()
        }
        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(stars.formatted()) \(tr("stars"))")
    }
}

/// One addon of the directory in a list.
struct AddonRow: View {
    let model: AppModel
    let desk: AddonDesk
    let addon: DirectoryAddon
    let place: String
    @State private var over = false

    var body: some View {
        HStack(spacing: 16) {
            AddonMark(addon: addon.descriptor, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(addon.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if addon.stars > 0 { StarCount(stars: addon.stars) }
                    if let up = desk.rise(addon) {
                        Label(up, systemImage: "arrow.up.right").labelStyle(TightLabel()).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Theme.success)
                    }
                    if desk.mode == .new, addon.isNew(now: Date()) { Text(tr("New")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted) }
                }
                Text(addon.description).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(2).lineSpacing(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            AddonInstallButton(desk: desk, addon: addon, place: place)
        }
        .padding(14)
        .frame(minHeight: 84)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { over = $0 }
        .spot(place, press: open) { v, lit in
            v.background(RoundedRectangle(cornerRadius: 14).fill(Theme.fillWell.opacity(lit ? 1.7 : over ? 1.2 : 0)))
                .animation(Motion.quick, value: lit).animation(Motion.quick, value: over)
        }
        .accessibilityElement(children: .contain)
        .panelMenu { AddonMenu(addon: addon) }
    }

    private func open() { model.open(.addon(addon)) }
}

struct AddonMenu: View {
    let addon: DirectoryAddon
    var body: some View {
        if let slug = addon.slug, let page = URL(string: AddonDirectory.page(of: slug)) {
            Button(tr("On Stremio-Addons"), systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(page) }
        }
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// One in a row of cards: the addon's own picture behind its logo.
struct AddonCard: View {
    let model: AppModel
    let desk: AddonDesk
    let addon: DirectoryAddon
    let place: String
    let width: CGFloat
    @State private var over = false

    var body: some View {
        let art = (width * 0.5).rounded()
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                Theme.elevated.overlay { if let b = addon.background { RemoteImage(b, width: width, height: art).opacity(0.75) } }.clipped().allowsHitTesting(false)
                LinearGradient(colors: [.clear, Theme.canvas.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                AddonMark(addon: addon.descriptor, size: 52).padding(14)
            }
            .overlay(alignment: .topTrailing) {
                if addon.stars > 0 { StarCount(stars: addon.stars).padding(.horizontal, 9).frame(height: 24).background(.black.opacity(0.55), in: .capsule).padding(10) }
            }
            .frame(width: width, height: art)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            VStack(alignment: .leading, spacing: 4) {
                Text(addon.name).font(Typeface.cardTitle).foregroundStyle(Theme.ink).lineLimit(1)
                Text(addon.description).font(Typeface.cardCaption).foregroundStyle(Theme.inkMuted).lineLimit(2, reservesSpace: true).lineSpacing(2)
            }
            HStack {
                Text((addon.descriptor["manifest"]?.object?.strings("types") ?? []).prefix(3).joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                Spacer(minLength: 8)
                AddonInstallButton(desk: desk, addon: addon, place: place)
            }
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { over = $0 }
        .spot(place, press: open) { v, lit in v.lift(lit || over, width: width) }
        .accessibilityElement(children: .contain)
        .panelMenu { AddonMenu(addon: addon) }
    }

    private func open() { model.open(.addon(addon)) }
}

/// Cards side by side, to scroll sideways.
struct AddonCards: View {
    let model: AppModel
    let desk: AddonDesk
    let addons: [DirectoryAddon]
    let place: String
    @Environment(\.layoutDirection) private var direction
    @State private var at = ScrollPosition(edge: .leading)

    private func settle() { if direction == .rightToLeft { at.scrollTo(edge: .leading) } }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 20) {
                ForEach(addons) { a in AddonCard(model: model, desk: desk, addon: a, place: "\(place).\(a.id)", width: 280) }
            }
            .padding(.horizontal, Theme.pageInset).padding(.vertical, 16)
            .background(alignment: .topLeading) { RowHook() }
        }
        .scrollIndicators(.never)
        .scrollClipDisabled()
        .scrollPosition($at)
        // Read from the right, it stays shifted when its cards or its width change.
        .onChange(of: addons.first?.id, initial: true) { settle() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in settle() }
        .modifier(HandledRow(stride: 300))
        .padding(.vertical, -16)
    }
}

/// The heading of a part of the page.
struct AddonHeading<Trailing: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) { words; Spacer(minLength: 0); trailing().fixedSize() }
            VStack(alignment: .leading, spacing: 14) { words; trailing() }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            if let note { Text(note).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

extension AddonHeading where Trailing == EmptyView {
    init(title: String, note: String? = nil) { self.init(title: title, note: note) { EmptyView() } }
}

/// A field on a page or a sheet.
struct AddonField: View {
    let prompt: String
    @Binding var text: String
    var symbol: String?
    var focus: FocusState<Bool>.Binding
    var submit: () -> Void = {}

    var body: some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol).foregroundStyle(Theme.inkSubtle) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle))
                .textFieldStyle(.plain).fieldSide().tint(Theme.ink).focused(focus).onSubmit(submit).autocorrectionDisabled()
                .accessibilityLabel(prompt)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }.buttonStyle(.plain).accessibilityLabel(tr("Clear"))
            }
        }
        .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 36)
        .background(focus.wrappedValue ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
        .animation(Motion.quick, value: focus.wrappedValue)
    }
}

/// One of a few, side by side, which the page's arrow keys reach.
struct SpotPills<Value: Hashable>: View {
    let options: [(value: Value, label: String, count: Int?, help: String?)]
    let picked: Value
    let id: String
    let pick: (Value) -> Void
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ id: String, _ options: [(value: Value, label: String, count: Int?, help: String?)], picked: Value, pick: @escaping (Value) -> Void) {
        (self.id, self.options, self.picked, self.pick) = (id, options, picked, pick)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.element.value) { i, o in
                let on = o.value == picked
                Button { go(o.value) } label: {
                    HStack(spacing: 6) {
                        Text(o.label)
                        if let c = o.count { Text(verbatim: "\(c)").monospacedDigit().opacity(0.55).contentTransition(.numericText()) }
                    }
                    .font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(height: 28)
                    .foregroundStyle(on ? Color.black : Theme.inkMuted)
                    .background { if on { Capsule().fill(Theme.ink).matchedGeometryEffect(id: "on", in: space) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .help(o.help ?? "")
                .spot("\(id).\(i)", radius: 18) { go(o.value) }
            }
        }
        .padding(3)
        .background(Theme.fillWell, in: .capsule)
        .fixedSize()
    }

    private func go(_ v: Value) { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { pick(v) } }
}
