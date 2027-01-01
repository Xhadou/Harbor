import HarborKit
import SwiftUI

// "Who's watching?" (profile-picker/picker-modal.tsx): the profiles, the PIN of the one pressed and the
// form for a new one, in one place, so a picture can travel from its tile to the PIN and back, and the
// form can grow out of the "+" it was opened from.

/// Where the pictures stand in the window, by profile; and the "+" and the PIN's own.
@MainActor
final class WhoPlaces {
    static let add = " add", pin = " pin"
    var at: [String: CGRect] = [:]
}

struct WhoView: View {
    let model: AppModel
    @State private var places = WhoPlaces()
    /// The picture on its way between its tile and the PIN, and where it is.
    @State private var flying: Profile?
    @State private var spot = CGPoint.zero
    /// The form for a new profile: out of the "+", there, or on its way back.
    @State private var creating = false
    @State private var open: CGFloat = 0
    /// Picked while a grown-up's PIN holds the child who was on.
    @State private var asking: Profile?

    private static let fly = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.56)
    private var still: Bool { model.reduceMotion }

    var body: some View {
        ZStack {
            if case .pin(let p) = model.phase {
                PinView(model: model, profile: p, places: places, away: flying != nil || model.entering != nil, back: { leavePin(p) }, landed: land)
                    .opacity(model.entering == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.36), value: model.entering)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.22))))
            } else if !creating {
                WhoList(model: model, places: places, flying: flying?.syncId, waits: asking != nil, pick: pick, add: startCreate, landed: land)
                    .opacity(asking == nil ? 1 : 0)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.22))))
            }
            if creating {
                NewProfilePanel(model: model, cancel: leaveCreate) { p, from in model.comeIn(p, from: from) }
                    .modifier(GrowsOut(from: still ? nil : places.at[WhoPlaces.add], open: open))
                    .opacity(model.entering == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.36), value: model.entering)
                    .transition(still ? .opacity : .identity)
            }
            if let flying {
                GeometryReader { g in
                    let o = g.frame(in: .pages).origin
                    WhoFace(profile: flying).position(x: spot.x - o.x, y: spot.y - o.y)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
            }
            if let next = asking, let child = model.heldChild {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { ask(nil) }
                PinPad(model: model, profile: child, title: tr("Grown-ups only"), note: tr("Ask a grown-up to enter the parent PIN."), done: { ask(nil); go(next, allowed: true) }, cancel: { ask(nil) })
                    .padding(36)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    .transition(still ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            // Ready before anything is pressed.
            try? await Task.sleep(for: .milliseconds(400))
            EntrySound.prepare(.launch)
        }
    }

    private func pick(_ p: Profile) {
        guard model.entering == nil, flying == nil, asking == nil else { return }
        if model.asksParent(before: p) { return ask(p) }
        go(p, allowed: false)
    }

    private func ask(_ p: Profile?) { withAnimation(Motion.pick(Motion.quick, reduce: still)) { asking = p } }

    private func go(_ p: Profile, allowed: Bool) {
        let at = places.at[p.syncId]
        guard model.hasPin(p), let at, !still else { return model.choose(p, from: at, parentAllowed: allowed) }
        takeOff(p, at) { model.choose(p, parentAllowed: allowed) }
    }

    private func leavePin(_ p: Profile) {
        guard flying == nil, model.entering == nil else { return }
        guard let at = places.at[WhoPlaces.pin], !still else { return model.cancelPin() }
        // Where its tile was may no longer be where it is.
        places.at[p.syncId] = nil
        takeOff(p, at, then: model.cancelPin)
    }

    /// The copy stands over the picture before the page under it goes.
    private func takeOff(_ p: Profile, _ at: CGRect, then: @escaping () -> Void) {
        spot = CGPoint(x: at.midX, y: at.midY)
        flying = p
        model.nextFrame(then)
    }

    /// The page it flies to has said where the picture stands there.
    private func land(_ id: String, _ at: CGRect) {
        guard let p = flying, p.syncId == id else { return }
        withAnimation(Self.fly) { spot = CGPoint(x: at.midX, y: at.midY) } completion: { flying = nil }
    }

    private func startCreate() {
        guard model.entering == nil, flying == nil, !creating else { return }
        if still { return withAnimation(Motion.reduced) { creating = true; open = 1 } }
        open = 0
        creating = true
        model.nextFrame { withAnimation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.46)) { open = 1 } }
    }

    private func leaveCreate() {
        guard model.entering == nil else { return }
        if still { return withAnimation(Motion.reduced) { creating = false } }
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.34)) { open = 0 } completion: { creating = false }
    }
}

