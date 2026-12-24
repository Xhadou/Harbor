import HarborKit
import HarborPlayer
import SafariServices
import SwiftUI

/// Whichever sheet a title's page has open.
struct TitleSheetPage: View {
    let sheet: TitleSheet
    let desk: TitleDesk

    var body: some View {
        switch sheet {
        case .trailer(let id):
            // YouTube's own page can't be muted from here; the one for other sites starts muted, and only when it is pressed.
            if let u = URL(string: Quiet.on ? "https://www.youtube.com/embed/\(id)?mute=1&autoplay=0" : "https://www.youtube.com/watch?v=\(id)") { SafariOnly(url: u) { WebPage(url: u).ignoresSafeArea() } }
        case .episodes: EpisodesSheet(desk: desk)
        case .comments: if let t = desk.title.talk { CommentsSheet(talk: t) }
        case .threads: if let t = desk.title.threads { ThreadsSheet(talk: t) }
        case .letterboxd: if let l = desk.title.letterboxd { LetterboxdSheet(film: l) }
        case .reviews(let l, let of): ReviewsSheet(list: l, episode: of)
        }
    }
}

/// A page of the web over Harbor's, in the system's own browser sheet.
struct WebPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let c = SFSafariViewController(url: url)
        c.preferredBarTintColor = .black; c.preferredControlTintColor = .white; c.dismissButtonStyle = .close
        return c
    }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

/// The frame of every list of comments: its name, its order, and how it closes.
private struct TalkFrame<Order: Hashable, Rows: View>: View {
    let title: String
    let orders: [(Order, String)]
    @Binding var order: Order
    /// Nil while they are on their way.
    let count: Int?
    let none: String
    /// Hidden until asked for; what the button says that shows them.
    var veil: (title: String, words: String, lift: () -> Void)?
    var again: (() -> Void)?
    @ViewBuilder let rows: () -> Rows
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { if veil == nil { rows().listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 14, leading: Theme.inset, bottom: 14, trailing: Theme.inset)) } }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .overlay {
                    if count == nil { ProgressView() } else if count == 0 { Nothing(symbol: "text.bubble", title: none, action: again == nil ? nil : tr("Try again")) { again?() } } else if let veil {
                        Nothing(symbol: "eye.slash", title: veil.title, action: veil.words, go: veil.lift)
                    }
                }
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if orders.count > 1 {
                        ToolbarItem(placement: .topBarLeading) {
                            Menu { Picker(tr("Sort"), selection: $order) { ForEach(orders, id: \.0) { Text($0.1).tag($0.0) } } } label: { Label(tr("Sort"), systemImage: "arrow.up.arrow.down") }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One comment, wherever it was written.
private struct Remark<Foot: View>: View {
    let name: String
    var picture: String?
    var stars: String?
    var at: Int?
    var title: String?
    let text: CommentText
    var spoiler = false
    @ViewBuilder var foot: () -> Foot
    @State private var shown = false
    @State private var whole = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Art(url: picture, side: 32, without: String(name.prefix(1))).frame(width: 32, height: 32).clipShape(.circle)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                if let stars { Text(stars).font(.footnote).foregroundStyle(Theme.ink).lineLimit(1) }
                Spacer(minLength: 4)
                if let at, at > 0 { Text(ago(at)).font(.footnote).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
            }
            if let title, !title.isEmpty { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink) }
            if hides {
                Button { withAnimation(Motion.quick) { shown = true } } label: {
                    Label(tr("Spoilers"), systemImage: "eye").font(.subheadline).foregroundStyle(Theme.ink).padding(.horizontal, 12).padding(.vertical, 6).background(Theme.elevated, in: .capsule)
                        .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.sinks).padding(.vertical, -6)
            } else {
                Text(words).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.86)).lineSpacing(2).lineLimit(whole ? nil : 8).textSelection(.enabled)
                    .onTapGesture { withAnimation(Motion.quick) { whole.toggle() } }
            }
            foot().font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hides: Bool { !shown && (spoiler || text.hidesSome) }

    private var words: AttributedString {
        text.runs.reduce(into: AttributedString()) { out, r in
            var a = AttributedString(r.text)
            var how: InlinePresentationIntent = []
            if r.bold { how.insert(.stronglyEmphasized) }
            if r.italic || r.quoted { how.insert(.emphasized) }
            if r.struck { how.insert(.strikethrough) }
            if r.code { how.insert(.code) }
            a.inlinePresentationIntent = how
            if let l = r.link, let u = URL(string: l), ["http", "https"].contains(u.scheme?.lowercased() ?? "") { a.link = u; a.underlineStyle = .single }
            out += a
        }
    }
}

extension Remark where Foot == EmptyView {
    init(name: String, picture: String?, at: Int, text: CommentText) { self.init(name: name, picture: picture, at: at, text: text) { EmptyView() } }
}

private struct Likes: View {
    let n: Int
    var body: some View { if n > 0 { Label("\(n)", systemImage: "heart").accessibilityLabel(tr("Likes")).accessibilityValue("\(n)") } }
}

/// More of them, asked for by being come to.
private struct NextRows: View {
    let load: () async -> Void
    var body: some View { ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden).task { await load() } }
}

/// What people wrote on Trakt, to be read: writing is the Mac's.
struct CommentsSheet: View {
    @Bindable var talk: CommentsModel
    @Environment(AppModel.self) private var app

