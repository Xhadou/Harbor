import HarborKit
import SwiftUI

/// Four cells typed from the keyboard, checked once the fourth is seen filled (pin-entry.tsx): used by the
/// picker's lock, the one before Settings, and to set or change a PIN.
struct PinEntry: View {
    /// What the four digits come to. Asked for anew after each answer that isn't `.right`.
    let check: (String) -> AppModel.PinAnswer
    var waitMs: () -> Int = { 0 }
    /// Said under the cells, in place of "Wrong PIN".
    var wrongText = tr("Wrong PIN")
    /// Something else opened it: all four stand filled.
    var open = false
    @State private var digits = ""
    @State private var wrong = false
    @State private var answering = false
    @State private var shake: CGFloat = 0
    @State private var wait = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) { ForEach(0..<4, id: \.self) { i in cell(i) } }
                // Digits run from the left in every language.
                .environment(\.layoutDirection, .leftToRight)
                .offset(x: shake)
            ZStack {
                if wait > 0 {
                    Text(tr("Too many tries. Try again in {seconds}s.", ["seconds": Int((Double(wait) / 1000).rounded(.up))])).foregroundStyle(Theme.danger)
                } else if wrong {
                    Text(wrongText).foregroundStyle(Theme.danger)
                }
            }
            .font(Typeface.body)
            .frame(height: 18)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .task {
            wait = waitMs()
            // Again on the next turns: the view this one replaced keeps the keyboard until it has gone.
            for ms in [0, 60, 300] {
                try? await Task.sleep(for: .milliseconds(ms))
                focused = true
            }
        }
        #if HARBOR_DRIVE
        .onReceive(NotificationCenter.default.publisher(for: DevDrive.pin)) { if let d = $0.object as? String { type(d) } }
        #endif
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in type(press.characters); return .handled }
        .onDeleteKey {
            if !digits.isEmpty, !answering { digits.removeLast() }
            return .handled
        }
        .task(id: wait > 0) {
            while wait > 0, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                wait = waitMs()
            }
        }
        .accessibilityLabel(tr("PIN"))
    }

    private func cell(_ i: Int) -> some View {
        let filled = open || i < digits.count
        let current = i == digits.count && wait == 0 && !open
        return RoundedRectangle(cornerRadius: 14)
            .fill(wrong ? Theme.danger.opacity(0.1) : Theme.ink.opacity(current ? 0.1 : 0.06))
            .overlay(
                RoundedRectangle(cornerRadius: 14).strokeBorder(
                    wrong ? Theme.danger.opacity(0.6) : current ? Theme.ink.opacity(0.55) : Theme.edge.opacity(0.55),
                    lineWidth: current ? 2 : 1))
            .overlay {
                Circle().fill(Theme.ink).frame(width: 14, height: 14)
                    .scaleEffect(filled ? 1 : 0.2)
                    .opacity(filled ? 1 : 0)
            }
            .frame(width: 58, height: 68)
            .animation(Motion.quick, value: filled)
            .animation(Motion.quick, value: current)
    }

    private func type(_ s: String) {
        guard wait == 0, !answering, !open else { return }
        wrong = false
        if digits.count == 4 { digits = "" }
        for c in s where digits.count < 4 { if let d = c.wholeNumberValue { digits.append(String(d)) } }
        guard digits.count == 4 else { return }
        let typed = digits
        answering = true
        Task {
            try? await Task.sleep(for: Motion.digit)
            answering = false
            switch check(typed) {
            // They stay filled while the page goes.
            case .right: break
            case .wrong: failed()
            case .wait(let ms):
                failed()
                wait = ms
            }
        }
    }

    /// Clears the digits and shakes: -8, 8, -5, 5, 0 over 340 ms.
    private func failed() {
        digits = ""
        wrong = true
        Task {
            for x in [-8.0, 8, -5, 5, 0] {
                withAnimation(.easeInOut(duration: 0.068)) { shake = x }
                try? await Task.sleep(for: .milliseconds(68))
            }
        }
    }
}

/// Asks for a profile's PIN, with the way round a forgotten one, before something it guards.
struct PinPad: View {
    let model: AppModel
    let profile: Profile
    let title: String
    let note: String
    let done: () -> Void
    let cancel: () -> Void
    @State private var forgot = false

