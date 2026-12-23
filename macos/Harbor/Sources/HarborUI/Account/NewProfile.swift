import HarborKit
import SwiftUI

struct NewProfilePanel: View {
    let model: AppModel
    let cancel: () -> Void
    let made: (Profile, CGRect?) -> Void
    var body: some View {
        VStack { Text(tr("profile.new")); Button(tr("common.cancel"), action: cancel).keyboardShortcut(.cancelAction) }.frame(width: 560, height: 420).background(Theme.elevated, in: .rect(cornerRadius: 16))
    }
}
