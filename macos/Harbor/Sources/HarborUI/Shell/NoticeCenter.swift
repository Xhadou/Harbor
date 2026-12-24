import AppKit
import HarborKit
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

    private var due: Bool { ContinuousClock.now - lastAt >= .seconds(NSApp.isActive ? 120 : 600) }

    /// One that failed keeps what is shown.
    func refresh() async {
        guard app.harbor.signedIn, !app.harbor.ended else { return }
        lastAt = .now
        do {
            let i = try await app.harbor.inbox(inUse: NSApp.isActive)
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

/// The bell beside the gear, with what is new.
struct NoticeBell: View {
    @Bindable var desk: NoticeDesk

    var body: some View {
        let n = desk.count
        Button { desk.open.toggle() } label: {
            Image(systemName: "bell").font(.system(size: 14.5)).foregroundStyle(Theme.inkMuted)
                .frame(width: 28, height: 28).contentShape(Rectangle())
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(n > 9 ? "9+" : "\(n)").font(.system(size: 9, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas)
                            .padding(.horizontal, 3.5).frame(minWidth: 14, minHeight: 14).background(Theme.ink, in: .capsule)
                            .offset(x: 3, y: -1).transition(.scale.combined(with: .opacity))
                    }
                }
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: n)
        .help(tr("Notifications"))
        .accessibilityLabel(n > 0 ? "\(tr("Notifications")), \(n)" : tr("Notifications"))
        .panelPopover(isPresented: $desk.open) { NoticeList(desk: desk).environment(\.layoutDirection, desk.direction).environment(\.locale, desk.locale) }
        .onChange(of: desk.open) { _, open in if open { Task { await desk.refresh() } } else { desk.read() } }
    }
}

private struct NoticeList: View {
    let desk: NoticeDesk
    @State private var opened: AccountNotice?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if opened != nil {
                    Button { show(nil) } label: { Label(tr("Back"), systemImage: "chevron.backward") }.buttonStyle(.plain).foregroundStyle(Theme.inkMuted)
                } else {
                    Text(tr("Notifications")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize()
                }
                Spacer()
                if opened == nil, !desk.shown.isEmpty {
                    // Side by side they don't fit beside the heading in every language.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { actions }.buttonStyle(.plain).lineLimit(1).fixedSize()
                        PanelMenu { actions } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).frame(width: 28, height: 20).contentShape(Rectangle()) }
                            .buttonStyle(.plain).fixedSize().accessibilityLabel(tr("More"))
                    }
                    .foregroundStyle(Theme.inkMuted)
                }
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            ZStack(alignment: .top) {
                if let n = opened {
                    Group { if n.kind == .collection { ShareDetail(desk: desk, notice: n) { show(nil) } } else { NoticeDetail(desk: desk, notice: n) } }
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else { list.transition(.opacity.combined(with: .move(edge: .leading))) }
            }
            .clipped()
        }
        .frame(width: 360)
        .panelEscape(opened != nil) { show(nil) }
    }

    @ViewBuilder private var actions: some View {
        if desk.shown.contains(where: { !$0.read }) { Button(tr("Mark all read"), action: desk.read) }
        Button(tr("Clear all")) { desk.read(); desk.dismiss(desk.shown.map(\.id)) }
    }

    private func show(_ n: AccountNotice?) { withAnimation(Motion.open) { opened = n } }

    @ViewBuilder private var list: some View {
        if desk.shown.isEmpty, desk.inbox.requests.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "bell").font(.system(size: 26)).foregroundStyle(Theme.inkSubtle)
                Text(tr("You are all caught up.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 44)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !desk.inbox.requests.isEmpty {
                        head(tr("Friend requests"))
                        ForEach(desk.inbox.requests) { RequestRow(desk: desk, request: $0) }
                        if !desk.shown.isEmpty { head(tr("Earlier")) }
                    }
                    ForEach(desk.shown) { n in NoticeRow(desk: desk, notice: n, open: { show(n) }) { desk.dismiss([n.id]) } }
                }
                .padding(.horizontal, 8).padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func head(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 8).padding(.top, 6) }
}

private struct RequestRow: View {
    let desk: NoticeDesk
    let request: FriendRequest

    var body: some View {
        HStack(spacing: 10) {
            Button { desk.visit(request.handle) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Theme.raised)
                        if let p = request.picture { RemoteImage(p, width: 34, height: 34).clipShape(Circle()) } else { Image(systemName: "person.fill").font(.system(size: 13)).foregroundStyle(Theme.inkSubtle) }
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(request.alias).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(request.slogan ?? tr("wants to connect")).font(.system(size: 11.5)).foregroundStyle(Theme.inkMuted)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(tr("Accept")) { desk.answer(request, accept: true) }.buttonStyle(.setting).fixedSize()
            Button { desk.answer(request, accept: false) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).contentShape(Circle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).help(tr("Decline")).accessibilityLabel(tr("Decline"))
        }
        .padding(8)
    }
}

