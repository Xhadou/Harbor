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

struct TraktSection: View {
    let model: AppModel
    @Bindable var talk: CommentsModel
    @State var reader: CommentReader
    let nav: CardNav
    let writing: (Bool) -> Void
    /// The profile's own picture there.
    @State private var face: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { heading; Spacer(minLength: 16); if !talk.folded { tools.fixedSize().transition(.opacity) } }
                VStack(alignment: .leading, spacing: 12) { heading; if !talk.folded { tools.transition(.opacity) } }
            }
            if !talk.folded {
                CommentVeil(on: model.flag("blurComments") && !talk.revealed, nav: nav, reveal: { talk.revealed = true }) { content }
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .task(id: model.center.connections[.trakt]) { await talk.load() }
        .task(id: TrackerFaces.key(model, .trakt)) { face = await TrackerFaces.find(model, .trakt) }
    }

    private var heading: some View { FoldHeading(title: tr("Trakt Comments"), folded: $talk.folded, nav: nav) }

    private var tools: some View {
        HStack(spacing: 8) {
            if talk.me != nil { Button(tr("My")) { withAnimation(Motion.quick) { talk.mineOnly.toggle() } }.buttonStyle(PillButton(on: talk.mineOnly)) }
            PillPicker(CommentOrder.allCases.map { ($0, Self.name($0)) }, value: $talk.order)
            Button(tr("Open on Trakt")) { if let u = URL(string: talk.trakt.link) { NSWorkspace.shared.open(u) } }.buttonStyle(PillButton())
        }
    }

    private static func name(_ o: CommentOrder) -> String { switch o { case .likes: tr("Likes"); case .newest: tr("Newest"); case .oldest: tr("Oldest") } }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let me = talk.me {
                HStack(spacing: 10) {
                    Text(tr("Rating")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    Stars(value: talk.stars ?? 0, pick: { n in Task { await talk.rate(n == talk.stars ? nil : n) } })
                    if talk.stars != nil {
                        Button(tr("Remove")) { Task { await talk.rate(nil) } }.buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkSubtle).transition(.opacity)
                    }
                }
                CommentForm(name: me, picture: face, spoilers: true, note: tr("Comments may take a moment to appear on Trakt"), writing: writing) { words, spoiler in try await talk.write(words, spoiler: spoiler) }
            } else {
                ConnectLine(title: tr("Connect Trakt"), text: tr("Connect your Trakt account to leave comments and reviews."), model: model)
            }
            if let list = talk.list {
                let shown = talk.shown, open = shown.filter { !$0.spoiler && !$0.text.hidesSome }.map(\.text.plain)
                if list.isEmpty { Quiet(talk.failed ? tr("Something went wrong. Try again.") : tr("No comments yet")) } else if shown.isEmpty { Quiet(tr("You haven't commented yet")) }
                if !open.isEmpty { TranslateBar(reader: reader, texts: open).frame(maxWidth: .infinity, alignment: .trailing) }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(shown) { c in
                        CommentCard(comment: c, model: model, reader: reader, replies: talk.replies[c.id], connected: talk.me != nil, nav: nav,
                                    like: { on in try await talk.trakt.like(c.id, on); return nil },
                                    answers: c.replies > 0 ? { await talk.answers(c) } : nil,
                                    remove: c.mine ? { try await talk.remove(c) } : nil)
                            .transition(.opacity)
                    }
                }
                if talk.more, !talk.mineOnly { MoreLine(title: tr("Load more comments"), busy: talk.fetching, nav: nav) { nav.set(shown.last.map { CardID(row: "comments", item: "c\($0.id)") }); Task { await talk.next() } } }
            } else { CommentGhosts().transition(.opacity) }
        }
    }
}

// MARK: AniList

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

