import HarborKit
import SwiftUI

/// Into Harbor: the account, its recovery key when it is new, and what opens its sign-ins (GateDesk).
struct SignInPage: View {
    @Bindable var gate: GateDesk
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                switch gate.step {
                case .form: AccountForm(gate: gate).transition(.opacity)
                case .checking:
                    GateHead(title: tr("Signed in to Harbor"), text: tr("Checking…")).transition(.opacity)
                    ProgressView()
                case .code(let code): CodeStep(code: code, done: gate.proceed).transition(.opacity)
                case .key: KeyStep(done: app.arrive).transition(.opacity)
                }
            }
            .frame(maxWidth: 420).padding(.horizontal, 28).padding(.vertical, 32).frame(maxWidth: .infinity)
            .opacity(gate.resting ? 0 : 1).disabled(gate.resting)
        }
        .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { if gate.resting { ProgressView().padding(.bottom, 60).transition(.opacity) } }
    }
}

// MARK: Parts

struct GateHead: View {
    var symbol: String?
    let title: String
    var text: String?

    var body: some View {
        VStack(spacing: 12) {
            if let symbol { Image(systemName: symbol).font(.largeTitle).foregroundStyle(Theme.inkMuted).padding(.bottom, 4).accessibilityHidden(true) } else if let icon = UIImage(named: "Mark") {
                Image(uiImage: icon).resizable().frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 17)).padding(.bottom, 8).accessibilityHidden(true)
            }
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader).contentTransition(.opacity)
            if let text { Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).contentTransition(.opacity) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

/// A field to type in, with what is wrong with it under it.
struct GateBox<Field: View>: View {
    var wrong: String?
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            field.font(.body).fieldSide().padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 54).background(Theme.elevated, in: .rect(cornerRadius: 16))
            if let wrong { Text(wrong).font(.footnote).foregroundStyle(Theme.danger).padding(.horizontal, 18).transition(.opacity) }
        }
        .animation(Motion.quick, value: wrong)
    }
}

struct GateWhy: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(Theme.danger).multilineTextAlignment(.center).frame(maxWidth: .infinity).transition(.opacity) }
}

/// A code to read off, or to copy.
struct GateCodeBox: View {
    let code: String
    /// Copied by its button alone: what is picked out by hand goes to the owner's other devices too.
    var secret = false
    var body: some View {
        ZStack { if secret { words } else { words.textSelection(.enabled) } }
            .environment(\.layoutDirection, .leftToRight).padding(18).frame(maxWidth: .infinity).background(Theme.elevated, in: .rect(cornerRadius: 16))
    }

    private var words: some View { Text(code).font(.title3.weight(.semibold).monospaced()).minimumScaleFactor(0.6).multilineTextAlignment(.center) }
}

/// Covers what is under it once the app isn't in front: the phone keeps a picture of it for its list of open apps.
private struct HiddenAway: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View { content.overlay { if phase != .active { Theme.canvas.ignoresSafeArea() } } }
}
extension View { func hiddenAway() -> some View { modifier(HiddenAway()) } }

struct CopyButton: View {
    let text: String
    var words = tr("Copy code")
    var secret = false
    @State private var copied = 0
    var body: some View {
        Button(copied > 0 ? tr("Copied") : words, systemImage: copied > 0 ? "checkmark" : "doc.on.doc") { if secret { System.copy(secret: text, seconds: 120) } else { System.copy(text) }; copied += 1 }
            .contentTransition(.symbolEffect(.replace)).animation(Motion.quick, value: copied > 0)
            .task(id: copied) { if copied > 0, (try? await Task.sleep(for: .seconds(1.5))) != nil { copied = 0 } }
    }
}

// MARK: The account

private struct AccountForm: View {
    @Bindable var gate: GateDesk
    @Environment(AppModel.self) private var app
    @State private var key = ""
    @FocusState private var field: Field?
    private enum Field { case name, key, word, again }