    var body: some View {
        TalkFrame(title: tr("Trakt Comments"), orders: [(CommentOrder.likes, tr("Most liked")), (.newest, tr("Newest")), (.oldest, tr("Oldest"))], order: $talk.order,
                  count: talk.list?.count, none: talk.failed ? tr("Something went wrong. Try again.") : tr("No comments yet"),
                  veil: app.flag("blurComments") && !talk.revealed ? (tr("Comments are hidden"), tr("Reveal comments"), { withAnimation(Motion.quick) { talk.revealed = true } }) : nil,
                  again: talk.failed ? { Task { await talk.load() } } : nil) {
            ForEach(talk.shown) { c in
                remark(c)
                ForEach(talk.replies[c.id] ?? []) { r in remark(r, reply: true).padding(.leading, 28) }
            }
            if talk.more { NextRows { await talk.next() } }
        }
        .task { if talk.list == nil { await talk.load() } }
    }

    private func remark(_ c: TitleComment, reply: Bool = false) -> some View {
        Remark(name: c.name, picture: c.picture, stars: c.stars.map { "★ \($0)" }, at: c.at, text: c.text, spoiler: c.spoiler) {
            HStack(spacing: 18) {
                Likes(n: c.likes)
                if c.replies > 0, !reply { Button { Task { await talk.answers(c) } } label: { Label("\(c.replies)", systemImage: "bubble.left").frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).padding(.vertical, -10) }
            }
        }
    }
}

/// AniList's threads on an anime, and the comments in one.
struct ThreadsSheet: View {
    let talk: ThreadsModel
    @Environment(AppModel.self) private var app

    var body: some View {
        TalkFrame(title: talk.open?.title ?? tr("AniList Comments"), orders: [(0, "")], order: .constant(0),
                  count: talk.connected == false ? 0 : talk.open != nil ? talk.comments.map { $0.count + 1 } : talk.threads?.count,
                  none: talk.connected == false ? tr("Connect your AniList account to see forum threads and comments.") : talk.failed ? tr("Something went wrong. Try again.") : tr("No threads for this title yet."),
                  veil: app.flag("anilistBlurComments") && !talk.revealed ? (tr("Comments are hidden"), tr("Reveal comments"), { withAnimation(Motion.quick) { talk.revealed = true } }) : nil,
                  again: talk.failed ? { Task { await talk.load() } } : nil) {
            if let t = talk.open {
                Button { talk.leave() } label: { Label(tr("Back to threads"), systemImage: "chevron.backward").font(.subheadline.weight(.semibold)) }.foregroundStyle(Theme.ink)
                if let words = t.text { Remark(name: t.name, picture: t.picture, at: t.at, text: words) }
                ForEach(talk.comments ?? []) { c in Remark(name: c.name, picture: c.picture, at: c.at, text: c.text, spoiler: c.spoiler) { Likes(n: c.likes) } }
            } else {
                ForEach(talk.threads ?? []) { t in
                    Button { Task { await talk.enter(t) } } label: { MoreRow(words: t.title, note: TitleLine.joined([t.name, ago(t.at)])) }
                }
                if talk.more { NextRows { await talk.next() } }
            }
        }
        .task { if talk.threads == nil { await talk.load() } }
    }
}

struct LetterboxdSheet: View {
    @Bindable var film: LetterboxdModel
    @Environment(AppModel.self) private var app

    var body: some View {
        TalkFrame(title: tr("Letterboxd Reviews"), orders: [(LetterboxdReviews.Sort.popular, tr("Popular")), (.newest, tr("Newest")), (.highest, tr("Highest rated")), (.lowest, tr("Lowest rated")), (.longest, tr("Longest"))], order: $film.sort,
                  count: film.reviews?.list.count, none: tr("Letterboxd unavailable right now."),
                  veil: app.flag("blurComments") && !film.revealed ? (tr("Reviews are hidden"), tr("Reveal reviews"), { withAnimation(Motion.quick) { film.revealed = true } }) : nil,
                  again: { Task { await film.read() } }) {
            ForEach(film.reviews?.list ?? []) { r in
                Remark(name: r.author, picture: r.avatar, stars: r.stars, at: r.date, text: CommentText(plain: r.text)) {
                    Button { openLetterboxd(r.page) } label: { Text(tr("Open on Letterboxd")).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain).padding(.vertical, -10)
                }
            }
        }
        .task { film.look() }
    }
}

struct ReviewsSheet: View {
    @Bindable var list: ReviewsModel
    let episode: String
    @Environment(AppModel.self) private var app
    @State private var lifted = false

    var body: some View {
        TalkFrame(title: episode, orders: [(ReviewOrder.liked, tr("Most liked")), (.recent, tr("Most recent")), (.highest, tr("Highest rated")), (.lowest, tr("Lowest rated")), (.longest, tr("Longest"))], order: $list.order,
                  count: list.all?.count, none: list.failed ? tr("Reviews couldn't be loaded right now.") : tr("No reviews for this episode yet."),
                  veil: app.flag("blurComments") && !lifted ? (tr("Reviews are hidden"), tr("Reveal reviews"), { withAnimation(Motion.quick) { lifted = true } }) : nil,
                  again: list.failed ? { Task { await list.load() } } : nil) {
            ForEach(list.shown) { r in
                Remark(name: r.name, picture: r.picture, stars: r.stars.map { "★ \($0)" }, at: r.at, title: r.title, text: r.text, spoiler: r.spoiler) {
                    HStack(spacing: 18) { Text(verbatim: r.source == .imdb ? "IMDb" : "Trakt"); Likes(n: r.likes) }
                }
            }
            if list.more { NextRows { await list.next() } }
        }
        .task { if list.all == nil { await list.load() } }
    }
}
