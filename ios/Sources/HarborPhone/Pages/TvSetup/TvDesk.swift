import HarborKit
import SwiftUI

/// Setting up a TV from this phone: the code it shows, from the camera or a link, till somebody has said yes or no to it.
/// Held here and not by the model: a sign-in as another account makes a new one of those.
@MainActor
@Observable
final class TvDesk {
    static let shared = TvDesk()

    enum Step: Equatable {
        case looking
        /// Whether to set this one up, signed in as `name`.
        case asks(TvAsk, name: String, bringsSignins: Bool)
        case sending, done
        case failed(TvSetup.Failure)
    }

    /// A code nobody has been asked about yet.
    struct Held: Equatable {
        let id = UUID()
        let code: TvCode
        let since: ContinuousClock.Instant
        /// Its TV does ask to be set up.
        var known = false
        /// The session there was while nobody was in, empty without one. With another, somebody has signed in since.
        var before: String?
    }

    /// Who is in, as far as it matters here.
    enum Stand { case signedOut, waits, child, restricted, free }

    /// The camera's page is open.
    private(set) var scans = false
    /// What the sheet says; nil: there is none.
    private(set) var step: Step?
    private(set) var held: Held?
    /// The camera read one, and its TV is being asked.
    private(set) var taken: TvCode?
    /// Why a code the camera reads leads nowhere.
    private(set) var note: String?
    /// Goes up when a TV was set up and its sheet is closed.
    private(set) var finished = 0

    /// How long a code waits, and how long a page that has just come is left alone.
    @ObservationIgnored private let life: Duration
    @ObservationIgnored private let rest: Duration
    @ObservationIgnored private let make: (AppModel) -> TvSetup
    @ObservationIgnored private let opens: (URL) -> Void
    /// What is asked of the service now. An answer to an earlier one counts no more.
    @ObservationIgnored private var setup: TvSetup?
    @ObservationIgnored private var code: TvCode?
    @ObservationIgnored private var account = ""
    /// Said yes to.
    @ObservationIgnored private var agreed: TvAsk?
    /// Read, and no good. The TV may go on showing it for a while.
    @ObservationIgnored private var spent: [TvCode: TvSetup.Failure] = [:]
    @ObservationIgnored private var seen = ContinuousClock.now
    @ObservationIgnored private var forgets: Task<Void, Never>?

    init(life: Duration = .seconds(600), rest: Duration = .milliseconds(700), opens: @escaping (URL) -> Void = { System.open($0) },
         make: @escaping (AppModel) -> TvSetup = { TvSetup(harbor: $0.harbor, vault: $0.vault) }) {
        self.life = life; self.rest = rest; self.opens = opens; self.make = make
    }

    // MARK: From outside

    /// A link that names a TV. Nothing is sent for it without a yes.
    func open(_ link: URL) {
        guard step != .sending, let code = TvCode(link.absoluteString, service: "") else { return }
        close()
        hold(Held(code: code, since: .now))
    }

    private func hold(_ h: Held) {
        forgets?.cancel()
        withAnimation(Motion.quick) { held = h }
        forgets = Task { [weak self, life] in
            try? await Task.sleep(until: h.since + life)
            if !Task.isCancelled, self?.held?.id == h.id { self?.drop() }
        }
    }

    private func drop() { forgets?.cancel(); withAnimation(Motion.quick) { held = nil } }

    func stand(_ app: AppModel) -> Stand {
        guard app.phase != .signIn else { return .signedOut }
        // Whoever has just typed the account's password needn't pick a profile first.
        let anew = held?.before.map { $0 != Self.session(app) } ?? false
        guard app.phase == .main, let p = app.active else { return anew ? .free : .waits }
        if p.kid { return .child }
        guard anew || app.allows(.harborAccount) else { return .restricted }
        return app.settingUp || app.covered || FilmKeeper.shared.pageUp ? .waits : .free
    }

    /// The part of the secret that a renewal leaves as it is.
    private static func session(_ app: AppModel) -> String { app.harbor.signed?.refresh?.split(separator: ".").first.map(String.init) ?? "" }

    /// Goes on with the code that waits, as far as whoever is in lets it: asked again when either changes.
    func settle(_ app: AppModel) async {
        guard let h = held else { return }
        let stands = stand(app)
        switch stands {
        case .waits: return
        case .signedOut:
            // The first time only: the model a new account gets has that one's session already, on the way in.
            if h.before == nil { held?.before = Self.session(app) }
            if !h.known { await look(h.code, app) }
        case .child, .restricted, .free:
            guard (try? await Task.sleep(for: rest)) != nil, held?.id == h.id, stand(app) == stands else { return }
            guard stands == .free else {
                drop()
                return app.say(stands == .child ? tr("A child's profile can't set up a TV.") : tr("Harbor master cloud account management is restricted to the primary profile."), "tv")
            }
            await Way.shared.closeSheets()
            guard held?.id == h.id, stand(app) == .free else { return }
            step = .looking
            // Its own: taking the code ends what this runs in.
            Task { await look(h.code, app) }
            drop()
        }
    }

    // MARK: The camera

    func scan() { spent = [:]; close(); scans = true }

