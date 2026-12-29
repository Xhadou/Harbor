import HarborKit
import SwiftUI

/// An episode in the panel beside the film (episode-row.tsx).
struct PanelEpisodeRow: View {
    let model: PlayerModel
    let browser: EpisodeBrowser
    let item: EpisodeItem
    /// It comes after the one that plays.
    let next: Bool
    let choose: (_ saving: Bool) -> Void
    @State private var over = false
    @State private var open = false

    private var now: Bool { item.id == model.request.videoId }

    var body: some View {
        let v = item.video, clock = model.appModel?.browse?.browsing.clock ?? BrowseClock(), later = EpisodeDates.isUpcoming(v.released, clock)
        let seen = !later && browser.watched.contains(v.key)
        let mask = model.appModel?.mask(watched: now || seen, next: next) ?? .init()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                still(v, hides: mask.still && !over)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]))
                            if now { Text(verbatim: "·"); Text(tr("Now Playing")).fontWeight(.semibold).foregroundStyle(.white.opacity(0.9)) }
                            else if seen { Text(verbatim: "·"); Label(tr("Watched"), systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(.white.opacity(0.75)) }
                            else if later { Text(verbatim: "·"); EpisodeCountdown(date: v.released, clock: clock).foregroundStyle(.white.opacity(0.8)) }
                        }
                        .font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        Spacer(minLength: 2)
                        chips(v)
                    }
                    .frame(height: 28)
                    Text(v.label).font(.system(size: 13, weight: .semibold)).lineLimit(2).hidden(mask.title && !over, radius: 5)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if open { details(v, hides: mask.words && !over).transition(.opacity) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(now ? 0.12 : over ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
        .accessibilityElement(children: .contain)
    }

    private func still(_ v: Video, hides: Bool) -> some View {
        let starting = model.starting == v.id
        return Button { play(v) } label: {
            ZStack {
                RemoteImage(v.thumbnail ?? browser.title.backdrop, width: 128, height: 72)
                    .frame(width: 128, height: 72).hidden(hides, radius: 14).background(.white.opacity(0.08))
                Rectangle().fill(.black.opacity(over || starting ? 0.45 : 0))
                if starting { ProgressView().controlSize(.small) } else {
                    Image(systemName: now ? "arrow.counterclockwise" : "play.fill").font(.system(size: 20)).opacity(over ? 1 : 0)
                }
                if model.appModel?.flag("showEpisodeRating") == true, !over { EpisodeScore(item: item).padding(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading) }
            }
            .frame(width: 128, height: 72)
            .clipShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(now ? tr("Restart") : tr("Play")).accessibilityLabel((now ? tr("Restart") : tr("Play")) + " · " + tr("S{s} E{e}", ["s": v.season, "e": v.episode]))
    }

    private func play(_ v: Video) {
        if browser.isHome { model.play(episode: v) } else { model.sleep.startedAnother(); model.start(browser.title, v, queued: nil) }
    }

    private func chips(_ v: Video) -> some View {
        HStack(spacing: 4) {
            if over || open {
                HStack(spacing: 4) {
                    IconChip(icon: "list.bullet", label: tr("Sources")) { choose(false) }
                    IconChip(icon: "text.badge.plus", label: tr("Add to queue")) { model.enqueue(v, of: browser.title) }
                    IconChip(icon: open ? "chevron.up" : "chevron.down", label: open ? tr("Hide details") : tr("Show details")) { withAnimation(Motion.quick) { open.toggle() } }
                }
                .transition(.opacity)
            }
            if let app = model.appModel, app.canDownload {
                let press = DownloadPress(model: app, title: browser.title, videoId: v.id, video: v), d = press.item
                if d != nil || over || open { SaveChip(item: d) { save(d, app) }.transition(.opacity) }
            }
        }
    }

    /// Stops one under way, takes a broken one up again, or asks which source to save.
    private func save(_ d: DownloadItem?, _ app: AppModel) {
        let center = app.extras.downloads
        if let d, d.active { center.cancel(d.id) } else if let d, center.can(d).retry { center.retry(d.id) } else { choose(true) }
    }

    private func details(_ v: Video, hides: Bool) -> some View {
        let facts = [EpisodeText.date(v.released), item.runtime.map { tr("{n} min", ["n": $0]) }].compactMap(\.self)
        return VStack(alignment: .leading, spacing: 4) {
            if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(Typeface.small.weight(.medium)).foregroundStyle(.white.opacity(0.6)) }
            if let text = v.overview, !text.isEmpty { Text(text).foregroundStyle(.white.opacity(0.75)).hidden(hides, radius: 5) }
            else { Text(tr("No description available.")).foregroundStyle(.white.opacity(0.55)) }
        }
        .font(Typeface.small).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An episode's download: saves it, says how far it is, stops it or takes it up again.
private struct SaveChip: View {
    let item: DownloadItem?
    let action: () -> Void
    @State private var over = false

    var body: some View {
        let done = item?.status == .done, percent = Int(((item?.ratio ?? 0) * 100).rounded())
        let label = switch item?.status {
        case .downloading, .paused: tr("Downloading {pct}%, click to cancel", ["pct": percent])
        case .done: tr("Saved offline")
        case .error, .interrupted: tr("Download failed, click to retry")
        default: tr("Download for offline")
        }
        Button(action: action) {
            ZStack {
                if item?.active == true {
                    DownloadRing(ratio: item?.ratio ?? 0).padding(2)
                    if over { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).transition(.opacity) }
                    else { Text(verbatim: "\(percent)").font(.system(size: 9.5, weight: .bold).monospacedDigit()).transition(.opacity) }
                } else {
                    Image(systemName: done ? "arrow.down.circle.fill" : item == nil ? "arrow.down.to.line" : "arrow.clockwise").font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 28, height: 28)
            .background(Circle().fill(.white.opacity(over && !done ? 0.2 : 0.11))).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(done)
        .help(label).accessibilityLabel(label)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

/// What was lined up by hand (queue-up-next.tsx).
struct PanelQueue: View {
    let model: PlayerModel
    @State private var clearing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let all = model.queued, now = [model.request.queueId, model.request.videoId].compactMap(\.self).first { id in all.contains { $0.id == id } }
        let next = model.lineup?.state.after(now)?.id
        VStack(spacing: 0) {
            if !all.isEmpty { head(all.count).padding(.horizontal, 16).padding(.bottom, 8) }
            ScrollView(.vertical) {
                LazyVStack(spacing: 4) {
                    if all.isEmpty { PanelNote(text: tr("Your queue is empty. Add an item or switch to This show.")) }
                    ForEach(Array(all.enumerated()), id: \.element.id) { i, item in
                        QueueRow(model: model, item: item, number: i + 1, now: item.id == now, next: item.id == next)
                            .draggable(item.id)
                            .dropDestination(for: String.self) { ids, _ in
                                guard let id = ids.first else { return false }
                                withAnimation(Motion.quick) { model.changeQueue { $0.move(id, onto: item.id) } }
                                return true
                            }
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
    }

    private func head(_ count: Int) -> some View {
        ZStack {
            if clearing {
                HStack(spacing: 8) {
                    Text(tr("Clear your queue?")).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Chip(title: tr("Cancel")) { ask(false) }
                    Chip(title: tr("Clear"), on: true) { withAnimation(Motion.quick) { clearing = false; model.changeQueue { $0.clear() } } }
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    Text(tr("In your queue")).font(Typeface.small.weight(.semibold))
                    Text("\(count)").font(Typeface.small.monospacedDigit()).contentTransition(.numericText())
                    Spacer(minLength: 0)
                    Chip(title: tr("Clear")) { ask(true) }
                }
                .foregroundStyle(.white.opacity(0.6))
                .transition(.opacity)
            }
        }
        .frame(height: 30)
    }

    private func ask(_ on: Bool) { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { clearing = on } }
}

private struct QueueRow: View {
    let model: PlayerModel
    let item: WatchQueue.Item
    let number: Int
    let now: Bool
    let next: Bool
    @State private var over = false

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(number)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(next || now ? 0.95 : 0.5)).frame(minWidth: 18)
            Button { if !now { model.play(queued: item) } } label: {
                ZStack {
                    RemoteImage(item.video?.thumbnail ?? item.background ?? item.poster, width: 112, height: 63).frame(width: 112, height: 63).background(.white.opacity(0.08))
                    Rectangle().fill(.black.opacity(over && !now ? 0.45 : 0))
                    if model.starting == item.id { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill").font(.system(size: 20)).opacity(over && !now ? 1 : 0) }
                }
                .frame(width: 112, height: 63)
                .clipShape(.rect(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                if next || now { Text(next ? tr("Next Up") : tr("Now Playing")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).transition(.opacity) }
                Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let v = item.video { Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
            }
            Spacer(minLength: 0)
            IconChip(icon: "xmark", label: tr("Remove from queue")) { withAnimation(Motion.quick) { model.changeQueue { $0.remove(item.id) } } }.opacity(over ? 1 : 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(now || next ? 0.12 : over ? 0.08 : 0)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
    }
}
