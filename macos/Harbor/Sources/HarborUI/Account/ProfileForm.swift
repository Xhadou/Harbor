import HarborKit
import SwiftUI

/// What the new-profile form holds; nothing is saved before "Create profile".
@MainActor @Observable
final class ProfileForm {
    enum Page: Hashable { case main, security, pin, tabs, parentPin(change: Bool), parentPinOff }

    var draft: ProfileDraft
    /// A picture of its own; it stays on this Mac.
    var picture: Data? { didSet { shown = picture.flatMap(SystemPicture.init(data:)) } }
    private(set) var shown: SystemPicture?
    var pin: String? { didSet { if pin == nil { finger = false } } }
    /// A finger may stand in for it on this Mac.
    var finger = false
    /// A child's PIN is asked for on the way in too.
    var opens = true
    var bring = ProfileBring()
    var source: ProfileSource?
    private(set) var page = Page.main
    var busy = false
    /// The name's field has the keyboard.
    var typing = false

    init(_ model: AppModel) {
        draft = ProfileDraft(colour: freeColour(taken: model.profiles.map(\.color)))
    }

    func go(_ next: Page) {
        withAnimation(Motion.open) { page = next }
    }

    func wear(_ p: PictureRequest.Pick?) {
        withAnimation(Motion.quick) {
            switch p {
            case .bundled(let address): picture = nil; draft.avatar = address
            case .own(let data): picture = data; draft.avatar = nil
            case nil: picture = nil; draft.avatar = nil
            }
        }
    }

    var pictured: Bool { picture != nil || draft.avatar != nil }

    /// Everything but the name.
    struct Choices: Equatable { let draft: ProfileDraft; let bring: ProfileBring }
    var choices: Choices {
        var d = draft
        d.name = ""
        return Choices(draft: d, bring: bring)
    }
}
