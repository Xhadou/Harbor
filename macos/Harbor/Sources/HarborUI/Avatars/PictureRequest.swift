import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Someone wants a picture for a profile. `worn` is marked in the grid.
struct PictureRequest: Identifiable {
    enum Pick { case bundled(String), own(Data) }

    let id = UUID()
    var worn: String?
    var kid = false
    /// The profile's colour, offered as a ground for the cut-out ones.
    var colour: String?
    let picked: (Pick) -> Void
}

extension AppModel {
    /// The one place a picture is chosen from: the apps' own, and the packs brought in on this Mac.
    func choosePicture(worn: String? = nil, kid: Bool = false, colour: String? = nil, _ picked: @escaping (PictureRequest.Pick) -> Void) {
        picturing = PictureRequest(worn: worn, kid: kid, colour: colour, picked: picked)
    }
}

struct AvatarSection: Identifiable {
    struct Tile: Identifiable {
        enum Source { case bundled(String), pack(AvatarShelf.Item, String) }
        let id: String
        let name: String
        let source: Source
    }

    let id: String
    let label: String
    var cutOut = false
    var pack: String?
    var tiles: [Tile]
}
