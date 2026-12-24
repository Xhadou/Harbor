import HarborKit
import SwiftUI

/// Into Harbor: the account, its recovery key when it is new, and what opens its sign-ins (GateDesk).
struct SignInPage: View {
    @Bindable var gate: GateDesk
    @FocusState private var field: Field?
    private enum Field { case name, word, again }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let icon = UIImage(named: "Mark") { Image(uiImage: icon).resizable().frame(width: 84, height: 84).clipShape(.rect(cornerRadius: 19)).padding(.bottom, 8) }
                Text(gate.form == .create ? tr("Create account") : tr("Sign in")).font(.largeTitle.bold()).padding(.bottom, 12).contentTransition(.opacity)
                box { TextField(tr("Username"), text: $gate.username).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).focused($field, equals: .name).onSubmit { field = .word } }
                box { SecureField(tr("Password"), text: $gate.password).textContentType(gate.form == .create ? .newPassword : .password)
                    .submitLabel(gate.form == .create ? .next : .go).focused($field, equals: .word).onSubmit { gate.form == .create ? field = .again : go() } }
                if gate.form == .create { box { SecureField(tr("Re-enter password"), text: $gate.again).textContentType(.newPassword).submitLabel(.go).focused($field, equals: .again).onSubmit(go) } }
                if let why = gate.note { Text(why).font(.subheadline).foregroundStyle(Theme.danger).multilineTextAlignment(.center).transition(.opacity) }
                MainButton(gate.form == .create ? tr("Create account") : tr("Sign in"), busy: gate.busy || gate.resting, go: go).padding(.top, 8).opacity(gate.ready ? 1 : 0.45).disabled(!gate.ready)
                Button(gate.form == .create ? tr("Sign in") : tr("Create account")) { gate.turn(to: gate.form == .create ? .signIn : .create) }.font(.subheadline).foregroundStyle(Theme.inkMuted).padding(12)
            }
            .frame(maxWidth: 420).padding(.horizontal, 28).padding(.top, 90).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
    }

    private func box(@ViewBuilder _ field: () -> some View) -> some View {
        field().font(.body).padding(.horizontal, 18).frame(minHeight: 54).background(Theme.elevated, in: .rect(cornerRadius: 16))
    }

    private func go() { field = nil; gate.send() }
}
