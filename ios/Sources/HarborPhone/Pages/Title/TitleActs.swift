import HarborKit
import SwiftUI

/// What a title's main button says, and whether it only opens the sources: what isn't out yet starts nothing by itself.
struct MainAct: Equatable {
    var words: String
    var symbol: String
    var asks: Bool

    init(words: String, symbol: String, asks: Bool) { self.words = words; self.symbol = symbol; self.asks = asks }

    /// `episode`: the show's that is played next. `soon`: how long until it is out, in words.
    @MainActor init(film: Bool, episode: Video?, begun: Bool, upcoming: Bool = false, soon: String? = nil) {
        if upcoming { self.init(words: TitleLine.joined([tr("Upcoming"), soon]), symbol: "calendar", asks: true); return }
        self.init(words: Self.play(film ? nil : episode, begun: begun), symbol: "play.fill", asks: false)
    }

    /// "Resume S2 E4": the words are the Mac's, the episode is written as everywhere on the phone.
    @MainActor static func play(_ episode: Video?, begun: Bool) -> String {
        let words = TitleModel.playLabel(episode, begun: begun)
        guard let e = episode else { return words }
        return words.replacing("S\(e.season):E\(e.episode)", with: EpisodeWords.number(e))
    }
}

/// The line of facts under a title's name.
enum TitleLine {
    static func joined(_ parts: [String?]) -> String { parts.compactMap { $0?.nilIfBlank }.joined(separator: " · ") }

    /// `year` is the one it began in.
    static func words(kind: String, genres: [String], year: String?, length: String?, rated: String?, seen: String?) -> String {
        joined([kind, genres.prefix(2).joined(separator: ", "), year.map { String($0.prefix(4)) }, length, rated, seen])
    }
}

/// The line under an episode's name: what matters most of it now.
@MainActor enum EpisodeWords {
    static func number(_ v: Video) -> String { tr("S{s} E{e}", ["s": v.season, "e": v.episode]) }

    static func line(seen: Bool, left: String?, ahead: String?, minutes: String?, date: String?) -> String {
        if seen { return TitleLine.joined([tr("Watched"), minutes]) }
        return left ?? ahead ?? TitleLine.joined([minutes, date])
    }
}
