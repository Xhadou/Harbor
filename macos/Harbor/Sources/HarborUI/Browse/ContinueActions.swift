import HarborKit
import SwiftUI

extension AppModel {
    // MARK: Dropping a show

    /// Asks first (drop-show-confirm-modal.tsx), and says what each tracker made of it.
    func askToDrop(_ t: TitleRef, _ standing: TitleStanding, done: @escaping () -> Void = {}) {
        desk.ask { close in DropDialog(model: self, title: t, standing: standing, done: done, close: close) }
    }
}

private struct DropDialog: View {
    let model: AppModel
    let title: TitleRef
    let standing: TitleStanding
    let done: () -> Void
    let close: () -> Void
    @State private var busy = false
    @State private var left: DropLeft?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DialogText(title: tr("Drop show?"), text: tr("\"{title}\" will be removed from Continue Watching and marked Dropped on connected trackers that support it.", ["title": title.name]))
            if let left {
                VStack(alignment: .leading, spacing: 6) {
                    if let done = left.done { Text(done).foregroundStyle(Theme.inkMuted) }
                    ForEach(left.wrong, id: \.self) { Text($0).foregroundStyle(Theme.danger) }
                }
                .font(Typeface.body).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(left == nil ? tr("common.cancel") : tr("Close"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : left == nil ? tr("Drop show") : tr("Try again"), action: go)
                    .buttonStyle(SettingButtonStyle(danger: true)).keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .frame(width: 420)
    }

    private func go() {
        busy = true
        let who = model.active?.syncId
        Task {
            let what = await model.drop(title, standing)
            busy = false
            done()
            if let what { withAnimation(Motion.quick) { left = what } } else {
                close()
                model.say(tr("Dropped {title}", ["title": title.name]), "nosign", to: who)
            }
        }
    }
}
