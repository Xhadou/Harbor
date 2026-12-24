import HarborKit
import SwiftUI

/// One of a list that can be long: a pill that opens it, with a search from seven on.
struct PickPill<Value: Hashable>: View {
    struct Option: Identifiable {
        var value: Value
        var label: String
        var note: String?
        var logo: String?
        var count: Int?
        /// A flag, before the name.
        var mark: String?
        var id: Value { value }
    }

    /// Before the picked one's name.
    var label: String?
    let options: [Option]
    let picked: Value
    var logos = false
    let id: String
    let pick: (Value) -> Void
    @State private var open = false
    @State private var over = false

    var body: some View {
        let now = options.first { $0.value == picked }
        Button { open = true } label: {
            HStack(spacing: 7) {
                if let label { Text(label).foregroundStyle(Theme.inkSubtle) }
                if logos, let now, now.logo != nil { SourceLogo(logo: now.logo, name: now.note ?? now.label, size: 18) }
                Text(now?.label ?? "—").foregroundStyle(Theme.ink).lineLimit(1).contentTransition(.opacity)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle).rotationEffect(.degrees(open ? 180 : 0))
            }
            .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 36).frame(maxWidth: 300)
            .background(over || open ? Theme.fill : Theme.fillWell, in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .onHover { over = $0 }
        .animation(Motion.quick, value: over).animation(Motion.quick, value: open).animation(Motion.quick, value: picked)
        .panelPopover(isPresented: $open) { PickList(options: options, picked: picked, logos: logos) { v in open = false; pick(v) } }
        .spot(id, radius: 22) { open = true }
        .accessibilityLabel([label, now?.label].compactMap { $0 }.joined(separator: ": "))
    }
}

struct PickList<Value: Hashable>: View {
    let options: [PickPill<Value>.Option]
    let picked: Value
    let logos: Bool
    var prompt: String?
    let pick: (Value) -> Void
    @State private var query = ""
    @State private var lit: Value?
    @FocusState private var typing: Bool
    @FocusState private var listening: Bool

    private var found: [PickPill<Value>.Option] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? options : options.filter { "\($0.label) \($0.note ?? "")".lowercased().contains(q) }
    }

    var body: some View {
        let searches = options.count > 6
        VStack(spacing: 8) {
            if searches { AddonField(prompt: prompt ?? tr("Search"), text: $query, symbol: "magnifyingglass", focus: $typing) { (found.first { $0.value == lit } ?? found.first).map { pick($0.value) } } }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 2) {
                        if found.isEmpty { Text(tr("No matches")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).padding(.vertical, 14) }
                        ForEach(found) { o in line(o).id(o.value) }
                    }
                }
                .scrollIndicators(.automatic)
                .frame(height: min(CGFloat(max(found.count, 1)) * (options.contains { $0.note != nil } ? 46 : 36), 340))
                .onAppear { proxy.scrollTo(picked, anchor: .center) }
                .onChange(of: lit) { if let lit { proxy.scrollTo(lit) } }
            }
        }
        .padding(10).frame(width: 290)
        .focusable(!searches).focusEffectDisabled().focused($listening)
        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.return) { guard let lit else { return .ignored }; pick(lit); return .handled }
        .onAppear { lit = picked; if searches { typing = true } else { listening = true } }
        .onChange(of: query) { lit = found.first?.value }
    }

    private func step(_ by: Int) -> KeyPress.Result {
        let all = found
        let at = all.firstIndex { $0.value == lit }.map { $0 + by } ?? 0
        if all.indices.contains(at) { lit = all[at].value }
        return .handled
    }

    private func line(_ o: PickPill<Value>.Option) -> some View {
        Button { pick(o.value) } label: {
            HStack(spacing: 10) {
                if logos { SourceLogo(logo: o.logo, name: o.note ?? o.label, size: 24) }
                if let m = o.mark { Text(verbatim: m).font(.system(size: 17)).frame(width: 24).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    if let n = o.note { Text(n).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let c = o.count { Text(verbatim: "\(c)").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                if o.value == picked { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink) }
            }
            .padding(.horizontal, 10).frame(height: o.note == nil ? 34 : 44)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill).opacity(lit == o.value ? 1 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { lit = o.value } }
    }
}

/// An addon's logo, or its first letter.
struct SourceLogo: View {
    let logo: String?
    let name: String
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            Theme.elevated
            Text(verbatim: name.prefix(1).uppercased()).font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            if let logo { Theme.elevated; RemoteImage(logo, width: size, height: size) }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.22, style: .continuous)).accessibilityHidden(true)
    }
}