struct AniListSection: View {
    let model: AppModel
    @Bindable var talk: ThreadsModel
    @State var reader: CommentReader
    let nav: CardNav
    let writing: (Bool) -> Void
    @State private var introShown = false
    @State private var face: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                if talk.open != nil {
                    Button(action: back) { Label(tr("Back to threads"), systemImage: "chevron.backward") }.buttonStyle(PillButton(lit: lit("back"))).stop("back", nav, press: back).transition(.opacity)
                }
                FoldHeading(title: tr("AniList Comments"), folded: $talk.folded, nav: nav)
                Spacer(minLength: 16)
                if talk.connected == true, talk.open == nil, !talk.starting, !talk.folded {
                    Button { withAnimation(Motion.open) { talk.starting = true } } label: { Label(tr("New thread"), systemImage: "plus") }.buttonStyle(PillButton()).transition(.opacity)
                }
            }
            if !talk.folded {
                CommentVeil(on: talk.connected == true && model.flag("anilistBlurComments") && !talk.revealed, nav: nav, reveal: { talk.revealed = true }) {
                    ZStack(alignment: .topLeading) {
                        if talk.connected == false {
                            ConnectLine(title: tr("Connect AniList"), text: tr("Connect your AniList account to see forum threads and comments."), model: model)
                        } else if let open = talk.open { thread(open).transition(.opacity.combined(with: .offset(x: 24))) } else { all.transition(.opacity.combined(with: .offset(x: -24))) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .task(id: TrackerFaces.key(model, .aniList)) { face = await TrackerFaces.find(model, .aniList) }
        .task(id: model.center.connections[.aniList]) { await talk.load() }
    }

    private func lit(_ item: String) -> Bool { nav.lit(CardID(row: "comments", item: item)).on }
    private func back() { nav.set(talk.open.map { CardID(row: "comments", item: "t\($0.id)") }); talk.leave() }

    private var all: some View {
        VStack(alignment: .leading, spacing: 12) {
            if talk.starting {
                ThreadForm(writing: writing, close: { withAnimation(Motion.close) { talk.starting = false } }) { title, words in try await talk.start(title, words) }
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
            if let threads = talk.threads {
                if threads.isEmpty { Quiet(talk.failed ? tr("Something went wrong. Try again.") : tr("No threads for this title yet.") + " " + tr("Be the first to start a discussion.")) }
                ForEach(threads) { t in
                    let enter = { introShown = false; nav.set(CardID(row: "comments", item: "back")); Task { await talk.enter(t) }; return () }
                    ThreadRow(thread: t, lit: lit("t\(t.id)"), open: enter).stop("t\(t.id)", nav, press: enter).transition(.opacity)
                }
                if talk.more { MoreLine(title: tr("Load more threads"), busy: talk.fetching, nav: nav) { nav.set(threads.last.map { CardID(row: "comments", item: "t\($0.id)") }); Task { await talk.next() } } }
            } else { CommentGhosts() }
        }
    }

    private func thread(_ t: CommentThread) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: t.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if let words = t.text { CommentWords(text: words, revealed: $introShown) }
                HStack(spacing: 8) {
                    CommentFace(name: t.name, picture: t.picture, size: 24)
                    Text(verbatim: t.name).foregroundStyle(Theme.inkMuted)
                    Text(verbatim: "· \(ago(t.at))").foregroundStyle(Theme.inkSubtle)
                    if let link = t.link.flatMap(URL.init(string:)), ["http", "https"].contains(link.scheme ?? "") {
                        Button(tr("Open on AniList")) { NSWorkspace.shared.open(link) }.buttonStyle(.plain).foregroundStyle(Theme.inkMuted).padding(.leading, 6)
                    }
                }
                .font(Typeface.small).lineLimit(1)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
            if t.locked { Label(tr("This thread is locked."), systemImage: "lock.fill").font(Typeface.body).foregroundStyle(Theme.inkMuted) } else {
                CommentForm(name: model.center.connections[.aniList]?.name ?? "?", picture: face, spoilers: false, note: nil, writing: writing) { words, _ in try await talk.write(words) }
            }
            if let comments = talk.comments {
                if comments.isEmpty { Quiet(talk.missed ? tr("Something went wrong. Try again.") : tr("No comments yet")) }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(comments) { c in
                        CommentCard(comment: c, model: model, reader: reader, replies: nil, connected: true, nav: nav,
                                    like: { _ in try await talk.talk.like(c.id) }, answers: nil,
                                    remove: c.mine ? { try await talk.remove(c) } : nil)
                            .transition(.opacity)
                    }
                }
            } else { CommentGhosts().transition(.opacity) }
        }
    }
}

private struct ThreadRow: View {
    let thread: CommentThread
    let lit: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                CommentFace(name: thread.name, picture: thread.picture, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if thread.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Theme.inkSubtle) }
                        if thread.locked { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Theme.inkSubtle) }
                        Text(verbatim: thread.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 12) {
                        Text(verbatim: thread.name)
                        Label(thread.replies.formatted(), systemImage: "bubble")
                        Label(thread.views.formatted(), systemImage: "eye")
                    }
                    .labelStyle(TightLabel()).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
            }
            .padding(14).background(lit ? Theme.elevated : Theme.surface, in: .rect(cornerRadius: Theme.cardRadius)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).animation(Motion.quick, value: lit)
    }
}

