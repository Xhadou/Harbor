import HarborKit
import SwiftUI

/// The page Loaf shows when nobody is signed in: sign in, make an account or reset a forgotten password,
/// one question at a time (GateDesk). The dots and the language stay where they are.
struct SignInPage: View {
    let gate: GateDesk
    @Environment(AppModel.self) private var app
    @State private var keys = KeyDesk()
    /// The step whose field has the keyboard: none as the page opens, so that it is seen whole.
    @State private var typing: GatePage?

    var body: some View {
        let page = gate.page(keys)
        StepFrame(page: page, depth: gate.depth(page), typing: $typing, back: back, arrow: arrow, step: step) { up in
            dots
            LanguagePick().padding(.top, 8).opacity(1 - up)
        }
        .opacity(gate.resting ? 0 : 1).disabled(gate.resting)
        .overlay(alignment: .bottom) { if gate.resting { ProgressView().padding(.bottom, 60).transition(.opacity) } }
        .keyLinks(keys, page: page, done: app.arrive)
    }

    private var back: (() -> Void)? {
        if gate.step == .key { return keys.back }
        return gate.canGoBack ? { gate.back() } : nil
    }

    /// Not beside a link that leads to the same place.
    private var arrow: Bool { if case .ask(let place) = gate.page(keys) { place.ask != .name } else { false } }

    private var dots: some View {
        let (count, at) = gate.dots
        return StepDots(count: count, at: at ?? count - 1).opacity(at == nil ? 0 : 1).accessibilityHidden(at == nil)
            .animation(.easeInOut(duration: 0.4), value: at).animation(.easeInOut(duration: 0.4), value: count)
    }

    @ViewBuilder private func step(_ p: GatePage) -> some View {
        switch p {
        case .ask(let place): AskStep(desk: gate, place: place, typing: $typing)
        case .checking:
            VStack(spacing: 28) {
                StepHead(title: tr("Signed in to Loaf")) { StepText(tr("Checking…")) }
                ProgressView().stepPart(2)
            }
        case .code(let code): CodeStep(code: code, done: gate.proceed)
        case .key(let at): KeyStep(keys: keys, at: at, typing: $typing, skip: app.arrive, done: app.arrive)
        }
    }
}

/// Setup asks for the language too, but only once there is an account to set up.
private struct LanguagePick: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let now = Words.languages.first { $0.code == app.language }?.nativeLabel ?? ""
        Menu {
            Picker(tr("Display language"), selection: Binding { app.language } set: { app.speak($0) }) { ForEach(Words.languages, id: \.code) { Text($0.nativeLabel).tag($0.code) } }
        } label: {
            HStack(spacing: 6) {
                Text(now).font(.subheadline.weight(.medium))
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .foregroundStyle(Theme.inkMuted).padding(.horizontal, 12).frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel(tr("Display language")).accessibilityValue(now)
    }
}

// MARK: One question

