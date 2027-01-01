import SwiftUI

struct NavigationMark: View {
    let name: String
    let size: CGFloat
    let fallback: String

    init(_ name: String, size: CGFloat = 18, fallback: String) {
        self.name = name
        self.size = size
        self.fallback = fallback
    }

    // Native symbols remain available for platform-specific actions and system states.
    static let actions = [
        "arrow.backward": "back",
        "arrow.clockwise": "refresh",
        "arrow.counterclockwise": "reset",
        "arrow.down": "down",
        "arrow.down.to.line": "downloads",
        "arrow.left.arrow.right": "switchProfile",
        "arrow.triangle.2.circlepath": "refresh",
        "arrow.up": "up",
        "arrow.up.arrow.down": "sort",
        "arrow.up.forward": "external",
        "arrow.up.right": "external",
        "aspectratio": "aspect",
        "bell": "bell",
        "captions.bubble": "subtitles",
        "chart.pie": "usage",
        "checkmark": "check",
        "checkmark.circle": "checked",
        "checkmark.seal": "shield",
        "chevron.backward": "previous",
        "chevron.before": "previous",
        "chevron.down": "down",
        "chevron.forward": "forward",
        "chevron.right": "forward",
        "chevron.up": "up",
        "clock": "history",
        "clock.arrow.circlepath": "history",
        "desktopcomputer": "desktop",
        "doc": "document",
        "doc.on.doc": "copy",
        "doc.text": "document",
        "envelope": "mail",
        "exclamationmark.triangle": "warning",
        "eye": "eye",
        "eye.line": "eye",
        "eye.slash": "hidden",
        "eye.slash.line": "hidden",
        "film.stack": "library",
        "folder": "folder",
        "gearshape": "general",
        "globe": "languages",
        "heart": "support",
        "info.circle": "about",
        "internaldrive": "storage",
        "iphone": "phone",
        "key": "metadata",
        "key.fill": "metadata",
        "keyboard": "shortcuts",
        "laptopcomputer": "laptop",
        "line.3.horizontal": "drag",
        "line.3.horizontal.decrease": "filter",
        "line.3.horizontal.decrease.circle": "streamFilters",
        "link": "link",
        "lock": "lock",
        "lock.fill": "lock",
        "lock.open": "unlock",
        "magnifyingglass": "search",
        "paintpalette": "appearance",
        "pause": "pause",
        "pencil": "edit",
        "pencil.line": "edit",
        "person.2": "profiles",
        "person.badge.key": "shield",
        "person.badge.plus": "addProfile",
        "person.crop.circle": "account",
        "photo": "photo",
        "photo.on.rectangle": "photo",
        "play": "play",
        "play.rectangle": "playback",
        "plus": "add",
        "plus.circle": "addCircle",
        "puzzlepiece.extension": "addons",
        "rectangle.portrait.and.arrow.right": "logout",
        "safari": "discover",
        "server.rack": "sources",
        "slider.horizontal.3": "advanced",
        "smartphone": "phone",
        "speaker.wave.2": "audio",
        "speedometer": "mpv",
        "square.and.arrow.down": "downloads",
        "square.and.arrow.up": "upload",
        "square.grid.2x2": "catalogs",
        "square.stack": "sources",
        "sun.max": "sun",
        "text.alignleft": "guide",
        "timer": "timer",
        "trash": "trash",
        "trophy": "awardIcons",
        "tv": "shows",
        "waveform": "waves",
        "xmark": "close",
    ]

    init(symbol: String, size: CGFloat) {
        self.init(Self.actions[symbol] ?? symbol, size: size, fallback: symbol)
    }

    var body: some View {
        if let path = navigationPaths[name] {
            path.applying(CGAffineTransform(scaleX: size / 24, y: size / 24))
                .stroke(style: StrokeStyle(lineWidth: size * 1.7 / 24, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
                .flipsForRightToLeftLayoutDirection(["back", "forward", "previous"].contains(name))
                .accessibilityHidden(true)
        } else {
            Image(systemName: fallback)
        }
    }
}

extension SettingsPage {
    @MainActor func navigationMark(size: CGFloat = 18) -> NavigationMark {
        // The motion settings page shares its id with the Anime destination.
        let key = ["anime": "motion", "harbor": "account", "stremio": "downloads"][id] ?? id
        return NavigationMark(key, size: size, fallback: symbol)
    }
}
