import HarborKit
import SwiftUI

/// The one model that runs. Held here and not by the view: making it reads and writes what views watch, so a view
/// that made it would be drawn again for it, and make the next.
@MainActor
@Observable
final class Running {
    static let shared = Running()
    private(set) var app: AppModel { didSet { curfew = Curfew(app) } }
    private(set) var curfew: Curfew

    private init() {
        let first = Running.made()
        curfew = Curfew(first)
        app = first
    }

    private static func made() -> AppModel {
        Handover.settle()
        let app = AppModel()
        Way.shared.app = app; Way.shared.follow(app)
        app.extras.downloads.follow(app)
        Task.detached(priority: .background) { AppPaths.collectionPictures.tidy(DefaultsStore()) }
        return app
    }

    /// What was the other account's is put away, and everything is read anew.
    func afresh() {
        let before = app
        Task {
            // Before what it holds is put away under its owner.
            await before.extras.downloads.leave()
            let next = Running.made()
            withAnimation(Motion.screen) { app = next }
        }
    }
}

public struct PhoneRoot: View {
    public init() {}

    public var body: some View {
        let app = Running.shared.app
        AppStage(app: app)
        .id(ObjectIdentifier(app))
        .environment(app)
        .environment(\.cardLook, app.cardLook)
        .environment(\.layoutDirection, app.isRightToLeft ? .rightToLeft : .leftToRight)
        .onChange(of: app.isRightToLeft, initial: true) { _, right in System.face(right: right) }
        .environment(\.locale, Locale(identifier: app.language))
        .foregroundStyle(Theme.ink).tint(Theme.ink).preferredColorScheme(.dark)
        .asks(Binding { app.desk.question } set: { app.desk.question = $0 })
        .onChange(of: Doors(pins: app.center.pinsChanged, there: app.profiles.map(\.syncId), out: app.phase == .signIn), initial: true) { FaceDoor.shared.settle(app, signedIn: app.harbor.signedIn) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .environment(\.pageWidth, width)
        .onReceive(NotificationCenter.default.publisher(for: .harborAfresh)) { _ in Running.shared.afresh() }
        .onChange(of: app.profiles.map(\.syncId)) { app.extras.ahead.profilesChanged() }
        .onOpenURL { app.open(link: $0) }
    }

    /// What Face ID's stand-ins for a PIN are checked against.
    private struct Doors: Equatable { let pins: Int, there: [String], out: Bool }
    @State private var width: CGFloat = 402
}

/// Which page there is: the sign-in, who is watching, or everything else.
private struct AppStage: View {
    let app: AppModel
    @State private var settled: Part
    /// How far the page that asks who is watching has opened to Home.
    @State private var open: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Part {
        case signIn, who, main
        init(_ p: AppModel.Phase) { self = switch p { case .signIn: .signIn; case .who, .pin: .who; case .main: .main } }
    }

    init(app: AppModel) {
        self.app = app
        let now = Part(app.phase)
        _settled = State(initialValue: now)
        _open = State(initialValue: now == .main ? 1 : 0)
    }

    var body: some View {
        let now = Part(app.phase)
        // Between who is watching and Home both stand there till the one has opened or closed over the other.
        let door = now != settled && now != .signIn && settled != .signIn
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if now == .signIn, let gate = app.gate { SignInPage(gate: gate).id(app.language).transition(.opacity) }
            // Another profile's are other pages: what was typed, scrolled to and laid open goes with the one who did.
            if now == .main || door {
                CurfewDoor(app: app, count: Running.shared.curfew.count) { MainTabs().id(app.active?.syncId) }.id(app.language).allowsHitTesting(now == .main).accessibilityHidden(now != .main).transition(door ? .identity : .opacity)
            }
            if now == .who || door { WhoPage(front: WhoOrder.front(app), pin: app.phase.pinned).modifier(Doorway(open: open)).zIndex(1).transition(door ? .identity : .opacity) }
        }
        .task(id: now) { await settle(now) }
    }

    /// Making Home takes longer than a frame: the door moves once it stands there, or nobody would see it move.
    private func settle(_ now: Part) async {
        let to: CGFloat = now == .main ? 1 : 0
        if open != to, now != .signIn, settled != .signIn {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            await withCheckedContinuation { done in withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { open = to } completion: { done.resume() } }
            guard !Task.isCancelled else { return }
        }
        open = to
        settled = now
    }
}

extension AppModel.Phase {
    var pinned: Profile? { if case .pin(let p) = self { p } else { nil } }
}
