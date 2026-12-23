import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// Looking for a subtitle by a title's name (subtitle-menu/search-section.tsx). Kept with the player, so the
/// panel shows it as it was left.
@MainActor
@Observable
final class SubtitleSearch {
    struct Target: Equatable {
        var title: TitleRef
        var season, episode: Int?
        var isShow: Bool { !title.isMovie }
    }

    var query = ""
    private(set) var target: Target?
    /// Another title than the one on screen, or another of its episodes.
    var isOther: Bool { target != playing }
    private(set) var suggestions: [TitleRef] = []
    private(set) var suggesting = false
    private(set) var found: [RankedSubtitle]?
    private(set) var asked = 0
    private(set) var left = 0
    private(set) var busy = false
    var hidesHI = false
    var forcedOnly = false
    var bySource = false
    var filtersShown = true
    /// The languages folded open; nil until the viewer touched one.
    var unfolded: Set<String>?
    var detailed: String?
    var place = ScrollPosition()

    @ObservationIgnored private var playing: Target?
    @ObservationIgnored private weak var finder: SubtitleFinder?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var typing: Task<Void, Never>?

    init(_ finder: SubtitleFinder) { self.finder = finder }

    var filters: Int { [hidesHI, forcedOnly, bySource].count { $0 } }

    /// Another film: nothing of the last one's search stays.
    func reset() {
        work?.cancel(); typing?.cancel()
        query = ""; target = nil; playing = nil; found = nil; suggestions = []; suggesting = false; busy = false; left = 0; asked = 0
        hidesHI = false; forcedOnly = false; bySource = false; filtersShown = true; unfolded = nil; detailed = nil
        place = ScrollPosition()
    }

    /// Opened: with what the player already found for its film, as long as nothing else was looked for.
    func open(_ film: SyncFilm?) {
        guard target == nil, let film, let finder else { return }
        let n = film.counted, t = Target(title: film.title, season: film.title.isMovie ? nil : n.season ?? film.season, episode: film.title.isMovie ? nil : n.episode ?? film.episode)
        playing = t; target = t
        query = named(t)
        if finder.searched { found = finder.found } else { run() }
    }

    private func named(_ t: Target) -> String {
        guard let s = t.season, let e = t.episode else { return t.title.name }
        return t.title.name + String(format: " S%02dE%02d", s, e)
    }

    // MARK: Which title

