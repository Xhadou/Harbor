import HarborKit
import SwiftUI

/// Which columns a list this wide has, and how wide each is (row-grid.ts).
struct PickerColumns: Equatable {
    var resolution: CGFloat = 112, seeders: CGFloat = 84, size: CGFloat = 72, actions: CGFloat = 76, gap: CGFloat = 10
    var audio: CGFloat?
    var from: CGFloat?

    init(_ width: CGFloat) {
        if width >= 700 { from = 148 }
        if width >= 800 { (resolution, seeders, size, from, gap) = (126, 100, 78, 160, 14) }
        if width >= 928 { audio = 104 }
        if width >= 1016 { (resolution, seeders, size, audio, from, gap) = (132, 112, 84, 116, 176, 18) }
    }
}

/// The order line, the headings that stay in view, and the rows.
struct PickerTable: View {
    let model: AppModel
    let desk: SourceDesk
    let state: PickerState
    let width: CGFloat
    let host: RoomSource?
    /// The headings cover what goes under them: with the page's own colour, or with material over artwork.
    let solid: Bool
    let lid: CGFloat
    let press: (TableSource) -> Void
    let change: (Bool) -> Void
    @State private var held = false
    private static let first = 100

    var body: some View {
        let c = PickerColumns(width)
        Section {
            let shown = state.everyRow ? state.rows : Array(state.rows.prefix(Self.first))
            LazyVStack(spacing: 2) {
                ForEach(shown) { s in
                    PickerRow(model: model, state: state, source: s, columns: c, match: host?.closeness(s.source.parsed), press: press).transition(.opacity)
                }
            }
            .onHover { inside in state.holding = inside; if !inside, state.changed { change(false) } }
            if state.rows.count > shown.count {
                Button(tr("Show all {n}", ["n": state.rows.count])) { withAnimation(Motion.quick) { state.everyRow = true } }
                    .buttonStyle(.setting).spot("all", radius: 13) { state.everyRow = true }.frame(maxWidth: .infinity).padding(.top, 18)
            }
            if state.rows.isEmpty { hidden.transition(.opacity) }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                orderLine
                headings(c)
            }
            .padding(.top, 12)
            .background {
                Group { if solid { Theme.canvas } else { Rectangle().fill(.ultraThinMaterial) } }
                    .padding(.top, held ? -lid : 0).padding(.horizontal, -14).opacity(held ? 1 : 0)
            }
            .onGeometryChange(for: Bool.self) { [lid] in $0.frame(in: .global).minY <= lid + 1 } action: { held = $0 }
        }
    }

    private var hidden: some View {
        VStack(spacing: 14) {
            Text(state.all.count == 1 ? tr("All {n} source is hidden by the active filter.", ["n": 1]) : tr("All {n} sources are hidden by the active filter.", ["n": state.all.count]))
                .font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
            let clear = { state.filters = [:]; state.cachedOnly = false; change(true) }
            Button(tr("Clear filters"), action: clear).buttonStyle(.setting).spot("unfilter", radius: 13, press: clear)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 56)
    }

    private var orderLine: some View {
        HStack(spacing: 10) {
            if state.changed {
                Text(tr("The list has changed."))
                link("update", tr("Update")) { change(true) }
            } else if let sort = state.shownSort {
                Text(PickerWords.sorted(sort))
                link("unsort", PickerWords.back(state.order)) { sortBy(nil) }
            } else {
                Text(PickerWords.order(state.order) + " " + tr("Click a heading to sort by it."))
            }
            Spacer(minLength: 0)
            if !desk.done {
                ProgressView().controlSize(.mini)
                Text(tr("Loading more sources"))
            }
        }
        .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
        .padding(.horizontal, 14)
    }

    private func link(_ id: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(label).fontWeight(.semibold).foregroundStyle(Theme.ink) }.buttonStyle(.plain).spot(id, radius: 6, press: go)
    }

    private func headings(_ c: PickerColumns) -> some View {
        HStack(spacing: c.gap) {
            heading(tr("Release"), .name).frame(maxWidth: .infinity, alignment: .leading)
            heading(tr("Resolution"), .resolution).frame(width: c.resolution, alignment: .leading)
            heading(tr("Seeders"), .seeders).frame(width: c.seeders, alignment: .leading)
            heading(tr("Size"), .size).frame(width: c.size, alignment: .leading)
            if let w = c.audio { plain(tr("Audio")).frame(width: w, alignment: .leading) }
            if let w = c.from { plain(tr("From")).frame(width: w, alignment: .leading) }
            Color.clear.frame(width: c.actions, height: 1)
        }
        .padding(.horizontal, 14).padding(.bottom, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1) }
    }

    private func plain(_ t: String) -> some View { Text(t).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkSubtle).lineLimit(1) }

    private func heading(_ label: String, _ key: TableSort.Key) -> some View {
        let on = state.shownSort?.key == key ? state.shownSort : nil
        let go = { sortBy(TableSort.next(state.usedSort, key)) }
        return Button(action: go) { HeadingLabel(text: label, way: on?.dir ?? TableSort.first(key), on: on != nil) }
            .buttonStyle(.plain)
            .accessibilityValue(on.map(PickerWords.sorted) ?? "")
            .spot("h:\(key.rawValue)", radius: 6, press: go)
    }

    private func sortBy(_ s: TableSort?) {
        state.sort = s; state.sorted = true
        model.change("pickerModernSort", s?.stored ?? .null)
        change(true)
    }
}

