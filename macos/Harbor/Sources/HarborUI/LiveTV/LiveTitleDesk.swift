import HarborKit
import SwiftUI

/// Which films and shows the channels in sight are. What was found once is there at once the next
/// time a card of it comes by.
@MainActor
final class LiveTitleDesk {
    private unowned let app: AppModel
    private let book: LiveTitles
    private var known: [String: LiveTitle?] = [:]
    private var keys: [String: String?] = [:]

    init(app: AppModel) {
        self.app = app
        book = LiveTitles(http: app.outside, file: AppPaths.caches.appending(path: "live-titles.json"))
    }

    /// Under strict sources only the installed addons are asked.
    private var allowed: Bool { app.browse.map { !$0.sources(app.addons).strict } ?? false }

    func key(_ c: LiveChannel, _ programme: String? = nil) -> String? {
        guard allowed else { return nil }
        let id = "\(c.id)\u{0}\(programme ?? "")"
        if let k = keys[id] { return k }
        if keys.count > 4000 { keys = [:] }
        let k = LiveTitles.key(c, programme: programme)
        keys[id] = .some(k)
        return k
    }

    func had(_ key: String?) -> LiveTitle? { key.flatMap { known[$0] ?? nil } }
    func isKnown(_ key: String) -> Bool { known[key] != nil }

    @discardableResult
    func find(_ key: String) async -> LiveTitle? {
        if let k = known[key] { return k }
        let found = await book.title(key)
        if !Task.isCancelled || found != nil { known[key] = .some(found) }
        return found
    }

    /// What is on, else the channel itself: for one that was picked out.
    func title(_ c: LiveChannel, _ programme: String?) -> LiveTitle? { (programme.flatMap { had(key(c, $0)) }) ?? had(key(c)) }

    func clear() async { known = [:]; await book.clear() }
}

/// Draws a channel with the title it is, once that is known. Asked for only where it stays in sight.
struct LiveTitled<Content: View>: View {
    let live: LiveModel
    let channel: LiveChannel
    var programme: String?
    @ViewBuilder let content: (LiveTitle?) -> Content
    @State private var found: Found?
    private struct Found { var key: String; var title: LiveTitle? }

    var body: some View {
        let desk = live.titles, key = desk.key(channel, programme)
        content(found.flatMap { $0.key == key ? $0.title : nil } ?? desk.had(key))
            .task(id: key) {
                guard let key, !desk.isKnown(key), (try? await Task.sleep(for: .milliseconds(200))) != nil, let title = await desk.find(key), !Task.isCancelled else { return }
                withAnimation(Motion.quick) { found = Found(key: key, title: title) }
            }
    }
}
