import AppKit
import HarborKit
import SwiftUI

/// The account's picture at the head of Edit profile (profile-media.tsx). It is the primary profile's.
struct PhotoPart: View {
    let model: AppModel
    let page: SocialProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let me = model.primary {
            let has = me.avatar != nil || OwnPictures.shared.image(me.syncId) != nil
            HStack(spacing: 18) {
                Group { if has { Avatar(profile: me, size: 72) } else { FacePicture(address: page.avatar, name: page.alias, size: 72) } }
                FlowLine(spacing: 10) {
                    Button(tr("Change photo"), systemImage: "camera") { change(me) }.buttonStyle(PillButton(large: true))
                    if has { Button(tr("Remove"), systemImage: "trash") { model.wear(nil, me) }.buttonStyle(PillButton(large: true)).transition(.opacity) }
                }
            }
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: has)
        }
    }

    private func change(_ me: Profile) {
        let model = model
        model.choosePicture(worn: OwnPictures.shared.image(me.syncId) == nil ? me.avatar : nil, colour: me.color) { model.wear($0, me) }
    }
}