/// Shows only the "+" of a panel drawn in its full place, then all of it (clipToTile, OPEN_CLIP).
struct GrowsOut: ViewModifier {
    let from: CGRect?
    let open: CGFloat
    @State private var frame = CGRect.zero

    func body(content: Content) -> some View {
        content
            .opacity(from == nil ? 1 : min(1, open * 2.2))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { frame = $0 }
            .clipShape(Opening(circle: from.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }, open: open))
    }

    private struct Opening: Shape {
        let circle: CGRect?
        var open: CGFloat
        var animatableData: CGFloat { get { open } set { open = newValue } }

        func path(in rect: CGRect) -> Path {
            let whole = rect.insetBy(dx: -64, dy: -64)
            guard let c = circle, open < 1 else { return Path(whole) }
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * open }
            let r = CGRect(x: mix(c.minX, whole.minX), y: mix(c.minY, whole.minY), width: mix(c.width, whole.width), height: mix(c.height, whole.height))
            return Path(roundedRect: r, cornerRadius: min(mix(c.width / 2, 80), min(r.width, r.height) / 2))
        }
    }
}

/// A profile's picture with its ring, as it stands on a tile, over the PIN and on its way between them.
struct WhoFace: View {
    let profile: Profile
    static let size: CGFloat = 96

    var body: some View {
        Avatar(profile: profile, size: Self.size)
            .background { Circle().fill(Color(css: profile.color)).padding(-EntryStageView.ring) }
    }
}

private struct WhoLock: View {
    var open = false
    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill").contentTransition(.symbolEffect(.replace)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.ink)
            .frame(width: 28, height: 28).background(Theme.canvas, in: .circle)
            .overlay(Circle().strokeBorder(Theme.ink.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            .offset(x: 4, y: 4)
            .accessibilityLabel(tr("PIN"))
    }
}

// MARK: The profiles

struct WhoList: View {
    let model: AppModel
    let places: WhoPlaces
    let flying: String?
    /// A question stands over it and has the keyboard.
    let waits: Bool
    let pick: (Profile) -> Void
    let add: () -> Void
    let landed: (String, CGRect) -> Void
    @State private var focus = 0
    @State private var shown = false
    @State private var more = false
    @State private var scroll = ScrollPosition()
    /// The one whose picture flies in: it doesn't rise with the others.
    @State private var coming: String?
    @FocusState private var focused: Bool

    private var canAdd: Bool { !model.profiles.isEmpty && model.canAddHere }
    private var count: Int { model.profiles.count + (canAdd ? 1 : 0) }
    private var going: Bool { model.entering != nil }

    var body: some View {
        // The height is known before anything is laid out: a picture flies to the first place its tile names.
        GeometryReader { g in list(g.size.height) }
    }

