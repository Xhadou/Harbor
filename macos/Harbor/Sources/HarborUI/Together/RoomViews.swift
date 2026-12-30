import HarborKit
import HarborPlayer
import SwiftUI

/// What a watch party puts over the film (room-layer.tsx): the lobby, who is here, what was said,
/// and why playback holds.
struct RoomLayer: View {
    let model: PlayerModel
    let party: Party
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        if let room = model.room {
            let on = room.inRoom && !model.tools.editing && !model.tools.askLeave
            let draws = on && model.tools.drawing && !room.inLobby
            ZStack {
                if on, !model.cast.onScreen { RoomStrokes(model: model, party: party) }
                if draws { DrawSurface(model: model, party: party) }
                if on {
                    corners.transition(.opacity)
                    ReactionsRising(party: party, left: !model.layout[.chat].isLeft).transition(.opacity)
                }
                if on, room.inLobby, model.failure == nil { Lobby(model: model, party: party, room: room).transition(lobby) }
                notices(room, on: on && !room.inLobby)
                if on, !room.inLobby { MismatchChip(model: model, party: party) }
                // The invitation to it says the same, and offers to go along.
                if let other = room.elsewhere, on, party.call == nil { elsewhere(other.title, room).transition(rise(.bottom)) }
            }
            // Drawing is for others to see.
            .onChange(of: party.shared && !model.cast.onScreen) { _, can in if !can { model.tools.draw(false) } }
            .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: on)
            .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: room.inLobby)
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: room.elsewhere?.title)
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: party.call == nil)
        }
    }

    /// The people and the chat, each in the corner the viewer gave it; one above the other in the same one.
    @ViewBuilder private var corners: some View {
        let faces = model.layout[.avatars], chat = model.layout[.chat]
        let people = PersonDock(model: model, party: party, left: faces.isLeft).environment(\.layoutDirection, direction)
        let talk = ChatOverFilm(model: model, party: party, left: chat.isLeft).environment(\.layoutDirection, direction)
        ZStack {
            if !faces.hidden, faces.corner == chat.corner {
                VStack(alignment: faces.isLeft ? .leading : .trailing, spacing: 12) { people; talk }.modifier(InCorner(model: model, place: chat))
            } else {
                if !faces.hidden { people.modifier(InCorner(model: model, place: faces)) }
                talk.modifier(InCorner(model: model, place: chat))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private struct InCorner: ViewModifier {
        let model: PlayerModel
        let place: PlayerLayout.Placement
        func body(content: Content) -> some View {
            // Above the bar while it is up.
            let low = model.controlsShown && !model.inLobby && !model.tools.drawing
            content
                .padding(.horizontal, 28)
                .padding(place.isTop ? .top : .bottom, place.isTop ? (PlayerModel.isFullScreen ? 78 : 62) : low ? max(176, (place.isLeft ? model.bars.left : model.bars.right) + 14) : 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place.alignment)
                .animation(Motion.quick, value: low)
        }
    }

    private var lobby: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)) }
    private func rise(_ edge: UnitPoint) -> AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: edge)) }

    private func notices(_ room: RoomPlayback, on: Bool) -> some View {
        let hold = on ? room.hold : nil, notice = on ? room.notice : nil
        return VStack(spacing: 8) {
            if let hold { HoldPill(hold: hold, goOn: goOn(hold, room)).id(hold.kind).transition(rise(.top)) }
            if let notice {
                Text(Self.words(notice)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9).darkGlass(in: .capsule)
                    .id(notice).transition(rise(.top))
            }
        }
        .padding(.top, 84)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: hold)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: notice)
    }

    private func goOn(_ hold: RoomPlayback.Hold, _ room: RoomPlayback) -> (() -> Void)? {
        switch hold {
        case .hostAway: { room.keepWatching() }
        case .loading, .reconnecting: room.isHost ? { room.stopWaiting() } : nil
        case .countdown, .hostLoading: nil
        }
    }

    static func words(_ n: RoomPlayback.Notice) -> String {
        switch n {
        case .did(let name, .pause, _): tr("{name} paused", ["name": name])
        case .did(let name, .play, _): tr("{name} resumed", ["name": name])
        case .did(let name, .seek, let to?): tr("{name} skipped to {time}", ["name": name, "time": clockText(to)])
        case .did(let name, .seek, nil): tr("{name} skipped", ["name": name])
        case .locked(let name): tr("{name} locked playback", ["name": name])
        case .unlocked(let name): tr("{name} unlocked playback", ["name": name])
        case .onlyHost(let name): tr("Only {name} can control playback", ["name": name])
        }
    }

    private func elsewhere(_ title: String?, _ room: RoomPlayback) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Now watching")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            Text(title ?? tr("Something else")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text(tr("Pick it from the home view to follow.")).font(Typeface.small).foregroundStyle(.white.opacity(0.7))
            Chip(title: tr("Dismiss")) { withAnimation(Motion.quick) { room.dismissElsewhere() } }.padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(16).frame(width: 290, alignment: .leading)
        .darkGlass(in: .rect(cornerRadius: 16))
        .padding(.bottom, model.controlsShown ? 190 : 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// "Ann, Ben and Cem" in the app's language.
@MainActor func nameList(_ names: [String]) -> String {
    let f = ListFormatter()
    f.locale = Locale(identifier: Words.current.language)
    return f.string(from: names) ?? names.joined(separator: ", ")
}

private extension RoomPlayback.Hold {
    var kind: Int {
        switch self {
        case .countdown: 0
        case .hostLoading: 1
        case .hostAway: 2
        case .loading: 3
        case .reconnecting: 4
        }
    }
}

/// Whole seconds until a moment, at least one.
private func left(_ at: Double, _ now: Date) -> Int { max(1, Int(((at - now.timeIntervalSince1970 * 1000) / 1000).rounded(.up))) }

private struct HoldPill: View {
    let hold: RoomPlayback.Hold
    var goOn: (() -> Void)?
    /// Every skip has the host load for a moment; only a real wait is worth a word.
    @State private var shown = false

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(.white)
            TimelineView(.periodic(from: .now, by: 0.2)) { t in Text(words(t.date)).font(.system(size: 13, weight: .medium)).monospacedDigit().lineLimit(1) }
            if let goOn { Chip(title: tr("Keep watching"), action: goOn) }
        }
        .foregroundStyle(.white)
        .padding(.leading, 14).padding(.trailing, goOn == nil ? 16 : 7).frame(height: 40)
        .darkGlass(in: .capsule)
        .opacity(shown ? 1 : 0)
        .task {
            if case .hostLoading = hold { try? await Task.sleep(for: .milliseconds(500)) }
            withAnimation(Motion.quick) { shown = true }
        }
    }

    private func words(_ now: Date) -> String {
        switch hold {
        case .countdown(let at): tr("Starting together in {n}…", ["n": left(at, now)])
        case .hostLoading(let name): tr("Waiting for {name} to load…", ["name": name])
        case .hostAway(let name): tr("{name} lost connection. Waiting for them to come back…", ["name": name])
        case .loading(let names): tr("Waiting for {names} to load…", ["names": nameList(names)])
        case .reconnecting(let names): tr("Waiting for {names} to reconnect…", ["names": nameList(names)])
        }
    }
}

