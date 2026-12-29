import HarborKit
import SwiftUI

/// What the custom calendar is made of (calendar/config): a panel beside the month, or over it in a narrow window.
struct CalendarFilters: View {
    let model: AppModel
    let session: BrowseSession
    /// How many releases the month has with these.
    let results: Int
    let active: Bool
    /// Escape: back to the month, or away with the panel.
    let leave: () -> Void
    let close: () -> Void
    static let width: CGFloat = 336

    @State private var nav = CardNav()
    @State private var open: Set<CalendarChoices.Group> = [.genres]
    @State private var query = ""
    @State private var found: [PersonHit] = []
    @State private var looking = false
    @FocusState private var focused: Bool
    @FocusState private var typing: Bool

    private var choices: CalendarChoices { CalendarChoices(settings: model.settings) }
    private var trakt: Bool { model.center.connections[.trakt]?.connected == true }

    private func change(_ how: (inout CalendarChoices) -> Void) {
        var c = choices
        how(&c)
        withAnimation(Motion.quick) { model.change("customCalendar", .object(c.json)) }
    }

    var body: some View {
        let c = choices
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(tr("Filters")).font(Typeface.heading).foregroundStyle(Theme.ink)
                Text(results == 0 ? tr("Nothing yet") : "\(results) " + (results == 1 ? tr("result") : tr("results"))).font(Typeface.small).foregroundStyle(Theme.inkMuted).monospacedDigit().contentTransition(.numericText())
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30).background(Theme.fill, in: .circle).contentShape(Circle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.ink).help(tr("Collapse filters")).accessibilityLabel(tr("Collapse filters"))
            }
            // Under the window's search field.
            .padding(.horizontal, 20).padding(.top, 58).padding(.bottom, 14)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            label(tr("Show"))
                            FlowLine(spacing: 8) { ForEach(CalendarChoices.Kind.allCases, id: \.self) { k in chip("kinds", k.rawValue, Self.name(k), on: c.shows(k)) { change { $0.toggle(k) } } } }.id("kinds")
                        }
                        ForEach(CalendarChoices.Group.allCases, id: \.self) { g in group(g, c) }
                        VStack(alignment: .leading, spacing: 10) {
                            label(tr("Trakt sources"))
                            source(.anticipated, tr("Trakt anticipated"), tr("Most-anticipated upcoming releases on Trakt"), c, can: true)
                            source(.watchlist, tr("My Trakt watchlist"), trakt ? tr("Upcoming items from your watchlist") : tr("Connect Trakt in settings first"), c, can: trakt)
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 6).padding(.bottom, 14)
                    .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
                }
                .quiets(nav)
            }
            HStack {
                Text(c.active > 0 ? "\(c.active) \(tr("active"))" : tr("No filters")).font(Typeface.small).foregroundStyle(Theme.inkMuted).monospacedDigit().contentTransition(.numericText())
                Spacer(minLength: 0)
                Button(tr("Clear all")) { change { $0.clear() } }.buttonStyle(PillButton(lit: nav.lit(CardID(row: "end", item: "clear")).on)).disabled(c.active == 0).opacity(c.active == 0 ? 0.45 : 1)
                let _ = nav.pressing(CardID(row: "end", item: "clear")) { change { $0.clear() } }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: Self.width).frame(maxHeight: .infinity)
        .background(Theme.surface)
        .cardKeys(nav, focused: $focused, when: active && !typing, model: model, escape: leave)
        .onAppear { nav.lines = lines; focused = active }
        .onChange(of: active) { _, on in if on { focused = true } }
        .task(id: query) { await look() }
    }

    private func lines() -> [CardNav.Line] {
        let c = choices
        return [.init(row: "kinds", items: CalendarChoices.Kind.allCases.map(\.rawValue))]
            + CalendarChoices.Group.allCases.flatMap { g -> [CardNav.Line] in
                let items: [String] = switch g {
                case .genres: CalendarChoices.genres.map(\.id)
                case .services: CalendarChoices.services.map(\.id)
                case .countries: CalendarChoices.countries.map(\.id)
                case .people: found.map { "find:\($0.id)" } + c.people.map(\.id)
                }
                return [.init(row: "head.\(g.rawValue)", items: [g.rawValue])] + (open.contains(g) ? [.init(row: g.rawValue, items: items)] : [])
            }
            + [.init(row: "trakt", items: CalendarChoices.Trakt.allCases.filter { $0 == .anticipated || trakt }.map(\.rawValue), columns: 1)] + (c.active > 0 ? [.init(row: "end", items: ["clear"])] : [])
    }

    private static func name(_ k: CalendarChoices.Kind) -> String {
        switch k {
        case .movie: tr("Movies")
        case .tv: tr("Series")
        case .anime: tr("Anime")
        }
    }

    private static func name(_ g: CalendarChoices.Group) -> String {
        switch g {
        case .genres: tr("Genres")
        case .services: tr("Where to watch")
        case .countries: tr("Origin country")
        case .people: tr("Track people")
        }
    }

    private func label(_ s: String) -> some View { Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }

    // MARK: A group that folds

    @ViewBuilder private func group(_ g: CalendarChoices.Group, _ c: CalendarChoices) -> some View {
        let unfolded = open.contains(g), id = CardID(row: "head.\(g.rawValue)", item: g.rawValue), lit = nav.lit(id).on
        let fold = { withAnimation(Motion.open) { if unfolded { open.remove(g) } else { open.insert(g) } } }
        let _ = nav.pressing(id, fold)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button(action: fold) {
                    HStack(spacing: 8) {
                        Text(Self.name(g)).font(.system(size: 14, weight: .semibold)).foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.88)).fixedSize()
                        if !unfolded, c.count(g) > 0 {
                            Text(c.names(g).map { Words.current.text($0) }.joined(separator: ", ")).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1).transition(.opacity)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if c.count(g) > 0 {
                    Button(tr("Clear")) { change { $0.clear(g) } }.buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkMuted).transition(.opacity)
                }
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(lit ? Theme.ink : Theme.inkSubtle).rotationEffect(.degrees(unfolded ? 180 : 0)).accessibilityHidden(true)
            }
            .frame(height: 26)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(lit ? Theme.fillWell : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .padding(.horizontal, -10)
            .onHover { nav.hover(id, $0) }
            .id(id.row)
            if unfolded { content(g, c).id(g.rawValue).transition(.opacity) }
        }
    }

    @ViewBuilder private func content(_ g: CalendarChoices.Group, _ c: CalendarChoices) -> some View {
        switch g {
        case .genres:
            FlowLine(spacing: 8) {
                ForEach(CalendarChoices.genres) { one in
                    chip(g.rawValue, one.id, one.kind == .tv ? tr("{name} (TV)", ["name": GenreNames.shown(one.name)]) : GenreNames.shown(one.name), on: c.has(one)) { change { $0.toggle(one) } }
                }
            }
        case .services: FlowLine(spacing: 8) { ForEach(CalendarChoices.services) { one in chip(g.rawValue, one.id, one.name, on: c.has(service: one.number)) { change { $0.toggle(service: one) } } } }
        case .countries: FlowLine(spacing: 8) { ForEach(CalendarChoices.countries) { one in chip(g.rawValue, one.id, Words.current.text(one.name), on: c.has(country: one.id)) { change { $0.toggle(country: one.id) } } } }
        case .people: people(c)
        }
    }

    private func chip(_ row: String, _ item: String, _ name: String, on: Bool, press: @escaping () -> Void) -> some View {
        let id = CardID(row: row, item: item)
        let _ = nav.pressing(id, press)
        return Button(name, action: press).buttonStyle(PillButton(on: on, lit: nav.lit(id).on)).accessibilityAddTraits(on ? .isSelected : [])
            .overlay { if on, nav.lit(id).on { Capsule().fill(Color.black.opacity(0.14)).allowsHitTesting(false) } }
            .onHover { nav.hover(id, $0) }.id(id.key)
    }

    private func source(_ t: CalendarChoices.Trakt, _ title: String, _ words: String, _ c: CalendarChoices, can: Bool) -> some View {
        let id = CardID(row: "trakt", item: t.rawValue), press = { if can { change { $0.toggle(t) } } else if model.canOpenSettings { model.openSettings(page: "trackers") } }
        let _ = nav.pressing(id, press)
        return Button(action: press) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(words).font(Typeface.small).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if can { Toggle("", isOn: .constant(c.has(t))).labelsHidden().toggleStyle(InkToggleStyle()).fixedSize().allowsHitTesting(false) } else { Text(tr("Connect")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.ink) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(nav.lit(id).on ? Theme.fillWell : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, -10)
        .onHover { nav.hover(id, $0) }.id(id.key)
    }

    // MARK: People

    private func people(_ c: CalendarChoices) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PageSearchField(prompt: session.hasKey ? tr("Search actors, directors…") : tr("Add a TMDB key in settings first"), text: $query, focus: $typing)
                .disabled(!session.hasKey)
                .onKeyPress(.escape) { if query.isEmpty { typing = false; focused = true } else { query = "" }; return .handled }
                .onKeyPress(.downArrow) { typing = false; focused = true; if let p = found.first { nav.set(CardID(row: "trackedPeople", item: "find:\(p.id)")) }; return .handled }
            ForEach(found) { p in
                let known = c.people.contains { $0.number == p.id }
                person("find:\(p.id)", p.name, p.knownFor, p.photo, symbol: known ? "checkmark" : "plus", help: known ? tr("added") : tr("Add")) {
                    guard !known else { return }
                    change { $0.follow(p) }
                    query = ""; typing = false; focused = true
                }
            }
            if !found.isEmpty, !c.people.isEmpty { Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.vertical, 2) }
            ForEach(c.people) { p in
                person(p.id, p.name, nil, p.photo.map { $0.hasPrefix("/") ? "https://image.tmdb.org/t/p/w185\($0)" : $0 }, symbol: "xmark", help: tr("Remove {name}", ["name": p.name])) { change { $0.unfollow(p.number) } }
            }
            if session.hasKey, !query.trimmingCharacters(in: .whitespaces).isEmpty, !looking, found.isEmpty { Text(tr("No people found")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
        }
    }

    private func person(_ item: String, _ name: String, _ note: String?, _ photo: String?, symbol: String, help: String, press: @escaping () -> Void) -> some View {
        let id = CardID(row: "trackedPeople", item: item), lit = nav.lit(id).on
        let _ = nav.pressing(id, press)
        return Button(action: press) {
            HStack(spacing: 11) {
                CommentFace(name: name, picture: photo, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    if let note { Text(verbatim: note).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(lit ? Theme.ink : Theme.inkSubtle).contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(lit ? Theme.fillWell : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, -10).help(help).accessibilityHint(help)
        .onHover { nav.hover(id, $0) }.id(id.key).transition(.opacity)
    }

    private func look() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, session.hasKey else { looking = false; return withAnimation(Motion.quick) { found = [] } }
        looking = true
        guard (try? await Task.sleep(for: .milliseconds(220))) != nil else { return }
        let hits = await session.browsing.people(named: q)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick) { found = hits; looking = false }
    }
}
