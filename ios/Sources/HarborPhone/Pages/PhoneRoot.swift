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
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch app.phase {
            case .signIn: if let gate = app.gate { SignInPage(gate: gate).transition(.opacity) }
            case .who: WhoPage().transition(.opacity)
            case .pin(let p): PinPage(profile: p).transition(.opacity)
            // Another profile's are other pages: what was typed, scrolled to and laid open goes with the one who did.
            case .main: CurfewDoor(app: app, count: Running.shared.curfew.count) { MainTabs().id(app.active?.syncId) }.transition(.opacity)
            }
        }
        .id(ObjectIdentifier(app)).id(app.language)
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
