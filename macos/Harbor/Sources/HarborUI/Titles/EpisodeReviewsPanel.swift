import HarborKit
import SwiftUI

/// The reviews of one episode, as far as they were asked for.
@MainActor @Observable
final class ReviewsModel {
    static let step = 25
    private let work: EpisodeReviews
    var order = ReviewOrder.liked { didSet { if order != oldValue { Task { await load() } } } }
    /// Nil while they are on their way.
    private(set) var all: [EpisodeReview]?
    private(set) var failed = false
    private(set) var open: Set<EpisodeReview.Source> = []
    private(set) var fetching = false
    private(set) var count = step
    var revealed: Set<String> = []
    @ObservationIgnored private var turn = 0

    init(_ work: EpisodeReviews) { self.work = work }

    var shown: [EpisodeReview] { Array(order.sorted(all ?? []).prefix(count)) }
    var more: Bool { (all?.count ?? 0) > count || !open.isEmpty }
    func number(_ s: EpisodeReview.Source) -> String { "\((all ?? []).count { $0.source == s })\(open.contains(s) ? "+" : "")" }

    func load() async {
        turn += 1
        let now = turn
        withAnimation(Motion.quick) { all = nil; failed = false; open = []; count = Self.step }
        let p = await work.first(order)
        guard now == turn else { return }
        withAnimation(Motion.quick) { all = p.reviews; failed = !p.failed.isEmpty; open = p.more }
    }

    func next() async {
        if (all?.count ?? 0) > count { return withAnimation(Motion.quick) { count += Self.step } }
        guard !fetching else { return }
        fetching = true
        let now = turn, p = await work.next()
        fetching = false
        guard now == turn else { return }
        let had = Set((all ?? []).map(\.id)), new = p.reviews.filter { !had.contains($0.id) }
        withAnimation(Motion.quick) { all = (all ?? []) + new; failed = !p.failed.isEmpty; open = p.more; if !new.isEmpty { count += Self.step } }
    }
}

/// What people wrote of an episode on IMDb and Trakt (episode-reviews-dialog.tsx).
struct EpisodeReviewsPanel: View {
    let model: AppModel
    @Bindable var list: ReviewsModel
    let heading: String
    let close: () -> Void
    @State private var reader: CommentReader
    @State private var place = ScrollPosition(edge: .top)
    @State private var at: CGFloat = 0
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth

    init(model: AppModel, list: ReviewsModel, heading: String, close: @escaping () -> Void) {
        self.model = model; self.list = list; self.heading = heading; self.close = close
        _reader = State(initialValue: CommentReader(model))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: heading).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                    Text(tr("Episode reviews")).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                    if list.all != nil {
                        Text(verbatim: "IMDb \(list.number(.imdb)) · Trakt \(list.number(.trakt))" + (EpisodeReviews.average(list.all ?? []).map { " · " + tr("Reviewers' average: {rating}", ["rating": "★ \($0.formatted(.number.precision(.fractionLength(1))))/10"]) } ?? ""))
                            .font(Typeface.small).foregroundStyle(Theme.inkMuted).transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.fill, in: .circle).contentShape(Circle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.ink).help(tr("Close")).accessibilityLabel(tr("Close"))
            }
            let texts = list.shown.filter { !$0.spoiler || list.revealed.contains($0.id) }.flatMap { [$0.title, $0.text.plain] }.filter { !$0.isEmpty }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { orders; Spacer(minLength: 12); TranslateBar(reader: reader, texts: texts) }
                VStack(alignment: .leading, spacing: 10) { orders; TranslateBar(reader: reader, texts: texts) }
                VStack(alignment: .leading, spacing: 10) { ScrollView(.horizontal) { orders }.scrollIndicators(.never); TranslateBar(reader: reader, texts: texts) }
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 12) { content }.frame(maxWidth: .infinity).padding(.bottom, 4)
            }
            .scrollPosition($place)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in at = y }
            .focusable().focusEffectDisabled().focused($focused)
            .onKeyPress(.downArrow) { scroll(160) }
            .onKeyPress(.upArrow) { scroll(-160) }
        }
        .frame(width: min(732, max(windowWidth, 480) - 112))
        .frame(maxHeight: 620)
        .task { focused = true; await list.load() }
    }

    private func scroll(_ by: CGFloat) -> KeyPress.Result {
        withAnimation(Motion.quick) { place.scrollTo(y: max(0, at + by)) }
        return .handled
    }

    private static func name(_ o: ReviewOrder) -> String {
        switch o {
        case .liked: tr("Most liked")
        case .recent: tr("Most recent")
        case .highest: tr("Highest rated")
        case .lowest: tr("Lowest rated")
        case .longest: tr("Longest")
        }
    }

    private var orders: some View { PillPicker(ReviewOrder.allCases.map { ($0, Self.name($0)) }, value: $list.order).fixedSize() }

    @ViewBuilder private var content: some View {
        if let all = list.all {
            if all.isEmpty, !list.failed { Quiet(tr("No reviews for this episode yet.")).frame(maxWidth: .infinity).padding(.vertical, 70) }
            ForEach(list.shown) { r in
                ReviewCard(review: r, reader: reader, revealed: !r.spoiler || list.revealed.contains(r.id)) { withAnimation(Motion.quick) { _ = list.revealed.insert(r.id) } }.transition(.opacity)
            }
            if list.failed { Text(tr("Reviews couldn't be loaded right now.")).font(Typeface.small).foregroundStyle(Theme.danger).frame(maxWidth: .infinity).padding(.top, all.isEmpty ? 60 : 4) }
            if list.more || list.failed {
                Button { Task { if all.isEmpty { await list.load() } else { await list.next() } } } label: {
                    HStack(spacing: 8) { if list.fetching { ProgressView().controlSize(.small) }; Text(list.failed ? tr("Try again") : tr("Show more")) }.frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButton(large: true)).disabled(list.fetching)
            }
        } else {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("Gathering reviews from IMDb and Trakt…")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                .frame(maxWidth: .infinity).padding(.vertical, 90).transition(.opacity)
        }
    }
}