// MARK: The host's source

/// The release the host has on, over the sources of the same film (host-source-banner.tsx).
struct HostSource: View {
    let source: RoomSource
    var small = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "crown.fill").font(.system(size: small ? 12 : 14)).foregroundStyle(Color(hex: 0xFACC15))
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Host is watching")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                Text(source.title ?? tr("Unknown release")).font(.system(size: small ? 12.5 : 14, weight: .medium)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(facts).font(Typeface.small).monospacedDigit().foregroundStyle(.white.opacity(0.6)).lineLimit(1).layoutPriority(1)
        }
        .padding(.horizontal, small ? 14 : 18).padding(.vertical, small ? 9 : 13)
        .background(RoundedRectangle(cornerRadius: small ? 12 : 16).fill(.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }

    private var facts: String {
        [source.resolution ?? "", source.sizeBytes.map { DownloadText.size(Int64($0)) } ?? "", source.durationSec.map(clockText) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// How near a source is to the host's.
struct HostMatch: View {
    let match: RoomSource.Closeness?
    var long = false

    var body: some View {
        if let match {
            let same = match == .same
            Text(same ? (long ? tr("Same file as host") : tr("Same file")) : (long ? tr("Close match to host") : tr("Close match")))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(same ? .black : .white.opacity(0.75))
                .padding(.horizontal, 8).frame(height: 20)
                .background(Capsule().fill(.white.opacity(same ? 0.92 : 0.13)))
                .fixedSize()
        }
    }
}

// MARK: The lobby

private struct Lobby: View {
    let model: PlayerModel
    let party: Party
    let room: RoomPlayback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let people = party.people, waiting = people.filter { !$0.ready }
        ZStack {
            Color.black.opacity(0.62).contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 0) {
                Image(systemName: "popcorn.fill")
                    .font(.system(size: 52)).foregroundStyle(.white.opacity(0.92))
                    .symbolEffect(.breathe, isActive: !reduceMotion)
                    .frame(height: 76)
                Text(room.isHost ? tr("Ready when you are") : tr("Waiting for the host to start")).font(.system(size: 26, weight: .bold)).padding(.top, 14)
                Text(line(waiting)).font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.top, 8)
                HStack(spacing: 8) { ForEach(people) { p in tag(p) } }.padding(.top, 22)
                buttons(waiting.count).padding(.top, 28)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: 560)
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: people)
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: room.slow)
        }
        .overlay(alignment: .topLeading) { BackButton(action: { model.close() }) }
    }

    private func line(_ waiting: [RoomPerson]) -> String {
        if !room.isHost { return tr("The host starts playback for the whole room.") }
        return waiting.isEmpty ? tr("Everyone is loaded in. Press play to start watching.") : tr("Loading on {names}…", ["names": nameList(waiting.map(\.name))])
    }

    private func tag(_ p: RoomPerson) -> some View {
        let slow = room.slow.contains(p.id)
        return HStack(spacing: 8) {
            PersonFace(person: p, size: 24)
            Text(p.name + (p.id == party.id ? tr(" (you)") : "") + (!p.ready && slow ? tr(" · still loading") : "")).font(.system(size: 13, weight: .medium)).lineLimit(1)
            ZStack {
                if p.ready { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).transition(.opacity.combined(with: .scale(scale: 0.5))) } else { ProgressView().controlSize(.small).tint(.white).scaleEffect(0.85).transition(.opacity) }
            }
            .frame(width: 16, height: 16)
        }
        .padding(.leading, 6).padding(.trailing, 12).frame(height: 36)
        .background(Capsule().fill(.white.opacity(p.ready ? 0.16 : 0.09)))
    }

    private func buttons(_ waiting: Int) -> some View {
        HStack(spacing: 12) {
            if room.isHost {
                pill(waiting == 0 ? tr("Start watching") : tr("Start anyway ({n} still loading)", ["n": waiting]), bright: true) { room.start() }
                if let at = room.autoStartAt {
                    TimelineView(.periodic(from: .now, by: 0.2)) { t in pill(tr("Starting in {n}… Cancel", ["n": left(at, t.date)]), bright: false) { room.cancelAutoStart() } }
                        .transition(.opacity)
                }
            } else if room.mayStartAlone { pill(tr("Play without sync"), bright: false) { room.startAlone() }.transition(.opacity) }
            pill(tr("Leave"), bright: false) { model.close() }
        }
        .animation(Motion.quick, value: room.autoStartAt == nil)
        .animation(Motion.quick, value: room.mayStartAlone)
    }

    private func pill(_ title: String, bright: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .padding(.horizontal, 22).frame(height: 44)
                .foregroundStyle(bright ? .black : .white)
                .background(Capsule().fill(.white.opacity(bright ? 1 : 0.15)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: People

/// A person's picture, or the first letter of their name on their colour.
struct PersonFace: View {
    let person: RoomPerson
    var size: CGFloat = 20

    var body: some View {
        let tint = Self.tint(person)
        ZStack {
            Circle().fill(tint)
            Text(person.name.prefix(1).uppercased()).font(.system(size: max(9, size * 0.45), weight: .bold, design: .rounded)).foregroundStyle(.black.opacity(0.75))
            if let a = person.avatar { RemoteImage(a, width: size, height: size).frame(width: size, height: size).clipShape(Circle()) }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(person.name)
    }

    static func tint(_ p: RoomPerson) -> Color { tint(p.color, name: p.name) }
    static func tint(_ color: String?, name: String) -> Color {
        if let c = color, c.hasPrefix("#") { return Color(css: c) }
        return Color(lightness: 0.78, chroma: 0.13, hue: Double(RoomLook.hue(name)))
    }
}

extension Color {
    /// `oklch()`, which the released app writes its people's colours in.
    init(lightness l: Double, chroma: Double, hue: Double) {
        let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3), y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3), z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        self.init(.sRGBLinear, red: max(0, 4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z),
                  green: max(0, -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z), blue: max(0, -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z))
    }
}

/// Everyone at the top right, with a mark on whoever leads, paused, loads, drifts or is gone
/// (avatar-dock.tsx). Shown with the controls, and whenever someone needs a look.
private struct PersonDock: View {
    let model: PlayerModel
    let party: Party
    let left: Bool
    @State private var over: String?

    var body: some View {
        let people = party.people, pauser = party.room.state?.pausedBy
        let shown = !model.tools.locked && (model.controlsShown || people.contains { p in
            p.id != party.id && (party.isAway(p) || party.leftFilm(p) || p.id == pauser || !p.ready || health(p).needsAttention)
        })
        VStack(alignment: left ? .leading : .trailing, spacing: 8) {
            HStack(spacing: 10) { ForEach(people) { p in face(p, pauser: pauser) } }
            if let p = people.first(where: { $0.id == over }) {
                Text(words(p, pauser: pauser)).font(Typeface.small.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 11).padding(.vertical, 6).darkGlass(in: .capsule)
                    .transition(.opacity)
            }
        }
        .opacity(shown && !(model.room?.inLobby ?? false) ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: shown)
        .animation(Motion.quick, value: people)
        .animation(Motion.quick, value: pauser)
        .animation(.easeOut(duration: 0.14), value: over)
    }

    private func health(_ p: RoomPerson) -> RoomHealth { RoomHealth(loading: party.room.loading.contains(p.id), offset: party.room.offsets[p.id]) }

    private func face(_ p: RoomPerson, pauser: String?) -> some View {
        let away = party.isAway(p), out = party.leftFilm(p), paused = p.id == pauser, h = health(p)
        return PersonFace(person: p, size: 38)
            .saturation(away || out ? 0.2 : 1)
            .opacity(away || out || paused || !p.ready ? 0.55 : 1)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
            .overlay(alignment: .bottomTrailing) {
                Group {
                    if out { mark("door.left.hand.open") }
                    else if paused { mark("pause.fill") }
                    else if away { mark("wifi.slash") }
                    else if h == .loading { ProgressView().controlSize(.mini).tint(.white).frame(width: 18, height: 18).background(Circle().fill(.black.opacity(0.8))) }
                    else if case .behind(let s) = h { drift(tr("−{n}s", ["n": s])) }
                    else if case .ahead(let s) = h { drift(tr("+{n}s", ["n": s])) }
                }
                .offset(x: 4, y: 4).transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
            .overlay(alignment: .topLeading) {
                if p.id == party.room.host { Image(systemName: "crown.fill").font(.system(size: 10)).foregroundStyle(Color(hex: 0xFACC15)).shadow(color: .black.opacity(0.8), radius: 2).rotationEffect(.degrees(-24)).offset(x: -3, y: -6).accessibilityLabel(tr("Host")) }
            }
            .onHover { over = $0 ? p.id : over == p.id ? nil : over }
    }

    private func mark(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Circle().fill(.black.opacity(0.8)))
    }

    private func drift(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(.white).padding(.horizontal, 5).frame(height: 16).background(Capsule().fill(.black.opacity(0.8)))
    }

    private func words(_ p: RoomPerson, pauser: String?) -> String {
        var s = p.name
        if p.id == party.id { s += tr(" · you") }
        if p.id == party.room.host { s += tr(" · host") }
        if party.isAway(p) { s += tr(" · away") }
        if p.id == pauser { s += tr(" · paused") }
        if party.leftFilm(p) { s += tr(" · left the video") }
        switch health(p) {
        case .inSync: break
        case .loading: s += tr(" · loading")
        case .behind(let n): s += tr(" · {n}s behind", ["n": n])
        case .ahead(let n): s += tr(" · {n}s ahead", ["n": n])
        }
        return s
    }
}

// MARK: Chat

/// The last things said, at the bottom left; T writes, and the clock keeps the history open (chat-overlay.tsx).
private struct ChatOverFilm: View {
    let model: PlayerModel
    let party: Party
    let left: Bool
    @State private var draft = ""
    @State private var reactedAt = Date()
    @FocusState private var writing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tools: PlayerTools { model.tools }
    /// The chat is put away; what else stands in its line stays.
    private var silent: Bool { model.layout[.chat].hidden }

    var body: some View {
        let history = tools.history || party.settings.historyOpen
        let list = RoomMessage.overFilm(party.chat, now: party.now, history: history)
        let low = model.controlsShown && !model.inLobby && !tools.drawing
        let bar = (low || tools.writing || tools.reacting || tools.drawing && !model.inLobby) && !tools.locked
        VStack(alignment: left ? .leading : .trailing, spacing: 10) {
            if !silent { messages(list, history: history) }
            if bar { foot.transition(.opacity) }
        }
        .frame(width: 330, alignment: left ? .bottomLeading : .bottomTrailing)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: list)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: bar)
        .onChange(of: tools.writing) { _, on in if on { draft = ""; writing = true } }
        .onChange(of: writing) { _, on in if !on, tools.writing { tools.set { tools.writing = false } } }
        // An empty line puts itself away.
        .task(id: "\(tools.writing)\(draft)") {
            guard tools.writing, draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled { tools.set { tools.writing = false } }
        }
        .task(id: reactedAt) {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, tools.reacting { tools.set { tools.reacting = false } }
        }
    }

    @ViewBuilder private func messages(_ list: [RoomMessage], history: Bool) -> some View {
        let stack = VStack(alignment: left ? .leading : .trailing, spacing: 5) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, m in
                Bubble(party: party, message: m, follows: RoomMessage.follows(m, i > 0 ? list[i - 1] : nil))
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
            }
        }
        .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
        if history {
            ScrollView(.vertical) { stack }
                .defaultScrollAnchor(.bottom)
                .scrollIndicators(.never)
                .frame(maxHeight: 280)
                .fixedSize(horizontal: false, vertical: list.count < 6)
        } else { stack.allowsHitTesting(false) }
    }

    @ViewBuilder private var foot: some View {
        if tools.writing {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                TextField(tr("Say something…"), text: $draft).textFieldStyle(.plain).font(.system(size: 13)).focused($writing)
                    .onSubmit { party.say(draft); draft = ""; tools.set { tools.writing = false } }
                    .onChange(of: draft) { _, d in if d.count > 300 { draft = String(d.prefix(300)) } }
                IconChip(icon: "paperplane.fill", label: tr("Send"), on: !draft.isEmpty) { party.say(draft); draft = ""; tools.set { tools.writing = false } }
            }
            .foregroundStyle(.white)
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 40)
            .darkGlass(in: .capsule)
            .onTapGesture {}
        } else {
            HStack(spacing: 6) {
                if !silent {
                    Button { tools.set { tools.writing = true } } label: {
                        Label(tr("Press T"), systemImage: "bubble.left.fill").font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 28)
                            .background(Capsule().fill(.white.opacity(0.14))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if party.room.social {
                    IconChip(icon: "face.smiling", label: tr("React"), on: tools.reacting) { reactedAt = Date(); tools.set { tools.reacting.toggle() } }
                }
                if !silent, !party.chat.isEmpty, !party.settings.historyOpen {
                    IconChip(icon: "clock.arrow.circlepath", label: tr("Chat history"), on: tools.history) { tools.set { tools.history.toggle() } }
                }
                if party.shared, !model.cast.onScreen {
                    IconChip(icon: tools.drawing ? "pencil.slash" : "pencil", label: tools.drawing ? tr("Stop drawing") : tr("Draw on screen"), on: tools.drawing) {
                        tools.draw(!tools.drawing)
                        model.activity()
                    }
                }
                if tools.drawing {
                    HStack(spacing: 6) {
                        IconChip(icon: "eraser", label: tr("Clear drawings")) { party.clearDrawing() }
                        IconChip(icon: party.hidesOthers ? "eye.slash" : "eye", label: party.hidesOthers ? tr("Show others' drawings") : tr("Hide others' drawings"), on: party.hidesOthers) {
                            tools.set { party.hidesOthers.toggle() }
                        }
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.7, anchor: .leading)))
                }
                if tools.reacting {
                    HStack(spacing: 0) {
                        ForEach(RoomProtocol.reactions, id: \.self) { e in
                            Button { party.react(e); reactedAt = Date() } label: { Text(e).font(.system(size: 20)).frame(width: 32, height: 34).contentShape(Rectangle()) }.buttonStyle(ReactionPress())
                        }
                    }
                    .padding(.horizontal, 6).darkGlass(in: .capsule)
                    .fixedSize()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.7, anchor: .leading)))
                    .accessibilityElement(children: .contain).accessibilityLabel(tr("Reactions"))
                }
            }
            .foregroundStyle(.white)
            .fixedSize()
        }
    }
}