    var body: some View {
        ZStack {
            if forgot {
                ForgotPin(model: model, profile: profile, done: done) { forgot = false }.transition(.opacity)
            } else {
                VStack(spacing: 22) {
                    VStack(spacing: 8) {
                        Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(note).font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineLimit(3)
                    }
                    PinEntry(check: { typed in
                        let answer = model.provePin(profile, typed)
                        if answer == .right { done() }
                        return answer
                    }, waitMs: { model.pinWaitMs(profile) })
                    HStack(spacing: 24) {
                        Button(tr("common.cancel"), action: cancel).keyboardShortcut(.cancelAction)
                        Button(tr("Forgot PIN?")) { forgot = true }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                .transition(.opacity)
            }
        }
        .frame(width: 380)
        .animation(Motion.quick, value: forgot)
    }
}

/// The account's Harbor password takes a forgotten PIN off everywhere (use-forgot-pin.ts).
struct ForgotPin: View {
    let model: AppModel
    let profile: Profile
    let done: () -> Void
    let back: () -> Void
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text(tr("Forgot PIN?")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Type the Harbor password for {name}. It takes this PIN off on all your devices.", ["name": model.username ?? ""]))
                    .font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SettingField(placeholder: tr("Your password"), text: $password, secure: true, width: 300, focus: $focused, submit: send)
            if let error { Text(error).font(Typeface.body).foregroundStyle(Theme.danger).multilineTextAlignment(.center) }
            HStack(spacing: 12) {
                Button(tr("common.back"), action: back).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Checking…") : tr("Take the PIN off"), action: send).buttonStyle(.settingMain)
                    .disabled(busy || password.isEmpty)
            }
        }
        .frame(width: 380)
        .task { focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
        .animation(Motion.quick, value: error)
    }

    private func send() {
        guard !busy, !password.isEmpty else { return }
        busy = true
        error = nil
        Task {
            error = await model.forgetPin(profile, password: password)
            busy = false
            if error == nil { done() }
        }
    }
}

/// Setting a PIN, or changing one: typed, then typed again. Then the finger that may stand in for it.
struct NewPin: View {
    let model: AppModel
    let profile: Profile
    let close: () -> Void
    @State private var first: String?
    @State private var missed = false
    @State private var proved = false
    /// The PIN that was set, while a finger is offered.
    @State private var set: String?
    @State private var finger: (name: String, symbol: String)?

    var body: some View {
        ZStack {
            if let set, let finger {
                FingerOffer(profile: profile, kind: finger, use: { allow(set) }, close: close).transition(.opacity)
            } else if model.hasAnyPin(profile), !proved {
                PinPad(model: model, profile: profile, title: tr("Enter current PIN"), note: tr("Confirm your current PIN, then pick a new one."),
                       done: { proved = true }, cancel: close)
                    .transition(.opacity)
            } else {
                VStack(spacing: 22) {
                    VStack(spacing: 8) {
                        Text(first != nil ? tr("Confirm your PIN") : profile.kid ? tr("Set a parent PIN") : tr("Set a PIN")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(first != nil ? tr("Type the same 4-digit PIN again.") : profile.kid ? tr("Pick a 4-digit PIN only you know.")
                            : tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."))
                            .font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                    }
                    PinEntry(check: take).id(first == nil)
                    if missed { Text(tr("PINs didn't match. Start over.")).font(Typeface.body).foregroundStyle(Theme.danger) }
                    Button(tr("common.cancel"), action: close).buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
                }
                .transition(.opacity)
            }
        }
        .frame(width: 380)
        .animation(Motion.quick, value: first)
        .animation(Motion.quick, value: proved)
        .animation(Motion.quick, value: set)
        .onAppear { finger = profile.kid ? nil : FaceDoor.kind }
    }

    private func take(_ typed: String) -> AppModel.PinAnswer {
        guard let one = first else {
            missed = false
            first = typed
            return .right
        }
        if one != typed {
            missed = true
            first = nil
            return .right
        }
        if finger == nil { close() } else { set = typed }
        Task { await model.setPin(profile, typed) }
        return .right
    }

    /// Not when another device has set a new one meanwhile.
    private func allow(_ typed: String) {
        if model.pins.check(profile.syncId, typed) { FaceDoor.shared.allow(model, profile, typed: FaceDoor.shared.stamp(model, profile)) }
        close()
    }
}

/// Words that act, without a shape of their own.
struct QuietButtonStyle: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(hovered || configuration.isPressed ? Theme.ink : Theme.inkMuted)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

// MARK: Dialogs

/// A question over the page. Held by the center, drawn by SettingsView.
struct SettingsDialog: Identifiable {
    let id = UUID()
    let content: AnyView
    /// Escape or a click outside puts it away; not when it shows something that can't be shown again.
    var letsGo = true
}

extension SettingsCenter {
    func ask<V: View>(letsGo: Bool = true, @ViewBuilder _ content: (_ close: @escaping () -> Void) -> V) {
        let view = AnyView(content { [weak self] in self?.closeDialog() })
        withAnimation(Motion.quick) { dialog = SettingsDialog(content: view, letsGo: letsGo) }
    }

    /// Escape, or a click outside.
    func waveDialogAway() { if dialog?.letsGo == true { closeDialog() } }

    func closeDialog() { withAnimation(Motion.quick) { dialog = nil } }

    /// A yes or no.
    func confirm(_ title: String, _ text: String, _ action: String, danger: Bool = true, dismiss: String? = nil, _ go: @escaping () async -> Void) {
        ask { close in ConfirmDialog(title: title, text: text, action: action, danger: danger, dismiss: dismiss, go: go, close: close) }
    }
}

struct DialogText: View {
    let title: String
    var text: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if let text, !text.isEmpty {
                Text(text).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ConfirmDialog: View {
    let title: String
    let text: String
    let action: String
    let danger: Bool
    var dismiss: String?
    let go: () async -> Void
    let close: () -> Void
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DialogText(title: title, text: text)
            HStack(spacing: 10) {
                Spacer()
                Button(dismiss ?? tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : action) {
                    busy = true
                    Task { await go(); close() }
                }
                .buttonStyle(SettingButtonStyle(main: !danger, danger: danger))
                .keyboardShortcut(.defaultAction)
                .disabled(busy)
            }
        }
        .frame(width: 400)
    }
}

/// One line typed: a name.
struct NameDialog: View {
    let title: String
    let placeholder: String
    var text = ""
    let action: String
    let go: (String) async -> Void
    let close: () -> Void
    var blankAllowed = false
    @State private var draft = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: title)
            SettingField(placeholder: placeholder, text: $draft, width: 380, focus: $focused, submit: send)
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : action, action: send).buttonStyle(.settingMain).disabled(busy || !ready)
            }
        }
        .frame(width: 380)
        .task { draft = text; focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private var ready: Bool { blankAllowed || !draft.trimmingCharacters(in: .whitespaces).isEmpty }

    private func send() {
        guard !busy, ready else { return }
        busy = true
        Task { await go(draft); close() }
    }
}
