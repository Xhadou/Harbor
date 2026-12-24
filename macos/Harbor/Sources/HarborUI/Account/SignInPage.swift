import AppKit
import HarborKit
import SwiftUI

/// The page Harbor shows when nobody is signed in: sign in, make an account or reset a forgotten
/// password, in the look of the account menu's panel (sign-in-page.tsx, account-auth-form.tsx).
struct SignInView: View {
    let model: AppModel
    let desk: GateDesk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 32) {
                    head
                    panel
                    if desk.step == .form { LanguagePick(model: model).transition(.opacity) }
                }
                .frame(width: 344)
                .opacity(desk.resting ? 0 : 1).disabled(desk.resting)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var head: some View {
        VStack(spacing: 16) {
            HarborMark(size: 60)
            VStack(spacing: 10) {
                Text(desk.ended ? tr("You've been signed out.") : tr("welcome.title"))
                    .font(.system(size: 32, weight: .medium)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let word { Text(word).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2) }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var word: String? {
        if desk.failed { return tr("Something went wrong. Try again.") }
        if desk.ended { return tr("Nothing on this Mac is syncing. Sign in again and it carries on.") }
        return desk.fromBefore ? tr("Harbor now needs an account. Your profiles and settings on this Mac move into it.") : nil
    }

    private var panel: some View {
        ZStack(alignment: .top) {
            Group {
                switch desk.step {
                case .form: if desk.form == .reset { ResetForm(desk: desk).id("reset") } else { AccountForm(desk: desk).id("account") }
                case .checking: PanelHead(icon: .key, title: tr("Signed in to Harbor"), text: tr("Checking…"))
                case .code(let code): CodeStep(code: code, done: desk.proceed)
                case .key: KeyStep(model: model, done: model.arrive)
                }
            }
            .transition(.opacity)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(Theme.elevated.opacity(0.9), in: .rect(cornerRadius: 16, style: .continuous))
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PanelLook.edge, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 18)
    }
}

/// Setup asks for the language too, but only once there is an account to set up.
private struct LanguagePick: View {
    let model: AppModel
    @State private var opener = MenuOpener()
    @State private var over = false

    var body: some View {
        Button {
            opener.open(Words.languages.map { l in .init(title: l.nativeLabel, on: l.code == model.language) { model.speak(l.code) } })
        } label: {
            HStack(spacing: 6) {
                Text(Words.languages.first { $0.code == model.language }?.nativeLabel ?? "").font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(over ? Theme.ink : Theme.inkSubtle)
            .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(MenuAnchor(opener: opener))
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.15), value: over)
        .accessibilityLabel(tr("Display language"))
        .accessibilityValue(Words.languages.first { $0.code == model.language }?.nativeLabel ?? "")
    }
}

// MARK: Sign in, or make an account

private struct AccountForm: View {
    let desk: GateDesk
    @FocusState private var field: GateFocus?

    var body: some View {
        @Bindable var desk = desk
        let creating = desk.form == .create
        VStack(spacing: 0) {
            PanelHead(title: creating ? tr("Create your Harbor account") : tr("Sign in to Harbor"),
                      text: creating ? tr("Keep your settings and profiles in sync across your devices.") : tr("Sign in to pick up where you left off."))
            GateRule()
            VStack(alignment: .leading, spacing: 12) {
                GateSwitch(options: [(.signIn, tr("Sign in")), (.create, tr("Create account"))], picked: desk.form) { desk.turn(to: $0) }.disabled(desk.busy)
                GateField(label: tr("Username"), text: $desk.username, placeholder: tr("yourname"), kind: .username, me: .username, focus: $field,
                          wrong: creating && !desk.name.isEmpty && !desk.nameIsRight ? tr("3 to 24 letters, numbers, or underscores.") : nil) { field = .password }
                GateField(label: tr("Password"), text: $desk.password, placeholder: creating ? tr("At least 8 characters") : tr("Your password"),
                          kind: creating ? .newPassword : .password, me: .password, focus: $field) { creating && desk.again.isEmpty ? (field = .again) : desk.send() }
                if creating {
                    GateField(label: tr("Re-enter password"), text: $desk.again, kind: .newPassword, me: .again, focus: $field,
                              wrong: desk.differs ? tr("Passwords don't match.") : nil, submit: desk.send)
                        .transition(.opacity)
                } else {
                    Button(tr("Forgot password?")) { desk.turn(to: .reset) }
                        .buttonStyle(GateLinkStyle()).disabled(desk.busy)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, -6)
                        .transition(.opacity)
                }
                if let note = desk.note { GateNote(text: note) }
                if creating {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        LineIcon.key.image.resizable().frame(width: 12, height: 12).offset(y: 2)
                        Text(tr("We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password."))
                    }
                    .modifier(GateSmall()).transition(.opacity)
                    AccountTerms().modifier(GateSmall()).transition(.opacity)
                }
            }
            .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 4)
            GateRule()
            GateAction(title: creating ? tr("Create my account") : tr("Sign in"), icon: .enter, busy: desk.busy, action: desk.send).disabled(!desk.ready)
        }
        .modifier(FirstField(field: $field) { desk.username.isEmpty ? .username : .password })
        .animation(Motion.quick, value: desk.name.isEmpty || desk.nameIsRight)
        .animation(Motion.quick, value: desk.differs)
    }
}

