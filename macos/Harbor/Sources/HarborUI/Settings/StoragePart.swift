import HarborKit
import SwiftUI

/// What this Mac keeps to be quick, by what it is for. All of it is made again as it is needed.
enum KeptCache: CaseIterable {
    case pages, pictures, temporary

    private static let pageFolders = ["people", "ids", "anime-names", "addon-directory", "addon-stars", "lists"]

    /// Left out: what the torrent engine keeps, which has its own button and its own limits.
    var places: [URL] {
        let all = AppPaths.caches
        switch self {
        case .pages:
            let homes = ((try? FileManager.default.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("home-") && $0.pathExtension == "json" }
            return Self.pageFolders.map { all.appending(path: $0, directoryHint: .isDirectory) } + homes
        case .pictures: return [all.appending(path: "images", directoryHint: .isDirectory)]
        case .temporary: return ["subtitles", "update", "mpv-cache"].map { all.appending(path: $0, directoryHint: .isDirectory) }
        }
    }

    struct Size: Equatable, Sendable { var bytes = 0, files = 0 }

    func size() -> Size { Self.size(of: files()) }

    static func size(of files: [URL]) -> Size {
        var out = Size()
        for file in files {
            out.bytes += (try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
            out.files += 1
        }
        return out
    }

    /// The files go, their folders stay: what keeps them holds on to those.
    func clear() -> Bool {
        var ok = true
        for file in files() { do { try FileManager.default.removeItem(at: file) } catch CocoaError.fileNoSuchFile {} catch { ok = false } }
        if self == .pages { URLCache.shared.removeAllCachedResponses() }
        return ok
    }

    private func files() -> [URL] { Self.files(in: places) }

    static func files(in places: [URL]) -> [URL] {
        places.flatMap { place -> [URL] in
            guard place.hasDirectoryPath else { return [place] }
            guard let all = FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey]) else { return [] }
            return all.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        }
    }
}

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