    /// What the camera reads, many times a second. A code is taken once.
    func saw(_ text: String, _ app: AppModel) {
        guard scans, step == nil, taken == nil else { return }
        guard let code = TvCode(text, service: app.harbor.api) else { return say(.foreign) }
        if let why = spent[code] { return say(why) }
        withAnimation(Motion.quick) { taken = code; note = nil }
        Task { await look(code, app) }
    }

    /// Stands as long as the code is seen, and a little after.
    private func say(_ why: TvSetup.Failure) {
        let words = Self.words(why)
        seen = .now
        guard note != words else { return }
        withAnimation(Motion.quick) { note = words }
        System.announce(words)
        Task {
            while note == words, seen + .seconds(2.5) > .now { try? await Task.sleep(until: seen + .seconds(2.5)) }
            if note == words { withAnimation(Motion.quick) { note = nil } }
        }
    }

    static func words(_ why: TvSetup.Failure) -> String {
        switch why {
        case .foreign: tr("This code isn't from a Harbor TV.")
        case .ended: tr("This code has ended. Scan the one your TV shows now.")
        case .unreachable: tr("Couldn't reach Harbor. Check your connection and try again.")
        case .unavailable: tr("This TV can't be set up right now. Try again in a while.")
        }
    }

    // MARK: The TV

    private func look(_ code: TvCode, _ app: AppModel) async {
        let setup = make(app)
        self.setup = setup; self.code = code; agreed = nil
        do {
            let found = try await setup.look(code), brings = await TvSetup.bringsSignins(app.vault)
            guard self.setup === setup else { return }
            switch found {
            case .page(let page):
                close(); drop()
                opens(page)
            case .setup(let ask):
                guard app.phase != .signIn, let name = app.username, let id = app.harbor.accountId else {
                    // The sign-in page goes on with it.
                    var h = held?.code == code ? held! : Held(code: code, since: .now)
                    h.known = true
                    h.before = h.before ?? Self.session(app)
                    close()
                    return hold(h)
                }
                account = id
                move(.asks(ask, name: name, bringsSignins: brings))
            }
        } catch {
            // Called off, not failed: what waits is looked at again.
            guard self.setup === setup, !Task.isCancelled else { return }
            drop()
            guard error != .foreign || !scans else { spent[code] = error; withAnimation(Motion.quick) { taken = nil }; return say(error) }
            fail(error)
        }
    }

    /// Yes: this is the one place anything is sent from.
    func agree() {
        guard case .asks(let ask, _, _) = step else { return }
        agreed = ask
        send(ask)
    }

    private func send(_ ask: TvAsk) {
        guard let setup else { return }
        move(.sending)
        let account = account
        Task {
            do throws(TvSetup.Failure) {
                try await setup.send(ask, to: account)
                if self.setup === setup { move(.done) }
            } catch { if self.setup === setup { fail(error) } }
        }
    }

    private func fail(_ why: TvSetup.Failure) {
        if let code, why == .ended || why == .foreign { spent[code] = why }
        move(.failed(why))
    }

    func again(_ app: AppModel) {
        guard case .failed = step, let code else { return }
        if let agreed { return send(agreed) }
        move(.looking)
        Task { await look(code, app) }
    }

    func scanAnother() {
        let open = scans
        close()
        if open { scans = true } else { scan() }
    }

    /// The sheet and the camera go, and with them what was made for a TV that never got it.
    func close() {
        guard step != .sending else { return }
        if step == .done { finished += 1 }
        if let setup { Task { [agreed] in await setup.giveUp(agreed) } }
        setup = nil; code = nil; agreed = nil
        step = nil; scans = false; taken = nil; note = nil
    }

    private func move(_ s: Step) {
        withAnimation(Motion.quick) { step = s }
        switch s {
        case .asks: System.announce(tr("Set up this TV?"))
        case .sending: System.announce(tr("Setting up your TV…"))
        case .done: System.announce(tr("Your TV is ready"))
        case .failed(let why): System.announce(Self.words(why))
        case .looking: break
        }
    }
}

/// The camera's page and the sheet, over whatever is open: the app, or Settings while that lies over it.
struct TvLayer: ViewModifier {
    let app: AppModel
    /// Of the two only the one in front shows them.
    let when: Bool
    @State private var desk = TvDesk.shared

    private struct Moment: Equatable { let held: UUID?, stand: TvDesk.Stand }

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: shown { desk.scans }) {
                TvScanPage().sheet(isPresented: shown { desk.scans && desk.step != nil }) { TvSheet().environment(app) }.environment(app)
            }
            .sheet(isPresented: shown { !desk.scans && desk.step != nil }) { TvSheet().environment(app) }
    }

    /// Whoever pulls it down closes all of it. What was taken down here says so as well, a while later: that closes nothing.
    private func shown(_ now: @escaping () -> Bool) -> Binding<Bool> { Binding { when && now() } set: { if !$0, when, now() { desk.close() } } }

    /// Once, on the app itself: what waits goes on when somebody is in.
    struct Goes: ViewModifier {
        let app: AppModel
        @State private var desk = TvDesk.shared
        func body(content: Content) -> some View {
            content
                .task(id: Moment(held: desk.held?.id, stand: desk.stand(app))) { await desk.settle(app) }
                .onChange(of: app.phase == .signIn) { _, out in if out { desk.close() } }
        }
    }
}
