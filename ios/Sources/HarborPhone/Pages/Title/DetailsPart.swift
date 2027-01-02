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
        let facts = title.extras?.facts
        let crew = CrewMember.all(facts?.credits ?? [])
        if !crew.isEmpty { crewRow(crew).transition(.opacity) }
        if !(facts?.credits ?? []).isEmpty || !title.facts.isEmpty || !(title.anime?.names(besides: title.ref.name) ?? []).isEmpty { details.transition(.opacity) }
        if !kid, app.browse?.hasKey == false, title.meta != nil {
            Text(tr("With a TMDB key, this page also has photos of the cast, their other work, and titles like this one.")).font(.footnote).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.inset)
        }
    }

    // MARK: Who made it, and the facts

    private func crewRow(_ crew: [CrewMember]) -> some View {
        Shelf(tr("Crew"), items: crew) { m in
            let from = "crew \(title.ref.id)|\(m.id)"
            Button { Way.shared.open(.person(PersonRef(number: m.number, name: m.name, photo: m.photo)), from: from) } label: { CrewFace(member: m, grows: from) }
                .buttonStyle(.sinks).disabled(m.number == 0 || kid).accessibilityElement(children: .combine)
        }
    }

    /// A few facts as tiles, what it is based on, and the way to all the rest.
    private var details: some View {
        let tiles = FactTile.all(title.facts, film: title.ref.isMovie)
        let source = title.facts.lazy.compactMap { if case .source(let w) = $0.value { w } else { nil } }.first
        return VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: tr("Details"))
            VStack(spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(tiles) { t in tile(t) }
                }
                if let source {
                    FactCard(label: tr("Based on"), value: source.title, note: TitleLine.joined([source.authors.joined(separator: " & "), source.year.map(String.init)]))
                }
                Button { sheet = .details } label: {
                    HStack(spacing: 6) {
                        Text(tr("All details"))
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.sinks)
            }
            .padding(.horizontal, Theme.inset)
        }
    }

    /// A tile that names one thing with a list of its titles opens it; the others open everything.
    private func tile(_ t: FactTile) -> some View {
        var value = "", label = Words.current.text(t.line.label), opens: TitleFilter?
        switch t.line.value {
        case .links(let all):
            if case .country = all.first?.opens, all.count > 1 {
                value = all.map { if case .country(let iso, _) = $0.opens { iso == "GB" ? "UK" : iso } else { $0.name } }.joined(separator: " · ")
            } else { value = all.first.map(FactWords.shown) ?? "" }
            if t.rest > 0, !(all.first.map { if case .country = $0.opens { true } else { false } } ?? false) { value += " +\(t.rest)" }
            if all.count == 1, !kid { opens = all[0].opens }
            if t.line.label == "Original language" { label = tr("Language") }
            if t.line.label == "Networks", all.count == 1 { label = tr("Network") }
        case .seasons(let n, let episodes): value = "\(n) · \(tr("{n} episodes", ["n": episodes]))"
        case .text(let w): value = w
        default: break
        }
        return Button {
            if let opens { app.open(.list(.filter(opens, kind: title.extras?.facts?.kind ?? "movie"))) } else { sheet = .details }
        } label: { FactCard(label: label, value: value) }
            .buttonStyle(.sinks).accessibilityElement(children: .combine)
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

/// Every credit and every fact, for who wants them all.
struct DetailsSheet: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var title: TitleModel { desk.title }
    private var kid: Bool { app.active?.kid == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(title.extras?.facts?.credits ?? []) { c in
                        fact(Words.current.text(c.label), LinkedWords(c.people.map { p in (p.name, p.number > 0 && !kid ? .person(PersonRef(number: p.number, name: p.name, photo: p.photo)) : nil) }))
                    }
                    ForEach(title.facts) { l in if let w = words(l.value) { fact(Words.current.text(l.label), w) } }
                    ForEach(title.anime?.names(besides: title.ref.name) ?? [], id: \.label) { n in fact(Words.current.text(n.label), LinkedWords([(n.text, nil)])) }
                }
                .padding(.horizontal, Theme.inset).padding(.vertical, 12)
            }
            .navigationTitle(tr("Details")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
    }

    // The sheet goes first: a page opened beneath it would not be seen.
    private func fact(_ label: String, _ words: LinkedWords) -> some View {
        Fact(label: label, words: words) { page in dismiss(); app.open(page) }
    }

    private func words(_ v: TitleFacts.Line.Value) -> LinkedWords? {
        switch v {
        case .text(let t): LinkedWords([(EpisodeText.date(t.count == 10 && t.dropFirst(4).first == "-" ? "\(t)T00:00:00.000Z" : nil) ?? t, nil)])
        case .seasons(let n, let episodes): LinkedWords([("\(n) · \(tr("{n} episodes", ["n": episodes]))", nil)])
        case .votes(let score, let count): LinkedWords([("\(score) · \(tr("{n} votes", ["n": count.formatted(.number.locale(FactWords.locale))]))", nil)])
        case .links(let all): LinkedWords(all.map { l in (FactWords.shown(l), kid ? nil : .list(.filter(l.opens, kind: title.extras?.facts?.kind ?? "movie"))) })
        case .source(let w): LinkedWords([(TitleLine.joined([w.title, w.authors.joined(separator: " & "), w.year.map(String.init)]), nil)])
        case .made(let all, _): LinkedWords([(all.joined(separator: " · "), nil)])
        // Podcasts are for reading beside a film: the Mac's.
        case .talks: nil
        }
    }
}

