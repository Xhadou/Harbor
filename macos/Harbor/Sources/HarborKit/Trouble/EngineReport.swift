import Foundation

/// What Settings hands over about the torrent engine when a stream misbehaves
/// (p2p-advanced-section.tsx, local-engine-section.tsx).
public enum EngineReport {
    /// The engine and the settings around it as text to paste into a report. A remote server's
    /// address keeps its host only: its path may be a key.
    public static func text(engine: JSON?, settings s: JSON.Object?, agent: String) -> String {
        let remote = s?.string("remoteStreamServerUrl")?.trimmed ?? ""
        let all: JSON.Object = [
            "engine": engine ?? .null,
            "directTorrentStream": .bool(s?["directTorrentStream"]?.bool ?? true),
            "p2pAutoConsent": .bool(s?["p2pAutoConsent"]?.bool ?? false),
            "remoteStreamServerUrl": remote.isEmpty ? .null : .string(LogPrivacy.scrub(remote)),
            "remoteStreamServerStrict": .bool(s?["remoteStreamServerStrict"]?.bool ?? false),
            "userAgent": .string(agent),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: JSON.object(all).data), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The network lets HTTPS out but not UDP: streams still start, only later.
    public static func udpBlocked(_ steps: [(label: String, ok: Bool)]) -> Bool {
        steps.first { $0.label == "udp egress" }?.ok == false && steps.first { $0.label == "https egress" }?.ok == true
    }
}
