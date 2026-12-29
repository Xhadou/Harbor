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
