import HarborKit
import SwiftUI

/// Harbor's pick above the list: the button that starts it, what it is in a sentence and why; and which kind of
/// source goes first.
struct PickerPick: View {
    let model: AppModel
    let state: PickerState
    let press: (TableSource) -> Void
    let mode: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 24) { pick.frame(minWidth: 380, maxWidth: .infinity, alignment: .leading); PickerModes(model: model, mode: mode) }
            VStack(alignment: .leading, spacing: 18) { pick; PickerModes(model: model, mode: mode) }
        }
    }

    @ViewBuilder private var pick: some View {
        if let p = state.pick {
            let failed = model.failedSources.has(p.source.parsed.stream)
            HStack(spacing: 22) {
                PickButton(model: model, source: p, press: press)
                VStack(alignment: .leading, spacing: 5) {
                    Text(PickerWords.pick(p, filtered: !state.filters.isEmpty)).font(.system(size: 20, weight: .medium))
                    let why = failed ? tr("Unavailable, try another.") : state.reasons.map(PickerWords.reason).joined(separator: " ")
                    if !why.isEmpty { Text(why).font(.system(size: 14, weight: failed ? .medium : .regular)).foregroundStyle(failed ? Theme.danger : Theme.inkMuted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .id(p.id).transition(.opacity)
            }
        }
    }
}

/// What starts the pick, and what pressing it does.
struct PickButton: View {
    let model: AppModel
    let source: TableSource
    let press: (TableSource) -> Void

    var body: some View {
        let p = source
        let action = PickAction.of(p, model), busy = model.extras.debrids.sending != nil && model.extras.debrids.sending == p.source.parsed.stream.infoHash?.lowercased()
        let together = model.extras.party.joined
        let (label, symbol): (String, String) = switch action {
        case .play: together ? (tr("Play Together"), "person.2.fill") : (tr("Play"), "play.fill")
        case .page: (tr("Open in browser"), "arrow.up.forward.square")
        case .cache(let s): busy ? (tr("Sending to {provider}", ["provider": s]), "arrow.down.to.line") : (tr("Cache on {provider}", ["provider": s]), "arrow.down.to.line")
        case .queued(let s): (tr("Queued on {provider}", ["provider": s]), "checkmark")
        case .none: (tr("Not cached"), "bolt.slash")
        }
        let main = action == .play || action == .page, dead = action == .none || busy || { if case .queued = action { true } else { false } }()
        return Button { press(p) } label: {
            Label(label, systemImage: symbol)
                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                .foregroundStyle(main ? .black : Theme.ink)
                .padding(.horizontal, 24).frame(height: 46)
                .background(main ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .capsule)
                .contentShape(Capsule())
                .contentTransition(.opacity)
        }
        .buttonStyle(.plain).fixedSize().disabled(dead).opacity(dead ? 0.6 : 1)
        .spot("pick", on: !dead, press: { press(p) }) { v, lit in v.buttonLift(lit) }
    }
}

/// Which kind of source goes first.
struct PickerModes: View {
    let model: AppModel
    let mode: (String) -> Void

    var body: some View {
        let now = model.setting("streamMode")?.string ?? "both"
        return HStack(spacing: 2) {
            ForEach([("both", tr("Both")), ("addons", tr("Direct/debrid")), ("p2p", tr("P2P"))], id: \.0) { value, label in
                let on = value == now
                Button { mode(value) } label: {
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Theme.canvas : Theme.inkMuted)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(on ? Theme.ink : .clear, in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                .spot("mode:\(value)", radius: 11) { mode(value) }
            }
        }
        .padding(3).background(Theme.elevated, in: .rect(cornerRadius: 11)).fixedSize()
        .help(tr("Prefer these sources"))
    }
}

/// Addons that failed, a service out of reach, and why a list is empty (picker-empty-ladder.tsx).
struct PickerNotes: View {
    let model: AppModel
    let desk: SourceDesk
    let state: PickerState
    let request: SourcesRequest
    let released: String?
    /// To the next part of the page.
    let gap: CGFloat
    let recheck: () -> Void
    let loosen: (StreamChoices.Safety) -> Void
    /// What went wrong, as far as it is told: a note would push the rows from under the pointer.
    @State private var told = Wrong()

    private struct Wrong: Equatable { var debrid: DebridDesk.Trouble?, failures: [AddonAnswer] = [] }
    private var wrong: Wrong { Wrong(debrid: model.extras.debrids.troubles.first, failures: desk.done ? desk.failures : []) }
    private func tell() { if !state.inUse, told != wrong { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { told = wrong } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let fault = told.debrid {
                note(fault.words, tr("Some of your cached sources may be missing from this list. This is a debrid-side issue, not a problem with your subscription."))
            }
            if !told.failures.isEmpty {
                note(told.failures.count == 1 ? tr("A source couldn't be reached") : tr("{n} sources couldn't be reached", ["n": told.failures.count]),
                     told.failures.map { "\($0.name.isEmpty ? tr("Addon") : $0.name) — \($0.failure.map(PickerWords.failure) ?? "")" }.joined(separator: " · "))
            }
            if none { if desk.done { nothing.transition(.opacity) } else { waiting } } else if desk.done { few }
        }
        .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: desk.done)
        // With nothing to say it takes no room.
        .padding(.bottom, told == Wrong() && !none && !(desk.done && scarce) ? 0 : gap)
        .onChange(of: wrong, initial: true) { tell() }
        .onChange(of: state.holding) { tell() }
    }

    private var none: Bool { model.active?.kid == true ? desk.found.playable.isEmpty : desk.found.all.isEmpty }
    /// One or two sources are left of more.
    private var scarce: Bool { desk.found.all.count <= 2 && desk.found.raw > desk.found.all.count && desk.safety != .off }

    private func note(_ title: String, _ words: String) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typeface.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(words).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(tr("Recheck"), action: recheck).buttonStyle(.setting).disabled(!desk.done).spot("recheck:\(title)", on: desk.done, radius: 13, press: recheck)
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .background(Theme.elevated, in: .rect(cornerRadius: 14))
        .transition(.opacity)
    }

    private var waiting: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(tr("Searching sources…")).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
        }
        .padding(.vertical, 60).frame(maxWidth: .infinity).transition(.opacity)
    }

    private var daysOut: Double? {
        guard request.title.isMovie, let released, let day = try? Date(String(released.prefix(10)) + "T00:00:00Z", strategy: .iso8601) else { return nil }
        return Date().timeIntervalSince(day) / 86_400
    }

    /// Plugins that said why they have nothing, lately.
    private var outages: some View {
        let desk = PluginDesk.shared, adult = model.adultPlugins
        let out = (model.flag("pluginsEnabled") ? desk.plugins.filter { $0.runs(adult: adult) } : []).compactMap { p -> (name: String, why: String)? in
            guard let h = desk.health[p.id], let why = h.skip, let at = h.skipped, at.timeIntervalSinceNow > -180 else { return nil }
            return (p.entry.name, why)
        }
        return Group {
            if !out.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text(tr("Sources unavailable")).font(Typeface.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    ForEach(out, id: \.name) { o in Text("\(Text(o.name).fontWeight(.semibold).foregroundStyle(Theme.ink)) · \(o.why)").font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.vertical, 13).background(Theme.elevated, in: .rect(cornerRadius: 14))
            }
        }
    }

    private var nothing: some View { VStack(alignment: .leading, spacing: 12) { outages; reasons } }

    @ViewBuilder private var reasons: some View {
        let found = desk.found, off = desk.safety == .off || model.setting("streamFilterLevel")?.string == "off"
        if found.raw == 0 {
            if desk.asked == 0 {
                empty(tr("No sources found"), request.title.name, tr("Harbor has no streaming source to ask yet. Add one to play this."),
                      model.canOpenSettings && model.seesStremio ? (tr("Browse addons"), { model.goTo(.addons) }) : nil)
            } else {
                empty(tr("No source returned a stream"),
                      desk.asked == 1 ? tr("Harbor queried 1 addon and got nothing back") : tr("Harbor queried {n} addons and got nothing back", ["n": desk.asked]),
                      tr("Tried IDs: {ids}", ["ids": request.videoId]), nil)
            }
        } else if SourcePick.stillInCinemas(daysOut: daysOut, reasons: found.dropped, found: found.raw) {
            empty(tr("Not out yet"), request.title.name,
                  tr("No clean release has surfaced yet. This may be too new. Harbor's filters dropped everything that came back as wrong-movie noise."),
                  off ? nil : (tr("Show everything anyway"), { loosen(.off) }), end: off ? tr("Filters off · still empty") : nil)
        } else if found.dropped.isEmpty {
            // Nothing suspicious: torrents, and neither a service nor peers to play them.
            empty(tr("No sources found"), request.title.name,
                  tr("No playable streams turned up, and no debrid is configured. Real-Debrid, TorBox, AllDebrid, Premiumize, or Debrid-Link will unlock raw torrent results. Some addons bake debrid in (Sootio, Comet/ElfHosted, MediaFusion/ElfHosted) and play without your own keys."),
                  model.canOpenSettings ? (tr("Set up a debrid"), { model.openSettings(page: "streaming") }) : nil)
        } else {
            VStack(alignment: .leading, spacing: 22) {
                empty(found.raw == 1 ? tr("1 source · 0 made it through") : tr("{n} sources · 0 made it through", ["n": found.raw]), tr("Strict filters dropped everything"),
                      tr("Harbor blocks suspicious files and mismatched releases by default. For older shows and unusual titles this is sometimes too tight."),
                      off ? nil : (tr("Search wider"), { loosen(desk.safety == .balanced || model.setting("streamFilterLevel")?.string == "balanced" ? .off : .balanced) }),
                      end: off ? tr("Wide search · still empty") : nil)
                Flow(spacing: 6) {
                    ForEach(SourcePick.leftOut(found.dropped), id: \.label) { r in
                        Text("\(r.count) \(PickerWords.leftOut(r.label))").font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted)
                            .padding(.horizontal, 10).frame(height: 26).background(Theme.fillWell, in: .capsule)
                    }
                }
            }
        }
    }

    private func empty(_ eyebrow: String, _ title: String, _ words: String, _ action: (String, () -> Void)?, end: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(eyebrow).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle)
            Text(title).font(Typeface.title).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(words).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(3).frame(maxWidth: 560, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action.0, action: action.1).buttonStyle(.settingMain).spot("wider", radius: 13, press: action.1).padding(.top, 8) }
            if let end { Text(end).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.top, 4) }
        }
        .padding(.top, 36)
    }

    @ViewBuilder private var few: some View {
        let n = desk.found.all.count, gone = desk.found.raw - n
        if scarce {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(n == 1 ? tr("Only 1 source after filtering") : tr("Only 2 sources after filtering")).font(Typeface.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text((n == 1 ? tr("Clean releases for this title haven't surfaced yet. The result below may not match the title you're looking for, so confirm the filename and size before playing.")
                        : tr("Clean releases for this title are still scarce. Confirm the filename and size before playing.")) + " "
                        + (gone == 1 ? tr("Harbor dropped {n} suspicious or mismatched result.", ["n": gone]) : tr("Harbor dropped {n} suspicious or mismatched results.", ["n": gone])))
                        .font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(tr("Show everything anyway")) { loosen(.off) }.buttonStyle(.setting).spot("wider", radius: 13) { loosen(.off) }
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background(Theme.elevated, in: .rect(cornerRadius: 14))
            .transition(.opacity)
        }
    }
}

/// Why a source marked as cached may still not play (cached-tip.tsx).
struct CachedTip: View {
    let model: AppModel
    @State private var open = false

    var body: some View {
        let flip = { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { open.toggle() } }
        VStack(alignment: .leading, spacing: 8) {
            Button(action: flip) {
                Label(tr("Says “cached” but won’t play?"), systemImage: "questionmark.circle").labelStyle(.titleAndIcon).font(Typeface.small.weight(.medium)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(open ? Theme.inkMuted : Theme.inkSubtle).spot("cachedTip", radius: 8, press: flip)
            if open {
                Text(tr("“Cached” just means your addon thinks that file is already saved on your debrid, ready to play instantly. That flag isn’t always right: sometimes the file isn’t actually there yet. When that happens the source won’t start, or it plays a short broken clip. It’s not a Harbor problem: pick another source, or give it a minute to finish caching and try again."))
                    .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineSpacing(3).frame(maxWidth: 520, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 11).background(Theme.elevated.opacity(0.7), in: .rect(cornerRadius: 12))
                    .transition(.opacity)
            }
        }
    }
}
