import HarborKit
import HarborPlayer

/// One line of the list: a track of the film, or a subtitle found online that isn't fetched yet.
struct SubtitleLine: Identifiable {
    var id: String
    var title: String
    var lang: String
    var detail: String
    var tags: [String]
    var percent: Int?
    var external: Bool
    var hearingImpaired: Bool
    var forced: Bool
    var track: Track?
    var found: OnlineSubtitle?
    /// It is surely made for this very release.
    var sure = false
    /// An add-on would translate it on request; `lang` is then its offer.
    var offer = false
}

extension SubtitleLine {
    static func offerName(_ l: String) -> String { l.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") }

    /// A subtitle that surely fits, where the one showing surely doesn't fit as well.
    static func better(_ all: [SubtitleLine]) -> SubtitleLine? {
        guard let now = all.first(where: { $0.track?.selected == true }), now.external, let p = now.percent else { return nil }
        return all.first { $0.sure && $0.lang == now.lang && $0.id != now.id && ($0.percent ?? 0) >= p + 15 && !$0.forced && $0.hearingImpaired == now.hearingImpaired }
    }

    /// The film's own first, then what was found online.
    @MainActor static func all(_ tracks: [Track], _ finder: SubtitleFinder) -> [SubtitleLine] {
        let byFile = Dictionary(tracks.compactMap { t in t.externalFilename.map { ($0, t) } }, uniquingKeysWith: { a, _ in a })
        var used = Set<Int>()
        let online = finder.found.map { r -> SubtitleLine in
            let s = r.subtitle, offer = SubLang.isOffer(s.lang), hi = s.hearingImpaired == true, forced = s.forced == true || s.foreignOnly == true
            let track = finder.files[s.url].flatMap { byFile[$0] }
            if let track { used.insert(track.number) }
            let name = spokenLanguage(SubLang.offered(s.lang) ?? s.lang)
            return SubtitleLine(id: "f" + s.url, title: s.releaseName ?? name, lang: offer ? s.lang : langKey(s.lang),
                                detail: [s.releaseName == nil ? nil : name, s.from, s.format?.uppercased()].compactMap { $0 }.joined(separator: " · "),
                                tags: tags(hi: hi, forced: forced) + (s.machineTranslated == true ? ["MT"] : []), percent: r.percent, external: true,
                                hearingImpaired: hi, forced: forced, track: track, found: s, sure: r.sure, offer: offer)
        }
        let own = tracks.filter { !used.contains($0.number) }.map { t -> SubtitleLine in
            let lang = langKey(t.lang)
            let title = t.title.flatMap { $0.isEmpty ? nil : $0 } ?? TrackWords.language(t)
            return SubtitleLine(id: "t\(t.number)", title: title, lang: lang,
                                detail: [title == spokenLanguage(lang) ? nil : spokenLanguage(lang), t.external ? tr("External") : tr("Embedded"), t.codec.map(codec)].compactMap { $0 }.joined(separator: " · "),
                                tags: tags(hi: t.hearingImpaired, forced: t.forced) + (t.isDefault ? [tr("Default")] : []), percent: SyncSession.isMade(t) ? 100 : nil,
                                external: t.external, hearingImpaired: t.hearingImpaired, forced: t.forced, track: t, found: nil)
        }
        return own + online
    }

    private static func tags(hi: Bool, forced: Bool) -> [String] { (forced ? [tr("Forced")] : []) + (hi ? ["HI"] : []) }

    private static func codec(_ c: String) -> String {
        ["subrip": "SRT", "hdmv_pgs_subtitle": "PGS", "dvd_subtitle": "VobSub", "mov_text": "TX3G", "webvtt": "WebVTT"][c] ?? c.uppercased()
    }
}
