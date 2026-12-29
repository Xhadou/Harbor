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
