import HarborKit
import HarborPlayer
import SwiftUI

// Stand-ins for two parts that are built in tasks of their own: the downloads and the player.

typealias Player = PhonePlayer

extension PhonePlayer {
    @discardableResult func run(_ command: [String]) async -> String? { nil }
    func addSubtitle(_ url: String, select: Bool, title: String?, lang: String?) { addSubtitle(url, title: title ?? "", lang: lang ?? "") }
}

@MainActor @Observable final class PlayerModel {
    let request: PlaybackRequest
    let player: PhonePlayer
    let current = false, resting = false, at = 0.0
    var state: PlayerState { player.state }
    init(request: PlaybackRequest) { self.request = request; player = PhonePlayer() }
}

@MainActor @Observable final class DownloadCenter {
    struct Can: Equatable { var play = false, pause = false, resume = false, cancel = false, retry = false, delete = false }
    private(set) var items: [DownloadItem] = []
    init(extras: Extras) {}
    func item(title: String, video: String) -> DownloadItem? { nil }
    func saved(title: String, video: String) -> DownloadItem? { nil }
    @discardableResult func add(_ title: TitleRef, video: Video?, videoId: String, source: ParsedStream, label: String? = nil, to: URL? = nil) -> String? { nil }
    func files(of infoHash: String) -> [Int] { [] }
    func keeps(_ infoHash: String) -> Bool { false }
    func can(_ d: DownloadItem) -> Can { Can() }
    func pause(_ id: String) {}
    func resume(_ id: String) {}
    func retry(_ id: String) {}
    func cancel(_ id: String) {}
    func delete(_ id: String) async throws {}
    func play(_ d: DownloadItem, fromStart: Bool = false) {}
}
