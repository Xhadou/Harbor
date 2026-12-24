import Foundation
import HarborKit

/// What is said of a download, in one line.
@MainActor enum DownloadWords {
    static func size(_ n: Int64) -> String { n.formatted(.byteCount(style: .file, spellsOutZero: false).locale(Locale(identifier: Words.current.language))) }

    static func episode(_ d: DownloadItem) -> String? {
        guard let s = d.season, let e = d.episode else { return nil }
        return tr("S{s} E{e}", ["s": s, "e": e])
    }

    /// `alone`: its show isn't said over it.
    static func name(_ d: DownloadItem, alone: Bool) -> String {
        guard let e = episode(d) else { return d.name }
        return alone ? d.name : d.episodeName.map { "\(e) · \($0)" } ?? e
    }

    static func line(_ d: DownloadItem, speed: Double = 0, waits: DownloadNet.Wait? = nil, resumeMs: Int? = nil) -> String {
        switch d.status {
        case .done: TitleLine.joined([d.label, size(d.bytes), resumeMs.map { tr("Resume from {time}", ["time": clockText(Double($0) / 1000)]) }])
        case .error, .interrupted, .canceled: d.error ?? FetchTrouble.network.words
        case .paused: TitleLine.joined([tr("Paused"), so(d)])
        case .downloading:
            switch waits {
            case .offline: TitleLine.joined([tr("You're offline"), so(d)])
            case .wifi: TitleLine.joined([tr("Waiting for Wi-Fi"), so(d)])
            case nil: d.received == 0 ? tr("Queued") : TitleLine.joined([so(d), DownloadText.left(d, speed: speed)])
            }
        }
    }

    /// "340 MB of 1.2 GB"
    private static func so(_ d: DownloadItem) -> String? {
        guard d.received > 0 else { return nil }
        return d.total.map { tr("{done} of {total}", ["done": size(d.received), "total": size($0)]) } ?? size(d.received)
    }
}
