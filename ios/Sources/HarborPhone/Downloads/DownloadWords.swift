import Foundation
import HarborKit

/// What is said of a download, in one line.
@MainActor enum DownloadWords {
    static func size(_ n: Int64) -> String {
        // The system's own says "0 bytes", whatever unit it is told.
        n == 0 ? Measurement(value: 0, unit: UnitInformationStorage.kilobytes).formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(Locale(identifier: Words.current.language)))
            : n.formatted(.byteCount(style: .file, spellsOutZero: false).locale(Locale(identifier: Words.current.language)))
    }

    static var mirrored: Bool { Words.languages.first { $0.code == Words.current.language }?.isRightToLeft == true }

    static func episode(_ d: DownloadItem) -> String? {
        guard let s = d.season, let e = d.episode else { return nil }
        return tr("S{s} E{e}", ["s": s, "e": e])
    }

    /// `alone`: its show isn't said over it.
    static func name(_ d: DownloadItem, alone: Bool) -> String {
        guard let e = episode(d) else { return d.name }
        return alone ? d.name : joined([e, d.episodeName])
    }

    /// Written from the right, a size keeps its unit and a time its place only when each part stands for itself.
    static func joined(_ parts: [String?], mirrored: Bool = DownloadWords.mirrored) -> String {
        mirrored ? "\u{200F}" + TitleLine.joined(parts.map { $0?.nilIfBlank.map { "\u{2068}\($0)\u{2069}" } }) : TitleLine.joined(parts)
    }

    /// `waits`: nothing comes for now, and why is said over all of them. `silent`: its source doesn't answer.
    static func line(_ d: DownloadItem, speed: Double = 0, waits: Bool = false, silent: Bool = false, resumeMs: Int? = nil) -> String {
        switch d.status {
        case .done: joined([d.label?.components(separatedBy: " · ").first, size(d.bytes), resumeMs.map { tr("Resume from {time}", ["time": clockText(Double($0) / 1000)]) }])
        case .error, .interrupted, .canceled: d.error ?? FetchTrouble.network.words
        case .paused: joined([tr("Paused"), so(d)])
        case .downloading where silent: tr("This source isn't answering. Try another source.")
        case .downloading:
            d.received == 0 ? tr("Queued") : joined([so(d), waits ? nil : DownloadText.left(d, speed: speed)])
        }
    }

    /// "340 MB of 1.2 GB"
    private static func so(_ d: DownloadItem) -> String? {
        guard d.received > 0 else { return nil }
        return d.total.map { tr("{done} of {total}", ["done": size(d.received), "total": size($0)]) } ?? size(d.received)
    }
}
