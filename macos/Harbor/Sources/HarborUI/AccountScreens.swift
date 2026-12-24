import AppKit
import HarborKit
import SwiftUI

/// Harbor's mark: the app's own icon.
struct HarborMark: View {
    var size: CGFloat = 56
    var body: some View {
        if let own = StartupArt.shared.image(.launch) { MovingPicture(image: own).frame(width: size, height: size) } else {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

// MARK: Who's watching

/// A profile's picture: its own image when it has one that can be fetched, else its initial on its colour.
struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 96

    var body: some View {
        AvatarFace(own: OwnPictures.shared.image(profile.syncId), address: profile.avatar, colour: profile.color, name: profile.name, size: size)
    }
}
