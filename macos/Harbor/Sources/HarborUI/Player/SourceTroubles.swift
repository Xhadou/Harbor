import Foundation
import HarborEngine
import HarborKit

/// How a torrent is doing, as the loader and the chip over the film show it.
struct Swarm: Equatable {
    enum Phase { case searching, connected, slow, none }

    var peers = 0
    var speed: Int64 = 0
    var downloaded: Int64 = 0
    var length: Int64 = 0
    var searching = true
    var sawData = false
    var phase = Phase.searching

    /// Percent of the film here.
    var percent: Int? { length > 0 ? Int(min(100, (Double(downloaded) / Double(length) * 100).rounded())) : nil }

    /// How near it is to starting, 0 to 1 (readinessScore).
    var readiness: Double {
        let enough = min(8_388_608, max(2_097_152, Double(length) * 0.008))
        return min(0.99, min(1, Double(peers) / 8) * 0.2 + min(1, Double(downloaded) / enough) * 0.7 + min(1, Double(speed) / 1_048_576) * 0.1)
    }

    mutating func take(_ s: TorrentEngine.Stats, waited: TimeInterval) {
        peers = s.unchoked > 0 ? s.unchoked : s.peers
        speed = s.downloadSpeed
        downloaded = max(s.streamProgress, s.finished ? s.streamLen : 0)
        length = s.streamLen
        searching = s.peerSearchRunning
        sawData = sawData || peers > 0 || downloaded > 0 || speed > 0
        if downloaded > 0 || speed > 0 { phase = .connected }
        else if peers == 0 { phase = !sawData && waited > 75 ? .none : .searching }
        else { phase = waited > 90 ? .slow : .connected }
    }

    var speedText: String {
        if speed >= 1_048_576 { return String(format: "%.1f MB/s", Double(speed) / 1_048_576) }
        return "\(speed / 1024) KB/s"
    }

    var peersText: String { "\(peers) \(peers == 1 ? tr("peer") : tr("peers"))" }
}

/// Why a source did not play, and what to do about it (source-error-card.tsx).
struct SourceError: Equatable {
    /// What the server answered; 0 when it didn't.
    var status: Int?
    var host: String?
    var title: String
    var detail: String
    /// Harbor went through all it had.
    var exhausted = false
    /// Nothing came so far; it still may.
    var silent = false
    /// What the player itself said of a file.
    var said: String?
    /// Its debrid services are down, not the source.
    var down = false

    /// A clip came in place of the film, and there is no other source to try.
    init(placeholder: Bool) {
        title = tr("Harbor couldn't play this source")
        detail = tr("Last source wasn't actually cached on your debrid yet. Pick another from the list.")
    }

    init(status: Int?, host: String?, exhausted: Bool = false) {
        self.status = status; self.host = host; self.exhausted = exhausted
        if exhausted {
            title = tr("Harbor couldn't start any source")
            detail = tr("Every source Harbor tried failed to start. Pick a different one, or try again in a moment.")
        } else if status == 0 {
            title = tr("This source didn't respond")
            detail = tr("The provider's server could not be reached. It may be offline, or you have no connection.")
        } else if let status, status >= 500 {
            title = tr("This source is down")
            detail = tr("The provider's server returned an error. Nothing on Harbor's side can fix this. Pick another source.")
        } else if let status, status >= 400 {
            title = tr("This source rejected the stream")
            detail = tr("The provider refused the request. The link is likely expired, region locked, or out of quota.")
        } else {
            title = tr("Harbor couldn't play this source")
            detail = tr("The source responded but the stream would not open. Try a different one.")
        }
    }
}