private extension AccountNotice {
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

/// A badge's own picture, else the sign for what it is about.
private struct NoticeSign: View {
    let desk: NoticeDesk
    let notice: AccountNotice
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size / 4).fill(Theme.raised)
            Image(systemName: notice.symbol).font(.system(size: size * 0.41)).foregroundStyle(Theme.inkMuted)
            if notice.kind == .badge, let p = notice.picture(api: desk.api) {
                RemoteImage(p, width: size, height: size, contentMode: .fit).padding(size / 8).background(Theme.raised).clipShape(.rect(cornerRadius: size / 4))
            }
        }
        .frame(width: size, height: size)
    }
}

/// One in full (`NotificationDetail`).
private struct NoticeDetail: View {
    let desk: NoticeDesk
    let notice: AccountNotice

    var body: some View {
        let said = notice.said
        VStack(spacing: 14) {
            NoticeSign(desk: desk, notice: notice, size: 60)
            VStack(spacing: 6) {
                Text(said.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                if let t = said.text { Text(t).foregroundStyle(Theme.inkMuted).lineSpacing(2).textSelection(.enabled) }
            }
            if let at = notice.at { Text(at.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: desk.locale))).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle) }
            if notice.kind == .badge, let handle = desk.handle { Button(tr("View badges")) { desk.visit(handle) }.buttonStyle(.settingMain).padding(.top, 4) }
        }
        .font(.system(size: 13)).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
    }
}

private struct NoticeRow: View {
    let desk: NoticeDesk
    let notice: AccountNotice
    let open: () -> Void
    let dismiss: () -> Void
    @State private var over = false

    var body: some View {
        let n = notice, said = n.said
        HStack(alignment: .top, spacing: 10) {
            NoticeSign(desk: desk, notice: n, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(said.title).font(.system(size: 13, weight: n.read ? .regular : .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                if let t = said.text { Text(t).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                if let at = n.at { Text(at, format: .relative(presentation: .named)).font(.system(size: 11)).foregroundStyle(Theme.inkSubtle) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 22).contentShape(Circle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).opacity(over ? 1 : 0).help(tr("Dismiss notification")).accessibilityLabel(tr("Dismiss notification"))
        }
        .padding(8)
        .background(Theme.ink.opacity(over ? 0.06 : 0), in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { over = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: tr("Dismiss notification"), dismiss)
    }

}

/// What a friend sent. Kept or not, the service's copy is taken off.
private struct ShareDetail: View {
    let desk: NoticeDesk
    let notice: AccountNotice
    let back: () -> Void
    @State private var share: SharedCollection?
    @State private var gone = false
    @State private var outcome: SharedCollection.Outcome?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.stack").font(.system(size: 26)).foregroundStyle(Theme.inkMuted).frame(width: 60, height: 60).background(Theme.raised, in: .rect(cornerRadius: 14))
            if let s = share {
                let c = s.collection, names = c.items.prefix(4).map(\.name).joined(separator: " · ")
                VStack(spacing: 5) {
                    Text(c.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    Button(tr("From @{handle}", ["handle": s.from])) { desk.visit(s.from) }.buttonStyle(.plain).foregroundStyle(Theme.inkMuted)
                    Text(titleCount(c.items.count)).foregroundStyle(Theme.inkMuted)
                    if let d = c.description { Text(d).foregroundStyle(Theme.inkMuted) }
                    if !names.isEmpty { Text(names + (c.items.count > 4 ? " …" : "")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle) }
                    if let o = outcome { Text(o == .saved ? tr("Saved to your collections.") : o == .already ? tr("You already have this collection.") : tr("Could not save the collection.")).foregroundStyle(o == .failed ? Theme.danger : Theme.ink).padding(.top, 4) }
                }
            } else if gone { Text(tr("This collection is no longer available.")).foregroundStyle(Theme.inkMuted) } else { ProgressView().controlSize(.small) }
            if let s = share, outcome == nil || outcome == .failed {
                HStack(spacing: 10) {
                    Button(tr("Decline")) { desk.discard(s); desk.dismiss([notice.id]); back() }.buttonStyle(.setting)
                    Button(tr("Save to my collections")) { withAnimation(Motion.quick) { outcome = desk.keep(s) } }.buttonStyle(.settingMain)
                }
            }
        }
        .font(.system(size: 13)).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        .animation(Motion.quick, value: share)
        .task {
            if let id = notice.target { share = await desk.share(id) }
            gone = share == nil
        }
    }
}
