import AppKit
import HarborKit
import SwiftUI

/// Watch Together (together-modal.tsx): a room to start or join; in one, its code, who is there,
/// the chat and what the host may set. The same out of the window's button and over the film.
struct PartyPanel: View {
    let party: Party
    @State private var name = ""
    @State private var code = ""
    @State private var refused = false
    @State private var link = false
    @State private var copied = false
    @State private var options = false
    @FocusState private var naming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: link ? tr("Invite via link") : tr("Watch together")) {
                if party.joined || link { Chip(title: link ? tr("Back") : tr("Invite")) { withAnimation(Motion.quick) { link.toggle() } } }
            }
            PanelList(most: 560) {
                VStack(alignment: .leading, spacing: 14) {
                    if link { invite.transition(.opacity) }
                    else if party.joined { room.transition(.opacity) }
                    else if party.relay.isEmpty { relay.transition(.opacity) }
                    else { door.transition(.opacity) }
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
                .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: party.joined)
            }
        }
        .foregroundStyle(Theme.ink)
        .onAppear { name = party.name }
        .onDisappear { party.rename(name) }
    }

    // MARK: Before a room

    private var relay: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Watch Together needs a relay.")).font(.system(size: 14, weight: .semibold))
            note("A relay is a tiny Cloudflare Worker that passes play/pause/seek messages between you and your friends. No video data ever touches it. Deploy your own in one click (free tier is plenty), or paste a friend's invite link to use theirs.")
            joinField(tr("Paste invite link"))
            failure
        }
    }

    private var door: some View {
        let connecting = party.room.phase == .connecting
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                label(tr("Your name"))
                TextField("", text: $name).textFieldStyle(.plain).font(.system(size: 13)).focused($naming).well()
                    .onChange(of: name) { _, n in if n.count > 32 { name = String(n.prefix(32)) } }
                    .onChange(of: naming) { _, on in if !on { party.rename(name) } }
            }
            wide(connecting ? tr("Starting…") : tr("Start a new room"), icon: connecting ? nil : "plus", bright: true, busy: connecting) { party.rename(name); party.start() }
                .disabled(connecting)
            HStack(spacing: 10) {
                PanelLine()
                Text(tr("or join")).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).fixedSize()
                PanelLine()
            }
            VStack(alignment: .leading, spacing: 6) {
                joinField("ABCD23")
                Text(tr("or paste an invite link")).font(Typeface.caption).foregroundStyle(.white.opacity(0.55))
            }
            failure
        }
    }

    private func joinField(_ prompt: String) -> some View {
        HStack(spacing: 8) {
            TextField(prompt, text: $code).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).well()
                .onChange(of: code) { _, c in
                    refused = false
                    if c.count <= RoomCode.length, !c.contains("/"), c != c.uppercased() { code = c.uppercased() }
                }
                .onSubmit(join)
            Chip(title: tr("Join"), on: !code.isEmpty, action: join)
        }
    }

    private func join() {
        party.rename(name)
        withAnimation(Motion.quick) { refused = !party.join(code) }
        if !refused { code = "" }
    }

    @ViewBuilder private var failure: some View {
        if refused { note("That isn't a room code or an invite link.") }
        if case .failed(let why) = party.room.phase {
            HStack(alignment: .top, spacing: 10) {
                Text(Self.words(why)).font(Typeface.small).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Chip(title: tr("Try again")) { party.retry() }
            }
            .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
            .transition(.opacity)
        }
    }

    private static func words(_ why: RoomFailure) -> String {
        switch why {
        case .overLimit: tr("The watch together relay is over its daily limit right now. Try again later, or point it at another relay in Settings.")
        case .refused: tr("The relay is reachable but refused the room, most likely over its daily limit. Try again later, or switch relays in Settings.")
        case .answered(let n): tr("The relay returned an error (HTTP {n}). Check the relay URL in Settings.", ["n": n])
        case .unreachable: tr("The watch together relay is unreachable. Check the relay URL in Settings or your connection.")
        case .said(let text): text
        }
    }

    // MARK: In a room

    @ViewBuilder private var room: some View {
        let snapshot = party.room
        if RoomSettings.outdated(relay: party.relay, version: snapshot.relayVersion) {
            oldRelay
        }
        if party.canReturn, let film = snapshot.state?.film { back(film) }
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                label(tr("Room code"))
                Text(snapshot.room ?? "").font(.system(size: 24, weight: .bold, design: .monospaced)).kerning(3).textSelection(.enabled)
            }
            Spacer()
            IconChip(icon: copied ? "checkmark" : "doc.on.doc", label: tr("Copy room code")) { copy(snapshot.room ?? "") }.contentTransition(.symbolEffect(.replace))
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
        VStack(alignment: .leading, spacing: 8) {
            label(tr("{n} watching", ["n": snapshot.people.count]))
            ForEach(party.people) { p in
                HStack(spacing: 9) {
                    PersonFace(person: p, size: 24)
                    Text(p.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if p.id == snapshot.host { Image(systemName: "crown.fill").font(.system(size: 10)).foregroundStyle(Color(hex: 0xFACC15)).accessibilityLabel(tr("Host")) }
                    Spacer(minLength: 0)
                }
                .opacity(p.away ? 0.5 : 1)
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: snapshot.people)
        ChatList(party: party)
        PanelLine()
        VStack(spacing: 10) {
            if party.hosting { hostOptions }
            choice("clock.arrow.circlepath", tr("Keep chat history open"), tr("Shows earlier messages over the video"), "togetherChatHistoryOpen", party.settings.historyOpen)
            choice("cursorarrow", tr("Show cursors"), "", "togetherShareCursors", party.settings.pointers)
        }
        wide(tr("Leave room"), icon: "rectangle.portrait.and.arrow.right", bright: false) { withAnimation(Motion.quick) { party.leave() } }
    }

    /// Harbor's own relay is kept new by Harbor; this one is for its owner to deploy again (relay-update-banner.tsx).
    private var oldRelay: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.arrow.circlepath").font(.system(size: 14, weight: .medium)).foregroundStyle(Color(hex: 0xF5B83D)).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Relay outdated. Your self-hosted relay is running an older version.")).font(.system(size: 13, weight: .semibold))
                    note("Redeploy it to get the latest Watch Together fixes. Harbor's public relay updates on its own.")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            // Over a film there is no Settings to go to.
            if party.app.canOpenSettings {
                Chip(title: tr("Open relay settings")) {
                    let app = party.app
                    party.panelOpen = false
                    if app.center.isOpen { app.center.show(page: "relay", tab: nil) } else { app.openSettings(page: "relay") }
                }
                .padding(.leading, 27)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
    }

    private func back(_ film: RoomFilm) -> some View {
        Button { party.returnToFilm() } label: {
            HStack(spacing: 11) {
                RemoteImage(film.poster, width: 36, height: 54).frame(width: 36, height: 54).background(.white.opacity(0.1)).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    label(tr("Now watching"))
                    Text(film.title ?? tr("Untitled")).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let e = film.episode?.shown { Text(tr("S{s} E{e}", ["s": e.season, "e": e.episode])).font(Typeface.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 14))
            }
            .padding(10).padding(.trailing, 6)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var hostOptions: some View {
        let s = party.settings, holds = party.room.knowsStatus
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Motion.quick) { options.toggle() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "crown").font(.system(size: 13)).frame(width: 18).foregroundStyle(.white.opacity(0.75))
                    Text(tr("Host options")).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).rotationEffect(.degrees(options ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if options {
                VStack(alignment: .leading, spacing: 10) {
                    choice("checklist", tr("Guests pick their own source"), tr("Prompts guests to choose instead of auto-matching"), "togetherGuestsPick", s.guestsPick)
                    choice("play.circle", tr("Start when everyone is ready"), tr("Counts down, then plays for the room"), "togetherAutoStart", s.autoStart)
                    choice("lock", tr("Only I control playback"), tr("Guests can't play, pause or skip"), "togetherHostOnlyControls", s.hostOnly)
                    let now = holds ? s.drop : .keepPlaying
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "wifi.slash").font(.system(size: 13)).frame(width: 18).foregroundStyle(.white.opacity(0.75)).padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("When someone drops")).font(.system(size: 13, weight: .medium))
                            Text(holds ? Self.hint(now) : tr("Update your relay to use this")).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                            Picker("", selection: Binding(get: { now }, set: { party.app.change("togetherDropPolicy", .string($0.rawValue)) })) {
                                ForEach(DropPolicy.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
                            }
                            .pickerStyle(.segmented).labelsHidden().disabled(!holds).padding(.top, 4)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private static func name(_ p: DropPolicy) -> String {
        switch p {
        case .keepPlaying: tr("Keep playing")
        case .auto: tr("Automatic")
        case .always: tr("Always wait")
        }
    }

    private static func hint(_ p: DropPolicy) -> String {
        switch p {
        case .keepPlaying: tr("Everyone else carries on")
        case .auto: tr("Pauses and waits in rooms of up to 3 people")
        case .always: tr("Pauses and waits up to 2 minutes for them to rejoin")
        }
    }

    private func choice(_ icon: String, _ title: String, _ detail: String, _ key: String, _ on: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 18).foregroundStyle(.white.opacity(0.75))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 6)
            Toggle(title, isOn: Binding(get: { on }, set: { party.app.change(key, .bool($0)) })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }

    // MARK: The link

    private var invite: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let code = party.room.room, party.joined {
                let url = RoomLink(relay: party.client?.relay ?? party.relay, room: code).url
                label(tr("Invite link"))
                Text(url).font(.system(size: 11, design: .monospaced)).lineLimit(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.1)))
                wide(copied ? tr("Link copied") : tr("Copy invite link"), icon: copied ? "checkmark" : "link", bright: true) { copy(url) }
                note("Anyone who opens this link in Harbor gets the relay URL and room code set automatically.")
            } else {
                Text(tr("Start a room first.")).font(.system(size: 14, weight: .semibold))
                note("Once you're in a room you can copy a link that joins anyone instantly: it sets the relay URL and the room code in one click.")
            }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(Motion.quick) { copied = true }
        Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation(Motion.quick) { copied = false } }
    }

    // MARK: Pieces

    private func label(_ text: String) -> some View { Text(text).font(Typeface.caption.weight(.medium)).foregroundStyle(.white.opacity(0.55)) }
    private func note(_ text: String) -> some View { Text(tr(text)).font(Typeface.small).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true) }

    private func wide(_ title: String, icon: String?, bright: Bool, busy: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) }
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity).frame(height: 36)
            .foregroundStyle(bright ? .black : .white)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(bright ? 0.95 : 0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The words `note` is given, for the list of strings.
    private static let notes = [
        trKey("A relay is a tiny Cloudflare Worker that passes play/pause/seek messages between you and your friends. No video data ever touches it. Deploy your own in one click (free tier is plenty), or paste a friend's invite link to use theirs."),
        trKey("That isn't a room code or an invite link."),
        trKey("Redeploy it to get the latest Watch Together fixes. Harbor's public relay updates on its own."),
        trKey("Anyone who opens this link in Harbor gets the relay URL and room code set automatically."),
        trKey("Once you're in a room you can copy a link that joins anyone instantly: it sets the relay URL and the room code in one click."),
    ]
}