/// What making an account agrees to, with both documents a press away (account-terms.tsx).
struct AccountTerms: View {
    var body: some View {
        Text(words).tint(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// The names go in as links, wherever the language puts them.
    private var words: AttributedString {
        let said = tr("By creating an account you agree to the {terms} and the {privacy}.", ["terms": "{terms}", "privacy": "{privacy}"])
        var out = AttributedString(said)
        for (mark, name, page) in [("{terms}", tr("Terms of Use"), LicencesPart.terms), ("{privacy}", tr("Privacy Policy"), LicencesPart.privacy)] {
            guard let at = out.range(of: mark) else { continue }
            var link = AttributedString(name)
            link.link = URL(string: page)
            link.underlineStyle = .single
            link.font = .system(size: 11.5, weight: .medium)
            out.replaceSubrange(at, with: link)
        }
        return out
    }
}

// MARK: A forgotten password

/// account-recover-form.tsx.
private struct ResetForm: View {
    let desk: GateDesk
    @FocusState private var field: GateFocus?

    var body: some View {
        @Bindable var desk = desk
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Button { desk.turn(to: .signIn) } label: { LineIcon.back.image.flipsForRightToLeftLayoutDirection(true).frame(width: 28, height: 28) }
                    .buttonStyle(GateQuietStyle(corner: true)).disabled(desk.busy).keyboardShortcut(.cancelAction)
                    .help(tr("Back")).accessibilityLabel(tr("Back"))
                PanelHead(title: tr("Reset your password"),
                          text: tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in."), padded: false).padding(.top, 5)
            }
            .padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 10)
            GateRule()
            VStack(alignment: .leading, spacing: 12) {
                GateField(label: tr("Username"), text: $desk.username, placeholder: tr("yourname"), kind: .username, me: .username, focus: $field) { field = .block(0) }
                RecoveryKeyField(key: $desk.key, focus: $field) { field = .password }
                GateField(label: tr("New password"), text: $desk.password, placeholder: tr("At least 8 characters"), kind: .newPassword, me: .password, focus: $field) { field = .again }
                GateField(label: tr("Re-enter password"), text: $desk.again, kind: .newPassword, me: .again, focus: $field,
                          wrong: desk.differs ? tr("Passwords don't match.") : nil, submit: desk.send)
                if let note = desk.note { GateNote(text: note) }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            GateRule()
            GateAction(title: tr("Reset password"), busy: desk.busy, action: desk.send).disabled(!desk.ready)
        }
        .modifier(FirstField(field: $field) { desk.username.isEmpty ? .username : .block(0) })
        .animation(Motion.quick, value: desk.differs)
    }
}

/// Four blocks of five, typed one after another or pasted whole.
private struct RecoveryKeyField: View {
    @Binding var key: RecoveryKeyBlocks
    var focus: FocusState<GateFocus?>.Binding
    let submit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                GateLabel(text: tr("Recovery key"))
                Spacer()
                Button {
                    if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty { focus.wrappedValue = .block(key.paste(text)) }
                } label: {
                    HStack(spacing: 6) { LineIcon.paste.image.resizable().frame(width: 12, height: 12); Text(tr("Paste")) }
                }
                .buttonStyle(GateLinkStyle(small: true))
            }
            HStack(spacing: 6) {
                ForEach(0..<RecoveryKeyBlocks.count, id: \.self) { i in
                    TextField("•••••", text: $key.blocks[i])
                        .textFieldStyle(.plain).autocorrectionDisabled().tint(Theme.ink)
                        .font(.system(size: 13, design: .monospaced)).tracking(1.2).multilineTextAlignment(.center)
                        .focused(focus, equals: .block(i))
                        .onChange(of: key.blocks[i]) { if let next = key.settle(i), focus.wrappedValue == .block(i) { focus.wrappedValue = .block(next) } }
                        .onKeyPress(.delete) {
                            guard key.blocks[i].isEmpty, i > 0 else { return .ignored }
                            focus.wrappedValue = .block(i - 1)
                            return .handled
                        }
                        .onSubmit(submit)
                        .modifier(GateWell(lit: focus.wrappedValue == .block(i), inset: 4))
                        .accessibilityLabel(tr("Recovery key block {current} of {total}", ["current": i + 1, "total": RecoveryKeyBlocks.count]))
                    if i < RecoveryKeyBlocks.count - 1 { Text("-").font(.system(size: 13)).foregroundStyle(Theme.inkSubtle.opacity(0.6)).accessibilityHidden(true) }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(tr("The 20-character key from when you created your account. Paste it or type each block.")).modifier(GateSmall())
        }
    }
}