private struct ReactionPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 1.35 : 1).animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct Bubble: View {
    let party: Party
    let message: RoomMessage
    let follows: Bool

    var body: some View {
        let person = party.room.people.first { $0.id == message.from } ?? RoomPerson(id: message.from, name: message.name)
        HStack(alignment: .top, spacing: 8) {
            if follows { Color.clear.frame(width: 24, height: 1) } else { PersonFace(person: person, size: 24).padding(.top, 2) }
            VStack(alignment: .leading, spacing: 1) {
                if !follows { Text(message.name).font(Typeface.caption.weight(.semibold)).foregroundStyle(PersonFace.tint(person)) }
                Text(message.text).font(.system(size: 13)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.58)))
        }
        .padding(.top, follows ? 0 : 3)
    }
}

/// Reactions rise at the side the chat isn't at.
private struct ReactionsRising: View {
    let party: Party
    let left: Bool
    var body: some View {
        GeometryReader { g in
            ForEach(party.reactions) { r in
                Rising(reaction: r).position(x: left ? 70 + CGFloat(r.lane) * 46 : g.size.width - 70 - CGFloat(r.lane) * 46, y: g.size.height - 210)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }

    private struct Rising: View {
        let reaction: Party.Reaction
        @State private var up = false
        @State private var out = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            VStack(spacing: 3) {
                Text(reaction.emoji).font(.system(size: 38))
                Text(reaction.name).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).shadow(color: .black, radius: 3)
            }
            .fixedSize()
            .scaleEffect(up || reduceMotion ? 1 : 0.5)
            .offset(y: up && !reduceMotion ? -230 : 0)
            .opacity(out ? 0 : up ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? Motion.reduced : .timingCurve(0.2, 0.7, 0.3, 1, duration: 2.7)) { up = true }
                withAnimation(.easeIn(duration: 0.7).delay(2)) { out = true }
            }
        }
    }
}