private extension View {
    func well() -> some View { padding(.horizontal, 11).frame(height: 34).background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.1))) }
}

private struct ChatList: View {
    let party: Party
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Chat")).font(Typeface.caption.weight(.medium)).foregroundStyle(.white.opacity(0.55))
            if party.chat.isEmpty { Text(tr("Say hi.")).font(Typeface.small).foregroundStyle(.white.opacity(0.5)) } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(party.chat) { m in
                            let person = party.room.people.first { $0.id == m.from } ?? RoomPerson(id: m.from, name: m.name)
                            HStack(alignment: .top, spacing: 8) {
                                PersonFace(person: person, size: 18)
                                Text("\(Text(m.name).fontWeight(.semibold).foregroundStyle(PersonFace.tint(person)))  \(m.text)").font(.system(size: 12)).textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .defaultScrollAnchor(.bottom)
                .frame(maxHeight: 130)
                .fixedSize(horizontal: false, vertical: party.chat.count < 5)
            }
            HStack(spacing: 8) {
                TextField(tr("Message"), text: $draft).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(send).well()
                IconChip(icon: "paperplane.fill", label: tr("Send"), on: !draft.isEmpty, action: send)
            }
        }
    }

    private func send() { party.say(draft); draft = "" }
}

// MARK: The window's button