// MARK: After the account

/// The recovery key, shown this once: on only when it is said to be saved (recovery-code-panel.tsx).
private struct CodeStep: View {
    let code: String
    let done: () -> Void
    @State private var saved = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHead(icon: .key, title: tr("Save your recovery code"), text: tr(
                "This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe."))
            GateRule()
            VStack(spacing: 6) {
                VStack(spacing: 4) {
                    GateCode(code: code)
                    CopyButton(code: code)
                }
                .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6).frame(maxWidth: .infinity)
                .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PanelLook.edgeSoft, lineWidth: 1))
                Button { withAnimation(Motion.quick) { saved.toggle() } } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 5).fill(saved ? Theme.ink : Theme.ink.opacity(0.07)).frame(width: 18, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(PanelLook.edge, lineWidth: saved ? 0 : 1))
                            .overlay { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.canvas).opacity(saved ? 1 : 0) }
                        Text(tr("I've saved my recovery code somewhere safe.")).font(.system(size: 12.5)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(GateQuietStyle(wide: true))
                .accessibilityAddTraits(saved ? [.isToggle, .isSelected] : .isToggle)
            }
            .padding(.horizontal, 4).padding(.top, 4)
            GateRule()
            GateAction(title: tr("Continue"), action: done).disabled(!saved)
        }
    }
}

private struct CopyButton: View {
    let code: String
    @State private var copied = 0

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
            copied += 1
        } label: {
            HStack(spacing: 8) {
                (copied > 0 ? LineIcon.tick : .copy).image.resizable().frame(width: 14, height: 14)
                Text(copied > 0 ? tr("Copied") : tr("Copy code")).font(.system(size: 12.5, weight: .medium))
            }
        }
        .buttonStyle(GateQuietStyle())
        .animation(Motion.quick, value: copied > 0)
        .task(id: copied) { if copied > 0, (try? await Task.sleep(for: .seconds(1.5))) != nil { copied = 0 } }
    }
}