    private func list(_ height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 10) {
                    Text(tr("Who's watching?")).font(.system(size: 40, weight: .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                    Text(tr("Pick a profile to continue.")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
                }
                .modifier(Rises(shown: shown, delay: 0))
                .opacity(going ? 0 : 1).offset(y: going ? -4 : 0)
                .animation(Self.leave(0.36), value: going)
                if model.profiles.isEmpty { WaitingMark(size: 72, spinner: .regular) } else {
                    Rows(across: 40, down: 32) {
                        ForEach(Array(model.profiles.enumerated()), id: \.element.syncId) { i, p in tile(p, i) }
                        if canAdd { plus.modifier(Rises(shown: shown, delay: delay(model.profiles.count))).modifier(Leaves(going: going, chosen: false)) }
                    }
                    .frame(maxWidth: 780)
                }
            }
            .padding(.horizontal, 40).padding(.vertical, 48)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scroll)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY > 24 } action: { _, m in withAnimation(Motion.quick) { more = m } }
        .overlay(alignment: .bottom) { if more, !going { down.transition(.opacity) } }
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            coming = flying
            shown = true
            if let last = coming, let i = model.profiles.firstIndex(where: { $0.syncId == last }) { focus = i }
            Timing.mark("who's watching shown")
        }
        .task { for ms in [0, 60, 300] { try? await Task.sleep(for: .milliseconds(ms)); focused = true } }
        .onChange(of: waits) { _, on in if !on { Task { focused = true } } }
        .onSideKeys { step($0) }
        .onKeyPress(.upArrow) { row(-1) }
        .onKeyPress(.downArrow) { row(1) }
        .onKeyPress(.return) { press() }
        .onKeyPress(.space) { press() }
    }

    private static func leave(_ s: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: s) }
    private func delay(_ i: Int) -> Double { 0.09 + Double(min(i, 8)) * 0.055 }

    private func step(_ by: Int) -> KeyPress.Result {
        guard count > 0 else { return .ignored }
        go(to: min(max(focus + by, 0), count - 1))
        return .handled
    }

    /// The nearest one in the line above or below.
    private func row(_ by: CGFloat) -> KeyPress.Result {
        guard let here = place(focus) else { return .handled }
        let near = (0..<count).compactMap { i in place(i).map { (i, $0) } }
            .filter { ($0.1.midY - here.midY) * by > 20 }
            .min { a, b in
                let da = abs(a.1.midY - here.midY), db = abs(b.1.midY - here.midY)
                return abs(da - db) > 20 ? da < db : abs(a.1.midX - here.midX) < abs(b.1.midX - here.midX)
            }
        if let near { go(to: near.0) }
        return .handled
    }

    private func key(_ i: Int) -> String { i < model.profiles.count ? model.profiles[i].syncId : WhoPlaces.add }
    private func place(_ i: Int) -> CGRect? { places.at[key(i)] }

    private func go(to i: Int) {
        withAnimation(Motion.liftIn) { focus = i; scroll.scrollTo(id: key(i), anchor: nil) }
    }

    private func press() -> KeyPress.Result {
        if model.profiles.indices.contains(focus) { pick(model.profiles[focus]) } else if canAdd { add() }
        return .handled
    }

    private func tile(_ p: Profile, _ i: Int) -> some View {
        let lit = focus == i, chosen = model.entering == p.syncId, mine = coming == p.syncId
        return Button { focus = i; pick(p) } label: {
            VStack(spacing: 11) {
                WhoFace(profile: p)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { r in
                        let first = places.at[p.syncId] == nil
                        places.at[p.syncId] = r
                        if first { landed(p.syncId, r) }
                    }
                    .opacity(flying == p.syncId || chosen ? 0 : 1)
                    .overlay(alignment: .bottomTrailing) { if model.hasPin(p) { WhoLock().modifier(Arrives(waits: mine && flying != nil)).opacity(chosen ? 0 : 1) } }
                    .scaleEffect(lit ? 1.04 : 1)
                    .shadow(color: .black.opacity(lit ? 0.5 : 0), radius: 14, y: 8)
                Text(p.name).font(.system(size: 14, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted).lineLimit(1)
                    .frame(maxWidth: 150)
                    .modifier(Arrives(waits: mine && flying != nil))
                    .opacity(chosen ? 0 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Switch to {name}", ["name": p.name]))
        .onHover { if $0, !going { withAnimation(Motion.liftIn) { focus = i } } }
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        // `coming` is known only once the page is there, and the place is asked for before.
        .modifier(Rises(shown: shown || mine || flying == p.syncId, delay: delay(i)))
        .modifier(Leaves(going: going, chosen: chosen))
        .id(p.syncId)
    }

    private var plus: some View {
        let lit = focus == model.profiles.count
        return Button { focus = model.profiles.count; add() } label: {
            VStack(spacing: 11) {
                Image(systemName: "plus").font(.system(size: 25, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkSubtle)
                    .frame(width: WhoFace.size, height: WhoFace.size)
                    .background(Circle().strokeBorder(lit ? Theme.ink : Theme.edge, style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { places.at[WhoPlaces.add] = $0 }
                    .scaleEffect(lit ? 1.04 : 1)
                Text(tr("Add profile")).font(.system(size: 14, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0, !going { withAnimation(Motion.liftIn) { focus = model.profiles.count } } }
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .id(WhoPlaces.add)
    }

    private var down: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Theme.canvas.opacity(0), Theme.canvas.opacity(0.6), Theme.canvas], startPoint: .top, endPoint: .bottom).frame(height: 80).allowsHitTesting(false)
            Button { withAnimation(Motion.open) { scroll.scrollTo(edge: .bottom) } } label: {
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.inkMuted)
                    .frame(width: 32, height: 32).background(Theme.canvas.opacity(0.8), in: .circle)
                    .overlay(Circle().strokeBorder(Theme.ink.opacity(0.1), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .modifier(Bobs())
            .padding(.bottom, 12)
            .accessibilityLabel(tr("Scroll down"))
        }
    }
}

/// Comes up into its place, each a little after the one before.
private struct Rises: ViewModifier {
    let shown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let up = shown || reduceMotion
        content.opacity(up ? 1 : 0).offset(y: up ? 0 : 14).animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.6).delay(delay), value: shown)
    }
}

/// The others step back as one is chosen.
private struct Leaves: ViewModifier {
    let going, chosen: Bool
    func body(content: Content) -> some View {
        let away = going && !chosen
        content.scaleEffect(away ? 0.9 : 1).opacity(away ? 0 : 1).blur(radius: away ? 2 : 0)
            .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.44), value: away)
    }
}

/// What belongs to a tile whose picture is still in the air.
private struct Arrives: ViewModifier {
    let waits: Bool
    func body(content: Content) -> some View {
        content.opacity(waits ? 0 : 1).animation(waits ? nil : .easeOut(duration: 0.28), value: waits)
    }
}

private struct Bobs: ViewModifier {
    @State private var low = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(y: low ? 0 : -6)
            .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { low = true } } }
    }
}

