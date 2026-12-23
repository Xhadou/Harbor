import HarborKit
import SwiftUI

/// Condensed: one source in full, the best of every other quality a press away, and the rest folded under them
/// (primary-card.tsx, tier-strip.tsx, source-drawer.tsx).
struct CondensedPicker: View {
    let model: AppModel
    let state: PickerState
    let request: SourcesRequest
    let host: RoomSource?
    let width: CGFloat
    let press: (TableSource) -> Void
    let mode: (String) -> Void
    let change: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let p = state.pick { card(p).transition(.opacity) }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 24) { qualities; Spacer(minLength: 0); PickerModes(model: model, mode: mode) }
                VStack(alignment: .leading, spacing: 18) { qualities; PickerModes(model: model, mode: mode) }
            }
            CondensedDrawer(model: model, state: state, host: host, width: width, press: press)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The pick

    private func card(_ p: TableSource) -> some View {
        let still = model.mask(watched: false, next: true).still ? nil : request.episode?.thumbnail
        let wide = still ?? request.title.background ?? request.title.backdrop, beside = width >= 640
        let layout = beside ? AnyLayout(HStackLayout(alignment: .center, spacing: 26)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        return layout {
            if let wide {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { RemoteImage(wide, width: 480, height: 270) }
                    .overlay { if request.title.logo != nil { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) } }
                    .overlay(alignment: .bottomLeading) {
                        if let logo = request.title.logo { RemoteImage(logo, width: 180, height: 60, contentMode: .fit).frame(maxWidth: 150, maxHeight: 46, alignment: .bottomLeading).padding(14).opacity(0.85) }
                    }
                    .clipShape(.rect(cornerRadius: Theme.cardRadius))
                    .frame(maxWidth: beside ? min(width * 0.38, 400) : 420)
            }
            VStack(alignment: .leading, spacing: 18) {
                words(p).id(p.id).transition(.opacity)
                HStack(spacing: 14) {
                    PickButton(model: model, source: p, press: press)
                    SourceActions(model: model, source: p.source.parsed, shown: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(beside ? 22 : 18)
        .background(Theme.raised.opacity(0.7), in: .rect(cornerRadius: 22))
        .contextMenu { SourceMenuItems(model: model, source: p.source.parsed) }
    }

    private func words(_ p: TableSource) -> some View {
        let s = p.source.parsed, facts = SourceDescription.facts(s), failed = model.failedSources.has(s.stream)
        let languages = s.audioLanguages.filter { !$0.isEmpty && $0.lowercased() != "unknown" }
        let spoken = languages.prefix(4).map { languageLabel($0, language: model.language) }.joined(separator: ", ") + (languages.count > 4 ? " " + tr("+{n} more", ["n": languages.count - 4]) : "")
        let why = failed ? tr("Unavailable, try another.") : state.reasons.map(PickerWords.reason).joined(separator: " ")
        return VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 8) {
                Text(Words.current.text(facts.quality)).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                if state.last == p.id { PlayedLast() }
                HostMatch(match: host?.closeness(s), long: true)
                StreamBadgeChips(desk: model.streamBadges, source: p.source, art: model.flag("showQualityBadge"))
            }
            Text(CondensedNames.breakable(CondensedNames.release(p))).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(3)
            if let file = CondensedNames.file(p, model), file != CondensedNames.release(p) { Text(CondensedNames.breakable(file)).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(3) }
            Text((facts.facts + [spoken, p.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            if !why.isEmpty { Text(why).font(.system(size: 13, weight: failed ? .medium : .regular)).foregroundStyle(failed ? Theme.danger : Theme.inkMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Other qualities

    @ViewBuilder private var qualities: some View {
        if state.steps.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Text(tr("Switch quality")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(Theme.inkSubtle)
                        .help(tr("Quality labels come from the addons, and some are wrong: a 4K or 1080p label on a film still in cinemas is often a camera recording."))
                }
                Flow(spacing: 10) { ForEach(state.steps) { tile($0) } }
            }
            .transition(.opacity)
        }
    }

    private func tile(_ s: SourceTable.Step) -> some View {
        let on = state.pick?.source.tier == s.tier, choose = { state.tier = s.tier; change(true) }
        let status = switch PickAction.of(s.source, model) {
        case .cache, .queued: tr("Not cached yet")
        case .none: tr("Not cached")
        case .play where s.source.source.parsed.playsFromPeers: "P2P"
        default: s.source.source.parsed.stream.infoHash == nil ? tr("Instant") : tr("Cached")
        }
        return Button(action: choose) {
            VStack(alignment: .leading, spacing: 4) {
                Text(CondensedNames.quality(s)).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .black : Theme.ink)
                Text([status, SourceDescription.formatSize(s.source.size) ?? tr("size unknown")].joined(separator: " · "))
                    .font(Typeface.small).monospacedDigit().foregroundStyle(on ? .black.opacity(0.65) : Theme.inkMuted)
            }
            .lineLimit(1)
            .padding(.horizontal, 16).frame(height: 58)
            .background(on ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        .spot("tier:\(s.tier.rawValue)", radius: 18, press: choose)
    }
}

@MainActor enum CondensedNames {
    /// A file name breaks after its dots, not inside its words, and its ending stays with it.
    static func breakable(_ t: String) -> String {
        guard let last = t.lastIndex(of: ".") else { return t }
        return String(t[..<last]).replacing(".", with: ".\u{200B}") + t[last...]
    }

    /// The file's name where the addon gave one: a group's name alone says little.
    static func release(_ s: TableSource) -> String {
        if let l = s.line, l.kind == .file { return l.text }
        return s.title.text.isEmpty ? tr("Source") : s.title.text
    }

    /// The release's own name, where the settings ask for it and it isn't said already.
    static func file(_ s: TableSource, _ model: AppModel) -> String? {
        let hints = s.source.parsed.stream.behaviorHints
        guard model.flag("pickerShowFilename"), let file = hints?.filename ?? hints?.fileName, !file.isEmpty, file != s.title.text, file != s.line?.text else { return nil }
        return file
    }

    static func quality(_ s: SourceTable.Step) -> String {
        let p = s.source.source.parsed
        if s.tier == .rough { return p.source.rawValue }
        guard s.source.resolution != nil else { return Words.current.text("Unknown quality") }
        return switch s.tier {
        case .k4DV: "4K · Dolby Vision"
        case .k4HDR: "4K · HDR"
        case .k4: "4K"
        case .p1080HDR: "1080p · HDR"
        case .p1080: "1080p"
        case .p720: "720p"
        case .sd, .rough: "SD"
        }
    }
}

struct PlayedLast: View {
    var body: some View {
        Label(tr("Played last"), systemImage: "clock.arrow.circlepath").font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.accent).fixedSize()
    }
}

/// Every source, folded until it is asked for: by an addon, and by size or seeders.
private struct CondensedDrawer: View {
    let model: AppModel
    let state: PickerState
    let host: RoomSource?
    let width: CGFloat
    let press: (TableSource) -> Void
    @State private var opener = MenuOpener()
    private static let most = 80

    var body: some View {
        let addons = SourceTable.addons(state.all)
        VStack(alignment: .leading, spacing: 16) {
            Button(action: flip) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.forward").imageScale(.small).rotationEffect(.degrees(state.drawerOpen ? 90 : 0))
                    Text(state.drawerOpen ? tr("Hide all sources") : tr("All sources"))
                    Text("\(state.rows.count)").monospacedDigit().foregroundStyle(Theme.inkSubtle)
                    Text(addons.count == 1 ? tr("1 addon") : tr("{n} addons", ["n": addons.count])).foregroundStyle(Theme.inkSubtle)
                }
            }
            .buttonStyle(PillButton(large: true)).id("drawer").spot("drawer", radius: 22, press: flip)
            if state.drawerOpen {
                VStack(alignment: .leading, spacing: 14) {
                    Flow(spacing: 8) {
                        sorting
                        if addons.count > 1 {
                            pill(tr("All"), state.rows.count, key: nil)
                            ForEach(addons) { a in pill(a.name.isEmpty ? tr("Source") : a.name, a.count, key: a.key) }
                        }
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(Array(listed.prefix(Self.most))) { s in
                            CondensedRow(model: model, state: state, source: s, match: host?.closeness(s.source.parsed), wide: width >= 620, press: press).transition(.opacity)
                        }
                    }
                    .onHover { state.holding = $0 }
                }
                .transition(.opacity.combined(with: .offset(y: -10)))
            }
        }
    }

    private var order: SourceSort { model.setting("sourceSort")?.string.flatMap(SourceSort.init) ?? .default }

    private var listed: [TableSource] { SourceDescription.sort(state.drawerAddon.map { key in state.rows.filter { $0.addonKey == key } } ?? state.rows, by: order) }

    private func flip() {
        let opens = !state.drawerOpen
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { state.drawerOpen = opens }
        if opens { state.keys.moved("drawer") }
    }

    private func pill(_ label: String, _ n: Int, key: String?) -> some View {
        let on = state.drawerAddon == key, go = { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { state.drawerAddon = key } }
        return Button(action: go) {
            HStack(spacing: 6) { Text(label); Text("\(n)").monospacedDigit().opacity(0.6) }
        }
        .buttonStyle(PillButton(on: on)).accessibilityAddTraits(on ? .isSelected : [])
        .spot("addon:\(key ?? "")", radius: 19, press: go)
    }

    private var sorting: some View {
        let order = order
        let open = { opener.open(SourceSort.allCases.map { s in .init(title: Self.name(s), on: s == order) { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { model.change("sourceSort", .string(s.rawValue)) } } }, under: true) }
        return Button(action: open) { Label(order == .default ? tr("Sort") : Self.name(order), systemImage: "arrow.up.arrow.down").labelStyle(.titleAndIcon) }
            .buttonStyle(PillButton(on: order != .default)).background(MenuAnchor(opener: opener))
            .accessibilityLabel(tr("Sort sources: {value}", ["value": Self.name(order)]))
            .spot("sort", radius: 19, press: open)
    }

    private static func name(_ s: SourceSort) -> String {
        switch s {
        case .default: tr("Default order")
        case .sizeDesc: tr("Largest first")
        case .sizeAsc: tr("Smallest first")
        case .seedersDesc: tr("Most seeders")
        }
    }
}

private struct CondensedRow: View {
    let model: AppModel
    let state: PickerState
    let source: TableSource
    let match: RoomSource.Closeness?
    let wide: Bool
    let press: (TableSource) -> Void
    @State private var over = false

    var body: some View {
        Color.clear.spot("row:\(source.id)", press: { press(source) }) { _, lit in row(lit: lit || over) }
            .onTapGesture { press(source) }
            .onHover { over = $0 }
            .contextMenu {
                Button(source.opensPage ? tr("Open in browser") : tr("Play"), systemImage: source.opensPage ? "safari" : "play.fill") { press(source) }
                SourceMenuItems(model: model, source: source.source.parsed)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func row(lit: Bool) -> some View {
        let s = source.source.parsed, facts = SourceDescription.facts(s), failed = model.failedSources.has(s.stream)
        let actions = wide && SourceActions.has(s, model)
        return HStack(spacing: 16) {
            PickerAddonLogo(logo: state.logos[s.stream.addonId], size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Flow(spacing: 8) {
                    Text(Words.current.text(facts.quality)).font(.system(size: 14, weight: .semibold)).foregroundStyle(failed ? Theme.inkMuted : Theme.ink)
                    if state.last == source.id { PlayedLast() }
                    HostMatch(match: match)
                    StreamBadgeChips(desk: model.streamBadges, source: source.source, art: model.flag("showQualityBadge"))
                }
                Text((facts.facts + sourceNotes(s, model.extras.debrids) + [source.addonName]).filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(wide ? 2 : 3).multilineTextAlignment(.leading)
                if let file = CondensedNames.file(source, model) { Text(CondensedNames.breakable(file)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(2).multilineTextAlignment(.leading) }
                if failed { Text(tr("Unavailable, try another.")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.danger) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if actions { SourceActions(model: model, source: s, shown: lit) }
            Image(systemName: PickAction.of(source, model).symbol).font(.system(size: 13, weight: .semibold)).frame(width: 40, height: 32)
                .foregroundStyle(lit ? .black : failed ? Theme.inkSubtle : Theme.ink)
                .background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .capsule)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(Theme.raised.opacity(lit ? 1 : 0.6), in: .rect(cornerRadius: 14))
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.15), value: lit)
    }
}