    var body: some View {
        let creating = gate.form == .create, resets = gate.form == .reset
        VStack(spacing: 28) {
            GateHead(title: title, text: text)
            if TvDesk.shared.held?.known == true {
                Label(tr("Sign in, and your TV is set up with the same account."), systemImage: "tv").font(.subheadline).labelIconToTitleSpacing(12).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 14).background(Theme.surface, in: .rect(cornerRadius: 16)).transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            VStack(spacing: 12) {
                GateBox(wrong: !gate.name.isEmpty && creating && !gate.nameIsRight ? tr("3 to 24 letters, numbers, or underscores.") : nil) {
                    TextField(tr("Username"), text: $gate.username).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next).focused($field, equals: .name).onSubmit { field = resets ? .key : .word }
                }
                if resets {
                    GateBox {
                        TextField(tr("Recovery key"), text: $key).font(key.isEmpty ? .body : .body.monospaced()).textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .submitLabel(.next).focused($field, equals: .key).onSubmit { field = .word }.environment(\.layoutDirection, .leftToRight)
                    }
                    .onChange(of: key) { old, new in type(old, new) }
                }
                GateBox { SecureField(resets ? tr("New password") : tr("Password"), text: $gate.password).textContentType(creating || resets ? .newPassword : .password)
                    .submitLabel(creating || resets ? .next : .go).focused($field, equals: .word).onSubmit { creating || resets ? field = .again : go() } }
                if creating || resets {
                    GateBox(wrong: gate.differs ? tr("Passwords don't match.") : nil) {
                        SecureField(tr("Re-enter password"), text: $gate.again).textContentType(.newPassword).submitLabel(.go).focused($field, equals: .again).onSubmit(go)
                    }
                }
                if let why = gate.note { GateWhy(why).padding(.top, 4) }
                if let small { Text(small).font(.footnote).foregroundStyle(Theme.inkSubtle).tint(Theme.inkMuted).multilineTextAlignment(.center).padding(.horizontal, 6).padding(.top, 4) }
                MainButton(resets ? tr("Reset password") : creating ? tr("Create account") : tr("Sign in"), busy: gate.busy, go: go).opacity(gate.ready ? 1 : 0.45).disabled(!gate.ready).padding(.top, 8)
            }
            VStack(spacing: 4) {
                if gate.form == .signIn { Button(tr("Forgot password?")) { turn(.reset) } }
                Button(gate.form == .signIn ? tr("Create account") : tr("Sign in")) { turn(gate.form == .signIn ? .create : .signIn) }
                Button { field = nil; TvDesk.shared.scan() } label: { Label(tr("Set up a TV"), systemImage: "tv").labelIconToTitleSpacing(8) }
                Menu {
                    Picker(tr("Display language"), selection: Binding { app.language } set: { app.speak($0) }) { ForEach(Words.languages, id: \.code) { Text($0.nativeLabel).tag($0.code) } }
                } label: { Label(Words.languages.first { $0.code == app.language }?.nativeLabel ?? "", systemImage: "globe").font(.body).foregroundStyle(Theme.inkMuted).frame(minHeight: 44) }
                    .accessibilityLabel(tr("Display language"))
            }
            .buttonStyle(QuietWords())
        }
    }

    private var title: String {
        switch gate.form {
        case .signIn: gate.ended ? tr("You've been signed out.") : tr("Sign in to Harbor")
        case .create: tr("Create your Harbor account")
        case .reset: tr("Reset your password")
        }
    }

    private var text: String {
        if gate.failed { return tr("Something went wrong. Try again.") }
        return switch gate.form {
        case .signIn: gate.ended ? tr("Nothing on this device is syncing. Sign in again and it carries on.") : tr("Sign in to pick up where you left off.")
        case .create: tr("Keep your settings and profiles in sync across your devices.")
        case .reset: tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in.")
        }
    }

    /// What making an account comes with, and agrees to.
    private var small: AttributedString? {
        guard gate.form == .create else { return gate.form == .reset ? AttributedString(tr("The 20-character key from when you created your account. Paste it or type each block.")) : nil }
        var out = AttributedString(tr("By creating an account you agree to the {terms} and the {privacy}.", ["terms": "{terms}", "privacy": "{privacy}"]))
        for (mark, name, page) in [("{terms}", tr("Terms of Use"), HarborPages.terms), ("{privacy}", tr("Privacy Policy"), HarborPages.privacy)] {
            guard let at = out.range(of: mark) else { continue }
            var link = AttributedString(name)
            link.link = URL(string: page)
            link.underlineStyle = .single
            out.replaceSubrange(at, with: link)
        }
        return AttributedString(tr("At least 8 characters") + ". ") + out
    }

    /// The key's blocks are told apart while it grows; taking a letter off leaves the rest alone.
    private func type(_ old: String, _ new: String) {
        var blocks = RecoveryKeyBlocks()
        _ = blocks.paste(new)
        gate.key = blocks
        let tidy = blocks.blocks.filter { !$0.isEmpty }.joined(separator: "-")
        if new.count > old.count, tidy != new { key = tidy }
    }

    private func turn(_ form: GateDesk.Form) { field = nil; key = ""; gate.key = RecoveryKeyBlocks(); gate.turn(to: form) }
    private func go() { guard gate.ready else { return }; field = nil; gate.send() }
}

