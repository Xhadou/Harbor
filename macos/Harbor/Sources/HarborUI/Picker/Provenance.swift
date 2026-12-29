import HarborKit
import SwiftUI

// Where the Card's source comes from, and what became of all that was found (play-provenance.tsx, source-diagnostic.tsx).

/// By the button that starts it: what it plays through, and which addon knew of it.
struct Provenance: View {
    let model: AppModel
    let source: TableSource
    let logo: String?

    var body: some View {
        let p = source.source.parsed, services = model.pickDebrids
        VStack(alignment: .leading, spacing: 4) {
            if p.stream.url?.isEmpty == false || source.opensPage { line(tr("via"), addon: true) } else if services.isEmpty {
                if TorrentRules(settings: model.settings).allows(p) {
                    line(tr("Streams from peers"))
                    line(tr("found by"), addon: true)
                } else {
                    line(tr("No debrid configured"), tone: Theme.danger)
                    line(tr("add one in settings") + " · " + tr("found by"), addon: true)
                }
            } else {
                if source.startsAtOnce { line("\(tr("plays via")) \((services.first { p.cached[$0.slug] == true || p.inLibrary[$0.slug] == true } ?? services[0]).name)", bolt: true) } else { line(tr("uncached on debrid")) }
                line(tr("found by"), addon: true)
            }
        }
        .font(Typeface.small.weight(.medium)).lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func line(_ words: String, addon: Bool = false, bolt: Bool = false, tone: Color = Theme.inkMuted) -> some View {
        HStack(spacing: 6) {
            if bolt { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(Theme.accent) }
            Text(words).foregroundStyle(tone)
            if addon {
                PickerAddonLogo(logo: logo, id: source.source.parsed.stream.addonId, name: source.addonName, size: 16)
                Text(source.addonName.isEmpty ? tr("Unknown") : source.addonName).foregroundStyle(Theme.ink)
            }
        }
    }
}

/// How many were found and by whom, pressed for the counts of each.
struct SourceTallyLine: View {
    let model: AppModel
    let tally: SourceTally
    @State private var open = false

    var body: some View {
        let flip = { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { open.toggle() } }
        VStack(alignment: .leading, spacing: 8) {
            Button(action: flip) {
                HStack(spacing: 7) {
                    Text(tr("{n} cached", ["n": tally.cached])).fontWeight(.semibold).foregroundStyle(Theme.inkMuted)
                    Text(verbatim: "·")
                    Text(tally.found.count == 1 ? tr("{total} found across 1 source", ["total": tally.total]) : tr("{total} found across {n} sources", ["total": tally.total, "n": tally.found.count]))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).spot("tally", radius: 8, press: flip)
            if open {
                Flow(spacing: 9) {
                    Text(tr("{n} kept after dedupe", ["n": tally.kept])).foregroundStyle(Theme.inkMuted)
                    if tally.found.isEmpty { Text(tr("no sources returned anything")) }
                    ForEach(tally.found, id: \.name) { f in Text("\(f.name.isEmpty ? tr("Unknown") : f.name) \(Text("\(f.count)").foregroundStyle(Theme.inkMuted))") }
                }
                .transition(.opacity)
            }
        }
        .font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
    }
}

/// That a quality is only what an addon says it is.
struct QualityWarning: View {
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: { Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(open ? Theme.ink : Theme.inkSubtle).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).onHover { open = $0 }
            .accessibilityLabel(tr("Quality labels come from addons"))
            .spot("qualityNote", radius: 8) { open.toggle() }
            .panelPopover(isPresented: $open, quiet: true) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Quality labels come from addons")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("Each source's resolution is whatever the addon claimed. Some addons mislabel files: a 1080p or 4K tag on a brand-new theatrical release is often a CAM or TS rebadged. Harbor pushes obvious mismatches down the ranking, but if a top result looks suspicious, look through all sources or pick a lower quality instead."))
                        .font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineSpacing(3)
                }
                .fixedSize(horizontal: false, vertical: true).padding(16).frame(width: 320, alignment: .leading)
            }
    }
}

/// A picked source that can't be opened, over the list it was picked from.
struct TroubleNote: View {
    let words: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.danger)
            Text(words).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            SettingIcon(symbol: "xmark", label: tr("Dismiss"), action: close).spot("trouble", radius: 13, press: close)
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 11)
        .background(Theme.elevated, in: .rect(cornerRadius: 14))
        .transition(.opacity)
    }
}
