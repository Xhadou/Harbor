import HarborKit
import SwiftUI

/// Which profile comes first.
enum WhoOrder {
    /// The one on last; without one, whoever the account belongs to.
    static func front(_ all: [Profile], last: Profile?) -> Profile? { last.flatMap { l in all.first { $0.syncId == l.syncId } } ?? all.first(where: \.isPrimary) ?? all.first }

    @MainActor static func front(_ app: AppModel) -> Profile? { front(app.profiles, last: WhoPrompt(app.store).last(app.profiles)) }
}

/// Who is watching: at every start, except with one profile without a PIN. The one on last comes first, in the
/// colours of its own picture; Home grows out of the face that is pressed, and goes back into it. A PIN is asked for
/// on the same page: its face goes to the top, and the keys come up under it.
struct WhoPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.passing) private var passing
    @Environment(\.displayScale) private var scale
    /// Stays as it is while the page goes: whoever goes in is the last one from then on.
    @State private var front: String?
    /// The one that was pressed. Nothing else can be before the page is back, whatever still moves.
    @State private var picked: String?
    @State private var pad: Pad?
    @State private var adds = false
    /// One just made, till its face is visible in the list.
    @State private var made: Profile?
    @State private var listAt = ScrollPosition(idType: String.self)
    @State private var spots = Spots()

    /// Whose PIN is asked for; `next`: a parent's, before that one may be opened.
    private struct Pad: Equatable {
        let face: Profile
        var next: Profile?
    }
    /// Where each face is on the screen, and the scrolling viewport.
    private final class Spots {
        var at: [String: CGRect] = [:], viewport = CGRect.zero
        func showsWhole(_ id: String) -> Bool { at[id].map { $0.minY >= viewport.minY && $0.maxY <= viewport.maxY } ?? false }
    }

    init(front: Profile?, pin: Profile?) {
        _front = State(initialValue: front?.syncId)
        _pad = State(initialValue: pin.map { Pad(face: $0) })
        _picked = State(initialValue: pin?.syncId)
    }

    private var going: Bool { picked != nil || app.phase == .main }
    private var first: Profile? { app.profiles.first { $0.syncId == front } ?? app.profiles.first }

    var body: some View {
        // It opens to Home like a door, or only fades.
        let open = reduceMotion ? 0 : passing
        let shown = pad?.face ?? app.profiles.first { $0.syncId == picked } ?? first
        ZStack {
            if let shown {
                FaceWash(profile: shown)
                Color.black.opacity(0.8).ignoresSafeArea().allowsHitTesting(false)
            }
            if app.profiles.isEmpty { Roster().transition(.opacity) } else {
                all.opacity(pad == nil ? 1 : 0).animation(Motion.quick, value: pad == nil).allowsHitTesting(!going && passing == 0).accessibilityHidden(pad != nil)
                // One that goes would fall behind the colours without its own place.
                if let pad { asked(pad).disabled(app.phase == .main).accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).environment(\.flight, spots.at[pad.face.syncId]).transformEnvironment(\.passing) { if reduceMotion { $0 = 0 } }.id(pad.face.syncId).zIndex(1).transition(reduceMotion ? .opacity : AnyTransition(Passing())) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlayPreferenceValue(FaceSpots.self) { at in
            GeometryReader { g in Door(open: open, from: at[pad == nil ? shown?.syncId ?? "" : FaceSpots.pad].map { g[$0] } ?? CGRect(x: g.size.width / 2, y: g.size.height / 2, width: 0, height: 0)).fill(.black).modifier(Soft(open: open, back: app.phase != .main)).blendMode(.destinationOut) }
                .ignoresSafeArea().allowsHitTesting(false)
        }
        .compositingGroup()
        .overlayPreferenceValue(FaceSpots.self) { at in
            GeometryReader { g in
                // After a parent's PIN the pad still shows the child's face: the one that grows is the one who goes in.
                let grows = pad?.next != nil && app.phase == .main ? app.active : shown
                if let grows, let place = at[pad == nil ? grows.syncId : FaceSpots.pad] { Face(profile: grows, size: g[place].width).modifier(Grown(open: open, back: app.phase != .main, from: g[place], room: g.size)) }
            }
            // Places on the screen: they don't turn over with the language.
            .environment(\.layoutDirection, .leftToRight).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
        .opacity(reduceMotion ? 1 - passing : 1)
        .animation(Motion.quick, value: app.profiles.isEmpty)
        .onChange(of: app.phase) { _, now in turned(now) }
        .onChange(of: app.profiles.map(\.syncId)) { if !app.profiles.contains(where: { $0.syncId == front }) { front = WhoOrder.front(app)?.syncId } }
        .task(id: app.profiles.map(\.syncId)) { for p in app.profiles where !Task.isCancelled { await FaceWash.make(p, scale) } }
        .onDisappear { FaceWash.keep(only: app.active) }
        .sheet(isPresented: $adds) { NewProfileSheet { p in picked = p.syncId; made = p }.environment(app) }
        .task(id: made?.syncId) {
            guard let p = made else { return }
            // Home opens out of where it stands, and the list can only go there once it has it.
            for turn in 0..<24 where !spots.showsWhole(p.syncId) {
                if spots.at[p.syncId] != nil { if turn % 2 == 0 { listAt.scrollTo(id: p.syncId, anchor: .center) } else { listAt.scrollTo(edge: .bottom) } }
                guard (try? await Task.sleep(for: .milliseconds(40))) != nil else { return }
            }
            made = nil
            if app.phase == .who { app.choose(p, parentAllowed: true) }
        }
    }

    @ViewBuilder private func asked(_ p: Pad) -> some View {
        if let next = p.next {
            PinPad(profile: p.face, title: tr("Grown-ups only"), text: tr("Ask a grown-up to enter the parent PIN."), cancel: { withAnimation(Motion.screen) { pad = nil; picked = nil } }) { _ in app.choose(next, parentAllowed: true) }
        } else { PinPage(profile: p.face) }
    }

    // MARK: The faces

    private var all: some View {
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("Who's watching?"))
                        .font(.title.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 30).opacity(going ? 0 : 1)
                    VStack(spacing: 0) {
                        ForEach([first].compactMap(\.self) + app.profiles.filter { $0.syncId != first?.syncId }, id: \.syncId) { p in
                            profileRow(p).id(p.syncId)
                        }
                        if app.canAddHere { add }
                    }
                    .scrollTargetLayout()
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: 440, alignment: .leading)
                .padding(.horizontal, min(35, space.size.width * 0.09)).padding(.vertical, 28)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
                .animation(Motion.quick, value: going)
            }
            .scrollPosition($listAt).scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spots] in spots.viewport = $0 }
        }
    }

    private var separator: some View {
        Rectangle().fill(Theme.ink.opacity(0.09)).frame(height: 1 / scale).padding(.leading, 82)
    }

    private func profileRow(_ p: Profile) -> some View {
        let id = p.syncId, away = pad?.face.syncId == id && !reduceMotion
        let locked = app.hasPin(p)
        return Button { press(p) } label: {
            HStack(spacing: 0) {
                Face(profile: p, size: 62)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spots] in spots.at[id] = $0 }
                    .anchorPreference(key: FaceSpots.self, value: .bounds) { [id: $0] }
                    .opacity(away ? 0 : 1).animation(away ? nil : .linear(duration: 0.01).delay(0.5), value: away)
                Text(p.name).font(.title3.weight(.medium)).lineLimit(type.isAccessibilitySize ? 3 : 2)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 20).padding(.trailing, 10)
                    .opacity(going ? 0 : 1)
                NavigationMark(symbol: locked ? "lock" : "chevron.forward", size: 20)
                    .opacity(going ? 0 : locked ? 0.52 : 0.38)
            }
            .foregroundStyle(Theme.ink).padding(.vertical, 14).contentShape(.rect)
        }
        .buttonStyle(Sinks(to: 1.02)).accessibilityLabel(p.name).accessibilityValue(locked ? tr("PIN") : "")
        .overlay(alignment: .top) { if id != first?.syncId && !going { separator } }
        .opacity(going && picked != id && !(picked == nil && id == first?.syncId) ? 0 : 1)
    }

    private var add: some View {
        Button { if !going, passing == 0 { adds = true } } label: {
            HStack(spacing: 20) {
                Image(systemName: "plus").font(.system(size: 20))
                    .frame(width: 42, height: 42).overlay(Circle().stroke(Theme.ink.opacity(0.18)))
                    .frame(width: 62)
                Text(tr("Add profile")).font(.body)
            }
            .foregroundStyle(Theme.ink.opacity(0.7)).frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(Sinks(to: 1.02)).overlay(alignment: .top) { separator }.opacity(going ? 0 : 1)
    }

    // MARK: In and back

    private func press(_ p: Profile) {
        guard !going, passing == 0, pad == nil, app.phase == .who else { return }
        guard app.asksParent(before: p) else { picked = p.syncId; return app.choose(p) }
        withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { picked = p.syncId; pad = app.heldChild.map { Pad(face: $0, next: p) } }
    }

    /// What a page that goes into Home shows stays till it is gone.
    private func turned(_ now: AppModel.Phase) {
        withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) {
            if case .pin(let p) = now { pad = Pad(face: p); picked = p.syncId }
            if now == .who { pad = nil; picked = nil; front = WhoOrder.front(app)?.syncId }
        }
    }
}

