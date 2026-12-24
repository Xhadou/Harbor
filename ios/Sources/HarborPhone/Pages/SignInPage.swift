import HarborKit
import SwiftUI

struct SignInPage: View {
    let model: PhoneModel
    @State private var name = ""
    @State private var word = ""
    @State private var busy = false
    @State private var wrong: String?
    @FocusState private var field: Field?
    private enum Field { case name, word }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let icon = UIImage(named: "Mark") { Image(uiImage: icon).resizable().frame(width: 84, height: 84).clipShape(.rect(cornerRadius: 19)).padding(.bottom, 10) }
                Text(tr("Sign in")).font(.system(size: 30, weight: .bold)).padding(.bottom, 14)
                box { TextField(tr("Username"), text: $name).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).focused($field, equals: .name).onSubmit { field = .word } }
                box { SecureField(tr("Password"), text: $word).textContentType(.password).submitLabel(.go).focused($field, equals: .word).onSubmit(go) }
                if let wrong { Text(wrong).font(.system(size: 14)).foregroundStyle(Theme.danger).multilineTextAlignment(.center).transition(.opacity) }
                MainButton(words: tr("Sign in"), busy: busy, go: go).padding(.top, 8).opacity(ready ? 1 : 0.45).disabled(!ready)
            }
            .frame(maxWidth: 420).padding(.horizontal, 28).padding(.top, 110).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
        .animation(Motion.quick, value: wrong).animation(Motion.quick, value: ready)
    }

    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !word.isEmpty }

    private func box(@ViewBuilder _ field: () -> some View) -> some View {
        field().font(.system(size: 17)).padding(.horizontal, 18).frame(height: 54).background(Theme.elevated, in: .rect(cornerRadius: 16))
    }

    private func go() {
        guard ready, !busy else { return }
        busy = true; wrong = nil; field = nil
        let name = name.trimmingCharacters(in: .whitespaces), word = word
        Task {
            wrong = await model.signIn(name, word)
            busy = false
            if wrong != nil { self.word = "" }
        }
    }
}
