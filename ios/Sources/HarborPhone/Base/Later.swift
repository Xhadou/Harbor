import HarborKit
import HarborPlayer
import SwiftUI

// A stand-in for a part that is built in a task of its own: the downloads.

typealias Player = PhonePlayer

@MainActor @Observable final class DownloadCenter {
    struct Can: Equatable { var play = false, pause = false, resume = false, cancel = false, retry = false, delete = false }
    private(set) var items: [DownloadItem] = []
    init(extras: Extras) {}
    func item(title: String, video: String) -> DownloadItem? { nil }
    func saved(title: String, video: String) -> DownloadItem? { nil }
    @discardableResult func add(_ title: TitleRef, video: Video?, videoId: String, source: ParsedStream, label: String? = nil, to: URL? = nil) -> String? { nil }
    func request(_ d: DownloadItem, meta known: Meta? = nil, fromStart: Bool = false) async -> PlaybackRequest { fatalError("nothing is saved yet") }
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
