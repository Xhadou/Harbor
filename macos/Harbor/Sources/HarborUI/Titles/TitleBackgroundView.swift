import AppKit
import HarborKit
import SwiftUI

/// "Based on": the book or play, whose, and from it everything else that was made of it (adaptation-row.tsx).
struct AdaptationFact: View {
    let model: AppModel
    let work: Adaptation
    let id: CardID
    let nav: CardNav

    private var facts: [String] { [work.authors.joined(separator: " & "), work.year.map(String.init) ?? ""].filter { !$0.isEmpty } }

    var body: some View {
        FactLink(text: work.title, notes: facts, id: id, nav: nav, opens: !work.versions.isEmpty) { close in
            FactPanel(title: work.title, note: (facts + [work.versions.count == 1 ? tr("One other screen version") : tr("{n} other screen versions", ["n": work.versions.count])]).joined(separator: " · "),
                      rows: work.versions.map { v in
                          .init(id: v.id, title: v.name, note: [v.year.map(String.init), v.isMovie ? nil : tr("Television")].compactMap(\.self).joined(separator: " · "), square: false,
                                picture: { [model] in await model.browse?.browsing.tmdb.poster(of: v) }) {
                              close()
                              model.nextFrame { model.open(TitleRef(id: v.id, type: v.isMovie ? "movie" : "series", name: v.name)) }
                          }
                      })
        }
    }
}

/// "Discussed on": the podcasts that talked about the film (criticism-row.tsx).
struct TalksFact: View {
    let title: String
    let talks: [PodcastTalk]
    let id: CardID
    let nav: CardNav

    var body: some View {
        FactLink(text: talks[0].show, notes: [tr("{n} min", ["n": talks[0].minutes])], id: id, nav: nav, opens: true) { close in
            FactPanel(title: title, note: talks.count == 1 ? tr("One episode · Apple Podcasts") : tr("{n} episodes · Apple Podcasts", ["n": talks.count]),
                      rows: talks.map { t in
                          .init(id: t.id, title: t.title, note: [t.show, tr("{n} min", ["n": t.minutes]), t.year.map(String.init)].compactMap(\.self).joined(separator: " · "), square: true,
                                picture: { t.artwork }) {
                              guard let u = t.page.flatMap(URL.init(string:)), u.scheme == "https" else { return }
                              close()
                              NSWorkspace.shared.open(u)
                          }
                      })
        }
    }
}

/// A fact whose first words open something, with quieter ones after them.
struct FactLink<Panel: View>: View {
    let text: String
    let notes: [String]
    let id: CardID
    let nav: CardNav
    let opens: Bool
    @ViewBuilder let panel: (@escaping () -> Void) -> Panel
    @State private var open = false

    var body: some View {
        FlowLine(spacing: 5) {
            if opens {
                let lit = nav.lit(id).on || open
                let show = { open = true }
                let _ = nav.pressing(id, show)
                HStack(spacing: 5) {
                    Button(action: show) { Text(verbatim: text).foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.86)).underline(lit, color: Theme.ink.opacity(0.5)).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .onHover { nav.hover(id, $0) }
                        .popover(isPresented: $open, arrowEdge: .bottom) { panel { open = false } }
                        .id(id.key)
                    if !notes.isEmpty { dot }
                }
            } else { HStack(spacing: 5) { Text(verbatim: text).foregroundStyle(Theme.ink.opacity(0.86)); if !notes.isEmpty { dot } } }
            ForEach(notes.indices, id: \.self) { i in HStack(spacing: 5) { Text(verbatim: notes[i]).foregroundStyle(Theme.inkMuted); if i < notes.count - 1 { dot } } }
        }
        .font(.system(size: 14.5))
    }

    private var dot: some View { Text(verbatim: "·").foregroundStyle(Theme.inkSubtle).accessibilityHidden(true) }
}

/// A list under a fact, walked with the arrow keys like the page it stands on.
private struct FactPanel: View {
    struct Row: Identifiable {
        var id: String
        var title: String
        var note: String
        /// An album's shape rather than a poster's.
        var square: Bool
        var picture: () async -> String?
        var open: () -> Void
    }
    let title: String
    let note: String
    let rows: [Row]
    @State private var at: String?
    /// Counts the arrow keys: the pointer doesn't scroll the list.
    @State private var walked = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                Text(verbatim: note).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(rows) { r in VStack(spacing: 0) { FactPanelRow(row: r, lit: at == r.id) { at = $0 ? r.id : nil }.id(r.id) } } }
                }
                .frame(maxHeight: 340).fixedSize(horizontal: false, vertical: rows.count < 6)
                .onChange(of: walked) { if let at { withAnimation(Motion.quick) { proxy.scrollTo(at) } } }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(12).padding(.top, 4).frame(width: 340)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.return) { rows.first { $0.id == at }?.open(); return .handled }
        .onAppear { focused = true }
        .preferredColorScheme(.dark)
    }

    private func step(_ by: Int) -> KeyPress.Result {
        let now = rows.firstIndex { $0.id == at }, to = min(rows.count - 1, max(0, (now ?? -by) + by))
        at = rows[to].id
        walked += 1
        return .handled
    }
}

private struct FactPanelRow: View {
    let row: FactPanel.Row
    let lit: Bool
    let over: (Bool) -> Void
    @State private var picture: String?

    var body: some View {
        Button(action: row.open) {
            HStack(spacing: 12) {
                ZStack {
                    Theme.raised
                    if let picture { RemoteImage(picture, width: 80, height: row.square ? 80 : 120).transition(.opacity) }
                }
                .frame(width: 40, height: row.square ? 40 : 60).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: row.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !row.note.isEmpty { Text(verbatim: row.note).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(8).background(lit ? Theme.fill : .clear, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover(perform: over).animation(Motion.quick, value: lit)
        .task { let p = await row.picture(); withAnimation(Motion.quick) { picture = p } }
    }
}

/// "Shot on", the cameras, lenses and film; the first of these lines says where they are from (production-rows.tsx).
struct MadeFact: View {
    let words: [String]
    let page: String?
    let id: CardID
    let nav: CardNav

    var body: some View {
        FlowLine(spacing: 5) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, w in
                HStack(spacing: 5) {
                    Text(Words.current.text(w)).foregroundStyle(Theme.ink.opacity(0.86))
                    if i < words.count - 1 || page != nil { Text(verbatim: "·").foregroundStyle(Theme.inkSubtle).accessibilityHidden(true) }
                }
            }
            if let u = page.flatMap(URL.init(string:)) {
                let lit = nav.lit(id).on, open = { _ = NSWorkspace.shared.open(u) }
                let _ = nav.pressing(id, open)
                Button(action: open) { HStack(spacing: 4) { Text(tr("ShotOnWhat")).underline(lit); Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold)) }.foregroundStyle(lit ? Theme.ink : Theme.inkSubtle).contentShape(Rectangle()) }
                    .buttonStyle(.plain).font(Typeface.small).onHover { nav.hover(id, $0) }.accessibilityAddTraits(.isLink).id(id.key)
            }
        }
        .font(.system(size: 14.5))
    }
}
