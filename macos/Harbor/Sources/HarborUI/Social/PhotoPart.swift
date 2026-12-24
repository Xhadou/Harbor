import AppKit
import HarborKit
import SwiftUI

extension AppModel {
    /// The pictures to choose one of `p`'s from, and what becomes of the choice: for Settings and the account's page alike.
    func picturePicker(for p: Profile, close: @escaping () -> Void) -> some View {
        let model = self
        return PicturePicker(profile: p, own: { png in
            close()
            OwnPictures.shared.put(png, for: p.syncId)
            model.extras.identity.picture(png, of: p)
            if p.isPrimary { model.extras.social.pictureChanged(own: true) }
        }, pick: { picture in
            close()
            model.setPicture(picture, of: p)
        }, close: close)
    }

    /// One of Harbor's own, or none.
    func setPicture(_ picture: String?, of p: Profile) {
        OwnPictures.shared.put(nil, for: p.syncId)
        let id = p.syncId, colour = p.color
        Task {
            await edit { doc, now in
                guard let picture else { return setProfileColour(doc, syncId: id, colour: colour, now: now) }
                return setProfilePicture(doc, syncId: id, avatar: picture, now: now)
            }
            if p.isPrimary { extras.social.pictureChanged() }
        }
    }
}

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
                    Button(tr("Change photo"), systemImage: "camera") { model.desk.ask { close in model.picturePicker(for: me, close: close) } }.buttonStyle(PillButton(large: true))
                    if has { Button(tr("Remove"), systemImage: "trash") { model.setPicture(nil, of: me) }.buttonStyle(PillButton(large: true)).transition(.opacity) }
                }
            }
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: has)
        }
    }
}
