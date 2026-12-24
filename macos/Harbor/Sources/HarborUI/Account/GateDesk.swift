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

    enum Form { case signIn, create, reset }

    private(set) var step = Step.form
    private(set) var form: Form
    var username: String
    var password = ""
    var again = ""
    var key = RecoveryKeyBlocks()
    private(set) var busy = false
    /// What went wrong.
    private(set) var note: String?
    /// About to start again: nothing here is to be used any more.
    private(set) var resting = false
    /// The last sign-in could not be let in over another account's things.
    private(set) var failed = Handover.takeFailed()
    /// The sign-in was ended by something other than a sign-out here.
    private(set) var ended: Bool
    /// This Mac was used before Harbor needed an account.
    let fromBefore: Bool

    @ObservationIgnored private unowned let app: AppModel

    init(app: AppModel, arriving: Bool = false) {
        self.app = app
        if arriving { step = .checking }
        let harbor = app.harbor, last = harbor.endedUsername
        ended = last != nil
        username = last ?? ""
        form = harbor.known == true ? .signIn : .create
        fromBefore = harbor.known == nil && Tips(app.store).setUp
    }

    private var reduce: Bool { app.reduceMotion }

    func turn(to f: Form) {
        guard !busy, f != form else { return }
        withAnimation(Motion.pick(Motion.close, reduce: reduce)) {
            form = f
            note = nil
            // A password typed for one is not the other's, but signing in and signing up share theirs.
            if f == .reset || form == .reset { password = ""; again = "" }
        }
    }

    // MARK: What is typed

    var name: String { username.trimmingCharacters(in: .whitespaces) }
    var nameIsRight: Bool { name.wholeMatch(of: /[a-zA-Z0-9_]{3,24}/) != nil }
    var differs: Bool { !again.isEmpty && again != password }

    var ready: Bool {
        switch form {
        case .signIn: !name.isEmpty && !password.isEmpty
        case .create: nameIsRight && password.count >= 8 && again == password
        case .reset: nameIsRight && key.isWhole && password.count >= 8 && again == password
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
            case .refused(let why): withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { note = why }
            case .signedIn(let code):
                password = ""; again = ""; key = RecoveryKeyBlocks()
                if let code { go(.code(code)) } else { proceed() }
            case .ignored: break
            }
        }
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
        for w in NSApp.windows { w.makeFirstResponder(nil) }
        withAnimation(.easeOut(duration: 0.42)) { resting = true }
        app.openAfresh()
    }

    /// It could not be started again: what is asked for happens the next time Harbor is opened.
    func stay() {
        withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { resting = false; step = .form; failed = true }
    }

    private func go(_ s: Step) { withAnimation(Motion.pick(Motion.open, reduce: reduce)) { step = s } }
}

enum GateAnswer { case signedIn(code: String?), refused(String), ignored }
