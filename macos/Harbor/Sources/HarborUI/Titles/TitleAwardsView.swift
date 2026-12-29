import HarborKit
import SwiftUI

/// What the title won: each prize with its wreath, then where critics' lists have it
/// (awards-block.tsx, anime-awards-block.tsx).
struct AwardsSection: View {
    let model: AppModel
    let title: String
    let awards: [TitleAward]
    var places: [CanonPlace] = []
    /// An anime's prizes went to a show or a season of it: said under the category, and nobody to open.
    var anime = false
    let wide: Bool
    let nav: CardNav

    static func top(anime: Bool) -> String { anime ? "anime-awards" : "awards" }
    static func row(_ id: String) -> String { "award-\(id)" }

    static func lines(_ awards: [TitleAward], _ places: [CanonPlace], anime: Bool = false) -> [CardNav.Line] {
        awards.map { a in .init(row: row(a.id), items: ["open"] + (anime ? [] : names(a).map(\.key))) }
            + places.map { p in .init(row: row(p.id), items: p.companion == nil ? ["open"] : ["open", "film"]) }
    }

    /// Everyone named for a prize, in the order they are shown.
    private static func names(_ a: TitleAward) -> [(key: String, name: String)] {
        [true, false].flatMap { won in a.listed(won: won).enumerated().flatMap { i, e in e.people.indices.map { (key(won, i, $0), e.people[$0]) } } }
    }
    private static func key(_ won: Bool, _ entry: Int, _ person: Int) -> String { "\(won ? "w" : "n")\(entry)-\(person)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            RowHeading(title: title).id(Self.top(anime: anime))
            VStack(alignment: .leading, spacing: 44) {
                ForEach(awards) { a in part(a.id) { head(a) } facts: { list(a) } }
                ForEach(places) { p in part(p.id) { head(p) } facts: { place(p) } }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private func find(_ name: String) {
        guard let browsing = model.browse?.browsing else { return }
        Task { if let hit = try? await browsing.person(named: name) { model.open(.person(PersonRef(number: hit.id, name: hit.name, photo: hit.photo)), from: nil) } }
    }

    /// The prize at the left with what it was for beside it, or over that in a narrow window.
    private func part(_ id: String, @ViewBuilder head: () -> some View, @ViewBuilder facts: () -> some View) -> some View {
        (wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 48)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))) {
            head().frame(width: wide ? 220 : nil, alignment: .leading)
            facts().frame(maxWidth: .infinity, alignment: .leading)
        }
        // Not on the part itself: the page doesn't find an id there, where `ForEach` has given one.
        .background { Color.clear.id(Self.row(id)) }
    }

    private func opener(_ row: String, _ name: String, action: @escaping () -> Void) -> some View {
        let id = CardID(row: Self.row(row), item: "open"), lit = nav.lit(id).on
        let _ = nav.pressing(id, action)
        return Button(action: action) {
            Text(name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).underline(lit, color: Theme.ink.opacity(0.5)).multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .accessibilityAddTraits(.isLink)
        .id(id.key)
    }

    private func head(_ a: TitleAward) -> some View {
        let shape = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
        return shape {
            if anime {
                CeremonyLogo(award: a.prize, width: 150, height: 46)
            } else {
                LaurelMark(award: a.prize, size: 84, wreath: a.wins > 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                opener(a.id, Words.current.text(a.prize.title)) { model.open(.award(a.prize), from: nil) }
                Text(counts(a)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.inkMuted)
                if let y = a.years { Text(verbatim: y).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
            }
        }
    }

    private func counts(_ a: TitleAward) -> String {
        [a.wins > 0 ? "\(a.wins) \(a.wins == 1 ? tr("Win") : tr("Wins"))" : nil, a.nominations > 0 ? "\(a.nominations) \(a.nominations == 1 ? tr("Nomination") : tr("Nominations"))" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private func list(_ a: TitleAward) -> some View {
        let won = a.listed(won: true), up = a.listed(won: false)
        VStack(alignment: .leading, spacing: 18) {
            if !won.isEmpty { rows(a, won, true) }
            if !up.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !won.isEmpty { FactLabel(text: tr("Also Nominated")) }
                    rows(a, up, false)
                }
            }
            if won.isEmpty, up.isEmpty { Text(tr("Recognized at the {award}.", ["award": Words.current.text(a.prize.title)])).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
        }
    }

    private func rows(_ a: TitleAward, _ entries: [TitleAward.Entry], _ won: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 40, alignment: .topLeading)], alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { i, e in
                line(year: e.year) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Words.current.text(e.category ?? "")).fontWeight(.medium).foregroundStyle(won ? Theme.ink : Theme.ink.opacity(0.8))
                        if anime {
                            Text(verbatim: e.people.joined(separator: ", ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                        } else if !e.people.isEmpty {
                            LinkedNames(row: Self.row(a.id), names: e.people.enumerated().map { n, name in
                                .init(id: Self.key(won, i, n), text: name, open: model.browse?.hasKey == true ? { find(name) } : nil)
                            }, nav: nav, size: 12, quiet: true)
                        }
                    }
                }
            }
        }
    }

    private func line(year: Int?, @ViewBuilder _ words: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(verbatim: year.map(String.init) ?? "–").monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 36, alignment: .leading)
            words()
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.fillWell).frame(height: 1) }
    }

    private func head(_ p: CanonPlace) -> some View {
        let shape = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
        return shape {
            if let l = p.list.logo { OneColourMark(name: l, width: 120, height: 48, colour: Theme.ink.opacity(0.9), side: .leading) }
            VStack(alignment: .leading, spacing: 5) {
                Text(Words.current.text(p.list.curator)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(p.place.map { "\(p.isSpine ? tr("Spine") : tr("Ranked")) #\($0)" } ?? tr("Listed")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    private func place(_ p: CanonPlace) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            line(year: p.list.published) { opener(p.id, p.list.shownTitle) { model.open(.curated(p.list.id), from: nil) } }
            if let film = p.companion {
                let id = CardID(row: Self.row(p.id), item: "film")
                let watch = { model.showTrailer(TrailerRequest(title: TitleRef(Meta(id: "list:\(p.id)", type: "movie", name: Words.current.text(film.title))), ids: [film.youtubeId], origin: nil)) }
                let _ = nav.pressing(id, watch)
                Button(action: watch) { Label(Words.current.text(film.title), systemImage: "play.fill") }
                    .buttonStyle(PillButton(lit: nav.lit(id).on))
                    .onHover { nav.hover(id, $0) }
                    .id(id.key)
            }
        }
    }
}

/// The best of what it won, beside the title's facts; pressing it goes to the rest (hero-awards.tsx).
struct AwardsCorner: View {
    let awards: [TitleAward]
    /// An anime's: the ceremony's own logo, and what it won there.
    var anime = false
    let id: CardID
    let nav: CardNav
    let open: () -> Void

    var body: some View {
        if let top = awards.first {
            let lit = nav.lit(id).on
            let _ = nav.pressing(id, open)
            Button(action: open) {
                HStack(spacing: 14) {
                    if anime {
                        CeremonyLogo(award: top.prize, width: 110, height: 38, alignment: .trailing)
                    } else { LaurelMark(award: top.prize, size: 62, wreath: top.wins > 0) }
                    VStack(alignment: .leading, spacing: 3) {
                        FactLabel(text: anime ? "\(top.prize.title) · \(tr("Winner"))" : top.wins > 0 ? tr("{award} Winner", ["award": Self.night(top)]) : tr("{award} Nominee", ["award": Self.night(top)]), tone: Theme.ink.opacity(0.62))
                        ForEach(lines, id: \.self) { Text(verbatim: $0).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.8)) }
                    }
                }
                .lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.canvas.opacity(lit ? 0.45 : 0), in: .rect(cornerRadius: 14))
                // The picture is at its brightest here, and some are nearly white.
                .background { Ellipse().fill(Theme.canvas.opacity(0.5)).blur(radius: 34).padding(-22) }
                .contentShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .onHover { nav.hover(id, $0) }
            .animation(Motion.quick, value: lit)
            .id(id.key)
        }
    }

    private var lines: [String] {
        if anime, let top = awards.first {
            let won = top.listed(won: true), first = won.prefix(3).map { [$0.year.map(String.init), $0.category.map { Words.current.text($0) }].compactMap { $0 }.joined(separator: " ") }
            let others = awards.dropFirst().map { $0.prize.shorthand + ($0.wins > 1 ? " ×\($0.wins)" : "") }
            return first + (won.count > 3 ? [tr("+{n} more", ["n": won.count - 3])] : []) + (others.isEmpty ? [] : ["\(tr("Also won")) \(others.joined(separator: ", "))"])
        }
        return awards.map { a in
            let noms = a.nominations == 1 ? tr("nomination") : tr("nominations")
            if a.wins == 0 { return "\(a.nominations) \(Self.noun(a, a.nominations)) \(noms)" }
            return "\(a.wins) \(Self.noun(a, a.wins))" + (a.nominations > 0 ? " · \(a.nominations) \(noms)" : "")
        }
    }

    /// "Oscars", "SAG Awards": a prize's own name, which no language changes.
    private static func noun(_ a: TitleAward, _ n: Int) -> String {
        let plain = ["oscar", "emmy", "bafta", "golden_globe"].contains(a.id)
        return a.prize.label + (plain ? "" : " Award") + (n == 1 ? "" : "s")
    }

    private static func night(_ a: TitleAward) -> String {
        switch a.id { case "oscar": "Academy Award"; case "emmy": "Primetime Emmy"; case "sag": "SAG Award"; default: a.prize.label }
    }
}
