import HarborKit
import SwiftUI

/// Who stands large in front.
enum WhoOrder {
    /// The one on last; without one, whoever the account belongs to.
    static func front(_ all: [Profile], last: Profile?) -> Profile? { last.flatMap { l in all.first { $0.syncId == l.syncId } } ?? all.first(where: \.isPrimary) ?? all.first }

    @MainActor static func front(_ app: AppModel) -> Profile? { front(app.profiles, last: WhoPrompt(app.store).last(app.profiles)) }
}

/// Who is watching: at every start, except with one profile without a PIN. The one on last stands in front, in the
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
    /// One just made, till its face stands in the row.
    @State private var made: Profile?
    @State private var rowAt = ScrollPosition(idType: String.self)
    @State private var spots = Spots()

    /// Whose PIN is asked for; `next`: a parent's, before that one may be opened.
    private struct Pad: Equatable {
        let face: Profile
        var next: Profile?
    }
    /// Where each face is on the screen, and the row that scrolls.
    private final class Spots {
        var at: [String: CGRect] = [:], row = CGRect.zero
        func showsWhole(_ id: String) -> Bool { at[id].map { $0.minX >= row.minX && $0.maxX <= row.maxX } ?? false }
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
            if let shown { FaceWash(profile: shown) }
            if app.profiles.isEmpty { Roster().transition(.opacity) } else {
                all.opacity(pad == nil ? 1 : 0).animation(Motion.quick, value: pad == nil).allowsHitTesting(!going && passing == 0).accessibilityHidden(pad != nil)
                // One that goes would fall behind the colours without its own place.
                if let pad { asked(pad).disabled(app.phase == .main).accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).environment(\.flight, spots.at[pad.face.syncId]).transformEnvironment(\.passing) { if reduceMotion { $0 = 0 } }.id(pad.face.syncId).zIndex(1).transition(reduceMotion ? .opacity : AnyTransition(Passing())) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlayPreferenceValue(FaceSpots.self) { at in
            GeometryReader { g in Door(open: open, from: at[pad == nil ? shown?.syncId ?? "" : FaceSpots.pad].map { g[$0] } ?? CGRect(x: g.size.width / 2, y: g.size.height / 2, width: 0, height: 0)).fill(.black).blendMode(.destinationOut) }
                .ignoresSafeArea().allowsHitTesting(false)
        }
        .compositingGroup()
        .overlayPreferenceValue(FaceSpots.self) { at in
            GeometryReader { g in
                if let shown, let place = at[pad == nil ? shown.syncId : FaceSpots.pad] { Face(profile: shown, size: g[place].width).modifier(Grown(open: open, from: g[place], room: g.size)) }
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
            // Home opens out of where it stands, and the row can only go there once it has it.
            for turn in 0..<24 where !type.isAccessibilitySize && !spots.showsWhole(p.syncId) {
                if spots.at[p.syncId] != nil { if turn % 2 == 0 { rowAt.scrollTo(id: p.syncId, anchor: .center) } else { rowAt.scrollTo(edge: .trailing) } }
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
        ZStack {
            if type.isAccessibilitySize { list.multilineTextAlignment(.leading) } else {
                GeometryReader { g in if g.size.width > g.size.height { across } else { down(g.size.height < 620) } }.multilineTextAlignment(.center)
            }
        }
    }

    private func down(_ low: Bool) -> some View {
        VStack(spacing: 0) {
            heading.padding(.top, low ? 16 : 28)
            Spacer(minLength: 16)
            if let first { large(first) }
            if app.profiles.count > 1 { row.padding(.top, low ? 32 : 56) }
            Spacer(minLength: 16)
            add.padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
    }

    private var across: some View {
        VStack(spacing: 0) {
            heading.padding(.top, 16)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if let first { large(first).frame(maxWidth: .infinity) }
                if app.profiles.count > 1 { row.frame(maxWidth: .infinity) }
            }
            Spacer(minLength: 8)
            add
        }
    }

    /// The largest words go beside the faces, one under the other.
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heading.padding(.vertical, 12)
                ForEach([first].compactMap(\.self) + others, id: \.syncId) { p in
                    face(p, 76) { picture in HStack(spacing: 18) { picture; name(p, .title3.weight(.semibold), lines: 3) }.frame(maxWidth: .infinity, alignment: .leading) }
                }
                add.padding(.leading, -12)
            }
            .padding(.horizontal, 28).padding(.vertical, 24)
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
    }

    private var others: [Profile] { app.profiles.filter { $0.syncId != first?.syncId } }
    private var heading: some View {
        Text(tr("Who's watching?")).font(.headline).foregroundStyle(Theme.inkMuted).accessibilityAddTraits(.isHeader).accessibilityHidden(pad != nil).opacity(going ? 0 : 1).animation(Motion.quick, value: going)
    }

    private func large(_ p: Profile) -> some View {
        face(p, 150) { picture in VStack(spacing: 16) { picture; name(p, .title.bold(), lines: 2).padding(.horizontal, 28) } }
    }

    /// Centred while they fit, scrolled sideways once they don't.
    private var row: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(others, id: \.syncId) { p in face(p, 84) { picture in VStack(spacing: 10) { picture; name(p, .subheadline.weight(.medium), lines: 1) }.frame(width: 104) } }
            }
            .scrollTargetLayout().padding(.horizontal, Theme.inset)
        }
        .scrollPosition($rowAt).defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize, axes: .horizontal).scrollIndicators(.hidden).scrollClipDisabled()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spots] in spots.row = $0 }
    }

    private func face(_ p: Profile, _ size: CGFloat, @ViewBuilder _ cell: (AnyView) -> some View) -> some View {
        let id = p.syncId, away = pad?.face.syncId == id && !reduceMotion
        return Button { press(p) } label: {
            cell(AnyView(Face(profile: p, size: size).shadow(color: .black.opacity(0.3), radius: size / 8, y: size / 20)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spots] in spots.at[id] = $0 }
                .anchorPreference(key: FaceSpots.self, value: .bounds) { [id: $0] }
                // The one over the keys is this one, on its way: here it is back when that has landed.
                .opacity(away ? 0 : 1).animation(away ? nil : .linear(duration: 0.01).delay(0.5), value: away)))
                .contentShape(.rect)
        }
        .buttonStyle(Sinks(to: 1.05)).accessibilityLabel(p.name).accessibilityValue(app.hasPin(p) ? tr("PIN") : "").accessibilityHidden(pad != nil)
        .opacity(going && picked != id && !(picked == nil && id == first?.syncId) ? 0 : 1).animation(Motion.quick, value: going)
    }

    private func name(_ p: Profile, _ font: Font, lines: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(p.name).font(font).lineLimit(lines).minimumScaleFactor(lines > 1 ? 0.7 : 1)
            if app.hasPin(p) { Image(systemName: "lock.fill").font(lines > 1 ? .subheadline : .caption2).foregroundStyle(Theme.inkMuted) }
        }
        .opacity(going ? 0 : 1).animation(Motion.quick, value: going)
    }

    /// Its room is there without it too: the faces don't stand elsewhere for that.
    private var add: some View {
        ZStack {
            Color.clear.frame(width: 0, height: 44)
            if app.canAddHere {
                Button { if !going, passing == 0 { adds = true } } label: { Label(tr("Add profile"), systemImage: "plus").labelIconToTitleSpacing(8) }.buttonStyle(QuietWords()).accessibilityHidden(pad != nil).opacity(going ? 0 : 1).animation(Motion.quick, value: going)
            }
        }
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

/// What is cut out of the page so that Home shows: from a face's circle to the whole screen.
private struct Door: Shape {
    var open: CGFloat
    let from: CGRect
    var animatableData: CGFloat { get { open } set { open = newValue } }
    /// The face's place is where it is on the screen, in every language.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    static func rect(_ from: CGRect, _ room: CGSize, _ open: CGFloat) -> CGRect {
        func way(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * open }
        return CGRect(x: way(from.minX, 0), y: way(from.minY, 0), width: way(from.width, room.width), height: way(from.height, room.height))
    }

    func path(in rect: CGRect) -> Path {
        guard open > 0 else { return Path() }
        return Path(roundedRect: Self.rect(from, rect.size, open), cornerRadius: from.width / 2 * (1 - open))
    }
}

/// The pressed face over that: it grows with it and is gone before it is large.
private struct Grown: ViewModifier, Animatable {
    var open: CGFloat
    let from: CGRect, room: CGSize
    nonisolated var animatableData: CGFloat { get { open } set { open = newValue } }

    func body(content: Content) -> some View {
        let now = Door.rect(from, room, open)
        content.scaleEffect(now.width / max(from.width, 1)).position(x: now.midX, y: now.midY).opacity(open > 0 ? max(0, 1 - open * 1.7) : 0)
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
                    Nothing(symbol: "wifi.slash", title: tr("Couldn't load this page"), text: tr("Couldn't reach Harbor. Check your connection and try again."), action: tr("Try again")) { lost = false }.fixedSize(horizontal: false, vertical: true)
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
                guard app.active?.syncId == profile.syncId else { return }
                app.desk.question = Question(title: tr("Open {name} with {face}?", ["name": profile.name, "face": kind.name]), text: tr("Everyone whose face or finger opens this device could open the profile too."),
                                             action: tr("Use {face}", ["face": kind.name]), dismiss: tr("Not now")) { door.allow(app, profile, typed: stamp) }
            }
        }
    }
}
