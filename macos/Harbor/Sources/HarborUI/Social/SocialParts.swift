import HarborKit
import SwiftUI

extension SocialDesk {
    /// Why something didn't happen, in words.
    func why(_ e: Error, _ other: String = trKey("Something went wrong. Try again.")) -> String {
        switch e as? SocialFailure {
        case .notFriends: tr("You are not friends with them anymore.")
        case .blocked: tr("Those words aren't allowed here. Change them and try again.")
        case .tooMany: tr("Too many tries. Wait a moment and try again.")
        case .signedOut: tr("Sign in to Harbor again.")
        default: tr(other)
        }
    }

    func standing(_ handle: String, _ was: FriendStatus) -> FriendStatus { standing[handle.lowercased()] ?? was }

    /// Changes how the viewer stands with someone, everywhere it shows.
    @discardableResult
    func turn(_ handle: String, to next: FriendStatus, edge: String? = nil) async -> Bool {
        do {
            switch next {
            case .outgoing: try await service.ask(handle)
            case .friends: guard let edge = edge ?? requests.first(where: { $0.from.handle.lowercased() == handle.lowercased() })?.id else { return false }; try await service.accept(edge)
            case .none: try await service.remove(handle)
            case .incoming: return false
            }
            withAnimation(Motion.quick) { standing[handle.lowercased()] = next }
            if next != .outgoing { edited += 1 }
            return true
        } catch { return false }
    }
}

extension AppModel {
    /// A page asked for outside the places: over whatever is open, once.
    func openFromSidebar(_ page: Page) {
        if center.isOpen { closeSettings() }
        if pages.last?.page != page { open(page, from: nil) }
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        say(tr("Copied"), "doc.on.doc")
    }

    func reportProfile(_ handle: String) {
        let service = extras.social.service
        desk.ask { close in ReportDialog(service: service, handle: handle, close: close) }
    }

    /// Asks before a friend is taken off.
    func unfriend(_ handle: String) {
        let desk = extras.social
        self.desk.ask { close in
            ConfirmDialog(title: tr("Remove friend?"), text: tr("@{handle} will be removed from your friends. You can add them again later.", ["handle": handle]), action: tr("Remove friend"), danger: true, go: { [weak self] in
                if await !desk.turn(handle, to: .none) { self?.say(tr("Something went wrong. Try again."), "exclamationmark.triangle") }
            }, close: close)
        }
    }
}

struct FriendButton: View {
    let model: AppModel
    let handle: String
    let was: FriendStatus
    let edge: String?
    @State private var busy = false
    @State private var over = false
    @State private var failed = false

    var body: some View {
        let desk = model.extras.social, now = desk.standing(handle, was)
        Button {
            switch now {
            case .none: change(.outgoing)
            case .incoming: change(.friends)
            case .outgoing: change(.none)
            case .friends: model.unfriend(handle)
            }
        } label: { Label(word(now), systemImage: symbol(now)).contentTransition(.opacity) }
            .buttonStyle(PillButton(on: now == .none || now == .incoming, large: true))
            .disabled(busy)
            .onHover { over = $0 }
            .animation(Motion.quick, value: now)
            .animation(Motion.quick, value: over)
    }

    private func word(_ s: FriendStatus) -> String {
        if failed { return tr("Try again") }
        return switch s {
        case .none: tr("Add friend")
        case .incoming: tr("Accept request")
        case .outgoing: over ? tr("Cancel request") : tr("Requested")
        case .friends: over ? tr("Remove friend") : tr("Friends")
        }
    }
    private func symbol(_ s: FriendStatus) -> String {
        switch s {
        case .none: "person.badge.plus"
        case .incoming: "checkmark"
        case .outgoing, .friends: over ? "person.badge.minus" : "checkmark"
        }
    }

    private func change(_ next: FriendStatus) {
        busy = true
        Task {
            failed = await !model.extras.social.turn(handle, to: next, edge: edge)
            busy = false
        }
    }
}

struct FriendMenu: View {
    let model: AppModel
    let handle: String
    let status: FriendStatus

    var body: some View {
        let desk = model.extras.social, now = desk.standing(handle, status)
        Button(tr("View profile"), systemImage: "person.crop.circle") { model.open(.profile(handle), from: nil) }
        Button(tr("Copy username"), systemImage: "doc.on.doc") { model.copy("@\(handle)") }
        if handle.lowercased() != desk.handle?.lowercased() {
            Divider()
            if now == .friends { Button(tr("Remove friend"), systemImage: "person.badge.minus", role: .destructive) { model.unfriend(handle) } }
            Button(tr("Report this profile"), systemImage: "flag") { model.reportProfile(handle) }
        }
    }
}

