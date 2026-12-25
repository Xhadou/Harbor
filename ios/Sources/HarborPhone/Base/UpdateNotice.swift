import Foundation
import HarborKit
import Observation

/// Whether a newer Harbor for iPhone is out. An app put on by hand is told by nobody, so Settings asks GitHub's public
/// list of releases as it is opened, once a day at most, and says so in a line. Nothing about anyone is in the question.
@MainActor
@Observable
final class UpdateNotice {
    static let list = "https://api.github.com/repos/Xhadou/Harbor/releases?per_page=100"
    private static let key = "harbor.phone.update.v1", day = 86_400_000.0

    /// The newest one out, when it is newer than this app.
    private(set) var newer: String?
    @ObservationIgnored private let store: any Store
    @ObservationIgnored private let http: any HTTPClient
    @ObservationIgnored private let mine: String

    init(store: any Store, http: any HTTPClient, version: String) {
        self.store = store; self.http = http; mine = version
        newer = newest([kept?["version"]?.string].compactMap(\.self))
    }

    static func page(_ version: String) -> String { "\(HarborPages.repo)/releases/tag/ios-v\(version)" }

    private var kept: JSON? { store.string(Self.key).flatMap { try? JSON(parsing: $0) } }

    func look(now: Date = .now) async {
        let ms = now.timeIntervalSince1970 * 1000, last = kept?["at"]?.double
        if let last, last <= ms, ms - last < Self.day { return }
        // Before it is asked: no answer is no reason to ask again today.
        keep(ms, kept?["version"]?.string)
        guard let r = try? await http.send(HTTPRequest("GET", Self.list, headers: ["Accept": "application/vnd.github+json"])), r.ok, let all = r.json?.array else { return }
        newer = newest(all.compactMap(Self.version))
        keep(ms, newer)
    }

    /// Of a release for the phone that has its file already. The Mac's and the TV's are in the same list.
    private static func version(_ release: JSON) -> String? {
        guard release["draft"]?.bool != true, release["prerelease"]?.bool != true, let tag = release["tag_name"]?.string, let m = tag.wholeMatch(of: /ios-v(\d+\.\d+\.\d+)/),
              release["assets"]?.array?.contains(where: { $0["name"]?.string?.hasSuffix(".ipa") == true }) == true else { return nil }
        return String(m.1)
    }

    private func newest(_ all: [String]) -> String? {
        guard let mine = UpdateVersion(mine) else { return nil }
        return all.compactMap { v in UpdateVersion(v).map { (v, $0) } }.filter { mine < $0.1 }.max { $0.1 < $1.1 }?.0
    }

    private func keep(_ at: Double, _ version: String?) {
        store.set(JSON.object(["at": JSON(at), "version": version.map { .string($0) } ?? .null]).serialized, for: Self.key)
    }
}
