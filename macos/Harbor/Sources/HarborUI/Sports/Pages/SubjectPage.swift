import AppKit
import HarborKit
import SwiftUI

/// The page of a league, a team or a person: a mark and a name over a picture, what can be done, and parts below.
struct SubjectPage<Mark: View, Actions: View, Content: View>: View {
    let model: AppModel
    let active: Bool
    var kicker = ""
    let title: String
    var lines: [String] = []
    let group: String
    var league: String?
    var banner: String?
    @Binding var searching: Bool
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var keys = SpotKeys()
    @State private var width: CGFloat = 0
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 28) {
                    if width > 0 {
                        head
                        VStack(alignment: .leading, spacing: 32) { content(width - Theme.pageInset * 2) }.padding(.horizontal, Theme.pageInset)
                    }
                }
                .padding(.bottom, 72)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(Theme.canvas)
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .holdsKeys($focused, when: active && !searching, model: model)
        .spotKeys(keys, start: "main", back: model.back)
    }

    private var head: some View {
        let h: CGFloat = width < 720 ? 300 : 340
        return ZStack(alignment: .bottomLeading) {
            SportScene(group: group, league: league, width: width, height: h)
            if let banner { CardPicture(banner, width: width, height: h).id(banner).transition(.opacity) }
            LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .black.opacity(0.5), location: 0.4), .init(color: Theme.canvas, location: 1)], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: width < 720 ? 18 : 28) {
                mark()
                VStack(alignment: .leading, spacing: 8) {
                    if !kicker.isEmpty { Text(verbatim: kicker).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
                    Text(verbatim: title).font(.system(size: CGFloat(40).fitted, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.6)
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in Text(verbatim: l).font(Typeface.lead).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    Flow(spacing: 10) { actions() }.padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Theme.pageInset)
        }
        .frame(width: width, height: h)
        .clipped()
    }
}

/// The choice of parts under a head.
struct PartPicker<Part: Hashable>: View {
    let model: AppModel
    let parts: [(Part, String)]
    @Binding var part: Part

    var body: some View {
        if parts.count > 1 {
            ScrollView(.horizontal) { Segments(options: parts, picked: part) { p in withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { part = p } } }.scrollIndicators(.never)
        }
    }
}

/// People as small cards: a portrait, a name and a line.
struct PeopleGrid: View {
    struct Person: Identifiable { var id: String; var name: String, note: String; var image: String?; var symbol = "person.fill"; var round = true }
    let people: [Person]
    let press: (String) -> Void
    @State private var limit = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], spacing: 10) {
                ForEach(people.prefix(limit)) { p in
                    let go = { press(p.id) }
                    PersonCell(person: p, press: go)
                }
            }
            if people.count > limit {
                let more = { withAnimation(Motion.quick) { limit += 60 } }
                Button(tr("Show more"), action: more).buttonStyle(PillButton()).spot("more-people", radius: 19, press: more)
            }
        }
    }
}

private struct PersonCell: View {
    let person: PeopleGrid.Person
    let press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 12) {
                let face = SportsMark([person.image], size: 44) { Image(systemName: person.symbol).font(.system(size: 16)).foregroundStyle(Theme.inkSubtle) }
                if person.round { face.background(Theme.fill, in: .circle).clipShape(.circle) } else { face }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: person.name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                    if !person.note.isEmpty { Text(verbatim: person.note).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(10).background(over ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 12)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .spot("person:\(person.id)", radius: 16, press: press)
    }
}

/// Figures with what they count under them.
struct FigureGrid: View {
    let figures: [(String, String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 18, alignment: .topLeading)], alignment: .leading, spacing: 18) {
            ForEach(Array(figures.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: SportsLineups.stat(f.1, SportsWords.locale)).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: f.0).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .slab()
    }
}
