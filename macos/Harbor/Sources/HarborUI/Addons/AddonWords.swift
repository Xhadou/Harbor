import HarborKit

enum AddonWords {
    /// The first sentence of what it says of itself, or what it gives (addons-utils.ts).
    static func about(_ a: JSON.Object) -> String {
        if let d = a["manifest"]?.object?["description"]?.text, !d.isEmpty {
            return String((d.split(whereSeparator: { $0 == "." || $0.isNewline }).first ?? "").prefix(90)).trimmingCharacters(in: .whitespaces)
        }
        return AddonManager.resources(a).joined(separator: " · ")
    }

    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    static func kind(_ k: AddonKind) -> String {
        switch k {
        case .metadata: tr("Catalogs & metadata")
        case .streams: tr("Streams")
        case .subtitles: tr("Subtitles")
        case .anime: tr("Anime")
        case .sports: tr("Sports")
        case .liveTv: tr("Live TV")
        case .tools: tr("Tools")
        case .adult: tr("Adult")
        }
    }
}