/// A linked name, in the language of the app where it has one there.
@MainActor enum FactWords {
    /// Shows on the black page and on the grey of a title's card alike.
    static let raised = Color.white.opacity(0.08)
    static var locale: Locale { Locale(identifier: Words.current.language) }

    static func shown(_ n: TitleFacts.Line.Link) -> String {
        switch n.opens {
        case .genre: GenreNames.shown(n.name)
        case .country(let iso, _): locale.localizedString(forRegionCode: iso) ?? n.name
        case .language(let iso, _): locale.localizedString(forLanguageCode: iso).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() } ?? n.name
        default: n.name
        }
    }
}

/// Somebody of the crew and what each did.
struct CrewMember: Identifiable, Hashable {
    var number: Int
    var name: String
    var photo: String?
    var roles: [String]
    var id: String { number > 0 ? "\(number)" : name }

    /// Each of them once: who made it first, those who pay for it last.
    static func all(_ credits: [TitleFacts.Credit]) -> [CrewMember] {
        let jobs: [([String], String)] = [
            (["Director", "Directors"], "Director"), (["Creator", "Creators"], "Creator"), (["Writer", "Writers"], "Writer"),
            (["Cinematography"], "Camera"), (["Music"], "Music"), (["Editor", "Editors"], "Editor"), (["Producers"], "Producer"),
        ]
        var out: [CrewMember] = []
        for (labels, role) in jobs {
            for p in credits.filter({ labels.contains($0.label) }).flatMap(\.people) {
                let new = CrewMember(number: p.number, name: p.name, photo: p.photo, roles: [role])
                if let i = out.firstIndex(where: { $0.id == new.id }) { out[i].roles.append(role) } else { out.append(new) }
            }
        }
        return out
    }
}

/// One of the few facts that stand on the page; how many more names its line has.
struct FactTile: Identifiable {
    let line: TitleFacts.Line
    var id: String { line.label }
    var rest: Int { if case .links(let all) = line.value { all.count - 1 } else { 0 } }

    static func all(_ lines: [TitleFacts.Line], film: Bool) -> [FactTile] {
        let wanted = film ? ["Studio", "Country", "Original language", "Status"] : ["Networks", "Seasons", "Original language", "Status", "Studio", "Country"]
        return wanted.compactMap { label in lines.first { $0.label == label }.map(FactTile.init) }.prefix(4).map(\.self)
    }
}

private struct CrewFace: View {
    let member: CrewMember
    let grows: String
    @Environment(\.zoom) private var zoom
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 88

    var body: some View {
        let w = min(width, 130)
        VStack(spacing: 6) {
            Group {
                // Art has a grey of its own for a missing picture, which is the card's.
                if let photo = member.photo { Art(url: photo, side: 72, keeps: .top) } else { FactWords.raised.overlay { Image(systemName: "person.fill").font(.title2).foregroundStyle(Theme.inkSubtle) } }
            }
            .frame(width: 72, height: 72).clipShape(.circle).growsPage(grows, zoom)
            VStack(spacing: 2) {
                Text(member.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(member.roles.map { Words.current.text($0) }.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            .multilineTextAlignment(.center)
        }
        .frame(width: w)
    }
}

private struct FactCard: View {
    let label: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Theme.inkMuted)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.8)
            if let note, !note.isEmpty { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(FactWords.raised, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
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
    let open: (Page) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Theme.inkMuted)
            Text(words.text).font(.body).foregroundStyle(Theme.ink).tint(Theme.ink).lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        .environment(\.openURL, OpenURLAction { url in
            guard let i = Int(url.absoluteString.dropFirst("harbor-page:".count)), words.pages.indices.contains(i), let p = words.pages[i] else { return .discarded }
            open(p)
            return .handled
        })
    }
}
