import HarborKit
import SwiftUI

/// A video's sources, ranked by StreamPipeline, best first (play-picker, stremio-row.tsx): the
/// quality, then what was read out of the release, then the addon. Up and Down move, Return plays.
struct SourcesView: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var ranked: [ScoredStream]?
    /// What is at home already: over the addons' sources, not ranked among them.
    @State private var held: [HeldCopy] = []
    @State private var meta: Meta?
    @State private var focus = 0
    @State private var hovered: Int?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            RemoteImage(request.title.backdrop, width: 1600, height: 900)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .blur(radius: 60)
                .opacity(0.35)
                .clipped()
            Theme.canvas.opacity(0.72)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        header.padding(.bottom, 16)
                        if !held.isEmpty {
                            HeldRows(model: model, title: request.title, copies: held, lit: active ? focus : nil, play: play).padding(.bottom, 14).transition(.opacity)
                        }
                        content
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, Theme.pageInset)
                    .padding(.top, 104)
                    .padding(.bottom, 64)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: focus) { _, f in withAnimation(Motion.quick) { proxy.scrollTo(f, anchor: .center) } }
            }
        }
        .background(Theme.canvas)
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .holdsKeys($focused, when: active, model: model)
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { focus = max(focus - 1, 0); return .handled }
        .onKeyPress(.downArrow) { focus = min(focus + 1, max(held.count + (ranked?.count ?? 0) - 1, 0)); return .handled }
        .onKeyPress(.return) {
            if held.indices.contains(focus) { play(held[focus]) } else if let list = ranked, list.indices.contains(focus - held.count) { play(list[focus - held.count]) }
            return .handled
        }
        .task {
            async let found = model.sources(request)
            async let details = try? model.meta(request.title)
            let list = await found
            meta = await details
            guard !Task.isCancelled else { return }
            if let auto = request.auto, active, let pick = model.pick(auto, from: list, title: request.title) {
                model.play(pick, for: filled, meta: meta, others: list.filter { $0 != pick })
                model.dropSources()
                return
            }
            withAnimation(Motion.quick) { ranked = list }
        }
        .task { let found = await model.held(request); withAnimation(Motion.quick) { held = found } }
    }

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
            Text(tr("Sources")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
            if let v = filled.episode {
                Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let ranked {
            if ranked.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("No sources found")).font(Typeface.heading).foregroundStyle(Theme.ink)
                    Text(request.title.name).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                }
                .padding(.top, 24)
            } else {
                let last = model.lastSource(request.title)
                let carry = model.carryOn(ranked, last: last)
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
        let lit = (index == focus && active) || hovered == index
        let line = (facts.facts + [s.parsed.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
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
                    }
                    Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if let words = description(s), !words.isEmpty {
                        Text(words).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.leading)
                            .lineLimit(model.flag("fullStreamDescription") ? nil : 1).truncationMode(.middle).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Label(tr("Play"), systemImage: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 32)
                    .foregroundStyle(lit ? .black : Theme.ink)
                    .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
            .contentShape(Rectangle())
            .compositingGroup()
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? index : (hovered == index ? nil : hovered) }
    }

    /// The addon's own words about it, and the release's name when that is asked for.
    private func description(_ s: ScoredStream) -> String? {
        let stream = s.parsed.stream
        let own = (stream.title ?? stream.description)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = stream.behaviorHints?.filename
        guard model.flag("pickerShowFilename"), let file, own?.contains(file) != true else { return own ?? file }
        return [own, file].compactMap { $0 }.joined(separator: "\n")
    }

    private func play(_ c: HeldCopy) { Task { await model.play(c, for: filled, meta: meta) } }

    private func play(_ s: ScoredStream) {
        model.play(s, for: filled, meta: meta)
    }
}