/// Lines of as many as fit, each in the middle.
private struct Rows: Layout {
    let across, down: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, proposal.width ?? .infinity)
        return CGSize(width: lines.map(\.width).max() ?? 0, height: lines.map(\.height).reduce(0, +) + down * CGFloat(max(0, lines.count - 1)))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for line in lines(subviews, b.width) {
            var x = b.midX - line.width / 2
            for (i, size) in line.items {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + across
            }
            y += line.height + down
        }
    }

    private struct Line { var items: [(Int, CGSize)] = []; var width: CGFloat = 0, height: CGFloat = 0 }

    private func lines(_ views: Subviews, _ width: CGFloat) -> [Line] {
        var out = [Line()]
        for (i, v) in views.enumerated() {
            let s = v.sizeThatFits(.unspecified), more = (out[out.count - 1].items.isEmpty ? 0 : across) + s.width
            if !out[out.count - 1].items.isEmpty, out[out.count - 1].width + more > width + 0.5 { out.append(Line()) }
            let n = out.count - 1
            out[n].width += (out[n].items.isEmpty ? 0 : across) + s.width
            out[n].height = max(out[n].height, s.height)
            out[n].items.append((i, s))
        }
        return out
    }
}

// MARK: PIN

/// The lock in front of a profile: its PIN, or the Loaf password when it is forgotten.
struct PinView: View {
    let model: AppModel
    let profile: Profile
    let places: WhoPlaces
    /// Its picture is in the air.
    let away: Bool
    let back: () -> Void
    let landed: (String, CGRect) -> Void
    @State private var forgot = false
    @State private var shown = false
    /// Its lock is seen open before the profile comes.
    @State private var unlocked = false
    @State private var leaving = false
    @State private var finger: String?
    private var door: FaceDoor { .shared }

