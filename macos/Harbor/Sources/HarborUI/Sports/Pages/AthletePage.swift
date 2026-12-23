import AppKit
import HarborKit
import SwiftUI

/// Somebody who competes (athlete-profile.tsx): who it is, the record by season, and clips.
struct AthletePage: View {
    let model: AppModel
    let sports: SportsModel
    let athlete: SportsAthlete
    let league: String
    let active: Bool
    @State private var profile: AthleteProfile?
    @State private var asking = true
    @State private var clips: [AthleteClip]?
    @State private var askingClips = true
    @State private var searching = false

    var body: some View {
        let l = sports.data.league(tag: league), p = profile, name = p?.name ?? athlete.name
        let bio = p?.bio ?? [], first = bio.prefix(3).joined(separator: " · "), rest = bio.dropFirst(3).joined(separator: " · ")
        SubjectPage(model: model, active: active, kicker: [l.map(SportsWords.name), p?.team?.name].compactMap { $0 }.joined(separator: " · "), title: name, lines: [first, rest].filter { !$0.isEmpty }, group: l?.group ?? "", league: league, searching: $searching) {
            SportsMark([p?.image, athlete.image, p?.team?.logo], size: 148) { Image(systemName: "person.fill").font(.system(size: 54)).foregroundStyle(Theme.inkSubtle) }
                .background(Theme.fill, in: .rect(cornerRadius: 22)).clipShape(.rect(cornerRadius: 22))
        } actions: {
            if let u = p?.recordUrl { OutLink(label: URL(string: u)?.host()?.replacing(/^www\./, with: "") ?? tr("Career profile"), address: u) }
            OutLink(label: tr("Search YouTube"), address: sports.people.youtube(name, league: league))
        } content: { w in
            if asking, p == nil { EventNote(text: tr("Loading athlete profile…"), busy: true) } else {
                if let s = p?.summary, !s.isEmpty { EventPart(title: Words.current.text(p?.summaryTitle ?? "")) { FigureGrid(figures: s.map { ($0.name, $0.value) }) } }
                ForEach(Array((p?.career ?? []).enumerated()), id: \.offset) { _, c in CareerTable(part: c, soccer: l?.group == "soccer") }
                if p == nil || p?.partial == true || (p?.career.isEmpty != false && p?.summary.isEmpty != false) {
                    let bad = p == nil || p?.partial == true
                    HStack(spacing: 12) {
                        Text(!bad ? tr("Detailed statistics are not provided for this athlete yet.") : p?.summary.isEmpty == false ? tr("Detailed statistics could not be loaded.") : tr("Statistics could not be loaded. Please try again.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        if bad { let again = { Task { await load(force: true) }; return () }; Button(tr("Retry"), action: again).buttonStyle(PillButton()).disabled(asking).spot("retry", radius: 19, press: again) }
                    }
                }
            }
            if askingClips || clips?.isEmpty == false || clips == nil {
                EventPart(title: tr("Highlights & videos"), note: clips?.isEmpty == false ? tr("Playback and regional availability are managed by the publisher.") : nil) {
                    if askingClips { EventNote(text: tr("Loading videos…"), busy: true) } else if let clips { ClipGrid(clips: clips) } else { EventNote(text: tr("Videos are unavailable right now.")) }
                }
            }
        }
        .task { await load() }
        .task {
            let c = await sports.people.clips(athlete.name, sport: l?.group ?? league)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { clips = c; askingClips = false }
        }
    }

    private func load(force: Bool = false) async {
        withAnimation(Motion.quick) { asking = true }
        let p = await sports.people.profile(athlete, league: league, force: force)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { profile = p ?? profile; asking = false }
    }
}

/// One part of a record: a table by season, or totals.
struct CareerTable: View {
    let part: CareerPart
    /// Football comes newest first already, and only totals in their own order.
    let soccer: Bool
    @State private var all = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = Words.current, totals = soccer ? tr("Career totals for this competition") : tr("Career totals")
        if part.rows.isEmpty {
            EventPart(title: words.text(part.name), note: part.season.map { "\(tr("Season")) \($0)" } ?? totals) { FigureGrid(figures: part.totals.enumerated().map { i, v in (words.text(part.descriptions[i]), v) }) }
        } else {
            // Football comes newest first already.
            let rows = soccer ? part.rows : part.rows.reversed(), shown = all ? rows : Array(rows.prefix(12)), teams = rows.contains { !$0.team.isEmpty }
            EventPart(title: words.text(part.name)) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        head(words.text(part.rowLabel ?? trKey("Season")))
                        if !part.totals.isEmpty { Text(totals).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).frame(height: 38) }
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, r in
                            HStack(spacing: 8) {
                                Text(verbatim: r.season).foregroundStyle(Theme.ink)
                                if teams { SportsMark([r.teamLogo], size: 20) { Color.clear }; Text(verbatim: r.team.replacing("-", with: " ")).foregroundStyle(Theme.inkMuted) }
                            }
                            .font(.system(size: 13, weight: .medium)).lineLimit(1).frame(height: 38)
                        }
                    }
                    .frame(width: teams ? 230 : 160, alignment: .leading).padding(.leading, 14)
                    ScrollView(.horizontal) {
                        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 0) {
                            GridRow { ForEach(Array(part.labels.enumerated()), id: \.offset) { i, l in head(words.text(l)).help(words.text(part.descriptions[i])) } }
                            if !part.totals.isEmpty { GridRow { ForEach(Array(part.totals.enumerated()), id: \.offset) { _, v in cell(v).fontWeight(.semibold).foregroundStyle(Theme.ink) } } }
                            ForEach(Array(shown.enumerated()), id: \.offset) { _, r in GridRow { ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in cell(v).foregroundStyle(Theme.inkMuted) } } }
                        }
                        .padding(.horizontal, 14)
                    }
                }
                .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
                if rows.count > 12 {
                    let turn = { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { all.toggle() } }
                    Button(all ? tr("Show less") : tr("Show all {count}", ["count": rows.count]), action: turn).buttonStyle(PillButton()).spot("career:\(part.name)", radius: 19, press: turn)
                }
            }
        }
    }

    private func head(_ s: String) -> some View { Text(verbatim: s).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle).lineLimit(1).fixedSize().frame(height: 34) }
    private func cell(_ s: String) -> some View { Text(verbatim: s).font(.system(size: 13)).monospacedDigit().lineLimit(1).fixedSize().frame(height: 38) }
}

/// Clips, watched where they are published.
private struct ClipGrid: View {
    let clips: [AthleteClip]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(clips) { c in ClipCard(clip: c) }
        }
    }
}

private struct ClipCard: View {
    let clip: AthleteClip
    @State private var over = false

    var body: some View {
        let go = { if let u = URL(string: clip.url) { NSWorkspace.shared.open(u) } }
        Button(action: go) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { GeometryReader { g in if let i = clip.image { CardPicture(i, width: g.size.width, height: g.size.height) } else { Theme.elevated } } }
                    .overlay { Image(systemName: "play.fill").font(.system(size: 16)).foregroundStyle(.white).frame(width: 40, height: 40).background(.black.opacity(0.5), in: .circle) }
                    .overlay(alignment: .bottomTrailing) { if let d = clip.duration, !d.isEmpty { Text(verbatim: d).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.65), in: .rect(cornerRadius: 5)).padding(8) } }
                    .clipShape(.rect(cornerRadius: Theme.cardRadius))
                Text(verbatim: clip.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(tr("Watch on ESPN")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .scaleEffect(over ? 1.02 : 1).animation(over ? Motion.liftIn : Motion.liftOut, value: over)
        .spot("clip:\(clip.id)", radius: 16, press: go)
    }
}