private struct ThreadForm: View {
    let writing: (Bool) -> Void
    let close: () -> Void
    let send: (String, String) async throws -> Void
    @State private var title = ""
    @State private var words = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WritingField(prompt: tr("Thread title"), text: $title, tall: false).focused($focus, equals: 0)
            WritingField(prompt: tr("Thread body (optional)"), text: $words, tall: true).focused($focus, equals: 1)
            if let problem { Text(verbatim: problem).font(Typeface.small).foregroundStyle(Theme.danger).transition(.opacity) }
            HStack(spacing: 8) {
                Button(tr("Create thread")) {
                    busy = true
                    Task {
                        do { try await send(title.tidy, words.tidy) } catch { withAnimation(Motion.quick) { problem = (error as? CommentFailure)?.said ?? tr("Failed to create thread") } }
                        busy = false
                    }
                }
                .buttonStyle(PillButton(on: true)).disabled(title.tidy.isEmpty || busy)
                Button(tr("Cancel"), action: close).buttonStyle(PillButton())
            }
        }
        .padding(16).background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .onAppear { focus = 0 }
        .onExitCommand(perform: close)
        .onChange(of: focus) { _, f in writing(f != nil) }
        .onDisappear { writing(false) }
    }
}

// MARK: Parts of both

extension View {
    /// A place in the section the arrow keys and the pointer come by. The box around it is what the page
    /// scrolls to: it doesn't find the root of what a list repeats.
    func stop(_ item: String, row: String = "comments", _ nav: CardNav, press: @escaping () -> Void) -> some View {
        let id = CardID(row: row, item: item)
        nav.pressing(id, press)
        return VStack(spacing: 0) { onHover { nav.hover(id, $0) }.id(id.key) }
    }
}

@MainActor func ago(_ ms: Int) -> String {
    let mins = max(0, (nowMs() - ms) / 60_000), hours = mins / 60, days = hours / 24
    return mins < 1 ? tr("just now") : mins < 60 ? tr("{n}m ago", ["n": mins]) : hours < 24 ? tr("{n}h ago", ["n": hours]) : days < 30 ? tr("{n}d ago", ["n": days]) : tr("{n}mo ago", ["n": days / 30])
}

struct Quiet: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Typeface.lead).foregroundStyle(Theme.inkMuted).transition(.opacity) }
}

private struct FoldHeading: View {
    let title: String
    @Binding var folded: Bool
    let nav: CardNav

    var body: some View {
        let lit = nav.lit(CardID(row: "comments", item: "head")).on
        let fold = { withAnimation(folded ? Motion.open : Motion.close) { folded.toggle() } }
        Button(action: fold) {
            HStack(spacing: 7) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.inkSubtle).rotationEffect(.degrees(folded ? -90 : 0)).opacity(lit || folded ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).animation(Motion.quick, value: lit)
        .help(folded ? tr("Show comments") : tr("Hide comments")).accessibilityLabel(title).accessibilityValue(folded ? tr("Show comments") : tr("Hide comments"))
        .accessibilityAddTraits(.isHeader)
        .stop("head", nav, press: fold)
    }
}

/// Settings: comments stay out of sight until asked for.
struct CommentVeil<Content: View>: View {
    let on: Bool
    var row = "comments"
    var button = tr("Reveal comments")
    var note = tr("Comments are hidden")
    /// Where the keyboard goes once they are shown.
    var after: String? = "head"
    let nav: CardNav
    let reveal: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        content
            .blur(radius: on ? 14 : 0).allowsHitTesting(!on).accessibilityHidden(on)
            .frame(maxHeight: on ? 320 : nil, alignment: .top).clipped(antialiased: false)
            .mask { if on { LinearGradient(colors: [.black, .black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom) } else { Rectangle().padding(-40) } }
            .overlay(alignment: .top) {
                if on {
                    let show = { nav.set(after.map { CardID(row: row, item: $0) }); withAnimation(Motion.open) { reveal() } }
                    VStack(spacing: 12) {
                        Button(button, action: show).buttonStyle(PillButton(on: true, large: true, lit: nav.lit(CardID(row: row, item: "reveal")).on)).stop("reveal", row: row, nav, press: show)
                        Text(note).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                    .padding(.top, 64).transition(.opacity)
                }
            }
    }
}

private struct ConnectLine: View {
    let title: String
    let text: String
    let model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(text).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if model.canOpenSettings { Button(title) { model.openSettings(page: "trackers") }.buttonStyle(PillButton()).fixedSize() }
        }
        .padding(16).background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
    }
}

