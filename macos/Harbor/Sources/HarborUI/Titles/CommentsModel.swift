import HarborKit
import SwiftUI

/// The comments under a title: Trakt's (trakt-comments.tsx), or AniList's threads for an anime (anilist-comments.tsx).
@MainActor @Observable
final class CommentsModel {
    let trakt: TraktComments
    var order = CommentOrder.likes { didSet { if order != oldValue { Task { await load() } } } }
    var mineOnly = false
    var folded = false
    var revealed = false
    /// Nil while they are on their way.
    private(set) var list: [TitleComment]?
    private(set) var failed = false
    private(set) var more = false
    private(set) var fetching = false
    private(set) var me: String?
    private(set) var stars: Int?
    private(set) var replies: [Int: [TitleComment]] = [:]
    private var page = 1
    private var turn = 0
    /// Trakt shows a new comment after a while: until then it stands first here.
    private static var written: [String: [TitleComment]] = [:]

    init(_ trakt: TraktComments) { self.trakt = trakt }

    var shown: [TitleComment] { (list ?? []).filter { !mineOnly || $0.mine } }

    /// What the arrow keys step through.
    func stops(veiled: Bool) -> [String] {
        folded ? ["head"] : veiled && !revealed ? ["head", "reveal"] : ["head"] + shown.map { "c\($0.id)" } + (more && !mineOnly ? ["more"] : [])
    }

    func load() async {
        turn += 1
        let now = turn
        me = await trakt.me
        withAnimation(Motion.quick) { list = nil; failed = false; more = false }
        let got = try? await trakt.list(order, page: 1)
        guard now == turn, !Task.isCancelled else { return }
        let own = me == nil ? [] : Self.written[trakt.link] ?? [], ids = Set(own.map(\.id))
        page = 1
        withAnimation(Motion.quick) { list = own + (got ?? []).filter { !ids.contains($0.id) }; failed = got == nil; more = (got?.count ?? 0) >= TraktComments.page }
        if me != nil, stars == nil, let s = try? await trakt.rating() { withAnimation(Motion.quick) { stars = s } }
    }

    func next() async {
        guard more, !fetching else { return }
        let now = turn
        withAnimation(Motion.quick) { fetching = true }
        let got = try? await trakt.list(order, page: page + 1)
        withAnimation(Motion.quick) { fetching = false }
        guard let got, now == turn else { return }
        page += 1
        let ids = Set((list ?? []).map(\.id))
        withAnimation(Motion.quick) { list = (list ?? []) + got.filter { !ids.contains($0.id) }; more = got.count >= TraktComments.page }
    }

    func write(_ words: String, spoiler: Bool) async throws {
        let c = try await trakt.write(words, spoiler: spoiler)
        Self.written[trakt.link, default: []].insert(c, at: 0)
        withAnimation(Motion.open) { list = [c] + (list ?? []) }
    }

    func remove(_ c: TitleComment) async throws {
        try await trakt.remove(c.id)
        Self.written[trakt.link]?.removeAll { $0.id == c.id }
        withAnimation(Motion.close) { list?.removeAll { $0.id == c.id } }
    }

    func answers(_ c: TitleComment) async {
        if replies[c.id] != nil { return withAnimation(Motion.close) { replies[c.id] = nil } }
        guard let got = try? await trakt.replies(to: c.id) else { return }
        withAnimation(Motion.open) { replies[c.id] = got }
    }

    func rate(_ n: Int?) async {
        let was = stars
        withAnimation(Motion.quick) { stars = n }
        do { try await trakt.rate(n) } catch { withAnimation(Motion.quick) { stars = was } }
    }
}

/// Which comments stand translated, and into what (review-translation.tsx).
@MainActor @Observable
final class CommentReader {
    private let work: ReviewTranslation
    private let model: AppModel
    var target: String { didSet { model.store.set(target, for: Self.key) } }
    private(set) var texts: [String: String] = [:]
    private(set) var shown: Set<String> = []
    private(set) var busy: Set<String> = []
    private(set) var missed: Set<String> = []
    private static let key = "harbor.reviews.translate-to.v1"

    init(_ model: AppModel) {
        self.model = model
        work = ReviewTranslation(http: model.outside)
        let saved = model.store.string(Self.key)
        target = Words.languages.contains { $0.code == saved } ? saved! : model.language
    }

