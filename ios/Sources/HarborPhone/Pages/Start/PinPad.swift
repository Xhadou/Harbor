import HarborKit
import SwiftUI

/// Four digits on keys of the phone's own size, checked on the fourth.
struct DigitPad: View {
    let title: String
    let text: String
    var face: Profile?
    /// Asked for anew after each answer that isn't `.right`.
    let check: (String) -> AppModel.PinAnswer
    var wait: () -> Int = { 0 }
    /// Beside the 0: a face in place of the digits.
    var other: (symbol: String, label: String, go: () -> Void)?
    @State private var digits = ""
    @State private var wrong = 0
    @State private var waits = 0
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 24) {
            if let face, !size.isAccessibilitySize { Face(profile: face, size: 84).modifier(FliesIn()).zIndex(1) }
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(said ?? text).font(.subheadline).lineLimit(size.isAccessibilitySize ? 4 : 2, reservesSpace: true).foregroundStyle(said == nil ? Theme.inkMuted : Theme.danger).contentTransition(.opacity)
                }
                .multilineTextAlignment(.center).animation(Motion.quick, value: said).modifier(RisesIn(within: 0.1))
                HStack(spacing: 20) { ForEach(0..<4, id: \.self) { i in Circle().fill(i < digits.count ? Theme.ink : .clear).stroke(Theme.ink.opacity(0.5), lineWidth: 1.5).frame(width: 14, height: 14) } }
                    .modifier(Shake(turns: reduceMotion ? 0 : CGFloat(wrong))).animation(.linear(duration: 0.4), value: wrong)
                    .accessibilityElement().accessibilityLabel(tr("PIN")).accessibilityValue("\(digits.count)").modifier(RisesIn(within: 0.1))
                VStack(spacing: 14) {
                    ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["other", "0", "delete"]], id: \.self) { row in HStack(spacing: 24) { ForEach(row, id: \.self) { key($0) } } }
                }
                // Digits run from the left in every language, and the keys keep their size.
                .environment(\.layoutDirection, .leftToRight).dynamicTypeSize(...DynamicTypeSize.xxxLarge).disabled(waits > 0).opacity(waits > 0 ? 0.4 : 1).animation(Motion.quick, value: waits > 0).modifier(RisesIn())
            }
        }
        .sensoryFeedback(.error, trigger: wrong)
        .task(id: wrong) {
            while !Task.isCancelled {
                waits = (wait() + 999) / 1000
                if waits == 0 { break }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var said: String? {
        waits > 0 ? tooMany(waits) : wrong > 0 && digits.isEmpty ? tr("Wrong PIN") : nil
    }

    private func tooMany(_ seconds: Int) -> String { tr("Too many tries. Try again in {seconds}s.", ["seconds": seconds]) }

    @ViewBuilder private func key(_ k: String) -> some View {
        switch k {
        case "other": if let other { quiet(other.symbol, other.label, other.go) } else { Color.clear.frame(width: 76, height: 76) }
        case "delete": quiet("delete.backward", tr("Delete")) { if !digits.isEmpty { digits.removeLast() } }.opacity(digits.isEmpty ? 0 : 1).disabled(digits.isEmpty)
        default:
            Button { type(k) } label: { Text(verbatim: k).font(.title).frame(width: 76, height: 76).background(.white.opacity(0.15), in: .circle).contentShape(.circle) }
                .buttonStyle(Sinks(to: 0.9))
        }
    }

    private func quiet(_ symbol: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.title2).frame(width: 76, height: 76).contentShape(.circle) }
            .buttonStyle(Sinks(to: 0.9)).accessibilityLabel(label)
    }

    private func type(_ k: String) {
        guard digits.count < 4 else { return }
        digits += k
        guard digits.count == 4 else { return }
        let pin = digits
        Task {
            // The last dot is seen before the page answers.
            try? await Task.sleep(for: Motion.digit)
            let answer = check(pin)
            digits = ""
            if answer != .right { wrong += 1; System.announce(wait() > 0 ? tooMany((wait() + 999) / 1000) : tr("Wrong PIN")) }
        }
    }
}

private struct Shake: GeometryEffect {
    var turns: CGFloat
    var animatableData: CGFloat { get { turns } set { turns = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: sin(turns * .pi * 6) * 9, y: 0)) }
}