struct MoreLine: View {
    let title: String
    var row = "comments"
    let busy: Bool
    let nav: CardNav
    let go: () -> Void

    var body: some View {
        Button(action: go) {
            HStack(spacing: 8) { if busy { ProgressView().controlSize(.small) }; Text(busy ? tr("Loading more") : title) }.frame(maxWidth: .infinity)
        }
        .buttonStyle(PillButton(large: true, lit: nav.lit(CardID(row: row, item: "more")).on)).disabled(busy).stop("more", row: row, nav, press: go)
    }
}

struct CommentGhosts: View {
    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(Theme.elevated).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 9) {
                        Capsule().fill(Theme.elevated).frame(width: 110, height: 10)
                        Capsule().fill(Theme.elevated).frame(height: 10)
                        Capsule().fill(Theme.elevated).frame(width: 260, height: 10)
                    }
                    .padding(.top, 5)
                }
                .padding(16).background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Someone's picture over the first letter of their name.
struct CommentFace: View {
    let name: String
    let picture: String?
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(Theme.raised)
            Text(name.prefix(1).uppercased()).font(.system(size: size * 0.4, weight: .semibold, design: .rounded)).foregroundStyle(Theme.inkMuted)
            if let picture { RemoteImage(picture, width: size, height: size).frame(width: size, height: size).clipShape(Circle()) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Five stars and their halves; `pick` makes them a control.
struct Stars: View {
    /// One to ten.
    let value: Int
    var size: CGFloat = 15
    var pick: ((Int) -> Void)?
    @State private var over = 0

    var body: some View {
        let lit = over > 0 ? over : value
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { n in
                Image(systemName: lit >= n * 2 ? "star.fill" : lit == n * 2 - 1 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size)).foregroundStyle(lit >= n * 2 - 1 ? Color(hex: 0xFACC15) : Theme.inkSubtle)
                    .frame(width: size * 1.25)
                    .overlay {
                        if let pick {
                            HStack(spacing: 0) {
                                ForEach([n * 2 - 1, n * 2], id: \.self) { h in Color.clear.contentShape(Rectangle()).onTapGesture { pick(h) }.onHover { if $0 { over = h } } }
                            }
                        }
                    }
            }
            if lit > 0 { Text(verbatim: (Double(lit) / 2).formatted(.number.precision(.fractionLength(0...1)))).font(Typeface.small.weight(.medium)).monospacedDigit().foregroundStyle(Theme.inkMuted).padding(.leading, 3) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onHover { if !$0 { over = 0 } }
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Rating")).accessibilityValue((Double(value) / 2).formatted())
        .accessibilityAdjustableAction { d in pick?(min(10, max(1, value + (d == .increment ? 1 : -1)))) }
    }
}

struct WritingField: View {
    let prompt: String
    @Binding var text: String
    let tall: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle), axis: .vertical)
            .textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(Typeface.body).lineLimit(tall ? 3...8 : 1...6)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
            .accessibilityLabel(prompt)
    }
}

