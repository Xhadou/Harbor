import HarborKit
import SwiftUI

/// What the sign-in page is at (sign-in-page.tsx). Kept outside the page, which is built again
/// when the language changes, so that nothing typed is lost.
@MainActor
@Observable
final class GateDesk {
    enum Step: Equatable {
        case form
        /// Signed in before a restart: its profiles have still to come.
        case checking
        /// The account's recovery key, shown this once.
        case code(String)
        /// This Mac still lacks what opens the account's sign-ins.
        case key
    }

    enum Form {
        case signIn, create, reset

        /// What it asks for, one thing after another. The phone asks for all of it at once.
        var asks: [Ask] {
            switch self {
            case .signIn: [.name, .password]
            case .create: [.name, .password, .again, .agree]
            case .reset: [.name, .key, .password, .again]
            }
        }
    }

    enum Ask {
        case name, key, password, again
        /// Nothing to type: what making an account comes with, and the button for it.
        case agree
    }

    struct Place: Hashable { var form: Form, ask: Ask }

    private(set) var step = Step.form
    private(set) var form: Form
    private(set) var ask: Ask
    /// The places before this one, which is where back leads.
    private(set) var trail: [Place]
    /// Where the page began: what it has to say first stands there.
    let start: Place
    var username: String
    var password = ""
    var again = ""
    var key = RecoveryKeyBlocks()
    private(set) var busy = false
    /// What went wrong.
    private(set) var note: String?
    /// Went on without the right answer.
    private(set) var tried = false
    /// About to start again: nothing here is to be used any more.
    private(set) var resting = false
    /// The last sign-in could not be let in over another account's things.
    private(set) var failed = Handover.takeFailed()
    /// The sign-in was ended by something other than a sign-out here.
    private(set) var ended: Bool
    /// This Mac was used before Harbor needed an account.
    let fromBefore: Bool

    @ObservationIgnored private unowned let app: AppModel
    /// Sent back to put one answer right: the ones after it stand.
    @ObservationIgnored private var mends = false

    init(app: AppModel, arriving: Bool = false) {
        self.app = app
        if arriving { step = .checking }
        let harbor = app.harbor, last = harbor.endedUsername
        ended = last != nil
        username = last ?? ""
        // Whose sign-in it was is known.
        start = harbor.known == true ? Place(form: .signIn, ask: last == nil ? .name : .password) : Place(form: .create, ask: .name)
        form = start.form
        ask = start.ask
        trail = start.ask == .name ? [] : [Place(form: start.form, ask: .name)]
        fromBefore = harbor.known == nil && Tips(app.store).setUp
    }

    private var reduce: Bool { app.reduceMotion }

