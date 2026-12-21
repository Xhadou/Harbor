import HarborKit
import SwiftUI

/// A video's sources, ranked by StreamPipeline, best first (play-picker, stremio-row.tsx): the
/// quality, then what was read out of the release, then the addon. Up and Down move, Return plays.
struct SourcesView: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var ranked: [ScoredStream]?
    @State private var meta: Meta?
    @State private var focus = 0
    @State private var hovered: Int?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            RemoteImage(request.title.backdrop, width: 1600, height: 900)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .blur(radius: 60)
                .opacity(0.35)
                .clipped()
            Theme.canvas.opacity(0.72)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        header.padding(.bottom, 16)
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
        .overlay(alignment: .topLeading) {
            Button(action: model.back) {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.ink)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.leading, 20)
            .padding(.top, 52)
            .keyboardShortcut("[", modifiers: .command)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = active }
        .onChange(of: active) { _, on in if on { focused = true } }
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { focus = max(focus - 1, 0); return .handled }
        .onKeyPress(.downArrow) { focus = min(focus + 1, max((ranked?.count ?? 1) - 1, 0)); return .handled }
        .onKeyPress(.return) {
            if let list = ranked, list.indices.contains(focus) { play(list[focus]) }
            return .handled
        }
        .task {
            async let found = model.sources(request)
            async let details = try? model.meta(request.title)
            let list = await found
            meta = await details
            withAnimation(Motion.quick) { ranked = list }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Sources")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
            if let v = request.episode {
                Text("S\(v.season) E\(v.episode) · \(v.label)").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let ranked {
            if ranked.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "No sources found")).font(Typeface.heading).foregroundStyle(Theme.ink)
                    Text(String(localized: "None of your addons has this one. Add one that does in Settings › Addons."))
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                }
                .padding(.top, 24)
            } else {
                let last = model.lastSource(request.title)
                let carry = model.carryOn(ranked, last: last)
                ForEach(Array(ranked.enumerated()), id: \.offset) { i, s in
                    row(s, index: i, playedLast: carry != nil && carry == s).id(i)
                }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(String(localized: "Loading sources")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .padding(.top, 24)
        }
    }

    private func row(_ s: ScoredStream, index: Int, playedLast: Bool) -> some View {
        let facts = SourceDescription.facts(s.parsed)
        let lit = (index == focus && focused) || hovered == index
        let line = (facts.facts + [s.parsed.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { play(s) } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(facts.quality).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        if playedLast {
                            Label(String(localized: "Played last"), systemImage: "clock.arrow.circlepath")
                                .font(Typeface.caption.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if let name = s.parsed.stream.behaviorHints?.filename ?? s.parsed.stream.title?.split(separator: "\n").first.map(String.init) {
                        Text(name).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Label(String(localized: "Play"), systemImage: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 32)
                    .foregroundStyle(lit ? .black : Theme.ink)
                    .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.elevated.opacity(lit ? 0.75 : 0.4)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(playedLast ? Theme.accent.opacity(0.6) : Theme.edge.opacity(0.25), lineWidth: 1))
            .contentShape(Rectangle())
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? index : (hovered == index ? nil : hovered) }
    }

    private func play(_ s: ScoredStream) {
        model.play(s, for: request, meta: meta)
    }
}
