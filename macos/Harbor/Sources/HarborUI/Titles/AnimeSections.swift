import HarborKit
import SwiftUI

/// "Episode 12 airs Friday, 2 Jan at 20:30", and how long until then (anime-airing-banner.tsx).
struct AiringBanner: View {
    let next: AnimeDetails.Airing
    /// Nil where nobody is to be reminded.
    let model: AppModel?
    let title: TitleRef
    @State private var reminding = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            let left = Double(next.at) / 1000 - t.date.timeIntervalSince1970
            if left > 0 {
                HStack(spacing: 14) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Episode {n} airs {when}", ["n": next.episode, "when": Self.when(next.at)])).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(tr("in {time}", ["time": Self.span(left)])).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    }
                    if let model {
                        let on = model.extras.reminders.all[title.id] != nil
                        Button { reminding.toggle() } label: { Label(on ? tr("Reminder set") : tr("Remind me"), systemImage: on ? "bell.fill" : "bell").contentTransition(.symbolEffect(.replace)) }
                            .buttonStyle(PillButton(on: on)).fixedSize().padding(.leading, 18)
                            .panelPopover(isPresented: $reminding) { ReminderForm(desk: model.extras.reminders, title: title) { reminding = false } }
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(Theme.fillWell, in: .rect(cornerRadius: 14))
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private static var locale: Locale { Locale(identifier: Words.current.language) }
    private static func when(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(locale: locale).weekday(.wide).month(.abbreviated).day().hour().minute())
    }
    /// "3d 4h", "4h 12m"
    static func span(_ seconds: Double) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let f = DateComponentsFormatter()
        f.calendar = calendar
        f.unitsStyle = .abbreviated
        f.allowedUnits = seconds >= 86400 ? [.day, .hour] : [.hour, .minute]
        return f.string(from: max(seconds, 60)) ?? ""
    }
}

/// In the episodes' place, where nobody knew any.
struct NoEpisodes: View {
    let again: () async -> Void
    @State private var asking = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { words.fixedSize(); button }
            VStack(alignment: .leading, spacing: 12) { words; button }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(Theme.fillWell, in: .rect(cornerRadius: 14))
        .padding(.horizontal, Theme.pageInset)
    }

    private var words: some View { Text(tr("Episode information is unavailable")).font(Typeface.lead).foregroundStyle(Theme.inkMuted) }

    private var button: some View {
        Button(tr("Retry")) { asking = true; Task { await again(); asking = false } }.buttonStyle(PillButton(on: true)).disabled(asking).opacity(asking ? 0.5 : 1).animation(Motion.quick, value: asking)
    }
}

/// Who it is about. They have no page of their own.
struct CharacterRow: View {
    let characters: [AnimeDetails.Character]
    let sizes: CardSizes
    let nav: CardNav
    private var liked: Bool { characters.contains { $0.favourites != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Characters · {n}", ["n": characters.count]))
            Strip(row: "characters", items: characters, nav: nav, cell: sizes.person, height: sizes.people + (liked ? 14 : 0), spacing: 20) { _, _ in } card: { c, _, lit in
                VStack(alignment: .leading, spacing: -4) {
                    PersonCard(name: c.name, caption: c.role.map { Words.current.text($0) }, photo: c.photo, width: sizes.person, lit: lit)
                    if let n = c.favourites {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill").font(.system(size: 9)).foregroundStyle(Color(hex: 0xE87A8D))
                            Text(verbatim: AnimeDetails.count(n)).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                        }
                        .belowLift(lit, width: sizes.person, height: PersonCard.tall(sizes.person))
                        .accessibilityElement(children: .ignore).accessibilityLabel(tr("{n} favourites", ["n": n]))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .id("characters")
    }
}

/// Its other names (anime-titles-block.tsx).
struct NamesSection: View {
    let names: [(label: String, text: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RowHeading(title: tr("Titles"))
            FactGrid {
                ForEach(names, id: \.label) { n in
                    VStack(alignment: .leading, spacing: 5) {
                        FactLabel(text: Words.current.text(n.label))
                        Text(verbatim: n.text).font(.system(size: 14.5)).foregroundStyle(Theme.ink.opacity(0.86)).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

/// How many on AniList are watching it, have seen it or gave up (anime-stats-donut.tsx).
struct WatchingSection: View {
    let shares: [AnimeDetails.Share]

    private var total: Int { max(shares.reduce(0) { $0 + $1.count }, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RowHeading(title: tr("Statistics"))
            HStack(spacing: 36) {
                ZStack {
                    ForEach(Array(shares.enumerated()), id: \.element.id) { i, s in
                        let from = shares[..<i].reduce(0) { $0 + $1.count }
                        Circle().trim(from: Double(from) / Double(total), to: Double(from + s.count) / Double(total))
                            .stroke(Self.colour(s.label, i), lineWidth: 15).rotationEffect(.degrees(-90))
                    }
                    VStack(spacing: 2) {
                        Text(Self.short(total)).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(tr("members")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                }
                .frame(width: 113, height: 113).padding(8)
                .accessibilityHidden(true)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 9) {
                    ForEach(Array(shares.enumerated()), id: \.element.id) { i, s in
                        GridRow {
                            Circle().fill(Self.colour(s.label, i)).frame(width: 9, height: 9)
                            Text(Words.current.text(s.label)).foregroundStyle(Theme.inkMuted).frame(minWidth: 130, alignment: .leading)
                            Text(Self.short(s.count)).monospacedDigit().foregroundStyle(Theme.ink).gridColumnAlignment(.trailing)
                            Text((Double(s.count) / Double(total)).formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: Words.current.language)))).monospacedDigit().foregroundStyle(Theme.inkSubtle).gridColumnAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(Typeface.body)
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private static func short(_ n: Int) -> String { n.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(Locale(identifier: Words.current.language))) }

    /// The released app's five, a little quieter.
    private static func colour(_ label: String, _ i: Int) -> Color {
        let known: [String: UInt32] = ["Watching": 0x4AACDB, "Completed": 0x4DB98A, "On Hold": 0xDDA74B, "Dropped": 0xD0626B, "Plan to Watch": 0x8A8BD6]
        return Color(hex: known[label] ?? 0xA98BC4)
    }
}