    private func slot(_ t: String) -> String { "\(target)\u{0}\(t)" }
    func isShown(_ t: String) -> Bool { shown.contains(slot(t)) && texts[slot(t)] != nil }
    func isBusy(_ t: String) -> Bool { busy.contains(slot(t)) }
    func isMissed(_ t: String) -> Bool { missed.contains(slot(t)) && texts[slot(t)] == nil }
    func text(_ t: String) -> String? { isShown(t) ? texts[slot(t)] : nil }
    var allBusy: Bool { !busy.isEmpty }

    func toggle(_ t: String) {
        if isShown(t) { return withAnimation(Motion.quick) { _ = shown.remove(slot(t)) } }
        Task { await translate([t]) }
    }

    @discardableResult func translate(_ all: [String]) async -> Int {
        let to = target, wanted = all.filter { !$0.tidy.isEmpty && texts[slot($0)] == nil }
        func at(_ t: String) -> String { "\(to)\u{0}\(t)" }
        if !wanted.isEmpty {
            withAnimation(Motion.quick) { busy.formUnion(wanted.map(at)) }
            let got = await work.translate(wanted, to: to, model: await model.browse?.ai.translator())
            withAnimation(Motion.quick) {
                for (t, g) in zip(wanted, got) { busy.remove(at(t)); if let g { texts[at(t)] = g; missed.remove(at(t)) } else { missed.insert(at(t)) } }
            }
        }
        withAnimation(Motion.quick) { shown.formUnion(all.map(at)) }
        return all.filter { texts[at($0)] == nil }.count
    }
}

@MainActor @Observable
final class ThreadsModel {
    let talk: AniListThreads
    var folded = false
    var revealed = false
    var starting = false
    private(set) var connected: Bool?
    private(set) var threads: [CommentThread]?
    private(set) var more = false
    private(set) var fetching = false
    private(set) var failed = false
    private(set) var open: CommentThread?
    private(set) var comments: [TitleComment]?
    private(set) var missed = false
    private var page = 1

    init(_ talk: AniListThreads) { self.talk = talk }

    /// What the arrow keys step through.
    func stops(veiled: Bool) -> [String] {
        guard !folded, connected == true else { return ["head"] }
        if veiled, !revealed { return ["head", "reveal"] }
        if open != nil { return ["back"] + (comments ?? []).map { "c\($0.id)" } }
        return ["head"] + (threads ?? []).map { "t\($0.id)" } + (more ? ["more"] : [])
    }

    func load() async {
        let there = await talk.isConnected
        withAnimation(Motion.quick) { connected = there; if !there { threads = nil; open = nil } }
        guard there else { return }
        let got = try? await talk.list(page: 1)
        guard !Task.isCancelled else { return }
        page = 1
        withAnimation(Motion.quick) { threads = got?.threads ?? []; more = got?.more ?? false; failed = got == nil }
    }

    func next() async {
        guard more, !fetching else { return }
        withAnimation(Motion.quick) { fetching = true }
        let got = try? await talk.list(page: page + 1)
        withAnimation(Motion.quick) { fetching = false }
        guard let got else { return }
        page += 1
        let ids = Set((threads ?? []).map(\.id))
        withAnimation(Motion.quick) { threads = (threads ?? []) + got.threads.filter { !ids.contains($0.id) }; more = got.more }
    }

    func start(_ title: String, _ words: String) async throws {
        let t = try await talk.start(title, words)
        withAnimation(Motion.open) { threads = [t] + (threads ?? []); starting = false }
    }

    func enter(_ t: CommentThread) async {
        comments = nil; missed = false
        withAnimation(Motion.open) { open = t }
        let got = try? await talk.comments(in: t.id)
        guard open?.id == t.id else { return }
        withAnimation(Motion.quick) { comments = got ?? []; missed = got == nil }
    }

    func leave() { withAnimation(Motion.open) { open = nil } }

    func write(_ words: String) async throws {
        guard let t = open else { return }
        let c = try await talk.write(words, in: t.id)
        if open?.id == t.id { withAnimation(Motion.open) { comments = (comments ?? []) + [c] } }
    }

    func remove(_ c: TitleComment) async throws {
        try await talk.remove(c.id)
        withAnimation(Motion.close) { comments?.removeAll { $0.id == c.id } }
    }
}

@MainActor func ago(_ ms: Int) -> String {
    let mins = max(0, (nowMs() - ms) / 60_000), hours = mins / 60, days = hours / 24
    return mins < 1 ? tr("just now") : mins < 60 ? tr("{n}m ago", ["n": mins]) : hours < 24 ? tr("{n}h ago", ["n": hours]) : days < 30 ? tr("{n}d ago", ["n": days]) : tr("{n}mo ago", ["n": days / 30])
}

extension String {
    var tidy: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
