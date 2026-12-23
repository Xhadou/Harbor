import HarborKit
import SwiftUI

extension AppModel {
    /// Download in a card's menu: a film's sources at once, of a show the episode or season first.
    func chooseDownload(_ t: TitleRef) {
        guard canDownload, let b = browse else { return }
        Task {
            let known = await b.resolved(t)
            if known.isMovie { return DownloadPress(model: self, title: known, videoId: known.id).press() }
            desk.ask { close in DownloadChooser(model: self, title: known, close: close) }
        }
    }
}

/// A show's episodes to save from its card (manual-download-picker.tsx): one, or what is left of a season.
private struct DownloadChooser: View {
    let model: AppModel
    let title: TitleRef
    let close: () -> Void
    @State private var videos: [Video]?
    @State private var watched: Set<String> = []
    @State private var next: String?
    @State private var season = 1
    @State private var failed = false

    private var seasons: [Int] { Set((videos ?? []).map(\.season)).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }

    var body: some View {
        let list = (videos ?? []).filter { $0.season == season }.sorted { $0.episode < $1.episode }
        let out = Set(releasedEpisodes(list, now: nowMs()))
        let left = SeasonPack.pending(list.filter { out.contains(SeasonEpisode(season: $0.season, episode: $0.episode)) }, title: title.id, in: model.extras.downloads.items)
        Chooser(title: title.name, note: tr("Download"), poster: title.poster,
                sections: [ChoiceSection(id: "s\(season)", choices: list.map { v in line(v, out: out.contains(SeasonEpisode(season: v.season, episode: v.episode))) })], first: next,
                side: { by in if let i = seasons.firstIndex(of: season), seasons.indices.contains(i + by) { withAnimation(Motion.quick) { season = seasons[i + by] } } }, close: close) {
            VStack(alignment: .leading, spacing: 14) {
                if seasons.count > 1 {
                    ScrollView(.horizontal) {
                        PillPicker(seasons.map { ($0, $0 == 0 ? tr("Specials") : tr("Season {n}", ["n": $0])) }, value: Binding(get: { season }, set: { season = $0 }))
                    }
                    .scrollIndicators(.never).followsPick()
                }
                if videos != nil {
                    FlowLine(spacing: 10) {
                        Button { close(); model.downloadSeason(title, left) } label: { Label(left.isEmpty ? tr("Season saved offline") : tr("Download this season"), systemImage: left.isEmpty ? "checkmark" : "arrow.down.to.line") }
                            .buttonStyle(PillButton()).disabled(left.isEmpty)
                        let auto = model.extras.autoDownloads, on = auto[title.id] != nil
                        Button { withAnimation(Motion.quick) { auto.toggle(title) } } label: { Label(tr("Auto-download new episodes"), systemImage: on ? "checkmark" : "arrow.down.to.line") }
                            .buttonStyle(PillButton(on: on))
                            .help(on ? tr("Enabled for newly released episodes") : tr("Grab each new episode as it airs"))
                    }
                    if list.isEmpty { Text(tr("No available episodes in this season.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                } else {
                    HStack(spacing: 10) {
                        if !failed { ProgressView().controlSize(.small) }
                        Text(failed ? tr("Couldn't load this title.") : tr("Loading episodes...")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        if failed { Button(tr("Try again")) { Task { await load() } }.buttonStyle(PillButton()) }
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        withAnimation(Motion.quick) { failed = false }
        guard let m = try? await model.meta(title) else { return withAnimation(Motion.quick) { failed = true } }
        let place = await model.place(of: title, imdb: m.imdbId), seen = await model.watched(m, place: place).episodes
        let at = model.opening(m, title, place: place, watched: seen)?.episode
        withAnimation(Motion.quick) {
            watched = seen
            next = at?.id
            season = at?.season ?? m.videos.map(\.season).filter { $0 > 0 }.min() ?? 1
            videos = m.videos
        }
    }

    private func line(_ v: Video, out: Bool) -> Choice {
        let press = DownloadPress(model: model, title: title, videoId: v.id, video: v), d = press.item
        let mask = model.mask(watched: watched.contains(v.key), next: v.id == next)
        let (words, busy): (String?, Bool) = switch d?.status {
        case .downloading: ("\(Int((d?.ratio ?? 0) * 100))%", true)
        case .paused: (tr("Paused"), true)
        case .done: (tr("Saved offline"), true)
        case .error, .interrupted: (tr("Retry download"), false)
        default: (nil, false)
        }
        return Choice(id: v.id, enabled: out && !busy, press: { close(); press.press() }) { lit in
            HStack(spacing: 14) {
                Text("E\(String(format: "%02d", v.episode))").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    .padding(.horizontal, 9).frame(minWidth: 46, minHeight: 28).background(Theme.elevated, in: .rect(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text(mask.title ? tr("Episode {n}", ["n": v.episode]) : v.label).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    if let day = v.released.flatMap({ Days.long($0) }) { Text(day).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let words { Text(words).font(Typeface.small.weight(.medium)).monospacedDigit().foregroundStyle(Theme.inkMuted).fixedSize() }
                PlayMark(lit: lit, symbol: "arrow.down.to.line")
            }
        }
    }
}