// MARK: Between two pages

extension EnvironmentValues {
    /// How far a page is from standing there: 0 when it does, -1 before it came, 1 once it has gone.
    @Entry var passing: CGFloat = 0
    /// Where the face over the keys comes from and goes back to.
    @Entry var flight: CGRect?
}

/// Tells what is inside how far it is, frame by frame; that moves by itself. The page stays till it has gone.
struct Passing: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View { content.modifier(Far(at: phase.value)) }

    private struct Far: ViewModifier, Animatable {
        var at: CGFloat
        nonisolated var animatableData: CGFloat { get { at } set { at = newValue } }
        func body(content: Content) -> some View { content.environment(\.passing, at) }
    }
}

/// The same for a page that opens over another and closes: from 0 to 1.
struct Doorway: ViewModifier, Animatable {
    var open: CGFloat
    nonisolated var animatableData: CGFloat { get { open } set { open = newValue } }
    func body(content: Content) -> some View { content.environment(\.passing, open) }
}

/// The faces on the page, by profile, and the one over the keys.
struct FaceSpots: PreferenceKey {
    static let pad = "pad"
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

/// What is cut out of the page so that Home shows: a circle, from the face's own to one that takes in the whole
/// screen. Any other shape would show round the face as it comes and goes.
struct Door: Shape {
    var open: CGFloat
    let from: CGRect
    var animatableData: CGFloat { get { open } set { open = newValue } }
    /// The face's place is where it is on the screen, in every language.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    static func circle(_ from: CGRect, _ room: CGSize, _ open: CGFloat) -> CGRect {
        // Well past the farthest corner. Only just reaching it, a dark sliver crept out of there as the movement slowed.
        let far = 1.18 * hypot(max(from.midX, room.width - from.midX), max(from.midY, room.height - from.midY))
        let r = from.width / 2 + (far - from.width / 2) * open
        return CGRect(x: from.midX - r, y: from.midY - r, width: 2 * r, height: 2 * r)
    }