    func turn(to f: Form) {
        guard !busy, f != form else { return }
        mends = false
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) {
            let named = ask != .name && nameIsRight
            move(to: Place(form: f, ask: .name))
            // The name was given on the way here.
            if f == .reset, named { move(to: Place(form: f, ask: .key)) }
        }
    }

    // MARK: One thing at a time

    var place: Place { Place(form: form, ask: ask) }
    var canGoBack: Bool { step == .form && !busy && !trail.isEmpty }

    /// On to the next thing asked for, or off with all of it after the last.
    func next() {
        guard !busy, step == .form else { return }
        guard answers(ask) else {
            return withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { note = nil; tried = true }
        }
        let after = Array(form.asks.drop { $0 != ask }.dropFirst())
        guard let to = mends ? after.firstIndex(where: { $0 == .agree || !answers($0) }) : after.indices.first else { return send() }
        mends = mends && after[to] != .agree
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) { for a in after[...to] { move(to: Place(form: form, ask: a)) } }
    }

    func back() {
        guard canGoBack, let last = trail.last else { return }
        mends = false
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) { move(to: last) }
    }

    /// Back to the name, from anywhere after it.
    func rename() {
        guard canGoBack, ask != .name else { return }
        mends = false
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) { move(to: Place(form: form, ask: .name)) }
    }

    /// Typing takes back what was said about it.
    func touched() {
        guard note != nil || tried || failed else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { note = nil; tried = false; failed = false }
    }

    private func move(to p: Place) {
        // A password typed for one is not the other's, but signing in and signing up share theirs.
        if (p.form == .reset) != (form == .reset) { password = ""; again = ""; key = RecoveryKeyBlocks() }
        if let i = trail.firstIndex(of: p) { trail.removeSubrange(i...) } else if p != place { trail.append(place) }
        form = p.form
        ask = p.ask
        note = nil
        tried = false
    }

    /// The rule for an answer, under its field.
    static func rule(_ p: Place) -> String? {
        switch p.ask {
        case .name: p.form == .signIn ? nil : tr("3 to 24 letters, numbers, or underscores.")
        case .key: tr("The 20-character key from when you created your account.")
        case .password: p.form == .signIn ? nil : tr("At least 8 characters")
        case .again, .agree: nil
        }
    }

    /// What is wrong here.
    var trouble: String? {
        if let note { return note }
        if failed { return tr("Something went wrong. Try again.") }
        guard tried, !answers(ask) else { return nil }
        return ask == .again && !again.isEmpty ? tr("Passwords don't match.") : Self.rule(place)
    }

    // MARK: What is typed

    var name: String { username.trimmingCharacters(in: .whitespaces) }
    var nameIsRight: Bool { name.wholeMatch(of: /[a-zA-Z0-9_]{3,24}/) != nil }
    var differs: Bool { !again.isEmpty && again != password }

    var ready: Bool { form.asks.allSatisfy(answers) }

    func answers(_ a: Ask) -> Bool {
        switch a {
        case .name: form == .signIn ? !name.isEmpty : nameIsRight
        case .key: key.isWhole
        case .password: form == .signIn ? !password.isEmpty : password.count >= 8
        case .again: again == password
        case .agree: true
        }
    }

    // MARK: Sent

    func send() {
        guard ready, !busy else { return }
        busy = true
        withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { note = nil; failed = false }
        Task {
            let answer = switch form {
            case .signIn: await app.signIn(username: name, password: password)
            case .create: await app.signUp(username: name, password: password, again: again)
            case .reset: await app.recover(username: name, key: key.text, password: password)
            }
            busy = false
            switch answer {
            case .refused(let why, let part): refused(why, part.map(Ask.init))
            case .signedIn(let code):
                password = ""; again = ""; key = RecoveryKeyBlocks()
                if let code { go(.code(code)) } else { proceed() }
            case .ignored: break
            }
        }
    }

    /// Said where the answer it is about was given.
    private func refused(_ why: String, _ a: Ask?) {
        guard let a, a != ask, trail.contains(Place(form: form, ask: a)) else {
            return withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { note = why }
        }
        mends = true
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) { move(to: Place(form: form, ask: a)); note = why }
    }

    /// On from the account: to its key when this Mac lacks it, else into Harbor. Another account's things are
    /// here: they are put away by a new start, and the rest follows it.
    func proceed() {
        if app.changesHands { return restart() }
        if app.vaultStatus == .locked { go(.key) } else { app.arrive() }
    }

    func restart() {
        guard !resting else { return }
        // The system's own offer of passwords stays with a field that is being typed in.
        System.endTyping()
        withAnimation(.easeOut(duration: 0.42)) { resting = true }
        app.openAfresh()
    }

    /// It could not be started again: what is asked for happens the next time Harbor is opened.
    func stay() {
        withAnimation(Motion.pick(Motion.quick, reduce: reduce)) {
            resting = false
            step = .form
            failed = true
            // There is an account by now, and what was typed for it is gone.
            form = .signIn
            ask = .password
            trail = [Place(form: .signIn, ask: .name)]
        }
    }

    private func go(_ s: Step) { withAnimation(Motion.pick(Motion.open, reduce: reduce)) { step = s } }
}

extension GateDesk.Ask {
    init(_ part: TypedPart) {
        self = switch part {
        case .name: .name
        case .password: .password
        case .again: .again
        case .key: .key
        }
    }
}

enum GateAnswer { case signedIn(code: String?), refused(String, about: TypedPart?), ignored }
