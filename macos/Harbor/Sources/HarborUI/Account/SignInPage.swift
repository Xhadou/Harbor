import AppKit
import HarborKit
import SwiftUI

/// The page Harbor shows when nobody is signed in: sign in, make an account or reset a forgotten password,
/// one question at a time (GateDesk). The mark, the dots and the language stay where they are.
struct SignInView: View {
    let model: AppModel
    let desk: GateDesk
    @State private var keys = KeyDesk()
    @FocusState private var focus: GatePage?

    var body: some View {
        GeometryReader { room in
            let low = room.size.height < 620
            let mark: CGFloat = low ? 58 : 76, top = max(low ? 40 : 56, (room.size.height - 500) / 2), foot: CGFloat = low ? 74 : 92
            ScrollView {
                VStack(spacing: 0) {
                    HarborMark(size: mark).accessibilityHidden(true)
                        .frame(width: StepLook.column).overlay(alignment: .leading) { backArrow }
                        .padding(.top, top).padding(.bottom, low ? 16 : 26)
                    StepStage(page: page, depth: depth, step: step)
                        .frame(minHeight: max(0, room.size.height - top - mark - (low ? 16 : 26) - foot), alignment: .top)
                    VStack(spacing: low ? 8 : 16) {
                        dots
                        LanguagePick(model: model)
                    }
                    .frame(height: foot, alignment: .top)
                }
                .padding(.horizontal, 32).frame(maxWidth: .infinity)
                .opacity(desk.resting ? 0 : 1).disabled(desk.resting)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task(id: page) { await takeKeyboard() }
        .task(id: page) { if page == .key(.linking) { await keys.link(model, done: model.arrive) } }
    }

    private var page: GatePage {
        switch desk.step {
        case .form: .ask(desk.place)
        case .checking: .checking
        case .code(let code): .code(code)
        case .key: .key(keys.at)
        }
    }

    private var depth: Int {
        switch page {
        case .ask: desk.trail.count
        case .checking: 20
        case .code: 21
        case .key(let at): at == .ask ? 22 : 23
        }
    }

    /// Into the step's field, again after the step before has let go of it.
    private func takeKeyboard() async {
        for wait in [0, 30, 60, 300] {
            guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
            if focus != page { focus = page }
        }
    }

    // MARK: What stays

    private var goesBack: Bool {
        if case .key(let at) = page { return at != .ask && !keys.busy }
        return desk.canGoBack
    }

    private var backArrow: some View {
        Button { if desk.step == .key { keys.turn(.ask) } else { desk.back() } } label: {
            LineIcon.back.image.resizable().frame(width: 20, height: 20).flipsForRightToLeftLayoutDirection(true).frame(width: 36, height: 36)
        }
        .buttonStyle(BackStyle()).keyboardShortcut(.cancelAction).padding(.leading, -8)
        .opacity(goesBack ? 1 : 0).disabled(!goesBack).accessibilityHidden(!goesBack)
        .animation(.easeOut(duration: 0.3), value: goesBack)
        .help(tr("Back")).accessibilityLabel(tr("Back"))
    }

    /// The recovery key at the end counts as a step too.
    private var dots: some View {
        let asks = desk.form.asks, count = asks.count + (desk.form == .signIn ? 0 : 1)
        let at: Int? = switch desk.step {
        case .form: asks.firstIndex(of: desk.ask)
        case .code: count - 1
        case .checking, .key: nil
        }
        return StepDots(count: count, at: at ?? count - 1).opacity(at == nil ? 0 : 1).accessibilityHidden(at == nil)
            .animation(.easeInOut(duration: 0.4), value: at).animation(.easeInOut(duration: 0.4), value: count)
    }

    // MARK: The steps

    @ViewBuilder private func step(_ p: GatePage) -> some View {
        switch p {
        case .ask(let place): AskStep(desk: desk, place: place, focus: $focus)
        case .checking:
            VStack(spacing: 30) {
                StepHead(title: tr("Signed in to Harbor"), text: tr("Checking…"))
                ProgressView().controlSize(.small).stepPart(2)
            }
        case .code(let code): CodeStep(code: code, done: desk.proceed)
        case .key(let at): KeyStep(model: model, keys: keys, at: at, focus: $focus)
        }
    }
}

private struct BackStyle: ButtonStyle {
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(over ? Theme.ink : Theme.inkMuted).opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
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

// MARK: One question

private struct AskStep: View {
    let desk: GateDesk
    /// The one this step is: the desk may be on by now, while this still leaves.
    let place: GateDesk.Place
    var focus: FocusState<GatePage?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            StepHead(title: title, text: text)
            // As high as the line that stands there on a first step: the field keeps its place.
            if place.ask != .name { who.frame(height: 18).padding(.top, 10).stepPart(1) }
            if place.ask == .agree {
                StepText(tr("We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password."))
                    .padding(.top, 22).stepPart(2)
                AccountTerms().frame(maxWidth: StepLook.column).padding(.top, 14).stepPart(2)
                StepButton(title: tr("Create my account"), busy: desk.busy, action: desk.next).padding(.top, 26).stepPart(3)
                StepWord(trouble: trouble).padding(.top, 12).stepPart(3)
            } else {
                field.frame(width: StepLook.column).padding(.top, 26).stepPart(2)
                StepWord(rule: GateDesk.rule(place), trouble: trouble).padding(.top, 12).stepPart(3)
                link.padding(.top, 4).stepPart(4)
            }
        }
    }

    private var me: GatePage { .ask(place) }
    private var here: Bool { desk.place == place }
    private var trouble: String? { here ? desk.trouble : nil }

    private var title: String {
        switch (place.form, place.ask) {
        case (.create, .name): tr("Choose a username")
        case (_, .name): tr("What's your username?")
        case (_, .key): tr("What's your recovery key?")
        case (.signIn, .password): tr("What's your password?")
        case (.create, .password): tr("Choose a password")
        case (.reset, .password): tr("Choose a new password")
        case (_, .again): tr("Enter it again")
        case (_, .agree): tr("One last thing")
        case (_, .password): tr("Password")
        }
    }

    private var text: String? {
        if place == desk.start {
            if desk.ended { return tr("You've been signed out.") + " " + tr("Nothing on this Mac is syncing. Sign in again and it carries on.") }
            if desk.fromBefore { return tr("Harbor now needs an account. Your profiles and settings on this Mac move into it.") }
        }
        return switch (place.form, place.ask) {
        case (.signIn, .name): tr("Sign in to pick up where you left off.")
        case (.create, .name): tr("Keep your settings and profiles in sync across your devices.")
        case (.reset, .name): tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in.")
        default: nil
        }
    }

    /// Whose account it is, a press away from being another.
    private var who: some View {
        Button(action: desk.rename) {
            HStack(spacing: 7) {
                Text(verbatim: desk.name).font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.middle)
                LineIcon.pencil.image.resizable().frame(width: 12, height: 12).opacity(0.75)
            }
        }
        .buttonStyle(StepLinkStyle()).disabled(desk.busy).help(tr("Change"))
        .accessibilityLabel(tr("Username")).accessibilityValue(desk.name).accessibilityHint(tr("Change"))
    }

