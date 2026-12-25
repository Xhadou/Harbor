import HarborKit
import Observation
import SwiftUI

/// What the account tells its owner: asked for every two minutes while Harbor is in use, else every
/// ten (use-notification-center.ts).
@MainActor
@Observable
final class NoticeDesk {
    @ObservationIgnored private unowned let app: AppModel
    private(set) var inbox = AccountInbox()
    private(set) var gone: Set<String>
    var open = false
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var lastAt = ContinuousClock.now - .seconds(3600)
    private static let key = "harbor.nc.dismissed.v1"

    init(app: AppModel) {
        self.app = app
        gone = Set(app.store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string) ?? [])
    }

    var shown: [AccountNotice] { inbox.shown(gone) }
    var count: Int { inbox.count(gone) }

    func turn(on: Bool) {
        polling?.cancel()
        open = false
        guard on else { inbox = AccountInbox(); return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                // Coming back to Harbor asks at once, but never within the two minutes.
                repeat { try? await Task.sleep(for: .seconds(5)) } while !Task.isCancelled && self?.due == false
            }
        }
    }

    private var due: Bool { ContinuousClock.now - lastAt >= .seconds(System.isActive ? 120 : 600) }

    /// One that failed keeps what is shown.
    func refresh() async {
        guard app.harbor.signedIn, !app.harbor.ended else { return }
        lastAt = .now
        do {
            let i = try await app.harbor.inbox(inUse: System.isActive)
            guard !Task.isCancelled, i != inbox else { return }
            withAnimation(Motion.quick) { inbox = i }
        } catch let e as HarborError where e.status == 429 {
            lastAt = .now + .seconds(60)
        } catch {}
    }

    func read() {
        guard shown.contains(where: { !$0.read }) else { return }
        withAnimation(Motion.quick) { for i in inbox.notices.indices { inbox.notices[i].read = true } }
        Task { try? await app.harbor.readNotices() }
    }

    func dismiss(_ ids: [String]) {
        withAnimation(Motion.quick) { gone.formUnion(ids) }
        // The oldest the service no longer sends need no remembering.
        let held = Set(inbox.notices.map(\.id))
        app.store.set(JSON.array((gone.subtracting(held).sorted() + held.intersection(gone).sorted()).suffix(500).map(JSON.string)).serialized, for: Self.key)
    }

    func answer(_ r: FriendRequest, accept: Bool) {
        withAnimation(Motion.quick) { inbox.requests.removeAll { $0.id == r.id } }
        Task {
            if (try? await app.harbor.answer(r, accept: accept)) != nil {
                app.extras.social.standing[r.handle.lowercased()] = accept ? .friends : FriendStatus.none
                app.extras.social.edited += 1
            }
            await refresh()
        }
    }

    /// The page of somebody named here.
    func visit(_ handle: String) {
        open = false
        app.nextFrame { [app] in app.openFromSidebar(.profile(handle)) }
    }
    /// A popover's own window takes neither from the page.
    var direction: LayoutDirection { app.language == "ar" ? .rightToLeft : .leftToRight }
    var locale: Locale { Locale(identifier: app.language) }

    var handle: String? { app.extras.social.handle }
    var api: String { HarborEnvironment.serviceURL(app.environment) }

    func share(_ id: String) async -> SharedCollection? { try? await app.harbor.share(id) }
    func keep(_ s: SharedCollection) -> SharedCollection.Outcome {
        guard let b = app.browse else { return .failed }
        let r = b.collections.keep(s)
        if r != .failed { discard(s); withAnimation(Motion.quick) { b.reloadCollections() } }
        return r
    }
    func discard(_ s: SharedCollection) { Task { try? await app.harbor.discardShare(s.id) } }
}

extension AccountNotice {
    var symbol: String {
        switch kind { case .friendAccepted, .friendRequest: "person.badge.plus"; case .collection: "square.stack"; case .badge: "rosette"; default: "bubble.left" }
    }

    /// What it says in short, and the rest.
    var said: (title: String, text: String?) {
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init), rest = lines.count > 1 ? lines[1] : nil
        guard kind == .badge else { return (lines.first ?? tr("Notification"), rest) }
        guard let badge else { return (lines.first ?? tr("New badge unlocked"), rest) }
        return (lines.first ?? tr("You earned the {name} badge", ["name": badge]), rest ?? tr("Congrats! Tap to view your badges."))
    }
}
