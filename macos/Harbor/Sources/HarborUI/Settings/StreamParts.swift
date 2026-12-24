import HarborKit
import SwiftUI

/// Settings › Sources › Sorting: which addon's results lead (stream-priority-card.tsx).
struct StreamPriorityPart: View {
    let model: AppModel
    @State private var held: CarriedLine?

    private struct Entry: Identifiable {
        var key: String
        var name: String
        var installed: Bool
        var id: String { key }
    }

    var body: some View {
        let own = StreamPriorityList.read(model.settings), list = entries(own), others = model.addons.count { !$0.givesStreams }
        VStack(alignment: .leading, spacing: 16) {
            if list.count(where: \.installed) < 2, own.isEmpty {
                Text(tr("Priority applies once you have two or more stream addons.")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
            } else {
                HStack(spacing: 14) {
                    Text(own.isEmpty ? tr("Following addon order") : tr("Custom")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    if !own.isEmpty { Button(tr("Use addon order")) { model.change(StreamPriorityList.field, .array([])) }.buttonStyle(.setting) }
                }
                .frame(height: 34)
                SettingLines {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                        SettingLine(id: "priority.\(e.key)", title: e.name, desc: e.installed ? nil : tr("Not installed"), step: { move(list, i, $0) }) {
                            DragGrip(id: e.key, order: list.map(\.key), held: $held, reduce: model.reduceMotion) { put(list.moving($0, to: $1)) }
                        } control: {
                            HStack(spacing: 2) {
                                if !e.installed { SettingIcon(symbol: "xmark", label: tr("Remove from list"), danger: true) { put(list.filter { $0.key != e.key }) } }
                                SettingIcon(symbol: "chevron.up", label: tr("Move up")) { move(list, i, -1) }.disabled(i == 0)
                                SettingIcon(symbol: "chevron.down", label: tr("Move down")) { move(list, i, 1) }.disabled(i == list.count - 1)
                            }
                        }
                        .opacity(e.installed ? 1 : 0.6)
                        .carried(e.key, held)
                    }
                }
            }
            if others > 0 {
                Text(tr("{n} addons don't provide streams and aren't listed.", ["n": others])).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
        }
        .animation(Motion.quick, value: list.map(\.key))
    }

    private func entries(_ own: [StreamPriorityList.Entry]) -> [Entry] {
        var live: [Entry] = [], seen = Set<String>()
        for a in model.addons where a.givesStreams {
            let key = AddonRanking.key(a.ranked)
            if seen.insert(key).inserted { live.append(Entry(key: key, name: a.name, installed: true)) }
        }
        let first = own.map { e in live.first { $0.key == e.key } ?? Entry(key: e.key, name: e.name, installed: false) }
        return first + live.filter { l in !own.contains { $0.key == l.key } }
    }

    private func move(_ list: [Entry], _ i: Int, _ by: Int) {
        var next = list
        guard next.indices.contains(i), next.indices.contains(i + by) else { return }
        next.swapAt(i, i + by)
        put(next)
    }

    private func put(_ list: [Entry]) {
        model.change(StreamPriorityList.field, StreamPriorityList.json(list.map { .init(key: $0.key, name: $0.name) }))
    }
}

/// Settings › Stream filters: the saved ones, and the one in use (stream-filters-panel.tsx).
struct StreamFiltersPart: View {
    let model: AppModel

    var body: some View {
        let list = CustomStreamFilters.saved(model.settings), active = CustomStreamFilters.active(model.settings)?.id
        VStack(alignment: .leading, spacing: 16) {
            SettingLines {
                SettingLine(id: "filter.none", title: tr("No filter"), desc: tr("Remove the saved quality preference. Your other stream settings still apply."),
                            press: { pick(nil) }) { Dot(on: active == nil) } control: { EmptyView() }
                ForEach(list, id: \.id) { f in
                    let empty = CustomStreamFilters.isEmpty(f)
                    SettingLine(id: "filter.\(f.id)", title: f.name.isEmpty ? tr("Untitled filter") : f.name,
                                desc: empty ? tr("No preferences selected. Edit this filter to choose the streams you prefer.") : Self.summary(f),
                                press: { empty ? model.center.push(.filter(f.id)) : pick(f.id) }) {
                        Dot(on: active == f.id).opacity(empty ? 0.4 : 1)
                    } control: {
                        HStack(spacing: 8) {
                            Button(tr("Edit")) { model.center.push(.filter(f.id)) }.buttonStyle(.setting)
                            SettingIcon(symbol: "trash", label: tr("Delete filter"), danger: true) { model.removeFilter(f) }
                        }
                    }
                }
            }
            if list.isEmpty {
                Text(tr("Create your first filter with the stream quality you prefer.")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
            }
            Text(tr("A filter applies everywhere Harbor picks a stream: the source picker and the instant pick.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            Button(tr("New filter")) { model.center.push(.filter(UUID().uuidString.lowercased())) }.buttonStyle(.settingMain)
        }
        .animation(Motion.quick, value: list.map(\.id))
    }

    private func pick(_ id: String?) { model.change(CustomStreamFilters.activeField, id.map(JSON.string) ?? .null) }

    /// "4K, 1080p · HEVC · HDR · Max 20 GB".
    static func summary(_ f: CustomStreamFilter) -> String {
        var parts = [f.resolution, f.source, f.codec, f.audio].compactMap { $0 }.filter { !$0.isEmpty }.map { $0.map(word).joined(separator: ", ") }
        if f.requireHdr == true { parts.append(tr("HDR")) }
        if f.cachedOnly == true { parts.append(tr("Cached")) }
        if let n = f.minSeeders, n > 0 { parts.append(tr("{n}+ seeds", ["n": Int(n)])) }
        if let n = f.maxSizeGb, n > 0 { parts.append(tr("Max {n} GB", ["n": n.formatted(.number.precision(.fractionLength(0...1)))])) }
        return parts.joined(separator: " · ")
    }

    static func word(_ v: String) -> String { v == "Other" ? tr("Other") : v }
}

/// The picked one of several: a ring, filled.
struct Dot: View {
    let on: Bool
    var body: some View {
        Circle().strokeBorder(on ? Theme.ink : Theme.edge, lineWidth: on ? 5.5 : 1.5).frame(width: 18, height: 18)
            .animation(Motion.quick, value: on)
    }
}

extension AppModel {
    /// `over`: asked over a page and not in Settings.
    func removeFilter(_ f: CustomStreamFilter, over: Bool = false, then: @escaping () -> Void = {}) {
        let name = f.name.isEmpty ? tr("Untitled filter") : f.name
        let title = tr("Delete filter"), text = tr("Delete {name}? Saved filters cannot be brought back.", ["name": name])
        let go = { [self] in
            change(CustomStreamFilters.removing(f.id, in: settings))
            then()
        }
        if over { desk.ask { close in ConfirmDialog(title: title, text: text, action: tr("Delete"), danger: true, go: go, close: close) } }
        else { center.confirm(title, text, tr("Delete"), go) }
    }
}

/// One filter: its name and what a stream has to be.
struct StreamFilterEditorPart: View {
    let model: AppModel
    let id: String
    /// Set where it stands over a page and not in Settings.
    var done: (() -> Void)?
    @State private var draft: CustomStreamFilter?
    @FocusState private var naming: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        let f = draft ?? CustomStreamFilter(id: id, name: ""), saved = model.streamFilter(id)
        VStack(alignment: .leading, spacing: 30) {
            Text(tr("Choose a name, then select the resolutions, sources, codecs and audio you prefer.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
            SettingField(placeholder: tr("My filter"), text: bind(\.name, ""), width: 320, focus: $naming, submit: { naming = false; leave() })
            Choices(title: tr("Resolution"), options: Resolution.allCases.map(\.rawValue), picked: bind(\.resolution))
            Choices(title: tr("Source"), options: Source.allCases.map(\.rawValue), picked: bind(\.source))
            Choices(title: tr("Codec"), options: Codec.allCases.map(\.rawValue), picked: bind(\.codec))
            Choices(title: tr("Audio"), options: AudioCodec.allCases.map(\.rawValue), picked: bind(\.audio))
            SettingLines {
                toggle("filter.hdr", tr("HDR only"), tr("Match Dolby Vision, HDR10 and HLG streams."), \.requireHdr)
                toggle("filter.cached", tr("Cached only"), tr("Match streams marked as cached or already in your debrid library."), \.cachedOnly)
                number("filter.seeds", tr("Minimum seeders"), tr("Excludes streams with fewer seeders or no seeder count. Leave blank or enter 0 for any."), \.minSeeders, 0...200, 5) { $0 > 0 ? "\(Int($0))+" : tr("Any") }
                number("filter.size", tr("Maximum size (GB)"), tr("Unknown sizes still match. Leave blank or enter 0 for any."), \.maxSizeGb, 0...100, 1) { $0 > 0 ? tr("{n} GB", ["n": Int($0)]) : tr("Any") }
            }
            if CustomStreamFilters.isEmpty(f) {
                Text(tr("No preferences selected. This filter matches every stream.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).transition(.opacity)
            }
            HStack(spacing: 10) {
                Button(saved == nil ? tr("Create") : tr("common.save")) { save(f) }.buttonStyle(.settingMain).disabled(saved == f)
                if let saved { Button(tr("Delete filter")) { model.removeFilter(saved, over: done != nil, then: done ?? { model.center.pop() }) }.buttonStyle(.settingDanger) }
            }
        }
        .animation(Motion.quick, value: CustomStreamFilters.isEmpty(f))
        .onAppear { if draft == nil { draft = model.streamFilter(id) ?? CustomStreamFilter(id: id, name: "") } }
    }

    private func save(_ f: CustomStreamFilter) {
        var next = f
        next.name = f.name.trimmingCharacters(in: .whitespaces)
        if next.name.isEmpty { next.name = tr("Untitled filter") }
        model.change(CustomStreamFilters.saving(next, in: model.settings))
        if let done { done() } else { model.center.pop() }
    }

    private func bind<V>(_ path: WritableKeyPath<CustomStreamFilter, V>, _ blank: V) -> Binding<V> {
        Binding(get: { draft?[keyPath: path] ?? blank }, set: { draft?[keyPath: path] = $0 })
    }

    private func bind(_ path: WritableKeyPath<CustomStreamFilter, [String]?>) -> Binding<[String]> {
        Binding(get: { draft?[keyPath: path] ?? [] }, set: { draft?[keyPath: path] = $0 })
    }

    private func toggle(_ id: String, _ title: String, _ desc: String, _ path: WritableKeyPath<CustomStreamFilter, Bool?>) -> some View {
        let on = draft?[keyPath: path] ?? false
        return SettingLine(id: id, title: title, desc: desc, press: { draft?[keyPath: path] = !on }, step: { draft?[keyPath: path] = $0 > 0 }) {
            WhiteSwitch(on: on) { draft?[keyPath: path] = !on }
        }
    }

    private func number(_ id: String, _ title: String, _ desc: String, _ path: WritableKeyPath<CustomStreamFilter, Double?>, _ range: ClosedRange<Double>, _ step: Double,
                        text: (Double) -> String) -> some View {
        let now = draft?[keyPath: path] ?? 0
        let put: (Double) -> Void = { v in
            let r = min(max((v / step).rounded() * step, range.lowerBound), range.upperBound)
            draft?[keyPath: path] = r > 0 ? r : nil
        }
        return SettingLine(id: id, title: title, desc: desc, step: { put(now + Double($0) * step) }) {
            SliderControl(value: min(now, range.upperBound), range: range, step: step, text: text(now), slide: put)
        }
    }
}

/// Words to pick any of, filled when picked.
private struct Choices: View {
    let title: String
    let options: [String]
    @Binding var picked: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: title)
            Flow(spacing: 8) {
                ForEach(options, id: \.self) { o in
                    let on = picked.contains(o)
                    Button { picked = options.filter { $0 == o ? !on : picked.contains($0) } } label: {
                        Text(StreamFiltersPart.word(o)).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Theme.canvas : Theme.ink)
                            .padding(.horizontal, 14).frame(height: 32)
                            .background(on ? Theme.ink : Theme.elevated, in: .rect(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .animation(Motion.quick, value: on)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// Lines of what fits, one after another.
struct Flow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let spots = place(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? spots.map(\.maxX).max() ?? 0, height: spots.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY), proposal: ProposedViewSize(spot.size))
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var out: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, first = 0
        // Lower ones stand in the middle of their line.
        func settle() { for i in first..<out.count { out[i].origin.y += (line - out[i].height) / 2 }; first = out.count }
        for v in subviews {
            var s = v.sizeThatFits(.unspecified)
            if s.width > width { s = v.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + s.width > width { settle(); x = 0; y += line + spacing; line = 0 }
            out.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + spacing
            line = max(line, s.height)
        }
        settle()
        return out
    }
}
