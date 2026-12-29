import Foundation
import HarborKit

/// For measuring and screenshots: `HARBOR_DEV_OPEN="series/tt0903747/tt0903747:1:2/1080p"` enters
/// the first profile and plays the first source whose name holds the last part; without that part
/// it stops at the sources, with only two parts at the title, and with one at that place of the sidebar. `HARBOR_DEV_PROFILE` names another profile.
@MainActor
enum DevRun {
    static func begin(_ app: AppModel) {
        #if HARBOR_DRIVE
        DevDrive.start()
        #endif
        guard let path = app.environment["HARBOR_DEV_OPEN"], app.phase == .who else { return }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let wanted = app.environment["HARBOR_DEV_PROFILE"]
        Task {
            guard let p = app.profiles.first(where: { $0.name == wanted }) ?? app.profiles.first, !app.hasPin(p) else { return }
            app.enter(p)
            for _ in 0..<200 where app.addons.isEmpty || app.phase != .main { try? await Task.sleep(for: .milliseconds(100)) }
            guard parts.count >= 2 else { return Place(rawValue: path).map(app.backToPlace) ?? () }
            var title = TitleRef(id: parts[1], type: parts[0], name: "")
            let meta = try? await app.meta(title)
            if let meta { title = TitleRef(meta) }
            guard parts.count >= 3 else { return app.open(title) }
            let request = SourcesRequest(title: title, videoId: parts[2], episode: meta?.videos.first { $0.id == parts[2] })
            guard parts.count >= 4 else { return app.showSources(request) }
            let found = await app.sources(request)
            if let pick = found.first(where: { ($0.parsed.stream.name ?? "").contains(parts[3]) }) { app.play(pick, for: request, meta: meta) }
        }
    }
}