/// In the window's corner once there is a relay or a room, with the room's code and who is in it.
struct PartyButton: View {
    let party: Party

    var body: some View {
        Button { party.panelOpen.toggle() } label: {
            HStack(spacing: 7) {
                if party.joined {
                    HStack(spacing: 3) { ForEach(party.people.prefix(3)) { PersonFace(person: $0, size: 20) } }
                    Text(party.room.room ?? "").font(.system(size: 12, weight: .semibold, design: .monospaced))
                } else { Image(systemName: "person.2") }
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, party.joined ? 12 : 0)
            .frame(minWidth: 36).frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .help(tr("Watch Together"))
        .accessibilityLabel(tr("Watch Together"))
        .panelPopover(isPresented: Binding(get: { party.panelOpen }, set: { party.panelOpen = $0 })) {
            PartyPanel(party: party).frame(width: 340).preferredColorScheme(.dark)
        }
    }

    static func shown(_ party: Party) -> Bool { party.available && (!party.relay.isEmpty || party.joined || party.panelOpen) }
}

/// Its place in the window's corner, on every page.
struct PartyCorner: View {
    let model: AppModel

    var body: some View {
        let party = model.extras.party, on = model.active?.kid == false && !model.covered && PartyButton.shown(party)
        ZStack { if on { PartyButton(party: party).transition(.opacity) } }
            .animation(Motion.quick, value: on)
            // Read the other way than the Mac, this side is the one with the window's buttons.
            .padding(.top, 12 + Chrome.shared.bar).padding(.trailing, model.language == "ar" ? Chrome.afterLights : 20)
    }
}
