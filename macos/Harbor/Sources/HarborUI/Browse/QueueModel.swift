import HarborKit
import Observation
import SwiftUI

/// The day's queue, for Discover's banner and its own page.
@MainActor
@Observable
final class QueueModel {
    private(set) var items: [QueueItem] = []
    private(set) var loading = true
    private(set) var current: String?
    /// Weak, and kept for the length of a load: a page may outlast its session (see PeopleModel).
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private let choices: QueueChoices
    @ObservationIgnored private var next = 1
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ session: BrowseSession) {
        self.session = session
        choices = QueueChoices(session.store, profile: session.profile.syncId)
    }

    var index: Int { current.flatMap { c in items.firstIndex { $0.id == c } } ?? 0 }
    var item: QueueItem? { items.indices.contains(index) ? items[index] : nil }

    func load() { if next == 1 { more() } }

    private func more() {
        guard let session, task == nil else { return }
        let page = next
        next += 1
        loading = true
        task = Task { [weak self, session] in
            let found = await session.browsing.queue(page: page)
            guard let self else { return }
            let had = Set(items.map(\.id))
            let new = choices.left(found).filter { !had.contains($0.id) && !session.isWatched(TitleRef($0.meta)) }
            withAnimation(Motion.quick) { items += new; loading = false }
            task = nil
        }
    }

    /// Its last few carry on into more.
    func show(_ id: String) {
        current = id
        if session?.hasKey == true, items.count - index <= 7, next < 40 { more() }
    }

    func step(_ by: Int) { if items.indices.contains(index + by) { show(items[index + by].id) } }

    /// What was watched since leaves, but not from under someone who is looking at it.
    func drop(_ gone: (Meta) -> Bool, but looked: Bool) {
        let left = items.filter { (looked && $0.id == item?.id) || !gone($0.meta) }
        guard left.count < items.count else { return }
        if let c = current, !left.contains(where: { $0.id == c }) { current = nil }
        withAnimation(Motion.quick) { items = left }
    }

    enum Leave { case skip, refuse }
    func leave(_ how: Leave) {
        guard let item else { return }
        switch how { case .skip: choices.skip(item.id); case .refuse: choices.refuse(item.id) }
        let i = index
        items.remove(at: i)
        if let to = items.indices.contains(i) ? items[i] : items.last { show(to.id) } else { current = nil }
    }
}