/// Finds people by their name and asks them (add-friends-modal.tsx).
struct AddFriendDialog: View {
    let model: AppModel
    let known: Set<String>
    let close: () -> Void
    @State private var text = ""
    @State private var found: [Friend] = []
    @State private var state = Looking.idle
    @State private var asked: Set<String> = []
    @State private var busy: String?
    @FocusState private var focused: Bool
    enum Looking { case idle, looking, done, failed }

    var body: some View {
        let mine = model.extras.social.handle?.lowercased()
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr("Add friend"), text: tr("Search by handle or name to send a request."))
            SettingField(placeholder: tr("@handle or name"), text: $text, width: 420, focus: $focused)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(found) { f in
                        HStack(spacing: 10) {
                            Button { close(); model.nextFrame { model.open(.profile(f.handle), from: nil) } } label: { PersonLine(person: f, lit: false) }.buttonStyle(.plain)
                                .accessibilityLabel(tr("Open {alias} profile", ["alias": f.alias]))
                            let h = f.handle.lowercased()
                            if h == mine { tag(tr("You")) } else if known.contains(h) { tag(tr("Friends")) } else if asked.contains(h) { tag(tr("Requested")) } else {
                                Button(tr("Add")) { ask(f) }.buttonStyle(.setting).disabled(busy == h)
                            }
                        }
                        .padding(.trailing, 8)
                        .transition(.opacity)
                    }
                    if found.isEmpty { Text(note).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, minHeight: 90).transition(.opacity) }
                }
            }
            .frame(height: 260)
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction) }
        }
        .frame(width: 420)
        .task { focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
        .task(id: text) { await look() }
    }

    private func tag(_ s: String) -> some View { Text(s).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 10) }

    private var note: String {
        switch state {
        case .idle: tr("Start typing to find people.")
        case .looking: tr("Searching...")
        case .done: tr("No one found by that name.")
        case .failed: tr("Something went wrong. Try again.")
        }
    }

    private func look() async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { withAnimation(Motion.quick) { found = []; state = .idle }; return }
        state = .looking
        do {
            try await Task.sleep(for: .milliseconds(300))
            let l = try await model.extras.social.service.search(q)
            try Task.checkCancellation()
            withAnimation(Motion.quick) { found = l; state = .done }
        } catch is CancellationError {
        } catch { if !Task.isCancelled { withAnimation(Motion.quick) { found = []; state = .failed } } }
    }

    private func ask(_ f: Friend) {
        let h = f.handle.lowercased()
        busy = h
        Task {
            if await model.extras.social.turn(h, to: .outgoing) { withAnimation(Motion.quick) { _ = asked.insert(h) } } else { model.say(tr("Could not send request."), "exclamationmark.triangle") }
            busy = nil
        }
    }
}

struct ReportDialog: View {
    let service: Social
    let handle: String
    let close: () -> Void
    @State private var reason: Social.Reason?
    @State private var details = ""
    @State private var busy = false
    @State private var sent = false
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if sent {
                DialogText(title: tr("Thanks. The report was sent."), text: tr("It is reviewed by hand. You will not get a reply."))
                HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.settingMain).keyboardShortcut(.defaultAction) }
            } else {
                DialogText(title: tr("Report this profile"), text: tr("Why are you reporting @{handle}?", ["handle": handle]))
                VStack(spacing: 2) {
                    ForEach(Social.Reason.allCases, id: \.self) { r in
                        Button { reason = r } label: {
                            HStack {
                                Text(tr(r.label)).font(.system(size: 14)).foregroundStyle(Theme.ink)
                                Spacer()
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).opacity(reason == r ? 1 : 0)
                            }
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(reason == r ? Theme.fill : .clear, in: .rect(cornerRadius: Theme.controlRadius))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(reason == r ? .isSelected : [])
                    }
                }
                .animation(Motion.quick, value: reason)
                SettingField(placeholder: tr("Anything we should know (optional)"), text: $details, width: 400, focus: $focused, submit: send)
                if failed { Text(tr("Something went wrong. Try again.")).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity) }
                HStack(spacing: 10) {
                    Spacer()
                    Button(tr("Cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                    Button(tr("Send report"), action: send).buttonStyle(.settingMain).disabled(reason == nil || busy)
                }
            }
        }
        .frame(width: 400)
        .animation(Motion.quick, value: sent)
        .animation(Motion.quick, value: failed)
    }

    private func send() {
        guard let reason, !busy else { return }
        busy = true
        Task {
            do { try await service.report(handle, reason, details); sent = true } catch { failed = true }
            busy = false
        }
    }
}

