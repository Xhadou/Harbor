import HarborKit
import SwiftUI

/// The profile's own addons, numbered in the order they are asked (installed-pane.tsx).
struct AddonsInstalled: View {
    let model: AppModel
    let desk: AddonDesk
    @AppStorage("harbor.addons.installedLayout") private var layout = "columns"

    var body: some View {
        let all = Array(desk.installed.enumerated()), q = desk.query.trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? all : all.filter { DirectoryAddon(descriptor: $0.element).says(q) }
        VStack(alignment: .leading, spacing: 14) {
            if model.center.shelf == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 60)
            } else if all.isEmpty {
                PageNote(symbol: "puzzlepiece.extension", title: tr("No addons installed yet"),
                         text: tr("Head to Discover. Cinemeta and OpenSubtitles cover the basics; Torrentio + a debrid key cover almost everything else."))
            } else if shown.isEmpty {
                PageNote(symbol: "magnifyingglass", title: tr("No installed addon matches that."), text: tr("Clear the search to see all {n} installed.", ["n": all.count]))
            } else {
                HStack(spacing: 10) {
                    Spacer()
                    layoutButton("columns", tr("Two columns"), "rectangle.split.2x1")
                    layoutButton("list", tr("One list"), "rectangle.grid.1x2")
                    Button { model.open(.addonOrder) } label: { Label(tr("Reorder"), systemImage: "arrow.up.arrow.down") }.buttonStyle(PillButton(large: true))
                        .help(tr("Change the order addons are tried in"))
                        .spot("reorder", radius: 22) { model.open(.addonOrder) }
                }
                .padding(.horizontal, Theme.pageInset)
                rows(shown).padding(.horizontal, Theme.pageInset - 14)
            }
        }
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: layout)
    }

    private func layoutButton(_ id: String, _ label: String, _ symbol: String) -> some View {
        Button { layout = id } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(layout == id ? Theme.ink : Theme.inkSubtle)
                .frame(width: 32, height: 32).background(layout == id ? Theme.fill : .clear, in: .rect(cornerRadius: 9)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityAddTraits(layout == id ? .isSelected : [])
        .spot("layout.\(id)", radius: 12) { layout = id }
    }

    /// Two columns read downwards, the first half on the left.
    @ViewBuilder private func rows(_ list: [(offset: Int, element: JSON.Object)]) -> some View {
        let half = layout == "list" || list.count < 2 ? list.count : (list.count + 1) / 2
        HStack(alignment: .top, spacing: 20) {
            column(Array(list.prefix(half)))
            if half < list.count { column(Array(list.dropFirst(half))).transition(.opacity) }
        }
    }

    private func column(_ list: [(offset: Int, element: JSON.Object)]) -> some View {
        LazyVStack(spacing: 4) {
            ForEach(list, id: \.element) { i, a in InstalledRow(model: model, desk: desk, addon: a, number: i + 1) }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct InstalledRow: View {
    let model: AppModel
    let desk: AddonDesk
    let addon: JSON.Object
    let number: Int
    @State private var over = false

    var body: some View {
        let url = AddonManager.urlOf(addon) ?? "", name = AddonManager.nameOf(addon), on = desk.isOn(url), busy = desk.busy.contains(url)
        let words = on ? (desk.isHere(url) ? tr("On this device only") + " · " : "") + AddonWords.about(addon) : tr("Off · catalogs and streams hidden")
        HStack(spacing: 14) {
            Text(verbatim: "\(number)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 22)
            AddonMark(addon: addon, size: 48).opacity(on ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? Theme.ink : Theme.inkMuted)
                if !words.isEmpty { Text(words).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            WhiteSwitch(on: on) { desk.turn(url, on: !on) }.scaleEffect(0.86)
                .help(on ? tr("Click to turn off") : tr("Click to turn on"))
                .accessibilityLabel(on ? tr("Turn {name} off", ["name": name]) : tr("Turn {name} on", ["name": name]))
                .spot("own.\(url).switch", radius: 16) { desk.turn(url, on: !on) }
            if AddonManager.configurable(addon) {
                Button(tr("Manage")) { desk.sheet = .manage(addon) }.buttonStyle(PillButton())
                    .help(tr("Re-configure this addon and apply the updated link"))
                    .spot("own.\(url).manage", radius: 19) { desk.sheet = .manage(addon) }
            }
            if AddonManager.isProtected(addon) { Color.clear.frame(width: 30, height: 30) } else {
                SettingIcon(symbol: "trash", label: busy ? tr("Uninstalling") : tr("Remove"), danger: true) { desk.remove(addon) }.disabled(busy)
                    .spot("own.\(url).remove", radius: 12) { desk.remove(addon) }
            }
        }
        .padding(.horizontal, 14).frame(height: 76)
        .opacity(busy ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { over = $0 }
        .spot("own.\(url)", press: open) { v, lit in
            v.background(RoundedRectangle(cornerRadius: 14).fill(Theme.fillWell.opacity(lit ? 1.7 : over ? 1.2 : 0)))
                .animation(Motion.quick, value: lit).animation(Motion.quick, value: over)
        }
        .animation(Motion.quick, value: on)
        .accessibilityElement(children: .contain)
    }

    private func open() { model.open(.addon(DirectoryAddon(descriptor: addon))) }
}

enum AddonWords {
    /// The first sentence of what it says of itself, or what it gives (addons-utils.ts).
    static func about(_ a: JSON.Object) -> String {
        if let d = a["manifest"]?.object?["description"]?.text, !d.isEmpty {
            return String((d.split(whereSeparator: { $0 == "." || $0.isNewline }).first ?? "").prefix(90)).trimmingCharacters(in: .whitespaces)
        }
        return AddonManager.resources(a).joined(separator: " · ")
    }

    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    static func kind(_ k: AddonKind) -> String {
        switch k {
        case .metadata: tr("Catalogs & metadata")
        case .streams: tr("Streams")
        case .subtitles: tr("Subtitles")
        case .anime: tr("Anime")
        case .sports: tr("Sports")
        case .liveTv: tr("Live TV")
        case .tools: tr("Tools")
        case .adult: tr("Adult")
        }
    }
}