private struct CommentForm: View {
    let name: String
    let picture: String?
    let spoilers: Bool
    let note: String?
    let writing: (Bool) -> Void
    let send: (String, Bool) async throws -> Void
    @State private var words = ""
    @State private var spoiler = false
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CommentFace(name: name, picture: picture)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 8) {
                    WritingField(prompt: tr("Write a comment..."), text: $words, tall: false).focused($focused)
                        .onKeyPress(.return, phases: .down) { k in if k.modifiers.contains(.command) { go(); return .handled }; return .ignored }
                        .onExitCommand { focused = false }
                    Button(action: go) {
                        ZStack { Image(systemName: "paperplane.fill").opacity(busy ? 0 : 1); if busy { ProgressView().controlSize(.small) } }
                    }
                    .buttonStyle(PillButton(on: true, large: true)).disabled(words.tidy.isEmpty || busy).accessibilityLabel(tr("Send")).help(tr("Send"))
                }
                if focused || !words.isEmpty || problem != nil {
                    HStack(spacing: 14) {
                        if spoilers {
                            HStack(spacing: 8) { WhiteSwitch(on: spoiler) { spoiler.toggle() }.scaleEffect(0.75).frame(width: 32, height: 18); Text(tr("Contains spoiler")).foregroundStyle(Theme.inkMuted) }
                                .contentShape(Rectangle()).onTapGesture { spoiler.toggle() }
                        }
                        if let problem { Text(verbatim: problem).foregroundStyle(Theme.danger).transition(.opacity) } else if let note { Text(note).foregroundStyle(Theme.inkSubtle) }
                    }
                    .font(Typeface.small).transition(.opacity)
                }
            }
        }
        .animation(Motion.quick, value: focused)
        .onChange(of: focused) { _, on in writing(on) }
        .onDisappear { writing(false) }
    }

    private func go() {
        let said = words.tidy
        guard !said.isEmpty, !busy else { return }
        busy = true
        Task {
            do {
                try await send(said, spoiler)
                withAnimation(Motion.quick) { words = ""; spoiler = false; problem = nil }
            } catch { withAnimation(Motion.quick) { problem = (error as? CommentFailure)?.said ?? tr("Failed to post comment") } }
            busy = false
        }
    }
}

/// Target language, and all of them at once.
struct TranslateBar: View {
    @Bindable var reader: CommentReader
    let texts: [String]
    @State private var missed = 0

    var body: some View {
        HStack(spacing: 8) {
            if missed > 0, !reader.allBusy { Text(tr("{n} reviews couldn't be translated. Try again.", ["n": missed])).font(Typeface.small).foregroundStyle(Theme.danger).transition(.opacity) }
            PanelMenu {
                ForEach(Words.languages, id: \.code) { l in Toggle(l.nativeLabel, isOn: Binding(get: { reader.target == l.code }, set: { _ in reader.target = l.code })) }
            } label: {
                HStack(spacing: 6) { Text(verbatim: Words.languages.first { $0.code == reader.target }?.nativeLabel ?? ""); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle) }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 12).frame(height: 28).background(Theme.fillWell, in: .capsule).contentShape(Capsule())
            }
            .buttonStyle(.plain).fixedSize().accessibilityLabel(tr("Translate reviews to"))
            Button { Task { missed = await reader.translate(texts) } } label: {
                HStack(spacing: 6) { if reader.allBusy { ProgressView().controlSize(.mini) } else { Image(systemName: "translate").imageScale(.small) }; Text(tr("Translate all")) }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(height: 28).background(Theme.fill, in: .capsule).contentShape(Capsule())
            }
            .buttonStyle(.plain).disabled(reader.allBusy)
        }
        .animation(Motion.quick, value: missed)
    }
}

/// The words with what was emphasised, linked or hidden in them.
private struct CommentWords: View {
    let text: CommentText
    var translated: String?
    var size: CGFloat = 13.5
    @Binding var revealed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(translated.map { AttributedString($0) } ?? styled).font(.system(size: size)).foregroundStyle(Theme.ink.opacity(0.9)).lineSpacing(3).tint(Theme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { u in ["http", "https"].contains(u.scheme?.lowercased() ?? "") ? .systemAction : .discarded })
            if text.hidesSome, !revealed { SpoilerButton { withAnimation(Motion.quick) { revealed = true } } }
        }
    }

    private var styled: AttributedString {
        text.runs.reduce(into: AttributedString()) { out, r in
            let hidden = r.spoiler && !revealed
            var a = AttributedString(hidden ? String(repeating: "▇", count: min(12, max(3, r.text.count / 2))) : r.text)
            var how: InlinePresentationIntent = []
            if r.bold { how.insert(.stronglyEmphasized) }
            if r.italic || r.quoted { how.insert(.emphasized) }
            if r.struck { how.insert(.strikethrough) }
            if r.code { how.insert(.code) }
            if !how.isEmpty { a.inlinePresentationIntent = how }
            if r.quoted || hidden { a.foregroundColor = Theme.inkMuted }
            if !hidden, let l = r.link.flatMap(URL.init(string:)) { a.link = l; a.underlineStyle = .single }
            out += a
        }
    }
}

private struct SpoilerButton: View {
    let show: () -> Void
    var body: some View {
        Button(action: show) { Label(tr("Spoiler — Click to reveal"), systemImage: "eye.slash") }.buttonStyle(PillButton())
    }
}

