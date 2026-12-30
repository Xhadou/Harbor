import Foundation
import HarborKit
import Observation

/// Fetches shader files into Harbor's folder, for the player and for Settings (shaders.rs, anime4k.rs).
@MainActor
@Observable
final class ShaderDesk {
    /// Being fetched now: a pack, or "smart" for all Smart picture uses.
    private(set) var busy: Set<String> = []
    private(set) var failed: Set<String> = []

    @ObservationIgnored private unowned let app: AppModel
    init(app: AppModel) { self.app = app }

    private static var root: URL { AppPaths.support.appending(path: "shaders") }
    /// Test runs fetch nothing unless they ask to.
    private var allowed: Bool { app.environment["HARBOR_DEV_ISOLATED"] == nil || app.environment["HARBOR_DEV_SHADERS"] != nil }

    /// True when Smart picture has files it didn't have.
    func fetchSmart() async -> Bool {
        guard allowed, !busy.contains("smart") else { return false }
        busy.insert("smart"); failed.remove("smart")
        let root = Self.root
        let folders = await withTaskGroup(of: (String, String)?.self) { group in
            for pack in SmartPlan.packs.keys { group.addTask { await Self.fetch(ShaderFiles.sources(pack), to: root.appending(path: pack)).map { (pack, $0) } } }
            var out: [String: String] = [:]
            for await one in group { if let (pack, folder) = one { out[pack] = folder } }
            return out
        }
        busy.remove("smart")
        if folders.count < SmartPlan.packs.count { failed.insert("smart") }
        guard !folders.isEmpty, folders != ShaderChoice(settings: app.settings).smartFolders else { return false }
        app.change("playerSmartDirs", .object(JSON.Object(folders.map { ($0.key, .string($0.value)) })))
        return true
    }

    /// One pack whole; its folder once everything is there. `again` fetches what is there too.
    func fetch(_ pack: String, again: Bool = false) async -> String? {
        guard allowed, !busy.contains(pack) else { return nil }
        busy.insert(pack); failed.remove(pack)
        let folder = await Self.fetch(ShaderFiles.whole(pack), to: Self.root.appending(path: pack), again: again)
        busy.remove(pack)
        if folder == nil { failed.insert(pack) }
        return folder
    }

    private nonisolated static func fetch(_ files: [(name: String, url: String)], to folder: URL, again: Bool = false) async -> String? {
        guard !files.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            let to = folder.appending(path: file.name)
            if !again, let size = try? to.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 { continue }
            guard let url = URL(string: file.url), let (data, r) = try? await CountedSession.shared.data(from: url),
                  (r as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty, (try? data.write(to: to, options: .atomic)) != nil else { return nil }
        }
        return folder.path
    }
}