// MARK: After the account

/// The recovery key, shown this once: on only when it is said to be saved.
private struct CodeStep: View {
    let code: String
    let done: () -> Void
    @State private var saved = false

    var body: some View {
        GateHead(symbol: "key.fill", title: tr("Save your recovery code"),
                 text: tr("This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe."))
        VStack(spacing: 8) {
            GateCodeBox(code: code, secret: true)
            CopyButton(text: code, secret: true).buttonStyle(QuietWords())
        }
        .hiddenAway()
        Toggle(tr("I've saved my recovery code somewhere safe."), isOn: $saved).font(.subheadline).toggleStyle(.ink)
        MainButton(tr("Continue"), go: done).opacity(saved ? 1 : 0.45).disabled(!saved)
    }
}

/// After a sign-in where this phone doesn't have the account's key yet: without it the sealed sign-ins stay shut.
struct KeyStep: View {
    /// In Settings there is a page to go back to.
    var skips = true
    let done: () -> Void
    @Environment(AppModel.self) private var app
    @State private var at = At.ask
    @State private var code: String?
    @State private var typed = ""
    @State private var busy = false
    @State private var note: String?
    @FocusState private var typing: Bool
    private enum At { case ask, linking, typing }

    var body: some View {
        VStack(spacing: 28) {
            switch at {
            case .ask:
                GateHead(symbol: "key.fill", title: tr("This device needs your key"), text: tr("Approve it from a device that already has your sign-ins, or use your recovery key."))
                if let note { GateWhy(note) }
                VStack(spacing: 8) {
                    MainButton(tr("Approve from another device")) { turn(.linking) }
                    Button(tr("Use recovery key")) { turn(.typing) }
                    if skips { Button(tr("Not now"), action: done) }
                }
                .buttonStyle(QuietWords())
            case .linking:
                GateHead(symbol: "iphone.and.arrow.forward", title: tr("Approve from another device"), text: tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:"))
                if let code { GateCodeBox(code: code).transition(.opacity) }
                HStack(spacing: 10) { ProgressView(); Text(tr("Waiting for your other device…")).font(.subheadline).foregroundStyle(Theme.inkMuted) }
                Button(tr("common.cancel")) { turn(.ask) }.buttonStyle(QuietWords())
            case .typing:
                GateHead(symbol: "key.fill", title: tr("Use recovery key"), text: tr("The 20-character key from when you created your account. Paste it or type each block."))
                VStack(spacing: 12) {
                    GateBox { TextField(tr("Recovery key"), text: $typed).font(typed.isEmpty ? .body : .body.monospaced()).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.go).focused($typing).onSubmit(unlock)
                        .environment(\.layoutDirection, .leftToRight) }
                    if let note { GateWhy(note) }
                    MainButton(tr("Confirm"), busy: busy, go: unlock).opacity(typed.isEmpty ? 0.45 : 1).disabled(typed.isEmpty)
                    Button(tr("common.cancel")) { turn(.ask) }.buttonStyle(QuietWords())
                }
            }
        }
        .transition(.opacity)
        .task(id: at) {
            guard at == .linking else { typing = at == .typing; return }
            switch await app.link(name: UIDevice.current.model, shown: { c in withAnimation(Motion.quick) { code = c } }) {
            case .done: done()
            case .unreachable: turn(.ask, tr("Couldn't reach Harbor. Check your connection and try again."))
            case .expired: turn(.ask)
            case .left: break
            }
        }
    }

    private func turn(_ to: At, _ why: String? = nil) {
        withAnimation(Motion.quick) { at = to; note = why; code = nil; typed = "" }
    }

    private func unlock() {
        guard !busy, !typed.isEmpty else { return }
        busy = true
        withAnimation(Motion.quick) { note = nil }
        Task {
            defer { busy = false }
            guard await app.vault.unlockWithRecovery(typed) else { return withAnimation(Motion.quick) { note = tr("That recovery key didn't work.") } }
            await app.unlocked()
            done()
        }
    }
}