private struct AskStep: View {
    let desk: GateDesk
    /// The one this step is: the desk may be on by now, while this still leaves.
    let place: GateDesk.Place
    @Binding var typing: GatePage?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            StepHead(title: place.title) {
                ZStack(alignment: .top) {
                    // As high as what stands there where a form begins: the field keeps its place. The largest words need the room.
                    if place.ask != .agree, !type.isAccessibilitySize { StepText(GateDesk.Place(form: .create, ask: .name).text ?? "").hidden() }
                    VStack(spacing: 10) {
                        if waits { StepText(Self.waiting, Theme.ink).transition(.opacity) } else if let text { StepText(text).transition(.opacity) }
                        if place.ask != .name { who }
                    }
                }
            }
            if place.ask == .agree {
                StepText(tr("We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password."))
                    .padding(.top, 20).stepPart(2)
                Text(accountTerms(link: .footnote.weight(.medium))).font(.footnote).lineSpacing(2).foregroundStyle(Theme.inkSubtle).tint(Theme.inkMuted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 14).stepPart(2)
                StepButton(title: tr("Create my account"), busy: desk.busy, action: desk.next).padding(.top, 26).stepPart(3)
                StepWord(trouble: trouble).padding(.top, 12).stepPart(3)
            } else {
                field.padding(.top, 20).stepPart(2)
                StepWord(rule: GateDesk.rule(place), trouble: trouble).padding(.top, 12).stepPart(3)
                link.stepPart(4)
                if comesIn {
                    Button { typing = nil; TvDesk.shared.scan() } label: { Label(tr("Set up a TV"), systemImage: "tv").labelIconToTitleSpacing(7) }
                        .buttonStyle(StepLinkStyle()).disabled(desk.busy || waits).opacity(waits ? 0 : 1).accessibilityHidden(waits).stepPart(5)
                }
            }
        }
        .animation(Motion.quick, value: waits)
        .onChange(of: waits) { _, now in if now, here { System.announce(Self.waiting) } }
        .sensoryFeedback(.error, trigger: trouble) { _, new in new != nil }
    }

    private static var waiting: String { tr("Sign in, and your TV is set up with the same account.") }
    /// Where somebody comes in, not where a password is reset.
    private var comesIn: Bool { place.ask == .name && place.form != .reset }
    /// A TV's code was scanned before anybody signed in.
    private var waits: Bool { comesIn && TvDesk.shared.held?.known == true }
    private var me: GatePage { .ask(place) }
    private var here: Bool { desk.place == place }
    private var trouble: String? { here ? desk.trouble : nil }

    private var text: String? {
        if place == desk.start, desk.ended { return tr("You've been signed out.") + " " + tr("Nothing on this device is syncing. Sign in again and it carries on.") }
        return place.text
    }

    /// Whose account it is, a press away from being another.
    private var who: some View {
        Button(action: desk.rename) {
            HStack(spacing: 7) {
                Text(verbatim: desk.name).lineLimit(1).truncationMode(.middle)
                Image(systemName: "pencil").font(.footnote.weight(.semibold)).opacity(0.75)
            }
            .padding(.vertical, 13).contentShape(.rect).padding(.vertical, -13)
        }
        .buttonStyle(StepLinkStyle(low: true)).disabled(desk.busy)
        .accessibilityLabel(tr("Username")).accessibilityValue(desk.name).accessibilityHint(tr("Change"))
    }

    @ViewBuilder private var field: some View {
        @Bindable var desk = desk
        let busy = here && desk.busy
        switch place.ask {
        case .name:
            StepField(label: tr("Username"), text: $desk.username, kind: .username, me: me, typing: $typing, lit: lit, busy: busy, go: go)
                .onChange(of: desk.username) { typed() }
                .background { if place.form == .signIn { PairedField(text: $desk.password, kind: .password) } }
        case .key:
            StepKeyField(key: $desk.key, me: me, typing: $typing, busy: busy, go: go).onChange(of: desk.key) { typed() }
        case .password:
            StepField(label: place.form == .reset ? tr("New password") : tr("Password"), text: $desk.password, kind: place.form == .signIn ? .password : .newPassword,
                      me: me, typing: $typing, last: place.form == .signIn, lit: lit, busy: busy, go: go)
                .onChange(of: desk.password) { typed() }
                // The name was asked a step back. Passwords fills a password only into a form it can tell whose it is.
                .background { PairedField(text: place.form == .signIn ? $desk.username : .constant(desk.name), kind: .username) }
        case .again:
            StepField(label: tr("Re-enter password"), text: $desk.again, kind: .newPassword, me: me, typing: $typing, last: place.form == .reset, lit: lit, busy: busy, go: go)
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
                    guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
                    _ = desk.key.paste(text)
                    typing = me
                }
            default: Color.clear.frame(height: 44).accessibilityHidden(true)
            }
        }
        .buttonStyle(StepLinkStyle()).disabled(desk.busy)
    }
}

// MARK: After the account

/// The recovery key, shown this once: on only when it is said to be saved.
private struct CodeStep: View {
    let code: String
    let done: () -> Void
    @State private var saved = false

    var body: some View {
        VStack(spacing: 0) {
            StepHead(title: tr("Save your recovery code")) {
                StepText(tr("This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe."))
            }
            VStack(spacing: 4) {
                StepCode(code: code, secret: true)
                CopyButton(text: code, secret: true).buttonStyle(StepLinkStyle())
            }
            .hiddenAway().padding(.top, 28).stepPart(2)
            Button { withAnimation(Motion.quick) { saved.toggle() } } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 7).fill(Theme.ink.opacity(saved ? 1 : 0.12)).frame(width: 24, height: 24)
                        .overlay { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.canvas).opacity(saved ? 1 : 0) }
                    Text(tr("I've saved my recovery code somewhere safe.")).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(StepLinkStyle()).accessibilityAddTraits(saved ? [.isToggle, .isSelected] : .isToggle)
            .padding(.top, 14).stepPart(3)
            StepButton(title: tr("Continue"), action: done).disabled(!saved).padding(.top, 18).stepPart(4)
        }
        .padding(.bottom, 20)
    }
}
