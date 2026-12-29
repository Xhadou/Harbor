import HarborKit
import HarborPlayer

/// How a track is written out.
enum TrackWords {
    static func language(_ t: Track) -> String { langKey(t.lang) == "und" ? (t.title ?? tr("Track {n}", ["n": t.number])) : spokenLanguage(t.lang) }

    static func audio(_ t: Track) -> (title: String, detail: String) {
        let lang = language(t)
        let title = t.title.flatMap { $0.isEmpty ? nil : $0 } ?? lang
        var parts = title == lang ? [] : [lang]
        if let c = t.codec { parts.append(c.uppercased()) }
        if let n = t.channels { parts.append(TrackLabels.channelLabel(layout: nil, count: Double(n))) }
        if t.isDefault { parts.append(tr("Default")) }
        return (title, parts.filter { !$0.isEmpty }.joined(separator: " · "))
    }
}
