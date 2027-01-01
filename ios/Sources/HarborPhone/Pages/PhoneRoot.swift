import HarborKit
import SwiftUI

/// The one model that runs. Held here and not by the view: making it reads and writes what views watch, so a view
/// that made it would be drawn again for it, and make the next.
///
/// It is made only once the keychain can be read. iOS also starts the app while the phone is locked (a download is
/// through), and one made then would find nobody signed in, no keys and no sign-ins, and act on that. The system goes
/// on with the downloads meanwhile; when the phone is unlocked all of it is read as at any start.
@MainActor
@Observable
final class Running {
    static let shared = Running(reads: { UIApplication.shared.isProtectedDataAvailable && secrets.learn() && settings.settle() }, save: { secrets.save() }, inFront: { UIApplication.shared.applicationState != .background }) { made() }
    private static var secrets: KeychainStore { KeychainStore(service: AppPaths.bundleId) }
    private static var settings: NewInstall {
        let file = URL.libraryDirectory.appending(path: "Preferences/\(Bundle.main.bundleIdentifier ?? AppPaths.bundleId).plist")
        // Read before the phone was first unlocked, they may still be thought empty.
        return NewInstall(store: DefaultsStore(), secrets: secrets, onDisk: { UserDefaults.standard.synchronize(); return NewInstall.names(in: file) }) { FaceKeychain().clear() }
    }

    private(set) var app: AppModel? { didSet { curfew = app.map { Curfew($0) }; returning = app.map { Returning($0, front: inFront()) } } }
    private(set) var curfew: Curfew?
    @ObservationIgnored private(set) var returning: Returning?
    /// In front of somebody, and the keychain still gives nothing.
    private(set) var refused = false

    @ObservationIgnored private let reads: () -> Bool
    @ObservationIgnored private let save: () -> Void
    @ObservationIgnored private let inFront: () -> Bool
    @ObservationIgnored private let make: () -> AppModel
    /// What is there is another account's by now.
    @ObservationIgnored private var turns = false
    @ObservationIgnored private var misses = 0
    @ObservationIgnored private var again: Task<Void, Never>?
    @ObservationIgnored private var watches: [any NSObjectProtocol] = []
    /// Came while there was no app to open it.
    @ObservationIgnored private var link: (to: URL, of: String?)?

    init(reads: @escaping () -> Bool, save: @escaping () -> Void = {}, inFront: @escaping () -> Bool, notices: NotificationCenter = .default, make: @escaping () -> AppModel) {
        self.reads = reads; self.save = save; self.inFront = inFront; self.make = make
        for n in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification] {
            watches.append(notices.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.woken(opened: n == UIApplication.didBecomeActiveNotification) } })
        }
        watches.append(notices.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.returning?.leaves() } })
        look()
    }

    /// What the phone still has to send goes before anything is read again.
    private func woken(opened: Bool) {
        save(); look(); app?.watching.unlocked()
        if opened { PicturesAgain.shared.ask(); returning?.opens() }
    }

    /// Makes what is wanted, if it can be read now.
    func look() {
        guard app == nil || turns else { return }
        guard reads() else { return insist() }
        turns = false; misses = 0; refused = false
        let next = make()
        withAnimation(Motion.screen) { app = next }
        if let link { self.link = nil; next.open(link: link.to, of: link.of) }
    }

    /// Whoever looks at it doesn't lock the phone again for it to be asked anew.
    private func insist() {
        guard inFront(), again == nil else { return }
        again = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self else { return }
            again = nil
            misses += 1
            if misses == 6 {
                Words.current = AppModel.words(Words.normalize(DefaultsStore().string("uiLanguage")))
                withAnimation(Motion.quick) { refused = true }
            }
            look()
        }
    }

    /// `profile`: whose it is, where it is one's alone.
    func open(_ url: URL, of profile: String? = nil) { if let app { app.open(link: url, of: profile) } else { link = (url, profile) } }

    private static func made() -> AppModel {
        Handover.settle()
        let app = AppModel()
        Way.shared.app = app; Way.shared.follow(app); Hand.shared.follow(app)
        app.extras.downloads.follow(app)
        Task.detached(priority: .background) { AppPaths.collectionPictures.tidy(DefaultsStore()) }
        return app
    }

    /// What was the other account's is put away, and everything is read anew.
    func afresh() {
        guard let before = app else { return }
        Task {
            // Before what it holds is put away under its owner.
            await before.extras.downloads.leave()
            before.extras.storage.leave()
            before.extras.usage.leave()
            turns = true
            look()
        }
    }
}

