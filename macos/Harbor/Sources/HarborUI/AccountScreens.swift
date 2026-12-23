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
        ZStack {
            Circle().fill(Color(css: profile.color))
            if let own = OwnPictures.shared.image(profile.syncId) {
                Image(nsImage: own).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else if let url = profile.avatar, url.hasPrefix("http") {
                RemoteImage(url, width: size, height: size).clipShape(Circle())
            } else if let picture = profile.avatar.flatMap(BundledAvatars.image) {
                Image(nsImage: picture).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else {
                Text(profile.name.prefix(2).uppercased())
                    .font(.system(size: size * 0.35, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The pictures that come with the apps, by the address the roster keeps ("/avatars/harbor_cat_01.webp").
@MainActor
enum BundledAvatars {
    private static var read: [String: NSImage] = [:]

    static func image(_ address: String) -> NSImage? {
        guard address.hasPrefix("/avatars/") || address.hasPrefix("/kids/avatars/"), !address.contains("..") else { return nil }
        if let known = read[address] { return known }
        guard let file = Bundle.main.resourceURL?.appending(path: String(address.dropFirst())), let image = NSImage(contentsOf: file) else { return nil }
        read[address] = image
        return image
    }

    /// What the picker offers, a child's own set for a kids profile.
    static func offered(kid: Bool) -> [String] {
        let folder = kid ? "kids/avatars" : "avatars"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourceURL?.appending(path: folder).path ?? "")) ?? []
        return files.filter { $0.hasSuffix(".webp") && !$0.hasPrefix("harbor_face_") && $0 != "harbor_misc_02.webp" }.sorted().map { "/\(folder)/\($0)" }
    }
}
