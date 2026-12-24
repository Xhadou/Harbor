import AppKit
import HarborKit
import SwiftUI

/// Who somebody in a list is, beside their row once it is stayed on (user-hover-card.tsx).
@MainActor
@Observable
final class FriendPeek {
    struct Card: Equatable { var friend: Friend; var beside: CGRect }
    private(set) var card: Card?
    private(set) var page: SocialProfile?
    private(set) var failed = false
    /// Where the card is, for a press or a scroll beside it.
    @ObservationIgnored var place = CGRect.zero
    @ObservationIgnored private var next: String?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?

    private static var kept: [String: (page: SocialProfile, at: Double)] = [:]
    private static let life = 30_000.0

    func row(_ f: Friend, lit: Bool, service: Social, beside: @escaping () -> CGRect?) {
        if !lit {
            if next == f.id { opening?.cancel(); next = nil }
            if card?.friend.id == f.id { leave() }
            return
        }
        if card?.friend.id == f.id { stay(); return }
        opening?.cancel()
        next = f.id
        opening = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, let rect = beside() else { return }
            self.next = nil
            self.open(f, rect, service)
        }
    }

    func stay() { closing?.cancel(); closing = nil }

    func leave() {
        guard closing == nil else { return }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        opening?.cancel()
        next = nil
        stay()
        reading?.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if card != nil { withAnimation(Motion.quick) { card = nil } }
    }

    private func open(_ f: Friend, _ rect: CGRect, _ service: Social) {
        close()
        let key = f.handle.lowercased(), now = Date().timeIntervalSince1970 * 1000, had = Self.kept[key]
        failed = false
        page = had?.page
        withAnimation(Motion.quick) { card = Card(friend: f, beside: rect) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown]) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let v = e.window?.contentView else { return }
                let p = v.convert(e.locationInWindow, from: nil), at = CGPoint(x: p.x, y: v.isFlipped ? p.y : v.bounds.height - p.y)
                if e.type == .scrollWheel || !self.place.contains(at) { self.close() }
            }
            return e
        }
        if let had, now - had.at < Self.life { return }
        reading = Task { [weak self] in
            let read = try? await service.profile(f.handle)
            guard !Task.isCancelled, let self else { return }
            withAnimation(Motion.quick) {
                if let read {
                    Self.kept[key] = (read, now)
                    self.page = read
                } else if self.page == nil { self.failed = true }
            }
        }
    }
}

/// The card over the page.
struct FriendPeekLayer: View {
    let model: AppModel
    let peek: FriendPeek
    let open: (String) -> Void
    @State private var height: CGFloat = 240
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let width: CGFloat = 300

    var body: some View {
        GeometryReader { g in
            if let c = peek.card {
                let all = g.frame(in: .global), r = c.beside
                let left = r.minX - 10 - Self.width, before = left >= all.minX + 12
                let x = before ? left : min(r.maxX + 10, all.maxX - Self.width - 12)
                let y = max(all.minY + 12, min(r.minY, all.maxY - height - 12))
                card(c.friend)
                    .environment(\.layoutDirection, direction)
                    .frame(width: Self.width)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { height = $0.height; peek.place = $0 }
                    .offset(x: x - all.minX, y: y - all.minY)
                    .id(c.friend.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: before ? 8 : -8)))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func card(_ f: Friend) -> some View {
        let p = peek.page, presence = f.presence
        return Button { peek.close(); open(p?.handle ?? f.handle) } label: {
            VStack(alignment: .leading, spacing: 0) {
                LinearGradient(colors: [Theme.inkSubtle.opacity(0.55), Theme.raised, Theme.elevated], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 72)
                    .overlay { LinearGradient(colors: [.clear, Theme.elevated.opacity(0.95)], startPoint: .top, endPoint: .bottom) }
                VStack(alignment: .leading, spacing: 0) {
                    FacePicture(address: p?.avatar ?? f.avatar, name: p?.alias ?? f.alias, size: 60, presence: presence)
                        .padding(3).background(Theme.elevated, in: .circle).padding(.top, -36).padding(.leading, -3).padding(.bottom, 10)
                    Text(p?.alias ?? f.alias).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("@\(p?.handle ?? f.handle)").font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).lineLimit(1).padding(.top, 2)
                    if let p { said(p, presence).transition(.opacity) } else if peek.failed {
                        Text(tr("Preview unavailable. Click to open profile.")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).padding(.top, 12).transition(.opacity)
                    } else { waiting.transition(.opacity) }
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.elevated)
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.55), radius: 28, y: 16)
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { $0 ? peek.stay() : peek.leave() }
        .panelMenu { FriendMenu(model: model, handle: f.handle, status: p?.friend ?? .friends) }
        .accessibilityLabel(tr("Open @{handle} profile", ["handle": p?.handle ?? f.handle]))
    }

    @ViewBuilder private func said(_ p: SocialProfile, _ presence: Presence) -> some View {
        HStack(spacing: 7) {
            Circle().fill(presence.color).frame(width: 8, height: 8)
            Text(tr(presence.seen))
            if let l = p.location { Text("·").foregroundStyle(Theme.inkSubtle); Text(Countries.flag(l) ?? Countries.name(l)).lineLimit(1).help(Countries.name(l)) }
        }
        .font(.system(size: 12)).foregroundStyle(Theme.inkMuted).padding(.top, 9)
        if let s = p.slogan?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            Text(s).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.top, 11)
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().fill(Theme.fill).frame(width: 96, height: 10)
            Capsule().fill(Theme.fillWell).frame(width: 200, height: 10)
        }
        .padding(.top, 14)
    }
}