// MARK: Collections between friends

struct SendCollectionDialog: View {
    let model: AppModel
    let collection: TitleCollection
    let close: () -> Void
    @State private var friends: [Friend]?
    @State private var failed = false
    @State private var picked: String?
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr("Send to a friend"), text: tr("They get a copy. Changes you make later do not reach them."))
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(friends ?? []) { f in
                        Button { picked = f.handle } label: {
                            PersonLine(person: f, lit: picked == f.handle).overlay(alignment: .trailing) {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).padding(.trailing, 14).opacity(picked == f.handle ? 1 : 0)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(picked == f.handle ? .isSelected : [])
                    }
                    if let note { Text(note).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 120).transition(.opacity) }
                    if friends == nil, !failed { ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120) }
                }
            }
            .frame(height: 240)
            if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("Cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Sending...") : tr("Send"), action: send).buttonStyle(.settingMain).keyboardShortcut(.defaultAction).disabled(picked == nil || busy || collection.items.isEmpty)
            }
        }
        .frame(width: 400)
        .animation(Motion.quick, value: picked)
        .animation(Motion.quick, value: problem)
        .task {
            do { let l = try await model.extras.social.service.friends(); withAnimation(Motion.quick) { friends = l } } catch { withAnimation(Motion.quick) { failed = true } }
        }
    }

    private var note: String? {
        if collection.items.isEmpty { return tr("Add a movie or show to this collection first.") }
        if failed { return tr("Could not load your friends.") }
        return friends?.isEmpty == true ? tr("You have no friends yet. Add someone from their profile first.") : nil
    }

    private func send() {
        guard let to = picked, !busy, !collection.items.isEmpty else { return }
        busy = true
        problem = nil
        Task {
            do {
                try await model.extras.social.service.send(collection, to: to)
                model.say(tr("Sent"), "paperplane")
                close()
            } catch SocialFailure.notFriends { problem = tr("You are not friends with them anymore.") } catch SocialFailure.tooMany {
                problem = tr("You have sent a lot of collections today. Try again tomorrow.")
            } catch SocialFailure.blocked { problem = tr("This collection's name or description is not allowed.") } catch { problem = tr("Could not send. Try again.") }
            busy = false
        }
    }
}

/// What a friend sent: its titles, and whether to keep it (collection-share-detail.tsx).
struct ReceivedCollection: View {
    let model: AppModel
    let sent: SentCollection
    let note: SocialNote?
    let close: () -> Void
    @State private var said: String?
    @State private var bad = false

    var body: some View {
        let c = sent.collection
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("From @{handle}", ["handle": sent.handle])).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                DialogText(title: c.name, text: c.description)
                Text(c.items.count == 1 ? tr("{n} title", ["n": 1]) : tr("{n} titles", ["n": c.items.count])).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(c.items) { i in
                        CardPicture(i.poster, width: 84, height: 126).frame(width: 84, height: 126).background(Theme.elevated).clipShape(.rect(cornerRadius: 8)).help(i.name).accessibilityLabel(i.name)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 126)
            if let said { Text(said).font(.system(size: 13)).foregroundStyle(bad ? Theme.danger : Theme.inkMuted).transition(.opacity) }
            HStack(spacing: 10) {
                Spacer()
                if said == nil || bad {
                    Button(tr("Decline"), action: decline).buttonStyle(.setting)
                    Button(tr("Save to my collections"), action: keep).buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
                } else { Button(tr("Close"), action: close).buttonStyle(.settingMain).keyboardShortcut(.defaultAction) }
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: said)
        .background { Button("", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private func gone() {
        if let note { model.extras.social.dismiss([note]) }
        let id = sent.id, service = model.extras.social.service
        Task { try? await service.discard(id) }
    }

    private func keep() {
        do {
            let new = try model.keepSent(sent)
            bad = false
            said = new ? tr("Saved to your collections.") : tr("You already have this collection.")
            gone()
        } catch { bad = true; said = tr("Could not save the collection.") }
    }

    private func decline() { gone(); close() }
}
