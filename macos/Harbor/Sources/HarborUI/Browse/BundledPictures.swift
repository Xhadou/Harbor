import HarborKit
import SwiftUI

/// The marks that come with the app: publishers' and festivals' logos, the awards', their wreath.
@MainActor
enum BundledArt {
    private static var kept: [String: NSImage] = [:]

    static func image(_ name: String) -> NSImage? {
        if let i = kept[name] { return i }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Lists/\(name)"), let i = NSImage(contentsOf: url) else { return nil }
        i.isTemplate = false
        kept[name] = i
        return i
    }
}

/// 1,518, as the language writes it.
@MainActor func counted(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: Words.current.language))) }

@MainActor func titleCount(_ n: Int) -> String { n == 1 ? tr("{n} title", ["n": 1]) : tr("{n} titles", ["n": counted(n)]) }

@MainActor func episodeCount(_ n: Int) -> String { n == 1 ? tr("{n} episode", ["n": 1]) : tr("{n} episodes", ["n": n]) }
