import HarborKit
import SwiftUI

/// The List's sources (play-picker, stremio-row.tsx): the quality, then what was read out of the release, then
/// the addon. The pointer and the keys share one light.
struct PickerList: View {
    let model: AppModel
    let state: PickerState
    let request: SourcesRequest
    let host: RoomSource?
    let press: (TableSource) -> Void
    let change: (Bool) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(state.rows) { s in
                PickerListRow(model: model, state: state, source: s, request: request, match: host?.closeness(s.source.parsed), press: press).transition(.opacity)
            }
        }
        .onHover { inside in state.holding = inside; if !inside, state.changed { change(false) } }
    }
}

private struct PickerListRow: View {
    let model: AppModel
    let state: PickerState
    let source: TableSource
    let request: SourcesRequest
    let match: RoomSource.Closeness?
    let press: (TableSource) -> Void

    var body: some View {
        let id = "row:\(source.id)", s = source.source, page = source.opensPage
        Color.clear.spot(id, press: { press(source) }) { _, lit in row(lit: lit) }
            .onTapGesture { press(source) }
            .onHover { if $0 { state.keys.point(id) } }
            .panelMenu {
                if !request.download {
                    if !page { Button(tr("Play"), systemImage: "play.fill") { press(source) } }
                    if model.canDownload, !page { Button(tr("Download this version"), systemImage: "arrow.down.to.line") { model.download(s, for: request) } }
                }
                SourceMenuItems(model: model, source: s.parsed)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func row(lit: Bool) -> some View {
        let s = source.source, facts = SourceDescription.facts(s.parsed), failed = model.failedSources.has(s.parsed.stream)
        let line = (facts.facts + sourceNotes(s.parsed, model.extras.debrids) + [s.parsed.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Flow(spacing: 8) {
                    Text(facts.quality).font(.system(size: 14, weight: .semibold)).foregroundStyle(failed ? Theme.inkMuted : Theme.ink)
                    if state.last == source.id { PlayedLast() }
                    HostMatch(match: match, long: true)
                    StreamBadgeChips(desk: model.streamBadges, source: s, art: model.flag("showQualityBadge"))
                }
                Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                if failed { Text(tr("Unavailable, try another.")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.danger).transition(.opacity) }
                if let words = description(s), !words.isEmpty {
                    Text(words).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.leading)
                        .lineLimit(model.flag("fullStreamDescription") ? nil : 1).truncationMode(.middle).padding(.top, 2)
                }
            }
            .opacity(failed ? 0.7 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if SourceActions.has(s.parsed, model) { SourceActions(model: model, source: s.parsed, shown: lit) }
            pill(s, lit: lit, failed: failed)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
        .contentShape(Rectangle())
        .compositingGroup()
        .lift(lit, width: 900)
    }

    /// The addon's own words about it, and the release's name when that is asked for.
    private func description(_ s: ScoredStream) -> String? {
        let stream = s.parsed.stream
        let own = (stream.title ?? stream.description)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = stream.behaviorHints?.filename
        guard model.flag("pickerShowFilename"), let file, own?.contains(file) != true else { return own ?? file }
        return [own, file].compactMap { $0 }.joined(separator: "\n")
    }

    /// What pressing the row does.
    private func pill(_ s: ScoredStream, lit: Bool, failed: Bool) -> some View {
        let page = source.opensPage
        return Group { if request.download { SourceDownloadLabel(model: model, request: request, source: s) } else { Label(page ? tr("Open in browser") : tr("Play"), systemImage: page ? "safari" : "play.fill") } }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 32)
            .foregroundStyle(lit ? .black : failed ? Theme.inkSubtle : Theme.ink)
            .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
            .fixedSize()
    }
}

/// What the List is of, over it.
struct ListHeader: View {
    let request: SourcesRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(request.download ? tr("Download") : tr("Sources")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
            if let v = request.episode {
                Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
        }
    }
}

/// There is another order now, and the rows stay as they are while the pointer or the keys are on them. Over the
/// list's foot: a line among the rows would move them.
struct ChangedPill: View {
    let change: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(tr("The list has changed."))
            Button { change(true) } label: { Text(tr("Update")).fontWeight(.semibold).foregroundStyle(Theme.ink).frame(height: 36).contentShape(Rectangle()) }
                .buttonStyle(.plain).spot("update", radius: 6) { change(true) }
        }
        .modifier(FootPill())
    }
}

private struct FootPill: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 12)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            .padding(.horizontal, 14).frame(height: 36)
            .background(.ultraThinMaterial, in: .capsule).background(Theme.elevated.opacity(0.8), in: .capsule)
            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
    }
}

/// Which addon hasn't answered yet, each in its turn (pending-addon.tsx).
struct WaitingPill: View {
    let model: AppModel
    let pending: [String]
    let logos: [String: String]
    @State private var turn = 0

    var body: some View {
        let waited = pending.compactMap { id in model.addon(like: id).map { (id: $0.id, name: $0.name, logo: logos[$0.id]) } }
        let now = waited.isEmpty ? nil : waited[turn % waited.count]
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            if let now {
                HStack(spacing: 8) {
                    Text(tr("Waiting for"))
                    SourceAddonMark(logo: now.logo, name: now.name).frame(width: 20, height: 20).background(Theme.fillWell).clipShape(.rect(cornerRadius: 5))
                    Text(now.name).fontWeight(.semibold).foregroundStyle(Theme.ink)
                }
                .id(now.id).transition(.opacity)
            } else { Text(tr("Loading more sources")) }
        }
        .modifier(FootPill())
        .allowsHitTesting(false)
        .task(id: waited.count > 1) {
            guard waited.count > 1 else { return }
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1800)); if !Task.isCancelled { withAnimation(Motion.quick) { turn += 1 } } }
        }
    }
}