    @ViewBuilder private var field: some View {
        @Bindable var desk = desk
        let busy = here && desk.busy
        switch place.ask {
        case .name:
            StepField(label: tr("Username"), text: $desk.username, kind: .username, me: me, focus: focus, lit: lit, busy: busy, go: go)
                .onChange(of: desk.username) { typed() }
        case .key:
            StepKeyField(key: $desk.key, me: me, focus: focus, busy: busy, go: go).onChange(of: desk.key) { typed() }
        case .password:
            StepField(label: place.form == .reset ? tr("New password") : tr("Password"), text: $desk.password, kind: place.form == .signIn ? .password : .newPassword,
                      me: me, focus: focus, lit: lit, busy: busy, go: go)
                .onChange(of: desk.password) { typed() }
        case .again:
            StepField(label: tr("Re-enter password"), text: $desk.again, kind: .newPassword, me: me, focus: focus, lit: lit, busy: busy, go: go)
                .onChange(of: desk.again) { typed() }
        case .agree: EmptyView()
        }
    }

    private var lit: Bool { desk.form == place.form && desk.answers(place.ask) }
    private func go() { if here { desk.next() } }
    private func typed() { if here { desk.touched() } }

    @ViewBuilder private var link: some View {
        Group {
            switch (place.form, place.ask) {
            case (.signIn, .name): Button(tr("Create account")) { desk.turn(to: .create) }
            case (.signIn, .password): Button(tr("Forgot password?")) { desk.turn(to: .reset) }
            case (_, .name): Button(tr("Sign in instead")) { desk.turn(to: .signIn) }
            case (_, .key):
                Button(tr("Paste")) {
                    guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
                    _ = desk.key.paste(text)
                    focus.wrappedValue = me
                }
            default: Color.clear.frame(height: 32).accessibilityHidden(true)
            }
        }
        .buttonStyle(StepLinkStyle()).disabled(desk.busy)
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
            StepHead(title: tr("Save your recovery code"), text: tr(
                "This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe."))
            VStack(spacing: 6) {
                StepCode(code: code)
                CopyButton(code: code)
            }
            .padding(.top, 26).stepPart(2)
            Button { withAnimation(Motion.quick) { saved.toggle() } } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.ink.opacity(saved ? 1 : 0.12)).frame(width: 20, height: 20)
                        .overlay { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.canvas).opacity(saved ? 1 : 0) }
                    Text(tr("I've saved my recovery code somewhere safe.")).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(StepLinkStyle()).accessibilityAddTraits(saved ? [.isToggle, .isSelected] : .isToggle)
            .padding(.top, 16).stepPart(3)
            StepButton(title: tr("Continue"), action: done).disabled(!saved).padding(.top, 18).stepPart(4)
        }
        .padding(.bottom, 20)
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
                Text(copied > 0 ? tr("Copied") : tr("Copy code"))
            }
        }
        .buttonStyle(StepLinkStyle())
        .animation(Motion.quick, value: copied > 0)
        .task(id: copied) { if copied > 0, (try? await Task.sleep(for: .seconds(1.5))) != nil { copied = 0 } }
    }
}