    func typed() {
        typing?.cancel()
        let q = TitleQuery(query)
        guard q.canSearch, let finder else { suggestions = []; suggesting = false; return }
        suggesting = true
        typing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let all = await finder.titles(q)
            guard let self, !Task.isCancelled else { return }
            self.suggestions = all
            self.suggesting = false
        }
    }

    func dropSuggestions() { typing?.cancel(); suggestions = []; suggesting = false }

    func pick(_ t: TitleRef) {
        let q = TitleQuery(query)
        aim(Target(title: t, season: t.isMovie ? nil : q.season ?? target?.season ?? 1, episode: t.isMovie ? nil : q.episode ?? target?.episode ?? 1))
    }

    /// Return, or the button: the title that fits best what was typed.
    func enter() {
        let q = TitleQuery(query)
        dropSuggestions()
        if let p = target, query == named(p) || !q.canSearch { return run() }
        work?.cancel()
        busy = true; found = nil
        work = Task { [weak self] in
            guard let finder = self?.finder else { return }
            let best = await finder.titles(q).first
            guard let self, !Task.isCancelled else { return }
            // Nobody knows it: looked for by the bare name.
            let t = best ?? TitleRef(id: "", type: q.season == nil ? "movie" : "series", name: q.title, releaseInfo: q.year)
            self.aim(Target(title: t, season: t.isMovie ? nil : q.season ?? 1, episode: t.isMovie ? nil : q.episode ?? 1))
        }
    }

    func back() { if let playing { aim(playing) } }

    func step(season: Int = 0, episode: Int = 0) {
        guard var t = target else { return }
        t.season = max(1, (t.season ?? 1) + season)
        t.episode = max(1, (t.episode ?? 1) + episode)
        aim(t)
    }

    private func aim(_ t: Target) {
        dropSuggestions()
        target = t
        query = named(t)
        unfolded = nil; detailed = nil
        run()
    }

    // MARK: Looking

    private func run() {
        guard let target, let finder else { return }
        work?.cancel()
        busy = true; found = nil; asked = 0; left = 0
        let own = target == playing
        work = Task { [weak self] in
            // Pressed a few times over, an episode's number is asked for once.
            if !own { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            for await step in finder.look(target.title, season: target.season, episode: target.episode, own: own) {
                guard let self, !Task.isCancelled else { return }
                if let all = step.found { self.found = all }
                self.left = step.left
                self.asked = max(self.asked, step.left)
            }
            guard let self, !Task.isCancelled else { return }
            if self.found == nil { self.found = [] }
            self.left = 0; self.busy = false
        }
    }

    // MARK: What is shown

    struct Group: Identifiable { var id: String; var items: [RankedSubtitle] }

    /// By language: those wanted first, then what an add-on would translate, then the rest.
    func groups(_ langs: [String]) -> [Group] {
        var order: [String] = [], by: [String: [RankedSubtitle]] = [:]
        for r in shown {
            let k = SubLang.isOffer(r.subtitle.lang) ? r.subtitle.lang : langKey(r.subtitle.lang)
            if by[k] == nil { order.append(k) }
            by[k, default: []].append(r)
        }
        func tier(_ l: String) -> Int { SubLang.isOffer(l) ? 1 : SubLang.score(l, langs) >= 0 && !langs.isEmpty ? 0 : 2 }
        return order.enumerated().sorted { tier($0.element) != tier($1.element) ? tier($0.element) < tier($1.element) : $0.offset < $1.offset }.map { _, l in
            let items = by[l]!
            return Group(id: l, items: bySource ? items.enumerated().sorted { $0.element.subtitle.source.rawValue != $1.element.subtitle.source.rawValue ? $0.element.subtitle.source.rawValue < $1.element.subtitle.source.rawValue : $0.offset < $1.offset }.map(\.element) : items)
        }
    }

    var shown: [RankedSubtitle] {
        (found ?? []).filter { r in !(hidesHI && r.subtitle.hearingImpaired == true) && !(forcedOnly && r.subtitle.forced != true) }
    }

    /// Out for less than two weeks: there may be none yet.
    var tooNew: Bool {
        guard let day = target?.title.released.flatMap({ parseDate($0) }) else { return false }
        return Date.now.timeIntervalSince(day) < 14 * 86400
    }

    private func parseDate(_ s: String) -> Date? {
        (try? Date(s, strategy: .iso8601)) ?? (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(String(s.prefix(10)), strategy: .iso8601.year().month().day()))
    }
}