private struct CommentCard: View {
    let comment: TitleComment
    let model: AppModel
    let reader: CommentReader
    let replies: [TitleComment]?
    let connected: Bool
    let nav: CardNav
    /// How it stands after, where the service says.
    let like: (Bool) async throws -> (liked: Bool, likes: Int)?
    let answers: (() async -> Void)?
    let remove: (() async throws -> Void)?
    @State private var liked: Bool?
    @State private var likes: Int?
    @State private var revealed = false
    @State private var liking = false
    @State private var asking = false
    @State private var leaving = false

    var body: some View {
        let on = liked ?? comment.liked, count = likes ?? comment.likes, words = comment.text.plain, item = "c\(comment.id)"
        let hides = !revealed && (comment.spoiler || comment.text.hidesSome)
        HStack(alignment: .top, spacing: 12) {
            CommentFace(name: comment.name, picture: comment.picture)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(verbatim: comment.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(verbatim: ago(comment.at)).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize()
                    Spacer(minLength: 8)
                    if let s = comment.stars { Stars(value: s, size: 11).fixedSize() }
                }
                if comment.spoiler, !revealed { SpoilerButton { withAnimation(Motion.quick) { revealed = true } } } else {
                    CommentWords(text: comment.text, translated: hides ? nil : reader.text(words), revealed: $revealed).transition(.opacity)
                }
                HStack(spacing: 16) {
                    Button { heart(!on, count) } label: { Label(count.formatted(), systemImage: on ? "heart.fill" : "heart").foregroundStyle(on ? Theme.danger : Theme.inkMuted).contentTransition(.numericText()) }
                        .disabled(!connected || liking).accessibilityLabel(tr("Likes")).accessibilityValue(count.formatted())
                    if let answers {
                        Button { asking = true; Task { await answers(); asking = false } } label: { Label(comment.replies.formatted(), systemImage: replies == nil ? "bubble" : "bubble.fill") }
                            .disabled(asking).accessibilityLabel(tr("Reply")).accessibilityValue(comment.replies.formatted())
                    }
                    if !hides, !words.isEmpty {
                        Button { reader.toggle(words) } label: {
                            HStack(spacing: 4) {
                                if reader.isBusy(words) { ProgressView().controlSize(.mini) } else { Image(systemName: "translate").imageScale(.small) }
                                Text(reader.isShown(words) ? tr("Show original") : reader.isMissed(words) ? tr("Couldn't translate. Try again") : tr("Translate"))
                            }
                        }
                        .disabled(reader.isBusy(words))
                    }
                    if let remove {
                        Button { leaving = true; Task { do { try await remove() } catch { leaving = false; model.say(tr("Something went wrong. Try again."), "exclamationmark.triangle") } } } label: { Image(systemName: "trash") }
                            .disabled(leaving).accessibilityLabel(tr("Delete")).help(tr("Delete"))
                    }
                }
                .labelStyle(TightLabel()).buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                if let replies {
                    VStack(alignment: .leading, spacing: 14) { ForEach(replies) { Reply(comment: $0) } }
                        .padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(Theme.fill).frame(width: 2) }.padding(.top, 6)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(nav.lit(CardID(row: "comments", item: item)).on ? Theme.elevated : Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .opacity(leaving ? 0.5 : 1)
        .animation(Motion.quick, value: on)
        .animation(Motion.quick, value: nav.lit(CardID(row: "comments", item: item)).on)
        .stop(item, nav) { if hides { withAnimation(Motion.quick) { revealed = true } } else if let answers { Task { await answers() } } }
    }

    private func heart(_ on: Bool, _ was: Int) {
        liking = true
        liked = on; likes = was + (on ? 1 : -1)
        Task {
            do { if let now = try await like(on) { liked = now.liked; likes = now.likes } } catch { liked = !on; likes = was }
            liking = false
        }
    }
}

private struct Reply: View {
    let comment: TitleComment
    @State private var revealed = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CommentFace(name: comment.name, picture: comment.picture, size: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(verbatim: comment.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(verbatim: ago(comment.at)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                }
                if comment.spoiler, !revealed { SpoilerButton { withAnimation(Motion.quick) { revealed = true } } } else { CommentWords(text: comment.text, size: 12.5, revealed: $revealed) }
            }
        }
    }
}

private extension String {
    var tidy: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