// MARK: Another copy

/// The guest's copy has another length than the host's, and a second in one is not a second in the other.
private struct MismatchChip: View {
    let model: PlayerModel
    let party: Party
    @State private var put: String?

    var body: some View {
        let source = party.hostSource(for: model.request.title, video: model.request.videoId, roomId: model.request.roomId)
        let mine = model.roomLength, theirs = source?.durationSec ?? 0
        let key = "\(source?.infoHash ?? "\(theirs)")|\(model.request.url)"
        let on = theirs > 0 && mine > 0 && abs(mine - theirs) > 4 && !model.cast.onScreen && model.tools.panel != .sources && put != key
        VStack {
            Spacer()
            if on {
                HStack(spacing: 10) {
                    Text(tr("Your copy runs {guest}, host's runs {host}. Sync may drift.", ["guest": clockText(mine), "host": clockText(theirs)])).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Chip(title: tr("Find closer match")) { model.activity(); model.tools.toggle(.sources, from: .sources) }
                    IconChip(icon: "xmark", label: tr("Dismiss")) { put = key }
                }
                .foregroundStyle(.white)
                .padding(.leading, 16).padding(.trailing, 7).frame(height: 42)
                .darkGlass(in: .capsule)
                .padding(.bottom, model.controlsShown ? 170 : 56)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(Motion.quick, value: on)
        .animation(Motion.quick, value: model.controlsShown)
    }
}