struct SubtitleSearchView: View {
    let model: PlayerModel
    let finder: SubtitleFinder
    @Bindable var search: SubtitleSearch
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SearchField(text: $search.query, prompt: tr("Search any show or movie"), enter: { search.enter(); typing = false }).focused($typing)
                if search.isOther { IconChip(icon: "arrow.uturn.backward", label: tr("Back to what's playing")) { search.back() }.transition(.opacity.combined(with: .scale(scale: 0.7))) }
                Chip(title: tr("Search")) { search.enter(); typing = false }.disabled(search.query.trimmingCharacters(in: .whitespaces).count < 2)
                IconChip(icon: "line.3.horizontal.decrease", label: search.filtersShown ? tr("Hide filters") : tr("Show filters"), on: search.filters > 0) { search.filtersShown.toggle() }
            }
            .padding(.horizontal, 12)
            if typing, search.suggesting || !search.suggestions.isEmpty { suggestions.transition(.opacity) } else {
                if search.filtersShown { filters.transition(.opacity.combined(with: .move(edge: .top))) }
                progress
                results
            }
        }
        .frame(height: 330, alignment: .top)
        .clipped()
        .animation(Motion.quick, value: search.filtersShown)
        .animation(Motion.quick, value: search.isOther)
        .animation(Motion.quick, value: typing)
        .animation(Motion.quick, value: search.suggestions)
        .animation(Motion.quick, value: search.unfolded)
        .animation(Motion.quick, value: search.detailed)
        .animation(Motion.quick, value: search.left)
        .onAppear { search.open(finder.playing) }
        .onChange(of: search.query) { if typing { search.typed() } }
    }

    // MARK: Titles

    private var suggestions: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 2) {
                if search.suggestions.isEmpty { working(tr("Searching titles…")) }
                ForEach(search.suggestions) { t in
                    Button { search.pick(t); typing = false } label: {
                        HStack(spacing: 10) {
                            RemoteImage(t.poster, width: 32, height: 48).frame(width: 32, height: 48).background(.white.opacity(0.08)).clipShape(.rect(cornerRadius: 4))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text([t.isMovie ? tr("Movie") : tr("Series"), t.releaseInfo].compactMap { $0 }.joined(separator: " · ")).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                    }
                    .buttonStyle(LitRow())
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
    }

    // MARK: Filters

    private var filters: some View {
        HStack(spacing: 6) {
            if let t = search.target, t.isShow {
                NumberStep(label: tr("Season"), value: t.season ?? 1) { search.step(season: $0) }
                NumberStep(label: tr("Ep"), value: t.episode ?? 1) { search.step(episode: $0) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { chips; Spacer(minLength: 4); count }
                HStack(spacing: 6) { chips; Spacer(minLength: 0) }
                ScrollView(.horizontal) { HStack(spacing: 6) { chips } }.scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var chips: some View {
        Chip(title: tr("Hide HI/SDH"), on: search.hidesHI) { search.hidesHI.toggle() }
        Chip(title: tr("Forced only"), on: search.forcedOnly) { search.forcedOnly.toggle() }
        Chip(title: tr("Sort by source"), on: search.bySource) { search.bySource.toggle() }
    }

    @ViewBuilder private var count: some View {
        if let all = search.found, !all.isEmpty {
            Text(tr("{shown} of {total}", ["shown": search.shown.count, "total": all.count])).font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5)).fixedSize()
        }
    }

    // MARK: What was found

    @ViewBuilder private var progress: some View {
        if search.busy, search.found?.isEmpty != false {
            working(tr("Searching {count} sources…", ["count": max(1, search.asked)]))
        } else if search.left > 0 {
            working(tr("Still searching {count} more…", ["count": search.left]))
        } else if !search.busy, search.found?.isEmpty == true {
            PanelNote(text: search.tooNew ? tr("Too new. Subtitles haven't been published yet.") : tr("No subtitles found. Try another title above, or adjust the season and episode."))
        } else if !search.busy, search.shown.isEmpty, search.found != nil {
            PanelNote(text: tr("No tracks match these filters. Try toggling HI/SDH or Forced."))
        }
    }

    private func working(_ text: String) -> some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).font(Typeface.small).foregroundStyle(.white.opacity(0.6)) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 2)
    }

    private var results: some View {
        let groups = search.groups(finder.langs), open = search.unfolded ?? Set(groups.first.map { [$0.id] } ?? [])
        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(groups) { g in
                    Button {
                        var now = open
                        if now.remove(g.id) == nil { now.insert(g.id) }
                        search.unfolded = now
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open.contains(g.id) ? 90 : 0)).foregroundStyle(.white.opacity(0.55))
                            Text(SubLang.isOffer(g.id) ? g.id : spokenLanguage(g.id)).font(.system(size: 12, weight: .semibold))
                            Text("\(g.items.count)").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).frame(height: 32)
                    }
                    .buttonStyle(LitRow())
                    if open.contains(g.id) { ForEach(g.items) { FoundRow(model: model, finder: finder, search: search, r: $0) } }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
        .scrollPosition($search.place)
    }
}

/// − 3 +
private struct NumberStep: View {
    let label: String
    let value: Int
    let by: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).padding(.leading, 9).padding(.trailing, 2)
            button("minus", "\(label) -1", -1).disabled(value <= 1)
            Text("\(value)").font(.system(size: 12, weight: .semibold).monospacedDigit()).frame(minWidth: 18).contentTransition(.numericText()).animation(Motion.quick, value: value)
            button("plus", "\(label) +1", 1)
        }
        .frame(height: 27)
        .background(Capsule().fill(.white.opacity(0.11)))
        .fixedSize()
    }

    private func button(_ icon: String, _ label: String, _ d: Int) -> some View {
        Button { by(d) } label: { Image(systemName: icon).font(.system(size: 10, weight: .bold)).frame(width: 24, height: 27).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.8)).accessibilityLabel(label)
    }
}

/// Light under the pointer.
struct LitRow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Lit(label: configuration.label, pressed: configuration.isPressed) }
    private struct Lit<L: View>: View {
        let label: L
        let pressed: Bool
        @State private var over = false
        var body: some View {
            label.contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(pressed ? 0.18 : over ? 0.11 : 0)))
                .onHover { over = $0 }
                .animation(.easeOut(duration: 0.14), value: over)
        }
    }
}

private struct FoundRow: View {
    let model: PlayerModel
    let finder: SubtitleFinder
    let search: SubtitleSearch
    let r: RankedSubtitle

