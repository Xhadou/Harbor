import HarborKit
import SwiftUI

/// Who made it, the facts, where it streams, what it won and what is said of it.
struct DetailsPart: View {
    let desk: TitleDesk
    @Binding var sheet: TitleSheet?
    @Environment(AppModel.self) private var app

    private var title: TitleModel { desk.title }
    private var kid: Bool { app.active?.kid == true }

    var body: some View {
        let services = title.services.filter { $0.link != nil }, awards = title.animeAwards + title.awards
        if !services.isEmpty, !kid { watchOn(services).transition(.opacity) }
        if !awards.isEmpty || !title.places.isEmpty { honours(awards).transition(.opacity) }
        if title.talk != nil || title.threads != nil || title.letterboxd != nil { talk.transition(.opacity) }
        let credits = title.extras?.facts?.credits ?? [], names = title.anime?.names(besides: title.ref.name) ?? []
        if !credits.isEmpty || !title.facts.isEmpty || !names.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ShelfHead(title: tr("Details"))
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(credits) { c in
                        Fact(label: Words.current.text(c.label), words: linked(c.people.map { p in (p.name, p.number > 0 && !kid ? .person(PersonRef(number: p.number, name: p.name, photo: nil)) : nil) }))
                    }
                    ForEach(title.facts) { l in if let w = words(l.value) { Fact(label: Words.current.text(l.label), words: w) } }
                    ForEach(names, id: \.label) { n in Fact(label: Words.current.text(n.label), words: linked([(n.text, nil)])) }
                }
                .padding(.horizontal, Theme.inset)
            }
            .transition(.opacity)
        }
        if !kid, app.browse?.hasKey == false, title.meta != nil {
            Text(tr("With a TMDB key, this page also has photos of the cast, their other work, and titles like this one.")).font(.footnote).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.inset)
        }
    }

    // MARK: Facts

    private func linked(_ all: [(text: String, page: Page?)]) -> LinkedWords { LinkedWords(all) }

    private func words(_ v: TitleFacts.Line.Value) -> LinkedWords? {
        switch v {
        case .text(let t): LinkedWords([(EpisodeText.date(t.count == 10 && t.dropFirst(4).first == "-" ? "\(t)T00:00:00.000Z" : nil) ?? t, nil)])
        case .seasons(let n, let episodes): LinkedWords([("\(n) · \(tr("{n} episodes", ["n": episodes]))", nil)])
        case .votes(let score, let count): LinkedWords([("\(score) · \(tr("{n} votes", ["n": count.formatted(.number.locale(locale))]))", nil)])
        case .links(let all): LinkedWords(all.map { l in (shown(l), kid ? nil : .list(.filter(l.opens, kind: title.extras?.facts?.kind ?? "movie"))) })
        case .source(let w): LinkedWords([(TitleLine.joined([w.title, w.authors.joined(separator: " & "), w.year.map(String.init)]), nil)])
        case .made(let all, _): LinkedWords([(all.joined(separator: " · "), nil)])
        // Podcasts are for reading beside a film: the Mac's.
        case .talks: nil
        }
    }

    private var locale: Locale { Locale(identifier: Words.current.language) }

    private func shown(_ n: TitleFacts.Line.Link) -> String {
        switch n.opens {
        case .genre: GenreNames.shown(n.name)
        case .country(let iso, _): locale.localizedString(forRegionCode: iso) ?? n.name
        case .language(let iso, _): locale.localizedString(forLanguageCode: iso).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() } ?? n.name
        default: n.name
        }
    }

    // MARK: Where, and what it won

    private func watchOn(_ services: [TitleFacts.Service]) -> some View {
        Shelf(tr("Watch on"), items: services) { s in
            Button { if let u = s.link.flatMap(URL.init(string:)) { System.open(u) } } label: {
                HStack(spacing: 10) {
                    if let logo = s.logo { Art(url: logo, side: 32).frame(width: 32, height: 32).clipShape(.rect(cornerRadius: 8)) }
                    Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                .padding(.leading, s.logo == nil ? 16 : 8).padding(.trailing, 16).frame(minHeight: 48).background(Theme.surface, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
            }
            .buttonStyle(.sinks)
        }
    }

    private func honours(_ awards: [TitleAward]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ShelfHead(title: tr("Awards & Recognition"))
            VStack(spacing: 0) {
                ForEach(awards) { a in
                    Button { app.open(.award(a.prize)) } label: { MoreRow(words: Words.current.text(a.prize.title), note: TitleLine.joined([count(a.wins, "Win", "Wins"), count(a.nominations, "Nomination", "Nominations"), a.years]), mark: a.prize) }
                }
                ForEach(title.places) { p in
                    Button { app.open(.curated(p.list.id)) } label: { MoreRow(words: p.list.shownTitle, note: TitleLine.joined([Words.current.text(p.list.curator), p.place.map { "#\($0)" }])) }
                }
            }
            .buttonStyle(.plain).padding(.horizontal, Theme.inset)
        }
    }

    private func count(_ n: Int, _ one: String, _ many: String) -> String? { n == 0 ? nil : "\(n) \(Words.current.text(n == 1 ? one : many))" }

    private var talk: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShelfHead(title: tr("Comments"))
            VStack(spacing: 0) {
                if title.talk != nil { Button { sheet = .comments } label: { MoreRow(words: tr("Trakt Comments")) } }
                if title.threads != nil { Button { sheet = .threads } label: { MoreRow(words: tr("AniList Comments")) } }
                if title.letterboxd != nil { Button { sheet = .letterboxd } label: { MoreRow(words: tr("Letterboxd Reviews")) } }
            }
            .buttonStyle(.plain).padding(.horizontal, Theme.inset)
        }
    }
}

/// A line that leads on.
struct MoreRow: View {
    let words: String
    var note: String?
    /// Whose mark stands before the line.
    var mark: Award?

    var body: some View {
        HStack(spacing: 12) {
            if let mark { AwardMark(award: mark, size: 44) }
            VStack(alignment: .leading, spacing: 2) {
                Text(words).font(.body).foregroundStyle(Theme.ink)
                if let note, !note.isEmpty { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSubtle)
        }
        .padding(.vertical, 9).frame(minHeight: 48).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// Names after each other, some of which open a page.
struct LinkedWords {
    let text: AttributedString
    let pages: [Page?]

    init(_ all: [(text: String, page: Page?)]) {
        var out = AttributedString()
        for (i, x) in all.enumerated() {
            var a = AttributedString(x.text)
            if x.page != nil { a.link = URL(string: "harbor-page:\(i)") }
            out += a
            if i < all.count - 1 { out += AttributedString(", ") }
        }
        text = out; pages = all.map(\.page)
    }
}

private struct Fact: View {
    let label: String
    let words: LinkedWords
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Theme.inkMuted)
            Text(words.text).font(.body).foregroundStyle(Theme.ink).tint(Theme.ink).lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        .environment(\.openURL, OpenURLAction { url in
            guard let i = Int(url.absoluteString.dropFirst("harbor-page:".count)), words.pages.indices.contains(i), let p = words.pages[i] else { return .discarded }
            app.open(p)
            return .handled
        })
    }
}
