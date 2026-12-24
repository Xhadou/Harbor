import HarborKit
import SwiftUI

/// "Watch on": the services that stream a title in the profile's country (watch-on.tsx).
struct WatchOnRow: View {
    let model: AppModel
    let services: [TitleFacts.Service]
    let nav: CardNav

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FactLabel(text: tr("Watch on"))
            FlowLine(spacing: 10) {
                ForEach(services) { s in
                    let id = CardID(row: "services", item: String(s.id)), lit = nav.lit(id).on
                    let open = { if let link = s.link.flatMap(URL.init(string:)) { NSWorkspace.shared.open(link) } }
                    let _ = nav.pressing(id, open)
                    Button(action: open) {
                        HStack(spacing: 10) {
                            if let mark = s.mark.flatMap({ BundledArt.image("services/\($0)") }) {
                                Image(nsImage: mark).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 110).frame(height: 18)
                            } else {
                                if let logo = s.logo { RemoteImage(logo, width: 28, height: 28).frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 7)) }
                                Text(s.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            }
                        }
                        .padding(.leading, s.logo == nil ? 16 : 8).padding(.trailing, s.logo == nil ? 16 : 14).frame(height: 44)
                        .background(lit ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 12))
                        .contentShape(.rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .onHover { nav.hover(id, $0) }
                    .animation(Motion.quick, value: lit)
                    .accessibilityLabel(s.name)
                    .linkMenu(model, s.link.flatMap(URL.init(string:)))
                    .id(id.key)
                }
            }
        }
    }
}

/// The small words over a fact.
struct FactLabel: View {
    let text: String
    /// Lighter over a picture.
    var tone = Theme.inkSubtle

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).kerning(1.6).textCase(.uppercase).foregroundStyle(tone)
    }
}

/// Facts beside one another in even columns, as many as fit.
struct FactGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 40, alignment: .topLeading)], alignment: .leading, spacing: 22) { content }
            .padding(.horizontal, Theme.pageInset)
    }
}

/// Names after one another, each of which opens something.
struct LinkedNames: View {
    struct Name: Identifiable {
        var id: String
        var text: String
        /// Nil where nothing is known but the name.
        var open: (() -> Void)?
    }
    let row: String
    let names: [Name]
    let nav: CardNav
    var separator = ","
    var size: CGFloat = 14.5
    /// Small names under something else.
    var quiet = false
    private var ink: Color { quiet ? Theme.inkSubtle : Theme.ink.opacity(0.86) }

    var body: some View {
        FlowLine(spacing: 5) {
            ForEach(Array(names.enumerated()), id: \.element.id) { i, n in
                HStack(spacing: separator == "," ? 0 : 5) {
                    if let open = n.open {
                        let id = CardID(row: row, item: n.id), lit = nav.lit(id).on
                        let _ = nav.pressing(id, open)
                        Button(action: open) {
                            Text(n.text).foregroundStyle(lit ? Theme.ink : ink).underline(lit, color: Theme.ink.opacity(0.5)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { nav.hover(id, $0) }
                        .accessibilityAddTraits(.isLink)
                        .id(id.key)
                    } else {
                        Text(n.text).foregroundStyle(ink)
                    }
                    if i < names.count - 1 { Text(separator).foregroundStyle(Theme.inkSubtle).accessibilityHidden(true) }
                }
            }
        }
        .font(.system(size: size))
        .lineLimit(1)
    }
}

/// Who directed, wrote, shot and scored it (credit.tsx).
struct CrewSection: View {
    let model: AppModel
    let credits: [TitleFacts.Credit]
    let nav: CardNav

    static func key(_ c: TitleFacts.Credit, _ i: Int) -> String { "\(c.label):\(i)" }
    static func items(_ all: [TitleFacts.Credit]) -> [String] { all.flatMap { c in c.people.indices.filter { c.people[$0].number > 0 }.map { key(c, $0) } } }

    var body: some View {
        FactGrid {
            ForEach(credits) { c in
                VStack(alignment: .leading, spacing: 5) {
                    FactLabel(text: Words.current.text(c.label))
                    LinkedNames(row: "crew", names: c.people.enumerated().map { i, p in
                        .init(id: Self.key(c, i), text: p.name, open: p.number > 0 ? { model.open(.person(PersonRef(number: p.number, name: p.name, photo: nil)), from: nil) } : nil)
                    }, nav: nav)
                }
            }
        }
    }
}

/// Information: when it ran, who made it and where, what it cost and took (info-block.tsx).
struct InformationSection: View {
    let model: AppModel
    let title: String
    let kind: String
    let lines: [TitleFacts.Line]
    let nav: CardNav

    static func key(_ l: TitleFacts.Line, _ i: Int) -> String { "\(l.label):\(i)" }
    static func items(_ all: [TitleFacts.Line]) -> [String] {
        all.flatMap { l -> [String] in
            switch l.value {
            case .links(let n): n.indices.map { key(l, $0) }
            case .source(let a): a.versions.isEmpty ? [] : [key(l, 0)]
            case .made(_, let page): page == nil ? [] : [key(l, 0)]
            case .talks: [key(l, 0)]
            default: []
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RowHeading(title: tr("Information"))
            FactGrid {
                ForEach(lines) { l in
                    let id = CardID(row: "facts", item: Self.key(l, 0))
                    VStack(alignment: .leading, spacing: 5) {
                        FactLabel(text: Words.current.text(l.label))
                        switch l.value {
                        case .links(let names):
                            LinkedNames(row: "facts", names: names.enumerated().map { i, n in
                                .init(id: Self.key(l, i), text: Self.shown(n), open: { model.open(.list(.filter(n.opens, kind: kind)), from: nil) })
                            }, nav: nav, separator: "·")
                        case .source(let a): AdaptationFact(model: model, work: a, id: id, nav: nav)
                        case .talks(let t): TalksFact(title: title, talks: t, id: id, nav: nav)
                        case .made(let words, let page): MadeFact(words: words, page: page, id: id, nav: nav)
                        default:
                            Text(words(l.value)).font(.system(size: 14.5)).foregroundStyle(Theme.ink.opacity(0.86)).textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    private var locale: Locale { Locale(identifier: Words.current.language) }

    private func words(_ v: TitleFacts.Line.Value) -> String {
        switch v {
        case .text(let t): Self.day(t, locale) ?? t
        case .seasons(let n, let episodes): "\(n) · \(tr("{n} episodes", ["n": episodes]))"
        case .votes(let score, let count): "\(score) · \(tr("{n} votes", ["n": count.formatted(.number.locale(locale))]))"
        default: ""
        }
    }

    /// "2022-11-13" as a day in the app's language.
    static func day(_ t: String, _ locale: Locale) -> String? {
        guard t.count == 10, t.dropFirst(4).first == "-" else { return nil }
        let ms = isoMs(t)
        return ms > 0 ? Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: .gmt)) : nil
    }

    private static func shown(_ n: TitleFacts.Line.Link) -> String {
        let locale = Locale(identifier: Words.current.language)
        return switch n.opens {
        case .genre: GenreNames.shown(n.name)
        case .country(let iso, _): locale.localizedString(forRegionCode: iso) ?? n.name
        case .language(let iso, _): locale.localizedString(forLanguageCode: iso).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() } ?? n.name
        default: n.name
        }
    }
}