    func path(in rect: CGRect) -> Path {
        guard open > 0 else { return Path() }
        // A hair inside the face as it lands, so that no bright rim shows round it.
        return Path(ellipseIn: Self.circle(from, rect.size, open).insetBy(dx: max(0, 1 - open * 8), dy: max(0, 1 - open * 8)))
    }
}

/// The circle's edge: crisp where it leaves and meets the face, soft as it crosses the page. On the way `back` it
/// sharpens sooner: a small soft circle over the names reads as fog.
private struct Soft: ViewModifier, Animatable {
    var open: CGFloat
    let back: Bool
    nonisolated var animatableData: CGFloat { get { open } set { open = newValue } }
    func body(content: Content) -> some View { content.blur(radius: 36 * max(0, min(1, open * (back ? 2 : 5)))) }
}

/// The pressed face over that. On the way in it fills the circle, and has cleared before Home is read. On the way
/// `back` it comes only once the circle is nearly its own size, and solid: large and half there, it hung over the names.
private struct Grown: ViewModifier, Animatable {
    var open: CGFloat
    let back: Bool
    let from: CGRect, room: CGSize
    nonisolated var animatableData: CGFloat { get { open } set { open = newValue } }

    func body(content: Content) -> some View {
        let now = Door.circle(from, room, open)
        let size = now.width / max(from.width, 1)
        content.scaleEffect(size).position(x: now.midX, y: now.midY).opacity(open > 0 ? max(0, min(1, back ? (2.3 - size) / 0.5 : 1 - open * 6)) : 0)
    }
}

