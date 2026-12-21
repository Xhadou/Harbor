import AppKit
import HarborKit
import SwiftUI

/// Harbor's mark: the app's own icon.
struct HarborMark: View {
    var size: CGFloat = 56
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage())
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

// MARK: Sign in

/// The page Harbor shows when nobody is signed in: sign in, or make an account (sign-in-page.tsx).
struct SignInView: View {
    let model: AppModel
    @State private var creating = false
    @State private var username = ""
    @State private var password = ""
    @State private var again = ""
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Field { case username, password, again }

    private static let usernameRule = /^[a-zA-Z0-9_]{3,24}$/

    var body: some View {
        VStack(spacing: 32) {
            VStack(spacing: 18) {
                HarborMark(size: 64)
                Text(String(localized: "welcome.title", defaultValue: "Welcome to Harbor"))
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
            VStack(spacing: 20) {
                Picker("", selection: $creating.animation(Motion.pick(Motion.quick, reduce: reduceMotion))) {
                    Text(String(localized: "Sign in")).tag(false)
                    Text(String(localized: "Create account")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)

                VStack(alignment: .leading, spacing: 6) {
                    Text(creating ? String(localized: "Create your Harbor account") : String(localized: "Sign in to Harbor"))
                        .font(Typeface.heading)
                        .foregroundStyle(Theme.ink)
                    Text(creating ? String(localized: "Keep your settings and profiles in sync across your devices.")
                                  : String(localized: "Sign in to pick up where you left off."))
                        .font(Typeface.body)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(creating)
                .transition(.opacity)

                VStack(spacing: 12) {
                    labelled(String(localized: "Username")) {
                        TextField(String(localized: "yourname"), text: $username)
                            .textContentType(.username)
                            .focused($field, equals: .username)
                            .onSubmit { field = .password }
                    }
                    if creating, !username.isEmpty, username.wholeMatch(of: Self.usernameRule) == nil {
                        hint(String(localized: "3 to 24 letters, numbers, or underscores."))
                    }
                    labelled(String(localized: "Password")) {
                        SecureField(creating ? String(localized: "At least 8 characters") : String(localized: "Your password"), text: $password)
                            .textContentType(creating ? .newPassword : .password)
                            .focused($field, equals: .password)
                            .onSubmit { creating ? (field = .again) : submit() }
                    }
                    if creating {
                        labelled(String(localized: "Re-enter password")) {
                            SecureField("", text: $again)
                                .textContentType(.newPassword)
                                .focused($field, equals: .again)
                                .onSubmit(submit)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        if !again.isEmpty, again != password { hint(String(localized: "Passwords don't match.")) }
                    }
                }

                if creating {
                    Text(String(localized: "We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password."))
                        .font(Typeface.small)
                        .foregroundStyle(Theme.inkSubtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }

                if let note = model.accountNote {
                    Text(note)
                        .font(Typeface.body)
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }

                Button(action: submit) {
                    ZStack {
                        Text(creating ? String(localized: "Create my account") : String(localized: "Sign in"))
                            .opacity(model.busy ? 0 : 1)
                        if model.busy { ProgressView().controlSize(.small) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit || model.busy)
            }
            .frame(width: 344)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { field = .username }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.accountNote)
    }

    private var canSubmit: Bool {
        if creating {
            return username.wholeMatch(of: Self.usernameRule) != nil && password.count >= 8 && again == password
        }
        return !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        Task {
            if creating { await model.signUp(username: username, password: password, again: again) }
            else { await model.signIn(username: username, password: password) }
        }
    }

    private func labelled<V: View>(_ label: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted)
            content()
                .textFieldStyle(.plain)
                .font(Typeface.lead)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.5))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(Typeface.small).foregroundStyle(Theme.danger).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Recovery key

struct RecoveryView: View {
    let model: AppModel
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(spacing: 24) {
            HarborMark(size: 56)
            VStack(spacing: 8) {
                Text(String(localized: "Save your recovery key")).font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(String(localized: "It's the only way back in if you forget your password. Harbor can't show it again."))
                    .font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            }
            Text(code)
                .font(.system(size: 22, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 24).padding(.vertical, 16)
                .background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
            HStack(spacing: 12) {
                Button(copied ? String(localized: "Copied") : String(localized: "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                }
                .controlSize(.large)
                Button(String(localized: "I've saved it"), action: model.recoverySaved)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: 460)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Who's watching

/// A profile's picture: its own image when it has one that can be fetched, else its initial on its colour.
struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().fill(Color(css: profile.color).gradient)
            if let url = profile.avatar, url.hasPrefix("http") {
                RemoteImage(url, width: size, height: size).clipShape(Circle())
            } else {
                Text(profile.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

struct WhoView: View {
    let model: AppModel
    @State private var focus = 0
    @State private var shown = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 40) {
            VStack(spacing: 10) {
                Text(String(localized: "Who's watching?"))
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(String(localized: "Pick a profile to continue."))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.inkMuted)
            }
            if model.profiles.isEmpty {
                ProgressView().controlSize(.regular)
            } else {
                HStack(alignment: .top, spacing: 40) {
                    ForEach(Array(model.profiles.enumerated()), id: \.element.syncId) { i, p in
                        tile(p, index: i)
                            .opacity(shown || reduceMotion ? 1 : 0)
                            .offset(y: shown || reduceMotion ? 0 : 14)
                            .animation(Motion.liftIn.delay(Double(i) * 0.055), value: shown)
                    }
                }
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            shown = true
            Timing.mark("who's watching shown")
        }
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .onKeyPress(.return) { pick() }
        .onKeyPress(.space) { pick() }
    }

    private func move(_ by: Int) -> KeyPress.Result {
        guard !model.profiles.isEmpty else { return .ignored }
        withAnimation(Motion.liftIn) { focus = min(max(focus + by, 0), model.profiles.count - 1) }
        return .handled
    }

    private func pick() -> KeyPress.Result {
        guard model.profiles.indices.contains(focus) else { return .ignored }
        model.choose(model.profiles[focus])
        return .handled
    }

    private func tile(_ p: Profile, index: Int) -> some View {
        let lit = focus == index
        return Button { model.choose(p) } label: {
            VStack(spacing: 14) {
                Avatar(profile: p, size: 96)
                    .padding(3)
                    .overlay(Circle().strokeBorder(Color(css: p.color).opacity(lit ? 1 : 0), lineWidth: 3))
                    .overlay(alignment: .bottomTrailing) {
                        if model.hasPin(p) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 28, height: 28)
                                .glassEffect(.regular, in: .circle)
                                .accessibilityLabel(String(localized: "PIN"))
                        }
                    }
                    .scaleEffect(lit ? 1.04 : 1)
                    .shadow(color: .black.opacity(lit ? 0.5 : 0), radius: 14, y: 8)
                Text(p.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { withAnimation(Motion.liftIn) { focus = index } } }
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
    }
}

// MARK: PIN

/// Four cells typed from the keyboard; checked on the fourth digit (pin-entry.tsx).
struct PinView: View {
    let model: AppModel
    let profile: Profile
    @State private var digits = ""
    @State private var wrong = false
    @State private var shake: CGFloat = 0
    @State private var waitMs = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 28) {
            Avatar(profile: profile, size: 72)
            VStack(spacing: 8) {
                Text(String(localized: "Enter \(profile.name)'s PIN"))
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(String(localized: "Profile is locked. Enter the 4-digit PIN to continue."))
                    .font(Typeface.lead)
                    .foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in cell(i) }
            }
            .offset(x: shake)
            ZStack {
                if waitMs > 0 {
                    Text(String(localized: "Too many tries. Try again in \(Int((Double(waitMs) / 1000).rounded(.up)))s."))
                        .foregroundStyle(Theme.danger)
                } else if wrong {
                    Text(String(localized: "Wrong PIN")).foregroundStyle(Theme.danger)
                }
            }
            .font(Typeface.body)
            .frame(height: 18)
            Button(String(localized: "common.back", defaultValue: "Back"), action: model.cancelPin)
                .buttonStyle(.plain)
                .foregroundStyle(Theme.inkMuted)
                .keyboardShortcut(.cancelAction)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            waitMs = model.pinWaitMs(profile)
        }
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in
            type(press.characters)
            return .handled
        }
        .onKeyPress(.delete) {
            if !digits.isEmpty { digits.removeLast() }
            return .handled
        }
        .task(id: waitMs > 0) {
            while waitMs > 0 {
                try? await Task.sleep(for: .milliseconds(250))
                waitMs = model.pinWaitMs(profile)
            }
        }
    }

    private func cell(_ i: Int) -> some View {
        let filled = i < digits.count
        let current = i == digits.count && waitMs == 0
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
        guard waitMs == 0 else { return }
        wrong = false
        for c in s where c.isNumber && digits.count < 4 { digits.append(c) }
        guard digits.count == 4 else { return }
        let typed = digits
        switch model.tryPin(profile, typed) {
        case .right: break
        case .wrong:
            failed()
        case .wait(let ms):
            failed()
            waitMs = ms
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
