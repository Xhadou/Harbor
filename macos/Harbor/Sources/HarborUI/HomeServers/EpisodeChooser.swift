import HarborKit
import SwiftUI

/// One file of a show at home.
struct HeldEpisode: Identifiable {
    var id: String
    var span: EpisodeSpan
    var file: String
    var quality: String?
    /// Whose it is, beside the name.
    var mark: ServerConnection?
    /// How far it was watched, of 1.
    var progress = 0.0
    var menu: [MenuButton.MenuItem] = []
}

/// The episodes of a show that are at home (local-episodes-modal.tsx): which of all there are, and
/// a season's files to pick from.
struct EpisodeChooser: View {
    let model: AppModel
    let title: TitleRef
    let poster: String?
    let note: String
    /// Said of an episode that is there.
    let place: String
    let episodes: [HeldEpisode]
    let pick: (HeldEpisode) -> Void
    /// Saves all of these, where they can be saved.
    var save: (([HeldEpisode]) -> Void)?
    var symbol = "play.fill"
    let close: () -> Void
    @State private var season: Int?
    @State private var meta: Meta?
    /// Ticked to be saved together.
    @State private var picked: Set<String> = []
    @State private var last: (season: Int, episode: Int)?

    private var videos: [Video] { meta?.videos ?? [] }
    private var seasons: [Int] { Set(episodes.map(\.span.season)).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }
    private var shown: Int { season.flatMap { seasons.contains($0) ? $0 : nil } ?? last.flatMap { l in seasons.contains(l.season) ? l.season : nil } ?? seasons.first ?? 1 }
    private var descending: Bool { model.flag("localEpisodeSortDesc") }

