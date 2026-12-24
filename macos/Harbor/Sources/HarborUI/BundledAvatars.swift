import HarborKit
import SwiftUI

/// The pictures that come with the apps, by the address the roster keeps ("/avatars/harbor_cat_01.webp").
@MainActor
enum BundledAvatars {
    private static var read: [String: SystemPicture] = [:]

    static func image(_ address: String) -> SystemPicture? {
        guard address.hasPrefix("/avatars/") || address.hasPrefix("/kids/avatars/"), !address.contains("..") else { return nil }
        if let known = read[address] { return known }
        guard let file = Bundle.main.resourceURL?.appending(path: String(address.dropFirst())), let image = System.picture(at: file) else { return nil }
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