public struct PhoneRoot: View {
    public init() {}

    public var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if let app = Running.shared.app, let curfew = Running.shared.curfew { stage(app, curfew.count).environment(\.isCovered, !StartOpening.shared.isOver).transition(.opacity) } else if Running.shared.refused {
                Nothing(symbol: "lock", title: tr("Something went wrong. Try again."), action: tr("Try again")) { Running.shared.look() }.transition(.opacity)
            }
            if !StartOpening.shared.isOver {
                OpeningCover(ready: Running.shared.app != nil || Running.shared.refused, hurries: StartOpening.shared.hurries) { StartOpening.shared.end() }
                    .ignoresSafeArea().accessibilityHidden(true).zIndex(1)
            }
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: .harborAfresh)) { _ in Running.shared.afresh() }
        .onOpenURL { StartOpening.shared.hurry(); if ["loaf", "harbor"].contains($0.scheme?.lowercased()) { TvDesk.shared.open($0) } else { Running.shared.open($0) } }
    }

    private func stage(_ app: AppModel, _ count: CurfewCount) -> some View {
        AppStage(app: app, count: count).modifier(Returns(app: app))
        .modifier(TvLayer.Goes(app: app)).modifier(TvLayer(app: app, when: SettingsWay.front(app) == nil))
        .id(ObjectIdentifier(app))
        .environment(app)
        .environment(\.cardLook, app.cardLook)
        .environment(\.layoutDirection, app.isRightToLeft ? .rightToLeft : .leftToRight)
        .onChange(of: app.isRightToLeft, initial: true) { _, right in System.face(right: right) }
        .environment(\.locale, Locale(identifier: app.language))
        .foregroundStyle(Theme.ink).tint(Theme.ink)
        .asks(Binding { app.desk.question } set: { app.desk.question = $0 })
        .modifier(DoorsSettle(app: app)).modifier(TellsOfMobileData(app: app))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .environment(\.pageWidth, width)
        .onChange(of: app.profiles.map(\.syncId)) { app.extras.ahead.profilesChanged() }
    }

    @State private var width: CGFloat = 402
}

/// Which page there is: the sign-in, who is watching, or everything else.
private struct AppStage: View {
    let app: AppModel
    let count: CurfewCount
    @State private var settled: Part
    /// How far the page that asks who is watching has opened to Home.
    @State private var open: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Part {
        case signIn, who, main
        init(_ p: AppModel.Phase) { self = switch p { case .signIn: .signIn; case .who, .pin: .who; case .main: .main } }
    }

    init(app: AppModel, count: CurfewCount) {
        self.app = app; self.count = count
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
            if now == .signIn, let gate = app.gate { SignInPage(gate: gate).id(app.language).transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.22)))) }
            // Another profile's are other pages: what was typed, scrolled to and laid open goes with the one who did.
            if now == .main || door {
                CurfewDoor(app: app, count: count) { MainTabs().id(app.active?.syncId) }.id(app.language).allowsHitTesting(now == .main).accessibilityHidden(now != .main).transition(door ? .identity : .opacity)
            }
            if now == .who || door { WhoPage(front: WhoOrder.front(app), pin: app.phase.pinned).modifier(Doorway(open: open)).allowsHitTesting(now == .who).zIndex(1).transition(door ? .identity : settled == .signIn ? .asymmetric(insertion: .opacity.combined(with: .offset(y: 24)).animation(Motion.screen.delay(0.22)), removal: .opacity) : .opacity) }
        }
        .task(id: now) { await settle(now) }
    }

    /// Making Home takes longer than a frame: the circle opens once Home stands there, or nobody would see it move.
    private func settle(_ now: Part) async {
        let to: CGFloat = now == .main ? 1 : 0
        if open != to, now != .signIn, settled != .signIn {
            try? await Task.sleep(for: .milliseconds(40))
            // On the way in it opens on a Home that has its rows, not one still filling. Not for long: a slow line waits behind an open door.
            for _ in 0..<30 where now == .main && (app.browse == nil || app.homeLoading) { try? await Task.sleep(for: .milliseconds(20)) }
            guard !Task.isCancelled else { return }
            await withCheckedContinuation { done in withAnimation(Motion.pick(Motion.door, reduce: reduceMotion), completionCriteria: .removed) { open = to } completion: { done.resume() } }
            guard !Task.isCancelled else { return }
        }
        open = to
        settled = now
    }
}

extension AppModel.Phase {
    var pinned: Profile? { if case .pin(let p) = self { p } else { nil } }
}