    var body: some View {
        let list = episodes.filter { $0.span.season == shown }.sorted { a, b in
            a.span.episode == b.span.episode ? a.file < b.file : descending == (a.span.episode > b.span.episode)
        }
        Chooser(title: title.name, note: note, poster: poster, sections: [ChoiceSection(id: "s\(shown)", choices: list.map(line))], first: first(list),
                side: { by in if let i = seasons.firstIndex(of: shown), seasons.indices.contains(i + by) { withAnimation(Motion.quick) { season = seasons[i + by] } } }, close: close) {
            VStack(alignment: .leading, spacing: 16) {
                AvailabilityGrid(all: counts, held: held, place: place, last: last).frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    if seasons.count > 1 {
                        ScrollView(.horizontal) {
                            PillPicker(seasons.map { ($0, Self.name($0)) }, value: Binding(get: { shown }, set: { s in season = s }))
                        }
                        .scrollIndicators(.never).followsPick()
                    }
                    Spacer(minLength: 0)
                    if let save, !list.isEmpty, picked.isEmpty {
                        Button { save(list) } label: { Label(tr("Download this season"), systemImage: "arrow.down.to.line") }.buttonStyle(PillButton())
                    }
                    Button { model.change("localEpisodeSortDesc", .bool(!descending)) } label: {
                        Label(order(list), systemImage: descending ? "arrow.down" : "arrow.up").monospacedDigit()
                    }
                    .buttonStyle(PillButton())
                    .accessibilityLabel(tr("Sort episodes"))
                }
                if let save, !list.isEmpty { ticking(list, save) }
                if list.isEmpty { Text(tr("No available episodes in this season.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
            }
        }
        .task {
            if let at = await model.place(of: title)?.state.flatMap({ s in s.season.flatMap { a in s.episode.map { (a, $0) } } ?? seasonEpisode(title.id, s.videoId).map { ($0.season, $0.episode) } }) { last = at }
            if let found = try? await model.meta(title) { withAnimation(Motion.quick) { meta = found } }
        }
    }

    private func first(_ list: [HeldEpisode]) -> String? { list.first { e in last.map { e.span.contains(season: $0.season, episode: $0.episode) } ?? false }?.id }

    /// How many episodes each season has, as far as it is known.
    private var counts: [Int: Int] {
        var out: [Int: Int] = [:]
        for v in videos where v.season > 0 { out[v.season] = max(out[v.season] ?? 0, v.episode) }
        for e in episodes where e.span.season > 0 { out[e.span.season] = max(out[e.span.season] ?? 0, e.span.episodeEnd) }
        return out
    }

    private var held: Set<String> { Set(episodes.flatMap { e in (e.span.episode...e.span.episodeEnd).map { "\(e.span.season)x\($0)" } }) }

    static func name(_ s: Int) -> String { s == 0 ? tr("Specials") : "S\(String(format: "%02d", s))" }
    private static func number(_ e: Int) -> String { "E\(String(format: "%02d", e))" }

    private func order(_ list: [HeldEpisode]) -> String {
        guard list.count > 1, let a = list.first, let b = list.last else { return descending ? tr("Descending") : tr("Ascending") }
        return "\(Self.number(a.span.episode)) → \(Self.number(b.span.episode))"
    }

    /// Several at once: a season, all of them, or whichever are ticked.
    private func ticking(_ list: [HeldEpisode], _ save: @escaping ([HeldEpisode]) -> Void) -> some View {
        let here = Set(list.map(\.id)), all = Set(episodes.map(\.id))
        func tick(_ s: Set<String>) { withAnimation(Motion.quick) { picked = s } }
        return FlowLine(spacing: 10) {
            Button(tr("Select season")) { tick(here) }.buttonStyle(PillButton(on: picked == here))
            if seasons.count > 1 { Button(tr("Select all seasons")) { tick(all) }.buttonStyle(PillButton(on: picked == all)) }
            if !picked.isEmpty {
                Button(tr("Deselect all")) { tick([]) }.buttonStyle(PillButton()).transition(.opacity)
                Button { save(episodes.filter { picked.contains($0.id) }) } label: { Label(tr("Download selected ({n})", ["n": picked.count]), systemImage: "arrow.down.to.line").monospacedDigit() }
                    .buttonStyle(PillButton(on: true)).transition(.opacity)
            }
        }
    }

    private func turn(_ id: String) { withAnimation(Motion.quick) { if picked.remove(id) == nil { picked.insert(id) } } }

    /// How much of it was seen and when: by what Harbor itself noted, else by what is known of the file.
    private func seen(_ e: HeldEpisode) -> String? {
        let video = videos.first { $0.season == e.span.season && $0.episode == e.span.episode }
        let at = model.watching.left([title.id, meta?.id, meta?.imdbId].compactMap { $0 }, SeasonEpisode(season: e.span.season, episode: e.span.episode), aired: video?.place).map { EpisodeText.ago($0.t) }
        let own = meta.flatMap { m in video.map { model.watching.share(m, $0, runtime: nil) } } ?? 0
        let part = own > 0.01 ? own : e.progress
        if part > 0.01 { return [tr("{pct}% watched", ["pct": Int((min(part, 1) * 100).rounded())]), at].compactMap { $0 }.joined(separator: " · ") }
        return at.map { tr("Watched {ago}", ["ago": $0]) }
    }

    private func line(_ e: HeldEpisode) -> Choice {
        let ticks = !picked.isEmpty, on = picked.contains(e.id), said = seen(e)
        let menu = save == nil ? e.menu : [MenuButton.MenuItem(title: on ? tr("Deselect") : tr("Select")) { turn(e.id) }] + e.menu
        let name = videos.first { $0.season == e.span.season && $0.episode == e.span.episode }?.label
        let to = e.span.episodeEnd > e.span.episode ? "–\(Self.number(e.span.episodeEnd))" : ""
        return Choice(id: e.id, menu: menu, press: { if ticks { turn(e.id) } else { pick(e) } }) { lit in
            HStack(spacing: 14) {
                Text(Self.number(e.span.episode) + to).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    .padding(.horizontal, 9).frame(minWidth: 46, minHeight: 28).background(Theme.elevated, in: .rect(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text(name ?? e.file).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    HStack(spacing: 6) {
                        if let m = e.mark { ServerMark(provider: m.provider, size: 15); Text(m.name) }
                        if name != nil { Text((e.mark == nil ? "" : "· ") + e.file).truncationMode(.middle) }
                    }
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    if let said { Text(verbatim: said).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let q = e.quality { Text(q).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted).fixedSize() }
                if ticks {
                    Image(systemName: on ? "checkmark" : "circle").contentTransition(.symbolEffect(.replace)).font(.system(size: 12, weight: .bold)).foregroundStyle(on ? .black : Theme.inkSubtle)
                        .frame(width: 30, height: 30).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fillWell), in: .circle)
                } else { PlayMark(lit: lit, symbol: symbol) }
            }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// Every episode there is as a dot, full for those at home.
private struct AvailabilityGrid: View {
    let all: [Int: Int]
    let held: Set<String>
    let place: String
    let last: (season: Int, episode: Int)?

    var body: some View {
        let widest = max(all.values.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Availability")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Color.clear.frame(width: 34, height: 1)
                        ForEach(1...widest, id: \.self) { Text(verbatim: "\($0)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 16) }
                    }
                    ForEach(all.keys.sorted(), id: \.self) { s in
                        GridRow {
                            Text(EpisodeChooser.name(s)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                            ForEach(1...widest, id: \.self) { e in dot(s, e, there: e <= all[s] ?? 0) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.automatic)
            .frame(height: min(CGFloat(all.count) * 24 + 24, 168))
        }
        .padding(14)
        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Availability"))
    }

    private func dot(_ s: Int, _ e: Int, there: Bool) -> some View {
        let has = held.contains("\(s)x\(e)"), now = last.map { $0 == (s, e) } ?? false
        return Circle().strokeBorder(has ? .clear : Theme.edge, lineWidth: 1).background(Circle().fill(has ? Theme.ink.opacity(now ? 1 : 0.75) : .clear))
            .frame(width: now ? 14 : 11, height: now ? 14 : 11).frame(width: 16, height: 16)
            .opacity(there ? 1 : 0)
            .help(there ? "\(EpisodeChooser.name(s))E\(String(format: "%02d", e)) · \(has ? place : tr("not downloaded"))" : "")
    }
}