    var body: some View {
        let s = r.subtitle, track = finder.files[s.url].flatMap { f in model.state.subtitleTracks.first { $0.externalFilename == f } }
        let added = track != nil, open = search.detailed == s.url
        let working = finder.fetching == s.url || finder.translating.contains(s.url)
        VStack(alignment: .leading, spacing: 0) {
            PanelRow(title: s.releaseName ?? spokenLanguage(SubLang.offered(s.lang) ?? s.lang), detail: detail(s, added: added), chosen: track?.selected == true) { model.use(s) } trailing: {
                HStack(spacing: 5) {
                    if working { ProgressView().controlSize(.mini) }
                    ForEach(SubtitleFlags.short(s), id: \.self) { SubtitleTag(text: $0) }
                    if let p = r.percent, p > 0 { Text("\(p)%").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(p >= 75 ? 0.9 : 0.5)) }
                    // An add-on may have a better translation by now.
                    if added, s.source == .addon { icon("arrow.clockwise", tr("Refresh subtitle")) { model.refresh(s) }.disabled(working) }
                    icon("info.circle", tr("Subtitle details"), on: open) { search.detailed = open ? nil : s.url }
                    if !SubLang.isOffer(s.lang) { icon("arrow.down.to.line", tr("Download this subtitle")) { model.save(s) } }
                }
            }
            if open { SubtitleFacts(r: r, film: finder.tags(for: search.target)).transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .clipped()
    }

    private func detail(_ s: OnlineSubtitle, added: Bool) -> String {
        if finder.translating.contains(s.url) { return tr("Translating… we'll add it when it's ready") }
        if let why = finder.refused[s.url] { return why == .limited ? tr("Limit reached") : tr("Couldn't add, try again") }
        let dl = s.downloads.flatMap { $0 > 0 ? tr("{count} dl", ["count": Int($0).formatted(.number.notation(.compactName))]) : nil }
        let state = added ? (s.source == .addon ? tr("Added · refresh for updates") : tr("Added")) : nil
        return [state, s.from, s.format?.uppercased(), dl].compactMap { $0 }.joined(separator: " · ")
    }

    private func icon(_ name: String, _ label: String, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: name).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(on ? 1 : 0.6)).help(label).accessibilityLabel(label)
    }
}

struct SubtitleTag: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 1.5).fixedSize()
            .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.12))).foregroundStyle(.white.opacity(0.75))
    }
}

enum SubtitleFlags {
    static func short(_ s: OnlineSubtitle) -> [String] {
        [s.forced == true || s.foreignOnly == true ? tr("Forced") : nil, s.hearingImpaired == true ? "HI" : nil, s.machineTranslated == true ? "MT" : nil].compactMap { $0 }
    }
    static func full(_ s: OnlineSubtitle) -> [String] {
        [s.hearingImpaired == true ? tr("Hearing impaired") : nil, s.forced == true ? tr("Forced") : nil, s.foreignOnly == true ? tr("Foreign-only") : nil,
         s.machineTranslated == true ? tr("Machine-translated") : nil].compactMap { $0 }
    }
}

/// All that is known of one (the released app's "Subtitle details").
private struct SubtitleFacts: View {
    let r: RankedSubtitle
    let film: ReleaseTags

    var body: some View {
        let s = r.subtitle
        VStack(alignment: .leading, spacing: 5) {
            ForEach(rows, id: \.0) { row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.0).foregroundStyle(.white.opacity(0.5)).frame(width: 104, alignment: .leading)
                    Text(row.1).foregroundStyle(.white.opacity(0.9)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            let flags = SubtitleFlags.full(s)
            if !flags.isEmpty { HStack(spacing: 5) { ForEach(flags, id: \.self) { SubtitleTag(text: $0) } }.padding(.top, 2) }
        }
        .font(Typeface.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 34).padding(.top, 4).padding(.bottom, 10)
    }

    private var rows: [(String, String)] {
        let s = r.subtitle, none = tr("Not provided"), tags = ReleaseTags(s.release ?? s.releaseName)
        let quality = [tags.resolution, tags.source?.rawValue.uppercased()].compactMap { $0 }.joined(separator: " · ")
        var out = [(tr("Language"), spokenLanguage(SubLang.offered(s.lang) ?? s.lang)), (tr("Provider"), s.from), (tr("Format"), s.format?.uppercased() ?? none),
                   (tr("Frame rate"), s.fps.map { $0.formatted(.number.precision(.fractionLength(0...3))) + " FPS" } ?? none), (tr("Quality"), quality.isEmpty ? none : quality), (tr("Author"), s.author ?? none)]
        if let d = s.downloads { out.append((tr("Downloads"), Int(d).formatted())) }
        if let p = r.percent, p > 0 { out.append((tr("Match estimate"), "\(p)%")) }
        if let name = s.releaseName { out.append((tr("Release"), name)) }
        return out
    }
}
