import HarborKit
import SwiftUI

/// The programme the pointer or the keys rest on, once TMDB knew it.
@MainActor
@Observable
final class ProgrammeLook {
    struct Shown: Equatable { var spot: GuideCursor.Spot; var programme: Programme; var facts: ProgrammeFacts; var place: CGRect }
    private(set) var shown: Shown?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// An empty one is an answer too.
    @ObservationIgnored private static var known: [String: ProgrammeFacts?] = [:]

    /// `place` is asked for when there is something to show: the grid may have moved meanwhile.
    func rest(_ spot: GuideCursor.Spot?, _ p: Programme?, tmdb: TmdbBrowse?, place: @escaping () -> CGRect?) {
        asking?.cancel()
        guard spot != shown?.spot else { return }
        hide()
        guard let spot, let p, let tmdb, tmdb.hasKey else { return }
        asking = Task {
            guard (try? await Task.sleep(for: .milliseconds(420))) != nil else { return }
            let key = "\(tmdb.options.language)|\(p.title.lowercased())", facts: ProgrammeFacts?
            if let k = Self.known[key] { facts = k } else {
                guard let found = try? await tmdb.programme(p.title) else { return }
                Self.known[key] = .some(found)
                facts = found
            }
            guard let facts, !Task.isCancelled, let at = place() else { return }
            withAnimation(Motion.open) { shown = Shown(spot: spot, programme: p, facts: facts, place: at) }
        }
    }

    func hide() {
        asking?.cancel()
        if shown != nil { withAnimation(Motion.close) { shown = nil } }
    }
}

/// The card beside the programme (guide-program-block.tsx): what it is, who is in it.
struct ProgrammeCard: View {
    static let width: CGFloat = 330
    let shown: ProgrammeLook.Shown
    let now: Int
    /// A low window has less room for the words.
    let room: CGFloat

    var body: some View {
        let p = shown.programme, f = shown.facts, on = p.startMs <= now && p.endMs > now
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                if let poster = f.poster {
                    RemoteImage(poster, width: 64, height: 96).frame(width: 64, height: 96).clipShape(.rect(cornerRadius: 7))
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if on { LiveBadge() } else if p.endMs <= now { Text(tr("Ended")).font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.inkSubtle) }
                        Text(verbatim: "\(LiveWords.clock(p.startMs)) – \(LiveWords.clock(p.endMs))").font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    }
                    .lineLimit(1)
                    Text(verbatim: p.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    HStack(spacing: 8) {
                        if let y = f.year { Text(verbatim: y) }
                        if let s = f.score { HStack(spacing: 3) { Image(systemName: "star.fill").font(.system(size: 9)); Text(verbatim: s.formatted(.number.precision(.fractionLength(1)))) } }
                        if let m = f.minutes { Text(verbatim: m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m") }
                    }
                    .font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    if !f.genres.isEmpty { Text(verbatim: f.genres.prefix(3).joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
                }
            }
            if let words = p.description ?? f.overview { Text(verbatim: words).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(room > 300 ? 4 : 2).lineSpacing(2) }
            if !f.cast.isEmpty, room > 240 {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(f.cast, id: \.self) { c in
                        VStack(spacing: 5) {
                            ZStack {
                                Theme.fill
                                if let photo = c.photo { RemoteImage(photo, width: 42, height: 42) } else { Text(verbatim: String(c.name.prefix(1))).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                            }
                            .frame(width: 42, height: 42).clipShape(.circle)
                            Text(verbatim: c.name).font(.system(size: 10)).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            if !f.directors.isEmpty { Text(tr("Directed by {names}", ["names": f.directors.joined(separator: ", ")])).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.elevated, in: .rect(cornerRadius: Theme.panelRadius))
        .shadow(color: .black.opacity(0.55), radius: 26, y: 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