private struct ReviewCard: View {
    let review: EpisodeReview
    let reader: CommentReader
    let revealed: Bool
    let reveal: () -> Void
    @State private var whole = false

    var body: some View {
        let words = review.text.plain, long = words.count > 700
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                CommentFace(name: review.name, picture: review.picture, size: 30)
                Text(verbatim: review.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: review.source == .imdb ? "IMDb" : "Trakt").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 6).frame(height: 18).background(Theme.fill, in: .rect(cornerRadius: 5)).fixedSize()
                if let s = review.stars { Label { Text(verbatim: "\(s)/10").monospacedDigit() } icon: { Image(systemName: "star.fill").imageScale(.small) }.labelStyle(.titleAndIcon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize() }
                Spacer(minLength: 8)
                HStack(spacing: 12) {
                    if review.likes > 0 { Label(review.likes.formatted(), systemImage: "heart").labelStyle(.titleAndIcon).fixedSize() }
                    if review.at > 0 { Text(EpisodeText.day(review.at)).fixedSize() }
                    if let u = URL(string: review.link) {
                        Button { NSWorkspace.shared.open(u) } label: { Image(systemName: "arrow.up.right.square").font(.system(size: 12.5)) }.buttonStyle(.plain).help(tr("Open original review")).accessibilityLabel(tr("Open original review"))
                    }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            // The title can spoil as much as the words do.
            VStack(alignment: .leading, spacing: 6) {
                if !review.title.isEmpty { Text(reader.text(review.title) ?? review.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink) }
                Text(reader.text(words) ?? words).font(.system(size: 13.5)).foregroundStyle(Theme.ink.opacity(0.84)).lineSpacing(3).lineLimit(whole || !long ? nil : 7).textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: revealed ? nil : 150, alignment: .topLeading).clipped()
            .hidden(!revealed, radius: 9).accessibilityHidden(!revealed)
            .overlay { if !revealed { Button(tr("Contains spoilers. Click to reveal"), action: reveal).buttonStyle(PillButton()).transition(.opacity) } }
            if revealed {
                HStack(spacing: 16) {
                    if long { Button(whole ? tr("Show less") : tr("Read more")) { withAnimation(Motion.open) { whole.toggle() } } }
                    Button { reader.toggle(words); if !review.title.isEmpty, reader.isShown(review.title) == reader.isShown(words) { reader.toggle(review.title) } } label: {
                        HStack(spacing: 4) {
                            if reader.isBusy(words) { ProgressView().controlSize(.mini) } else { Image(systemName: "translate").imageScale(.small) }
                            Text(reader.isShown(words) ? tr("Show original") : reader.isMissed(words) ? tr("Couldn't translate. Try again") : tr("Translate"))
                        }
                    }
                    .disabled(reader.isBusy(words))
                }
                .buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius))
    }
}
