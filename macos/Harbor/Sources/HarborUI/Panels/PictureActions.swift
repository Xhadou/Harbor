import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// A picture's own lines in a menu (context-image-viewer.tsx).
struct PictureMenuItems: View {
    let model: AppModel
    let picture: String?
    let name: String
    var large = true

    var body: some View {
        if let picture {
            if large { Button(tr("Open full-size image"), systemImage: "arrow.up.left.and.arrow.down.right") { model.viewLarge(picture, name: name) } }
            Button(tr("Copy image"), systemImage: "doc.on.doc") { PictureActions.copy(picture, model) }
            Button(tr("Save image"), systemImage: "square.and.arrow.down") { PictureActions.save(picture, name: name, model) }
        }
    }
}

/// Someone in a cast, under the right button (cast-card.tsx).
struct PersonMenu: View {
    let model: AppModel
    let person: PersonRef
    let open: () -> Void

    var body: some View {
        PanelHeading { Text(verbatim: person.name) }
        if person.number > 0 { Button(tr("View person"), systemImage: "person.crop.circle") { open() } }
        if person.photo != nil {
            if person.number > 0 { PanelRule() }
            PictureMenuItems(model: model, picture: person.photo, name: person.name)
        }
    }
}

@MainActor
enum PictureActions {
    /// TMDB's picture as it was sent in, not the size a card takes.
    nonisolated static func full(_ url: String) -> String { url.replacing(#/(image\.tmdb\.org/t/p/)w\d+(?:_and_h\d+[a-z_]*)?//#) { "\($0.output.1)original/" } }

    /// The same for the whole window.
    nonisolated static func large(_ url: String) -> String { url.replacing(#/(image\.tmdb\.org/t/p/)w\d+/#) { "\($0.output.1)w1280" } }

    static func copy(_ url: String, _ model: AppModel) {
        Task {
            guard let data = await ImageCache.shared.file(of: full(url)), let image = NSImage(data: data) else { return model.say(tr("Could not copy image."), "exclamationmark.triangle") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
            model.say(tr("Image copied"), "doc.on.doc")
        }
    }

    static func save(_ url: String, name: String, _ model: AppModel) {
        Task {
            guard let data = await ImageCache.shared.file(of: full(url)), let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init) else { return model.say(tr("Could not save image."), "exclamationmark.triangle") }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name.replacing(/[<>:"\/\\|?*]/, with: "")
            panel.allowedContentTypes = [type]
            guard await panel.begin() == .OK, let to = panel.url else { return }
            do { try data.write(to: to, options: .atomic); model.say(tr("Image saved"), "checkmark") } catch { model.say(tr("Could not save image."), "exclamationmark.triangle") }
        }
    }
}
