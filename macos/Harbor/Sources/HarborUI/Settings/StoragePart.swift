import HarborKit
import SwiftUI

/// Settings › Storage › Caches (storage-panel.tsx, temp-files-card.tsx).
struct CachesPart: View {
    let model: AppModel
    let which: [KeptCache]
    @State private var sizes: [KeptCache: KeptCache.Size] = [:]
    @State private var cleared: KeptCache?

    var body: some View {
        SettingLines {
            ForEach(which, id: \.self) { c in
                let title = Self.title(c), empty = sizes[c]?.files == 0
                SettingLine(id: "cache.\(c)", title: title, desc: [about(c), size(c)].compactMap(\.self).joined(separator: "\n"), press: empty ? nil : { clear(c) }) {
                    Button { clear(c) } label: { Text(cleared == c ? tr("Cleared") : c == .temporary ? tr("Clear now") : tr("Clear")).contentTransition(.opacity) }
                        .buttonStyle(.setting).disabled(empty)
                }
            }
        }
        .animation(Motion.quick, value: cleared)
        .animation(Motion.quick, value: sizes)
        .task { await measure() }
    }

    private static func title(_ c: KeptCache) -> String {
        switch c {
        case .pages: tr("App data cache")
        case .pictures: tr("Poster thumbnails")
        case .temporary: tr("Space in use")
        }
    }

    private func about(_ c: KeptCache) -> String {
        switch c {
        case .pages: tr("Cached episode lists, season details and artwork references. Rebuilds as you browse.")
        case .pictures: tr("Posters and pictures, up to {size}. The oldest go first.", ["size": bytes(ImageCache.most)])
        case .temporary: tr("Clearing these is always safe. Nothing you downloaded on purpose is removed.")
        }
    }

    private func bytes(_ n: Int) -> String { Int64(n).formatted(.byteCount(style: .file).locale(Locale(identifier: model.language))) }

    private func size(_ c: KeptCache) -> String? { sizes[c].map { $0.files == 1 ? bytes($0.bytes) : tr("{size} across {n} files", ["size": bytes($0.bytes), "n": $0.files]) } }

    private func measure() async {
        let which = which
        sizes = await Task.detached(priority: .userInitiated) { Dictionary(uniqueKeysWithValues: which.map { ($0, $0.size()) }) }.value
    }

    private func clear(_ c: KeptCache) {
        model.center.confirm(tr("Clear {name}", ["name": c == .temporary ? tr("Temporary files") : Self.title(c)]),
                             c == .temporary ? about(c) : tr("Safe to clear anytime. Nothing here touches your watch history, library, themes, or sign-ins."),
                             tr("Clear")) {
            let ok = await Task.detached(priority: .userInitiated) { c.clear() }.value
            await measure()
            if !ok { model.center.say(tr("Could not clear this cache. Try again."), bad: true); return }
            cleared = c
            Task { try? await Task.sleep(for: .seconds(2.2)); if cleared == c { cleared = nil } }
        }
    }
}