private struct KeyStep: View {
    let model: AppModel
    let keys: KeyDesk
    let at: KeyDesk.At
    var focus: FocusState<GatePage?>.Binding

    var body: some View {
        @Bindable var keys = keys
        VStack(spacing: 0) {
            switch at {
            case .ask:
                StepHead(title: tr("This device needs your key"), text: tr("Approve it from a device that already has your sign-ins, or use your recovery key."))
                StepButton(title: tr("Approve from another device")) { keys.turn(.linking) }.padding(.top, 28).stepPart(2)
                StepWord(trouble: keys.at == at ? keys.note : nil).padding(.top, 12).stepPart(3)
                Button(tr("Use recovery key")) { keys.turn(.typing) }.buttonStyle(StepLinkStyle()).padding(.top, 4).stepPart(3)
                Button(tr("Not now"), action: model.arrive).buttonStyle(StepLinkStyle()).stepPart(4)
            case .linking:
                StepHead(title: tr("Approve from another device"),
                         text: tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:"))
                ZStack { if let code = keys.code { StepCode(code: code).transition(.opacity) } else { ProgressView().controlSize(.small).transition(.opacity) } }
                    .frame(minHeight: 30).padding(.top, 28).stepPart(2)
                StepWord(rule: tr("Waiting for your other device…")).padding(.top, 14).stepPart(3)
                cancel
            case .typing:
                StepHead(title: tr("What's your recovery key?"))
                StepField(label: tr("Recovery key"), text: $keys.typed, kind: .key, me: .key(.typing), focus: focus, lit: !keys.typed.isEmpty, busy: keys.busy) {
                    if keys.at == at { keys.unlock(model, done: model.arrive) }
                }
                .onChange(of: keys.typed) { keys.touched() }
                .frame(width: StepLook.column).padding(.top, 26).stepPart(2)
                StepWord(trouble: keys.at == at ? keys.note : nil).padding(.top, 12).stepPart(3)
                cancel
            }
        }
    }

    private var cancel: some View {
        Button(tr("common.cancel")) { keys.turn(.ask) }.buttonStyle(StepLinkStyle()).disabled(keys.busy).padding(.top, 8).stepPart(4)
    }
}