/// The face over the keys, on its way from its place on the page or back.
struct FliesIn: ViewModifier {
    @Environment(\.passing) private var passing
    @Environment(\.flight) private var from

    func body(content: Content) -> some View {
        let away = abs(passing), from = from
        content.anchorPreference(key: FaceSpots.self, value: .bounds) { [FaceSpots.pad: $0] }
            .visualEffect { c, g in
                let own = g.frame(in: .global), to = from ?? own
                return c.scaleEffect(1 + (to.width / max(own.width, 1) - 1) * away).offset(x: (to.midX - own.midX) * away, y: (to.midY - own.midY) * away)
            }
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// What comes up under it, seen from `within` of the way on: words where the face flies by only once it has. They go
/// before it is back where they stand, but not at once.
/// The next press of a hurried finger isn't a digit yet.
struct RisesIn: ViewModifier {
    var within: CGFloat = 0.6
    @Environment(\.passing) private var passing
    func body(content: Content) -> some View { content.opacity(1 - min(1, abs(passing) / (passing > 0 ? max(within, 0.35) : within))).offset(y: 90 * abs(passing)).allowsHitTesting(abs(passing) < 0.4) }
}

/// Signed in, but the account's profiles haven't been read yet: never a page without a way on.
private struct Roster: View {
    @Environment(AppModel.self) private var app
    @State private var lost = false

    var body: some View {
        ZStack {
            if lost {
                VStack(spacing: 8) {
                    Nothing(symbol: "wifi.slash", title: tr("Couldn't load this page"), text: tr("Couldn't reach Loaf. Check your connection and try again."), action: tr("Try again")) { lost = false }.fixedSize(horizontal: false, vertical: true)
                    Button(tr("Sign out")) { Task { await app.signOut() } }.buttonStyle(QuietWords())
                }
                .transition(.opacity)
            } else { ProgressView().controlSize(.large).transition(.opacity) }
        }
        .animation(Motion.quick, value: lost)
        .task(id: lost) { if !lost { await app.refreshAccount(); lost = app.profiles.isEmpty } }
    }
}

/// A profile that opens only with its PIN.
struct PinPage: View {
    let profile: Profile
    @Environment(AppModel.self) private var app

    var body: some View {
        PinPad(profile: profile, title: tr("Enter {name}'s PIN", ["name": profile.name]), text: tr("Profile is locked. Enter the 4-digit PIN to continue."), faces: true, cancel: app.cancelPin) { typed in
            let door = FaceDoor.shared, stamp = door.stamp(app, profile)
            app.comeIn(profile)
            // Asked once, and never where the PIN is a parent's.
            guard typed, let stamp, let kind = FaceDoor.kind, !door.isOn(app, profile), door.asksFirst(app, profile) else { return }
            let app = app, profile = profile
            Task {
                // Asked over its Home, in its language: both are there once its settings are read.
                for _ in 0..<100 where app.browse == nil { try? await Task.sleep(for: .milliseconds(100)) }
                // Not into the circle that is still opening.
                try? await Task.sleep(for: .milliseconds(1400))
                guard app.active?.syncId == profile.syncId else { return }
                app.desk.question = Question(title: tr("Open {name} with {face}?", ["name": profile.name, "face": kind.name]), text: tr("Everyone whose face or finger opens this device could open the profile too."),
                                             action: tr("Use {face}", ["face": kind.name]), dismiss: tr("Not now")) { door.allow(app, profile, typed: stamp) }
            }
        }
    }
}
