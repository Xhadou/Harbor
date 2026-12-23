import HarborKit
import SwiftUI

/// Which of the review's names a run of its text is.
private struct NameMark: TextAttribute { let at: Int }

/// The names a review holds, and the one whose card is open.
@MainActor
@Observable
final class NamePointer {
    struct Spot: Equatable { var at: Int; var person: Int; var rect: CGRect }
    private(set) var shown: Spot?
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var wanted: Spot?

    /// The pointer or the keys rest on a name (person-link.tsx): its card opens after a moment, and
    /// stays a little longer than that, so the pointer can go over to it.
    func point(_ s: Spot?) {
        turn?.cancel()
        wanted = s
        guard s != shown else { return }
        turn = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(s == nil ? 180 : 380))) != nil else { return }
            withAnimation(Motion.quick) { self?.shown = s }
        }
    }

    /// From one name straight to the next, the next may be known of first: it isn't given up for the one left.
    func leave(_ s: Spot) { if wanted == s { point(nil) } }
    func stay() { turn?.cancel() }
    func close() { turn?.cancel(); if shown != nil { withAnimation(Motion.quick) { shown = nil } } }
}

/// What a critic wrote; the names of the film's people in it open their pages (critics-pick/linked-review.tsx).
struct CriticReview: View {
    let model: AppModel
    let nav: CardNav
    let words: CriticWords
    let people: [CriticFacts.Person]
    let pointer: NamePointer

    static let space = "critics"
    static func item(_ at: Int) -> String { "n\(at)" }

    var body: some View {
        written
            .font(.system(size: 15)).lineSpacing(3).foregroundStyle(Theme.ink.opacity(0.9))
            .lineLimit(7)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { geo in
                    let origin = geo.frame(in: .named(Self.space)).origin
                    ForEach(spots(layouts, geo), id: \.id) { s in
                        CardButton(id: CardID(row: CriticsPickRow.row, item: Self.item(s.at) + (s.part == 0 ? "" : "-\(s.part)")), nav: nav, press: { _ in open(s.person) }) { lit in
                            Color.clear.frame(width: s.rect.width, height: s.rect.height)
                                .overlay(alignment: .bottom) { Theme.ink.opacity(lit ? 0.9 : 0).frame(height: 1) }
                                .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
                                .onChange(of: lit) { _, on in
                                    let spot = NamePointer.Spot(at: s.at, person: s.person, rect: s.rect.offsetBy(dx: origin.x, dy: origin.y))
                                    if on { pointer.point(spot) } else { pointer.leave(spot) }
                                }
                        }
                        .accessibilityLabel(people.first { $0.id == s.person }?.name ?? "")
                        .position(x: s.rect.midX, y: s.rect.midY)
                    }
                }
                // The words' places are measured from the left, whichever way they run.
                .environment(\.layoutDirection, .leftToRight)
            }
            .onDisappear { pointer.close() }
    }

    private struct Spot { var at: Int; var part: Int; var person: Int; var rect: CGRect; var id: String { "\(at)-\(part)" } }

    /// A name over two lines has a place on each.
    private func spots(_ layouts: Text.LayoutKey.Value, _ geo: GeometryProxy) -> [Spot] {
        let who = words.named
        var out: [Spot] = []
        for l in layouts {
            let o = geo[l.origin]
            for line in l.layout { for run in line {
                guard let at = run[NameMark.self]?.at, who.indices.contains(at) else { continue }
                let r = run.typographicBounds.rect.offsetBy(dx: o.x, dy: o.y)
                if let i = out.lastIndex(where: { $0.at == at && abs($0.rect.midY - r.midY) < 2 }) { out[i].rect = out[i].rect.union(r) } else { out.append(Spot(at: at, part: out.count { $0.at == at }, person: who[at], rect: r)) }
            } }
        }
        return out
    }

    private var written: Text {
        var out = Text(verbatim: ""), n = 0
        for p in words.parts {
            var t = Text(verbatim: p.text)
            if p.slanted { t = t.italic() }
            if p.bold { t = t.fontWeight(.semibold).foregroundStyle(Theme.ink) }
            if p.person != nil {
                t = t.fontWeight(.medium).foregroundStyle(Theme.ink).underline(true, color: Theme.ink.opacity(0.35)).customAttribute(NameMark(at: n))
                n += 1
            }
            out = Text("\(out)\(t)")
        }
        return out
    }

    private func open(_ id: Int) {
        guard let p = people.first(where: { $0.id == id }) else { return }
        pointer.close()
        model.open(.person(PersonRef(number: p.id, name: p.name, photo: p.photo)), from: nil)
    }
}

/// Who that is: their picture and trade, where they are from, three of their titles and what they
/// won (person-hover-card.tsx).
struct PersonPeek: View {
    let session: BrowseSession
    let person: CriticFacts.Person
    @State private var page: PersonPage?
    @State private var prizes: [PersonAward] = []

    static let width: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                PersonPicture(name: person.name, photo: person.photo, width: 68, height: 68).clipShape(.rect(cornerRadius: Theme.cardRadius))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: page?.name ?? person.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(page?.trade.map { tr($0) } ?? " ").font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    Text(verbatim: life).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                }
            }
            if let page {
                VStack(alignment: .leading, spacing: 10) {
                    if let bio = page.shortBio { Text(verbatim: bio).font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(Theme.inkMuted).lineLimit(3) }
                    let known = page.bestKnown
                    if !known.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(tr("Known For")).foregroundStyle(Theme.inkSubtle).fixedSize()
                            Text(verbatim: known.joined(separator: " · ")).foregroundStyle(Theme.ink.opacity(0.85)).lineLimit(1)
                        }
                        .font(Typeface.small)
                    }
                    if !prizes.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(prizes.prefix(4)) { a in
                                HStack(spacing: 4) {
                                    LaurelMark(award: a.award, size: 28)
                                    Text(verbatim: counted(a.wins > 0 ? a.wins : a.nominations)).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(Words.current.text(a.award.label)) \(a.wins > 0 ? a.wins : a.nominations)")
                            }
                        }
                    }
                }
                .padding(.top, 12)
                .transition(.opacity)
            }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.elevated, in: .rect(cornerRadius: Theme.panelRadius))
        .compositingGroup()
        .shadow(color: .black.opacity(0.55), radius: 26, y: 14)
        .task {
            async let won = session.extras.history.of(person: person.name)
            guard let p = try? await session.people.person(person.id) else { return }
            let w = await won
            withAnimation(Motion.quick) { (page, prizes) = (p, w) }
        }
    }

    /// "Born 1970 · Germany", or the years they lived.
    private var life: String {
        guard let page else { return " " }
        let born = page.born.map { String($0.prefix(4)) }, place = page.place?.components(separatedBy: ",").last?.trimmingCharacters(in: .whitespaces)
        if let born, let died = page.died { return "\(born) – \(died.prefix(4))" }
        return [born.map { tr("Born {year}", ["year": $0]) }, place].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
