import HarborKit
import SwiftUI

/// The profile at the sidebar's foot: its menu, how it can be reached, and what it was told.
struct FootProfile: View {
    let model: AppModel
    let profile: Profile

    var body: some View {
        let desk = model.extras.social, page = desk.hasPage
        Menu {
            if page {
                Button(tr("View my profile"), systemImage: "person.crop.circle") { if let h = desk.handle { model.openFromSidebar(.profile(h)) } }
                Picker(selection: Binding(get: { desk.presence }, set: { desk.pick($0) })) {
                    ForEach(Presence.allCases, id: \.self) { p in Text(tr(p.label)).tag(p) }
                } label: { Label(tr("Status"), systemImage: "circle.fill") }
                    .pickerStyle(.menu)
                Divider()
            }
            Button(tr("Switch profile"), systemImage: "person.2", action: model.switchProfile)
            if !profile.kid {
                Divider()
                Button(tr("Sign out"), systemImage: "rectangle.portrait.and.arrow.right") { Task { await model.signOut() } }
            }
        } label: {
            HStack(spacing: 8) {
                Avatar(profile: profile, size: 26).presenceDot(page ? desk.presence : nil, size: 26)
                Text(profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(Motion.quick, value: desk.presence)
        .accessibilityLabel(page ? "\(profile.name), \(tr(desk.presence.label))" : profile.name)
    }
}

/// The bell: what the service has to say, and who asks to be a friend (notification-center.tsx).
struct NewsButton: View {
    let model: AppModel
    @State private var open = false

    var body: some View {
        let desk = model.extras.social, n = desk.unseen
        if desk.on {
            Button { open.toggle() } label: {
                Image(systemName: n > 0 ? "bell.badge" : "bell").font(.system(size: 15)).foregroundStyle(n > 0 ? Theme.ink : Theme.inkMuted)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .animation(Motion.quick, value: n)
            .help(tr("Notifications"))
            .accessibilityLabel(tr("Notifications"))
            .accessibilityValue(n > 9 ? "9+" : n > 0 ? "\(n)" : "")
            .popover(isPresented: $open, arrowEdge: .top) { NewsPanel(model: model) { open = false }.environment(\.layoutDirection, model.language == "ar" ? .rightToLeft : .leftToRight) }
            .onChange(of: open) { _, on in if on { Task { await desk.ask() } } else { desk.markRead() } }
            .onChange(of: desk.received) { _, c in
                guard let c else { return }
                open = false
                let note = desk.notes.first { $0.target == c.id }
                desk.received = nil
                model.nextFrame { model.desk.ask { close in ReceivedCollection(model: model, sent: c, note: note, close: close) } }
            }
            .transition(.opacity)
        }
    }
}

private struct NewsPanel: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        let desk = model.extras.social
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(tr("Notifications")).font(.system(size: 15, weight: .semibold))
                Spacer()
                if !desk.notes.isEmpty {
                    Menu {
                        if desk.notes.contains(where: { !$0.read }) { Button(tr("Mark all read"), systemImage: "checkmark", action: desk.markRead) }
                        Button(tr("Clear all"), systemImage: "xmark") { desk.dismiss(desk.notes) }
                    } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 28, height: 28).contentShape(Rectangle()) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(tr("More"))
                }
            }
            .padding(.horizontal, 8)
            if desk.notes.isEmpty, desk.requests.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bell").font(.system(size: 24, weight: .light)).foregroundStyle(Theme.inkSubtle)
                    Text(tr("You are all caught up.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 130).transition(.opacity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !desk.requests.isEmpty {
                            heading(tr("Friend requests"))
                            ForEach(desk.requests) { r in request(r, desk).transition(.opacity) }
                        }
                        if !desk.notes.isEmpty {
                            if !desk.requests.isEmpty { heading(tr("Earlier")).padding(.top, 8) }
                            ForEach(desk.notes) { n in NoteLine(note: n, open: n.kind == "collection-share" ? { desk.open(n) } : nil, dismiss: { desk.dismiss([n]) }).transition(.opacity) }
                        }
                    }
                }
                .frame(maxHeight: 420).fixedSize(horizontal: false, vertical: desk.requests.count + desk.notes.count < 6)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(12).padding(.top, 4).frame(width: 360)
        .preferredColorScheme(.dark)
    }

    private func heading(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 8).padding(.bottom, 2) }

    private func request(_ r: FriendRequest, _ desk: SocialDesk) -> some View {
        HStack(spacing: 10) {
            Button { close(); model.nextFrame { model.openFromSidebar(.profile(r.from.handle)) } } label: {
                HStack(spacing: 10) {
                    FacePicture(address: r.from.avatar, name: r.from.alias, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.from.alias).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                        Text(r.slogan ?? tr("wants to connect")).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(tr("Accept")) { desk.answer(r, yes: true) }.buttonStyle(PillButton(on: true))
            Button(tr("Decline"), systemImage: "xmark") { desk.answer(r, yes: false) }.labelStyle(.iconOnly).buttonStyle(PillButton())
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
    }
}

private struct NoteLine: View {
    let note: SocialNote
    let open: (() -> Void)?
    let dismiss: () -> Void
    @State private var over = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { open?() } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: note.kind == "collection-share" ? "rectangle.stack" : note.kind == "system" ? "megaphone" : "bell").font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
                        .frame(width: 34, height: 34).background(Theme.fillWell, in: .circle)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr(note.words)).font(.system(size: 13.5, weight: note.read ? .regular : .semibold))
                        if let b = note.body { Text(b).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(3) }
                        Text(Self.ago(note.at)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(open == nil)
            Button(tr("Dismiss notification"), systemImage: "xmark", action: dismiss).labelStyle(.iconOnly).buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 24, height: 24).opacity(over ? 1 : 0.35)
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .background(over && open != nil ? Theme.fillWell : .clear, in: .rect(cornerRadius: 10))
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
    }

    static func ago(_ at: Int) -> String {
        let m = max(0, nowMs() - at) / 60_000
        if m < 1 { return tr("just now") }
        if m < 60 { return tr("{n}m ago", ["n": m]) }
        if m < 1440 { return tr("{n}h ago", ["n": m / 60]) }
        return m < 10_080 ? tr("{n}d ago", ["n": m / 1440]) : tr("{n}w ago", ["n": Int((Double(m) / 10_080).rounded())])
    }
}