    var body: some View {
        VStack(spacing: 28) {
            WhoFace(profile: profile)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { r in
                    places.at[WhoPlaces.pin] = r
                    landed(profile.syncId, r)
                }
                .opacity(away ? 0 : 1)
                // Gone at once as its copy sets off: fading, it would stand behind it.
                .animation(nil, value: away)
                .overlay(alignment: .bottomTrailing) { WhoLock(open: unlocked).animation(Motion.quick, value: unlocked).modifier(Arrives(waits: away)) }
            ZStack {
                if forgot {
                    ForgotPin(model: model, profile: profile, done: { model.comeIn(profile, from: places.at[WhoPlaces.pin]) }, back: { forgot = false }).transition(.opacity)
                } else {
                    VStack(spacing: 28) {
                        VStack(spacing: 8) {
                            Text(tr("Enter {name}'s PIN", ["name": profile.name])).font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(finger.map { tr("Profile is locked. Use {face} or enter the 4-digit PIN to continue.", ["face": $0]) } ?? tr("Profile is locked. Enter the 4-digit PIN to continue.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                        }
                        .multilineTextAlignment(.center)
                        PinEntry(check: { typed in
                            let answer = model.provePin(profile, typed)
                            if answer == .right { unlock(typed: true) }
                            return answer
                        }, waitMs: { model.pinWaitMs(profile) }, open: unlocked)
                        if let finger { FingerPane(model: model, profile: profile, name: finger, opened: { unlock() }, ended: { withAnimation(Motion.quick) { self.finger = nil } }).transition(.opacity) }
                        HStack(spacing: 28) {
                            Button(tr("common.back"), action: leave).keyboardShortcut(.cancelAction)
                            Button(tr("Forgot PIN?")) { forgot = true }
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    .transition(.opacity)
                }
            }
            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.quick, value: forgot)
        .onAppear {
            look()
            withAnimation(.easeOut(duration: 0.36).delay(0.08)) { shown = true }
        }
        // The lid went up or down, or it can be asked for again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in withAnimation(Motion.quick, look) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in withAnimation(Motion.quick, look) }
    }

    private func look() { finger = door.isOn(model, profile) && FaceDoor.ready ? FaceDoor.kind?.name : nil }

    private func leave() {
        guard !away, !unlocked else { return }
        leaving = true
        back()
    }

    private func unlock(typed: Bool = false) {
        guard !unlocked, !leaving, !forgot else { return }
        unlocked = true
        Task {
            try? await Task.sleep(for: Motion.unlock)
            model.comeIn(profile, from: places.at[WhoPlaces.pin])
            if typed { offerFinger() }
        }
    }

    /// Asked once, over Home, on a Mac that knows a finger; never where the PIN is a parent's.
    private func offerFinger() {
        let door = door, model = model, profile = profile
        guard let stamp = door.stamp(model, profile), let kind = FaceDoor.kind, !door.isOn(model, profile), door.asksFirst(model, profile) else { return }
        Task {
            // Not into the opening that is still under way.
            try? await Task.sleep(for: .milliseconds(1800))
            guard model.active?.syncId == profile.syncId else { return }
            model.desk.ask { close in
                ConfirmDialog(title: tr("Open {name} with {face}?", ["name": profile.name, "face": kind.name]), text: tr("Anyone with a fingerprint on this Mac could open the profile too."),
                              action: tr("Use {face}", ["face": kind.name]), danger: false, dismiss: tr("Not now"), go: { door.allow(model, profile, typed: stamp) }, close: close)
            }
        }
    }
}