/// The page a PIN is typed on, whole and scrolled where it doesn't fit.
struct PadPage<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { content.frame(maxWidth: 420).padding(.horizontal, 28).padding(.vertical, 24).frame(maxWidth: .infinity) }
            .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
    }
}

/// Asks for `profile`'s PIN before something it guards: typed, a face in its place, or taken off with the Loaf password.
struct PinPad: View {
    let profile: Profile
    let title: String
    let text: String
    /// A face opens the profile it was set for. Whatever else asks for a PIN wants the PIN itself.
    var faces = false
    let cancel: () -> Void
    /// `typed`: with the digits, not a face or the password.
    let done: (_ typed: Bool) -> Void
    @Environment(AppModel.self) private var app
    @State private var door = FaceDoor.shared
    @State private var forgot = false
    @State private var looking = false
    @Environment(\.isCovered) private var isCovered

    var body: some View {
        PadPage {
            if forgot { ForgotPin(profile: profile, back: { turn(false) }) { done(false) }.transition(.opacity) } else {
                VStack(spacing: 18) {
                    DigitPad(title: title, text: text, face: profile, check: { typed in
                        let answer = app.provePin(profile, typed)
                        if answer == .right { done(true) }
                        return answer
                    }, wait: { app.pinWaitMs(profile) }, other: face.map { f in (f.symbol, f.name, look) })
                    HStack(spacing: 12) {
                        Button(tr("common.cancel"), action: cancel)
                        Spacer(minLength: 0)
                        Button(tr("Forgot PIN?")) { turn(true) }
                    }
                    .buttonStyle(QuietWords()).frame(maxWidth: 320).modifier(RisesIn())
                }
                // Larger words would push the keys off the screen.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .transition(.opacity)
            }
        }
        .task(id: isCovered) { if !isCovered, face != nil { look() } }
    }

    private var face: (name: String, symbol: String)? { faces && door.isOn(app, profile) ? FaceDoor.kind : nil }

    private func turn(_ on: Bool) { withAnimation(Motion.quick) { forgot = on } }

    private func look() {
        guard !looking else { return }
        looking = true
        Task { if await door.opens(app, profile) { done(false) }; looking = false }
    }
}

/// Words that act, with room for a finger.
struct QuietWords: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body).foregroundStyle(Theme.inkMuted).opacity(configuration.isPressed ? 0.5 : 1).padding(.horizontal, 12).frame(minHeight: 44).contentShape(.rect)
    }
}

/// The account's Loaf password takes a forgotten PIN off everywhere.
struct ForgotPin: View {
    let profile: Profile
    let back: () -> Void
    let done: () -> Void
    @Environment(AppModel.self) private var app
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Text(tr("Forgot PIN?")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(tr("Type the Loaf password for {name}. It takes this PIN off on all your devices.", ["name": app.username ?? ""])).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            .multilineTextAlignment(.center).padding(.bottom, 6)
            GateBox { SecureField(tr("Your password"), text: $password).textContentType(.password).submitLabel(.go).focused($typing).onSubmit(send) }
            if let error { GateWhy(error) }
            MainButton(tr("Take the PIN off"), busy: busy, go: send).opacity(password.isEmpty ? 0.45 : 1).disabled(password.isEmpty).padding(.top, 6)
            Button(tr("Back"), action: back).buttonStyle(QuietWords())
        }
        .task { typing = true }
    }

    private func send() {
        guard !busy, !password.isEmpty else { return }
        busy = true
        withAnimation(Motion.quick) { error = nil }
        Task {
            let why = await app.forgetPin(profile, password: password)
            busy = false
            withAnimation(Motion.quick) { error = why }
            if why == nil { password = ""; done() }
        }
    }
}

/// A new PIN: typed, and typed again.
struct NewPin: View {
    let title: String
    let text: String
    let cancel: () -> Void
    let done: (String) -> Void
    @State private var first: String?
    @State private var missed = false

    var body: some View {
        PadPage {
            VStack(spacing: 18) {
                DigitPad(title: first == nil ? title : tr("Confirm your PIN"), text: missed ? tr("PINs didn't match. Start over.") : first == nil ? text : tr("Type the same 4-digit PIN again."), check: take)
                Button(tr("common.cancel"), action: cancel).buttonStyle(QuietWords())
            }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .animation(Motion.quick, value: first)
    }

    private func take(_ typed: String) -> AppModel.PinAnswer {
        if first == typed { done(typed) } else { missed = first != nil; first = first == nil ? typed : nil }
        return .right
    }
}