/// After a sign-in where this Mac doesn't have the account's key yet: without it the sealed Stremio
/// sign-in stays shut, and Stremio would be asked for again (vault-key-panel.tsx).
private struct KeyStep: View {
    let model: AppModel
    let done: () -> Void
    private enum At { case ask, linking, typing }
    @State private var at = At.ask
    @State private var code: String?
    @State private var typed = ""
    @State private var busy = false
    @State private var note: String?
    @FocusState private var field: GateFocus?

    var body: some View {
        VStack(spacing: 0) {
            switch at {
            case .ask:
                PanelHead(icon: .key, title: tr("This device needs your key"),
                          text: tr("Approve it from a device that already has your sign-ins, or use your recovery key."))
                GateRule()
                if let note { GateNote(text: note).padding(.horizontal, 10).padding(.bottom, 6) }
                GateAction(title: tr("Approve from another device")) { turn(.linking) }
                Button { turn(.typing) } label: { Text(tr("Use recovery key")).frame(maxWidth: .infinity) }.buttonStyle(GateQuietStyle(wide: true)).padding(.top, 4)
                GateRule()
                Button(action: done) { Text(tr("Not now")).frame(maxWidth: .infinity) }.buttonStyle(GateQuietStyle(wide: true))
            case .linking:
                PanelHead(icon: .key, title: tr("Approve from another device"),
                          text: tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:"))
                GateRule()
                ZStack { if let code { GateCode(code: code).transition(.opacity) } else { ProgressView().controlSize(.small) } }
                    .frame(maxWidth: .infinity, minHeight: 20).padding(12)
                    .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PanelLook.edgeSoft, lineWidth: 1)).padding(.horizontal, 4)
                Text(tr("Waiting for your other device…")).modifier(GateSmall()).padding(.horizontal, 10).padding(.top, 8)
                GateRule()
                back
            case .typing:
                PanelHead(icon: .key, title: tr("Use recovery key"))
                GateRule()
                VStack(alignment: .leading, spacing: 10) {
                    GateField(label: tr("Recovery key"), text: $typed, kind: .plain, me: .username, focus: $field, submit: unlock)
                    if let note { GateNote(text: note) }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                GateAction(title: tr("Confirm"), busy: busy, action: unlock).disabled(typed.isEmpty)
                back.padding(.top, 4)
            }
        }
        .transition(.opacity)
        .task(id: at) {
            guard at == .linking else { if at == .typing { field = .username }; return }
            switch await model.link(shown: { c in withAnimation(Motion.quick) { code = c } }) {
            case .done: done()
            case .unreachable: note = tr("Couldn't reach Harbor. Check your connection and try again."); turn(.ask, keepsNote: true)
            case .expired: turn(.ask)
            case .left: break
            }
        }
    }

    private var back: some View {
        Button { turn(.ask) } label: { Text(tr("common.cancel")).frame(maxWidth: .infinity) }.buttonStyle(GateQuietStyle(wide: true)).keyboardShortcut(.cancelAction)
    }

    private func turn(_ to: At, keepsNote: Bool = false) {
        withAnimation(Motion.close) {
            at = to
            if !keepsNote { note = nil }
            code = nil
            typed = ""
        }
    }

    private func unlock() {
        guard !busy, !typed.isEmpty else { return }
        busy = true
        note = nil
        Task {
            defer { busy = false }
            guard await model.vault.unlockWithRecovery(typed) else { return withAnimation(Motion.quick) { note = tr("That recovery key didn't work.") } }
            await model.refreshAccount()
            done()
        }
    }
}