private struct HeadingLabel: View {
    let text: String
    let way: TableSort.Direction
    let on: Bool
    @State private var over = false

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(way == .asc ? 180 : 0))
                .foregroundStyle(on ? Theme.accent : Theme.inkSubtle).opacity(on ? 1 : over ? 0.8 : 0)
        }
        .font(Typeface.small.weight(on ? .semibold : .medium))
        .foregroundStyle(on || over ? Theme.ink : Theme.inkSubtle)
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .animation(Motion.quick, value: over).animation(Motion.quick, value: way)
    }
}

/// One source in the columns. The whole row plays it; its link can be copied under the pointer.
struct PickerRow: View {
    let model: AppModel
    let state: PickerState
    let source: TableSource
    let columns: PickerColumns
    let match: RoomSource.Closeness?
    let press: (TableSource) -> Void
    @State private var over = false
    @State private var copied = false

    var body: some View {
        let failed = model.failedSources.has(source.source.parsed.stream), picked = state.pick?.id == source.id
        Color.clear.spot("row:\(source.id)", press: { press(source) }) { _, lit in row(lit: lit || over, failed: failed, picked: picked) }
        .onTapGesture { press(source) }
        .onHover { over = $0 }
        .contextMenu {
            Button(source.opensPage ? tr("Open in browser") : tr("Play"), systemImage: source.opensPage ? "arrow.up.forward.square" : "play.fill") { press(source) }
            if let link { Button(link.hasPrefix("magnet:") ? tr("Copy magnet link") : tr("Copy link"), systemImage: "doc.on.doc", action: copy) }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityLabel([source.opensPage ? tr("Open in browser") : tr("Play"), name, source.resolution?.rawValue ?? ""].joined(separator: " "))
    }

    private var p: ParsedStream { source.source.parsed }
    private var name: String { source.title.text.isEmpty ? tr("Source") : source.title.text }

    private func row(lit: Bool, failed: Bool, picked: Bool) -> some View {
        HStack(spacing: columns.gap) {
            release(failed: failed, picked: picked).frame(maxWidth: .infinity, alignment: .leading)
            Group {
                cell(columns.resolution) { resolution }
                cell(columns.seeders) { seeders }
                cell(columns.size) { size }
                if let w = columns.audio { cell(w) { sound } }
                if let w = columns.from { cell(w) { from } }
            }
            .opacity(failed ? 0.45 : 1)
            HStack(spacing: 6) {
                if link != nil {
                    Button(action: copy) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 12)).frame(width: 30, height: 30).contentShape(Rectangle())
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).opacity(lit ? 1 : 0).help(copied ? tr("Copied to clipboard") : tr("Copy link"))
                }
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 36, height: 30)
                    .foregroundStyle(lit ? .black : failed ? Theme.inkSubtle : Theme.ink)
                    .background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .rect(cornerRadius: 8))
            }
            .frame(width: columns.actions, alignment: .trailing)
        }
        .font(Typeface.body)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(failed ? Theme.danger.opacity(lit ? 0.12 : 0.06) : lit ? Theme.elevated : Theme.ink.opacity(picked ? 0.04 : 0)))
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.15), value: lit)
    }

    /// Holds its column's place with nothing in it too.
    private func cell(_ width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View { ZStack(alignment: .leading) { Color.clear.frame(height: 1); content() }.frame(width: width) }

    private var symbol: String {
        switch PickAction.of(source, state, model) {
        case .play: "play.fill"
        case .page: "arrow.up.forward.square"
        case .cache: "arrow.down.to.line"
        case .queued: "checkmark"
        case .none: "bolt.slash"
        }
    }

    private func release(failed: Bool, picked: Bool) -> some View {
        let whole = model.flag("fullStreamDescription"), file = source.line?.kind == .file ? source.line?.text : nil
        let under = failed ? [] : file.map { source.title.kind == .file ? [] : [Self.breakable($0)] } ?? (whole ? source.words : Array(source.words.prefix(1)))
        return VStack(alignment: .leading, spacing: 2) {
            Flow(spacing: 6) {
                Text(source.title.kind == .file ? Self.breakable(name) : name).font(.system(size: 13, weight: source.title.kind == .file ? .medium : .semibold)).foregroundStyle(failed ? Theme.inkMuted : Theme.ink)
                    .lineLimit(whole ? nil : 1).truncationMode(.middle).fixedSize(horizontal: false, vertical: whole)
                if columns.audio == nil, let d = dub { mark(d) }
                if picked { small(tr("Harbor's pick"), Theme.accent) }
                if state.last == source.id { Label(tr("Played last"), systemImage: "clock.arrow.circlepath").font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.accent).fixedSize() }
                HostMatch(match: match)
                if p.seasonPack, !source.opensPage { small(tr("Batch"), Theme.inkMuted) }
                if let e = p.edition, !source.opensPage { mark(e) }
                if !source.opensPage { StreamBadgeChips(desk: model.streamBadges, source: source.source, art: model.flag("showQualityBadge")) }
            }
            if failed { Text(tr("Unavailable, try another.")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.danger) }
            ForEach(Array(under.enumerated()), id: \.offset) { _, t in
                Text(t).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(whole ? nil : 1).truncationMode(.middle).fixedSize(horizontal: false, vertical: whole)
            }
        }
        .multilineTextAlignment(.leading)
    }

    /// A file name breaks after its dots, not inside its words, and its ending stays with it.
    private static func breakable(_ t: String) -> String {
        guard let last = t.lastIndex(of: ".") else { return t }
        return String(t[..<last]).replacing(".", with: ".\u{200B}") + t[last...]
    }

    private func small(_ t: String, _ c: Color) -> some View { Text(t).font(Typeface.small.weight(.semibold)).foregroundStyle(c).fixedSize() }

    private func mark(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 5).padding(.vertical, 2)
            .background(Theme.fillWell, in: .rect(cornerRadius: 4)).fixedSize()
    }

    private var dub: String? { source.dubSub.map { PickerWords.choice(.dub, $0.rawValue, names: [:]) } }

    @ViewBuilder private var resolution: some View {
        if !source.opensPage {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if let r = source.resolution { Text(r.rawValue).fontWeight(.semibold).foregroundStyle(Theme.ink) }
                    ForEach(p.hdrFormat.map { $0 == .dvHDR10 ? ["DV", "HDR10"] : [$0.rawValue] } ?? [], id: \.self) { mark($0) }
                }
                let made = [p.source == .remux ? tr("Remux") : p.source == .bluRay ? "Blu-ray" : p.source == .other ? "" : p.source.rawValue, p.codec == .other ? "" : p.codec.rawValue]
                    .filter { !$0.isEmpty }.joined(separator: ", ")
                if !made.isEmpty { Text(made).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1) }
            }
        }
    }

    @ViewBuilder private var seeders: some View {
        if let n = source.seeders {
            VStack(alignment: .leading, spacing: 6) {
                Text(Int(n), format: .number).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.ink)
                Capsule().fill(Theme.ink.opacity(0.1)).frame(width: 56, height: 3)
                    .overlay(alignment: .leading) { Capsule().fill(Theme.inkMuted).frame(width: n > 0 ? 56 * max(0.04, min(1, n / max(state.mostSeeders, 1))) : 0, height: 3) }
            }
        }
    }

    @ViewBuilder private var size: some View {
        if let text = SourceDescription.formatSize(source.size) {
            let parts = text.split(separator: " ")
            Text("\(Text(parts[0]).fontWeight(.semibold).foregroundStyle(Theme.ink)) \(Text(parts.last ?? "").foregroundStyle(Theme.inkMuted))").monospacedDigit().lineLimit(1)
        }
    }

    @ViewBuilder private var sound: some View {
        if !source.opensPage {
            let a = p.audio
            let layout = a.channels >= 8 ? "7.1" : a.channels == 7 ? "6.1" : a.channels == 6 ? "5.1" : ""
            let words = [a.codec == .other || a.codec == .atmos ? "" : a.codec.rawValue, layout].filter { !$0.isEmpty }.joined(separator: " ")
            let languages = p.audioLanguages.filter { !$0.isEmpty && $0.lowercased() != "unknown" }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if let dub { mark(dub) }
                    if !words.isEmpty { Text(words).foregroundStyle(Theme.inkMuted).lineLimit(1) }
                    if source.hasAtmos { mark("ATMOS") }
                }
                if !languages.isEmpty {
                    let more = languages.count - 2
                    Text(languages.prefix(2).map { languageLabel($0, language: model.language) }.joined(separator: ", ") + (more > 0 ? " " + tr("+{n} more", ["n": more]) : ""))
                        .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        .help(languages.map { languageLabel($0, language: model.language) }.joined(separator: ", "))
                }
            }
        }
    }

    private var from: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                PickerAddonLogo(logo: state.logos[p.stream.addonId])
                Text(source.addonName.isEmpty ? tr("Source") : source.addonName).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            if let (words, symbol, tone) = availability {
                Label { Text(words).lineLimit(1) } icon: { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
                    .labelStyle(.titleAndIcon).font(Typeface.small).foregroundStyle(tone)
            }
        }
    }

    private var availability: (String, String, Color)? {
        if source.opensPage { return (tr("External"), "arrow.up.forward.square", Theme.inkMuted) }
        let names = model.pickDebrids
        let library = names.filter { p.inLibrary[$0.slug] == true }.map(\.name), cached = names.filter { p.cached[$0.slug] == true }.map(\.name)
        if !library.isEmpty { return (tr("In your {providers} library", ["providers": library.joined(separator: " + ")]), "bolt.fill", Theme.ink) }
        if !cached.isEmpty { return (tr("Cached on {providers}", ["providers": cached.joined(separator: " + ")]), "bolt.fill", Theme.inkMuted) }
        if SourceTable.isCachedAnywhere(p) { return (tr("Cached"), "bolt.fill", Theme.inkMuted) }
        guard p.playsFromPeers else { return nil }
        if let h = p.stream.infoHash?.lowercased(), state.queued.contains(h) { return (tr("Queued on {provider}", ["provider": "TorBox"]), "checkmark", Theme.success) }
        return names.isEmpty ? ("P2P", "point.3.connected.trianglepath.dotted", Theme.inkMuted) : (tr("Not cached yet"), "arrow.down.to.line", Theme.inkSubtle)
    }

    private var link: String? { p.stream.copyLink }

    private func copy() {
        guard let link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        withAnimation(Motion.quick) { copied = true }
        Task { try? await Task.sleep(for: .seconds(1.6)); withAnimation(Motion.quick) { copied = false } }
    }
}

struct PickerAddonLogo: View {
    let logo: String?
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24).fill(Theme.fillWell)
            Image(systemName: "puzzlepiece.extension").font(.system(size: size * 0.45)).foregroundStyle(Theme.inkSubtle)
            if let logo { RemoteImage(logo, width: size, height: size).clipShape(.rect(cornerRadius: size * 0.24)) }
        }
        .frame(width: size, height: size)
    }
}
