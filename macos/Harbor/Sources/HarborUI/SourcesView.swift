import HarborKit
import SwiftUI

/// A video's sources, ranked by StreamPipeline, best first (play-picker, stremio-row.tsx): the
/// quality, then what was read out of the release, then the addon. Up and Down move, Return plays.
struct SourcesView: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var ranked: [ScoredStream]?
    @State private var desk = SourceDesk()
    /// What is at home already: over the addons' sources, not ranked among them.
    @State private var held: [HeldCopy] = []
    @State private var meta: Meta?
    @State private var light = ListLight()
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            RemoteImage(request.title.backdrop, width: 1600, height: 900)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .blur(radius: model.flag("streamBackdropBlur") ? 60 : 0)
                .opacity(0.35)
                .clipped()
            Theme.canvas.opacity(0.72)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        header.padding(.bottom, 16)
                        if !held.isEmpty {
                            HeldRows(model: model, title: request.title, copies: held, active: active, light: $light, play: play).padding(.bottom, 14).transition(.opacity)
                        }
                        content
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, Theme.pageInset)
                    .padding(.top, 72)
                    .padding(.bottom, 64)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: light.steps) { withAnimation(Motion.quick) { proxy.scrollTo(light.at, anchor: .center) } }
            }
        }
        .background(Theme.canvas)
        .holdsKeys($focused, when: active, model: model)
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { light.step(max(light.at - 1, saved == nil ? 0 : -1)); return .handled }
        .onKeyPress(.downArrow) { light.step(min(light.at + 1, max(held.count + (ranked?.count ?? 0) - 1, 0))); return .handled }
        .onKeyPress(.return) {
            if light.at == -1, let saved { model.extras.downloads.play(saved) } else if held.indices.contains(light.at) { play(held[light.at]) }
            else if let list = arranged, list.indices.contains(light.at - held.count) { play(list[light.at - held.count]) }
            return .handled
        }
        .task {
            async let run: Void = desk.run(request, model: model, partial: false, auto: request.auto, host: { host })
            async let details = try? model.meta(request.title)
            await run
            meta = await details
            guard !Task.isCancelled else { return }
            if active, let start = model.starting(desk.order, host: host) {
                model.play(start.pick, for: filled, meta: meta, others: start.others)
                model.dropSources()
                return
            }
            // It was to start, and the viewer has gone elsewhere: the list then, whole.
            if !desk.done { await desk.run(request, model: model, partial: false) }
            guard !Task.isCancelled else { return }
            let list = listsPages ? desk.found.all : desk.found.playable
            withAnimation(Motion.quick) { ranked = list; if saved != nil { light.at = -1 } }
            if !request.download { model.extras.debrids.prepare(list, for: filled) }
        }
        .onChange(of: desk.found.raw) { if desk.gaveUp, !desk.done { withAnimation(Motion.quick) { ranked = desk.found.playable } } }
        .task { if request.download || model.extras.party.joined { return }; let found = await model.held(request); withAnimation(Motion.quick) { held = found } }
    }

    private var listsPages: Bool { request.auto == nil && !request.download && model.active?.kid != true }

    /// What the party's host has on, when this is what the party watches.
    private var host: RoomSource? { request.download ? nil : model.extras.party.hostSource(for: request.title, video: request.videoId, roomId: request.roomId) }

    /// The nearest to the host's first; else as ranked.
    private var arranged: [ScoredStream]? { ranked.map { list in host?.nearest(list) ?? list } }

    /// The one on this Mac already, before all others.
    private var saved: DownloadItem? { request.download ? nil : model.extras.downloads.saved(title: request.title.id, video: request.videoId) }

    /// The request with what its details added: a card knows little more than a name.
    private var filled: SourcesRequest {
        guard let meta else { return request }
        var r = request
        r.episode = r.episode ?? meta.videos.first { $0.id == r.videoId }
        r.title.genres = r.title.genres.isEmpty ? meta.genres : r.title.genres
        r.title.background = r.title.background ?? meta.background
        r.title.logo = r.title.logo ?? meta.logo
        r.title.releaseInfo = r.title.releaseInfo ?? meta.releaseInfo
        return r
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(request.download ? tr("Download") : tr("Sources")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
            if let v = filled.episode {
                Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let host { HostSource(source: host).padding(.bottom, 8).transition(.opacity) }
        if ranked != nil { DebridTroubleNote(model: model) { recheck() } }
        if let ranked = arranged {
            if ranked.isEmpty, !held.isEmpty || saved != nil {
                // What stands above is enough.
            } else if ranked.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("No sources found")).font(Typeface.heading).foregroundStyle(Theme.ink)
                    Text(request.title.name).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                }
                .padding(.top, 24)
            } else {
                let carry = model.playedLast(ranked, filled)
                if let saved { savedRow(saved).id(-1) }
                ForEach(Array(ranked.enumerated()), id: \.offset) { i, s in
                    row(s, index: held.count + i, playedLast: carry != nil && carry == s).id(held.count + i)
                }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(tr("Searching sources…")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .padding(.top, 24)
        }
    }

    private func row(_ s: ScoredStream, index: Int, playedLast: Bool) -> some View {
        let facts = SourceDescription.facts(s.parsed)
        let lit = index == light.at && active
        let actions = SourceActions.has(s.parsed, model), page = s.parsed.stream.opensPage
        let line = (facts.facts + sourceNotes(s.parsed, model.extras.debrids) + [s.parsed.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { play(s) } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(facts.quality).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        if playedLast {
                            Label(tr("Played last"), systemImage: "clock.arrow.circlepath")
                                .font(Typeface.caption.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        HostMatch(match: host?.closeness(s.parsed), long: true)
                        StreamBadgeChips(desk: model.streamBadges, source: s, art: model.flag("showQualityBadge"))
                    }
                    Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if let words = description(s), !words.isEmpty {
                        Text(words).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.leading)
                            .lineLimit(model.flag("fullStreamDescription") ? nil : 1).truncationMode(.middle).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, actions ? 72 : 0)
                pill(s, lit: lit)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
            .contentShape(Rectangle())
            .compositingGroup()
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if actions { HStack(spacing: 8) { SourceActions(model: model, source: s.parsed, shown: lit); pill(s, lit: lit).hidden() }.padding(.trailing, 18) }
        }
        .panelMenu {
            if !request.download {
                if !page { Button(tr("Play"), systemImage: "play.fill") { play(s) } }
                if model.canDownload, !page { Button(tr("Download this version"), systemImage: "arrow.down.to.line") { model.download(s, for: request) } }
            }
            SourceMenuItems(model: model, source: s.parsed)
        }
        .points($light, at: index)
    }

    private func savedRow(_ d: DownloadItem) -> some View {
        let lit = light.at == -1 && active
        return Button { model.extras.downloads.play(d) } label: {
            SavedLine(item: d, lit: lit)
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
            .contentShape(Rectangle())
            .compositingGroup()
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .points($light, at: -1)
    }

    /// The addon's own words about it, and the release's name when that is asked for.
    private func description(_ s: ScoredStream) -> String? {
        let stream = s.parsed.stream
        let own = (stream.title ?? stream.description)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = stream.behaviorHints?.filename
        guard model.flag("pickerShowFilename"), let file, own?.contains(file) != true else { return own ?? file }
        return [own, file].compactMap { $0 }.joined(separator: "\n")
    }

    /// What pressing the row does. Drawn once more, unseen, to keep the buttons beside it in line.
    private func pill(_ s: ScoredStream, lit: Bool) -> some View {
        let page = s.parsed.stream.opensPage
        return Group { if request.download { SourceDownloadLabel(model: model, request: request, source: s) } else { Label(page ? tr("Open in browser") : tr("Play"), systemImage: page ? "safari" : "play.fill") } }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 32)
            .foregroundStyle(lit ? .black : Theme.ink)
            .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
    }

    private func recheck() {
        Task {
            let list = await model.sources(request, pages: listsPages, again: true)
            withAnimation(Motion.quick) { ranked = list }
        }
    }

    private func play(_ c: HeldCopy) { Task { await model.play(c, for: filled, meta: meta, byHand: true) } }

    private func play(_ s: ScoredStream) {
        if s.parsed.stream.opensPage { if let page = s.parsed.stream.webAddress { NSWorkspace.shared.open(page) }; return }
        if request.download { model.download(s, for: filled) } else { model.asking(s.parsed) { model.play(s, for: filled, meta: meta) } }
    }
}

/// A video that is on this Mac already.
struct SavedLine: View {
    let item: DownloadItem
    let lit: Bool

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Label(tr("Saved offline"), systemImage: "arrow.down.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text([item.label ?? "", DownloadText.size(item.bytes)].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                Text(item.file.lastPathComponent).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label(tr("Play"), systemImage: "play.fill").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                .foregroundStyle(lit ? .black : Theme.ink).background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
        }
    }
}
