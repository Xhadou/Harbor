import AppKit
import SwiftUI

/// The line drawings the released app has beside a panel's words (lucide-react, ISC licence).
enum LineIcon: String {
    case person, people, pencil, plus, gear, leave

    private var drawing: String {
        switch self {
        case .person: #"<circle cx="12" cy="8" r="5"/><path d="M20 21a8 8 0 0 0-16 0"/>"#
        case .people: #"<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>"#
        case .pencil: #"<path d="M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z"/><path d="m15 5 4 4"/>"#
        case .plus: #"<path d="M5 12h14"/><path d="M12 5v14"/>"#
        case .gear: #"<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>"#
        case .leave: #"<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" x2="9" y1="12" y2="12"/>"#
        }
    }

    @MainActor private static var drawn: [LineIcon: NSImage] = [:]

    @MainActor var image: Image {
        if let known = Self.drawn[self] { return Image(nsImage: known) }
        let text = ##"<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">\##(drawing)</svg>"##
        let made = NSImage(data: Data(text.utf8)) ?? NSImage()
        made.isTemplate = true
        Self.drawn[self] = made
        return Image(nsImage: made)
    }
}

/// A panel's line with one of them in front.
struct LineButton: View {
    let title: String
    let icon: LineIcon
    let action: () -> Void

    init(_ title: String, _ icon: LineIcon, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.action = action }

    var body: some View {
        MenuRow(press: { _ in action() }) {
            SpokenLabel(title: title, shown: HStack(spacing: 12) {
                icon.image.flipsForRightToLeftLayoutDirection(icon == .leave).foregroundStyle(Theme.inkSubtle).frame(width: 16, height: 16)
                Text(title)
            })
        }
    }
}
