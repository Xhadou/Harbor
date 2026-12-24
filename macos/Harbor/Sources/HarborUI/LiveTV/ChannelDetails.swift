import HarborKit
import SwiftUI

/// A channel by itself: what is on, what follows, and what can be done with it.
struct ChannelDetails: View {
    let live: LiveModel
    let channel: LiveChannel
    /// The programme that was asked about, where it isn't the one that is on.
    var slot: GuideSlot?
    let close: () -> Void
    /// What the channel shows all day, where its name says so.
    @State private var title: LiveTitle?

    var body: some View {
        let slots = live.guide?.slots(channel) ?? [], now = live.now
        let from = slots.firstIndex { $0.endMs > now } ?? slots.count
        let coming = Array(slots[from...].prefix(24)), current = coming.first.flatMap { $0.startMs <= now ? live.guide?.guide.programme($0) : nil }
        let on = slot.flatMap { live.guide?.guide.programme($0) } ?? current, isNow = on.map { $0.startMs <= now && $0.endMs > now } ?? false
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                ChannelLogo(channel: channel, width: 86, height: 50).frame(width: 120, height: 72).background(Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: channel.name).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(verbatim: [channel.number, channel.group].compactMap { $0 }.joined(separator: " · ")).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
            }
            if let on {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if isNow { LiveBadge() }
                        Text(verbatim: [isNow ? LiveWords.left(on.endMs, now) : LiveGuideView.day(on.startMs, now: now), "\(LiveWords.clock(on.startMs)) – \(LiveWords.clock(on.endMs))", on.category].compactMap { $0 }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                    }
                    Text(verbatim: on.title).font(Typeface.heading).foregroundStyle(Theme.ink)
                    if let d = on.description { Text(verbatim: d).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(5) }
                    if isNow { OnBar(done: on.progress(now)).clipShape(.capsule) }
                }
            }
            FlowLine(spacing: 10) {
                let again = slot.flatMap { live.canReplay(channel, $0) ? $0 : nil }
                if let again { Button { close(); live.play(channel, again) } label: { Label(tr("Replay"), systemImage: "arrow.counterclockwise") }.buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction) }
                Button { close(); live.play(channel) } label: { Label(tr("Play"), systemImage: "play.fill") }.buttonStyle(PillButton(on: again == nil, large: true)).keyboardShortcut(again == nil ? .defaultAction : nil)
                let kept = live.isFavorite(channel), pinned = live.isPinned(channel)
                Button { live.toggleFavorite(channel) } label: { Label(kept ? tr("Remove from favorites") : tr("Add to favorites"), systemImage: kept ? "star.fill" : "star") }.buttonStyle(PillButton(large: true))
                if let title {
                    Button { close(); live.app.open(TitleRef(title.meta)) } label: { Label(title.type == "movie" ? tr("Open in Movies") : tr("Open in TV Shows"), systemImage: "arrow.up.forward") }.buttonStyle(PillButton(large: true)).transition(.opacity)
                }
                Button { live.togglePin(channel) } label: { Label(pinned ? tr("Unpin channel") : tr("Pin to top"), systemImage: pinned ? "pin.fill" : "pin") }.buttonStyle(PillButton(large: true))
            }
            if coming.isEmpty {
                Text(tr("No program info")).font(Typeface.body).foregroundStyle(Theme.inkSubtle)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(coming.dropFirst(current == nil ? 0 : 1)) { s in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(verbatim: LiveWords.clock(s.startMs)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 72, alignment: .leading)
                                Text(verbatim: live.guide?.guide.title(s) ?? "").foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 0)
                                if LiveGuideView.day(s.startMs, now: now) != tr("Today") { Text(LiveGuideView.day(s.startMs, now: now)).foregroundStyle(Theme.inkSubtle) }
                            }
                            .font(Typeface.body).frame(height: 32)
                        }
                    }
                }
                .frame(maxHeight: 230)
            }
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(width: 600)
        .background(Theme.surface)
        .task {
            // The programme that was asked about, or is on, before what the channel is named after.
            let programme = (slot ?? live.guide.flatMap { GuideMatch.at($0.slots(channel), live.now).current }).flatMap { live.guide?.guide.title($0) }
            for key in [programme.flatMap { live.titles.key(channel, $0) }, live.titles.key(channel)].compactMap({ $0 }) {
                guard let found = await live.titles.find(key), !Task.isCancelled else { continue }
                return withAnimation(Motion.quick) { title = found }
            }
        }
    }
}
