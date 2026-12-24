import Foundation
import HarborKit

extension PlayerModel {
    /// No service gave a link. Their own trouble may pass in a moment, so the same is asked again a
    /// few times; twice in a row over, and they are said to be down (use-pick-handler.ts).
    func refused(_ r: DebridDesk.Refused, startMs: Int?) {
        log.notice("no service gave a link: \(r.code, privacy: .public)")
        if request.auto {
            if !tryAnother() { failure = SourceError(status: nil, host: nil, exhausted: true) }
            return
        }
        if r.isOutage, refusals < 4 {
            refusals += 1
            let wait = refusals
            waitForService(.milliseconds(1500 * wait)) { [weak self] in self?.open(attempt: .first, startMs: startMs) }
            return
        }
        refusals = 0
        guard let center = app?.extras.debrids else { return }
        center.failures = r.isOutage ? center.failures + 1 : 0
        var e = SourceError(status: nil, host: nil)
        e.detail = tr(DebridWords.key(r.code))
        e.down = center.failures >= 2
        failure = e
    }

    /// The link that plays, for "Copy stream link" and the browser; a torrent from peers has none.
    var streamLink: URL? {
        guard !kid, let s = request.source?.stream, opened?.torrent == nil else { return nil }
        return s.webAddress ?? (opened?.proxy == nil ? opened.flatMap { URL(string: $0.url) } : nil)
    }

    func notes(_ s: ParsedStream) -> [String] { app.map { sourceNotes(s, $0.extras.debrids) } ?? [] }

    var magnet: String? { kid ? nil : request.source.flatMap { TorrentSource($0.stream) }?.magnet }
}
