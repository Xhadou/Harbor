import HarborKit
import SwiftUI

/// After a sign-in where this phone doesn't have the account's key yet: without it the sealed sign-ins stay shut (KeyDesk).
struct KeyStep: View {
    let keys: KeyDesk
    /// The one this step is: the desk may be on by now, while this still leaves.
    let at: KeyDesk.At
    @Binding var typing: GatePage?
    /// On without it. In Settings there is a page to go back to.
    var skip: (() -> Void)?
    let done: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var keys = keys
        VStack(spacing: 0) {
            switch at {
            case .ask:
                StepHead(title: tr("This device needs your key")) { StepText(tr("Approve it from a device that already has your sign-ins, or use your recovery key.")) }
                StepButton(title: tr("Approve from another device")) { keys.turn(.linking) }.padding(.top, 28).stepPart(2)
                StepWord(trouble: note).padding(.top, 12).stepPart(3)
                Button(tr("Use recovery key")) { keys.turn(.typing) }.buttonStyle(StepLinkStyle()).stepPart(3)
                if let skip { Button(tr("Not now"), action: skip).buttonStyle(StepLinkStyle()).stepPart(4) }
            case .linking:
                StepHead(title: tr("Approve from another device")) { StepText(tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:")) }
                ZStack { if let code = keys.code { StepCode(code: code).transition(.opacity) } else { ProgressView().transition(.opacity) } }
                    .frame(minHeight: 32).padding(.top, 28).stepPart(2)
                StepWord(rule: tr("Waiting for your other device…")).padding(.top, 14).stepPart(3)
                cancel
            case .typing:
                StepHead(title: tr("What's your recovery key?")) { StepText(tr("The 20-character key from when you created your account.")) }
                StepField(label: tr("Recovery key"), text: $keys.typed, kind: .key, me: .key(.typing), typing: $typing, last: true, lit: !keys.typed.isEmpty, busy: keys.busy) {
                    if keys.at == at { keys.unlock(app, done: done) }
                }
                .onChange(of: keys.typed) { keys.touched() }
                .padding(.top, 20).stepPart(2)
                StepWord(trouble: note).padding(.top, 12).stepPart(3)
                cancel
            }
        }
        .sensoryFeedback(.error, trigger: note) { _, new in new != nil }
    }

    private var note: String? { keys.at == at ? keys.note : nil }

    private var cancel: some View {
        Button(tr("common.cancel")) { keys.turn(.ask) }.buttonStyle(StepLinkStyle()).disabled(keys.busy).stepPart(4)
    }
}

/// The same in a sheet over Settings.
struct KeySheet: View {
    let done: () -> Void
    @State private var keys = KeyDesk()
    @State private var typing: GatePage?

    var body: some View {
        let page = GatePage.key(keys.at)
        StepFrame(page: page, depth: keys.at == .ask ? 0 : 1, typing: $typing, back: keys.back) { p in
            if case .key(let at) = p { KeyStep(keys: keys, at: at, typing: $typing, done: done) }
        } foot: { _ in }
            .keyLinks(keys, page: page, done: done)
    }
}

extension KeyDesk {
    /// Back to what can be done, where there is a way back.
    var back: (() -> Void)? { at == .ask || busy ? nil : { self.turn(.ask) } }
}

extension View {
    /// Asks the other devices for as long as the step that says so is up.
    func keyLinks(_ keys: KeyDesk, page: GatePage, done: @escaping () -> Void) -> some View { modifier(KeyLinks(keys: keys, page: page, done: done)) }
}

private struct KeyLinks: ViewModifier {
    let keys: KeyDesk
    let page: GatePage
    let done: () -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.task(id: page) { if page == .key(.linking) { await keys.link(app, name: UIDevice.current.model, done: done) } }
    }
}
