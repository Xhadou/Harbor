import Foundation

/// Which of the episodes Apple finds are really about the film (podcast-criticism/match.ts): a podcast
/// about films, the title said as a title, and not a sequel's.
enum PodcastRank {
    private static let curated = [
        "weird studies", "filmspotting", "the big picture", "the rewatchables", "blank check", "you must remember this", "the film comment podcast",
        "the next picture show", "the projection booth", "pure cinema podcast", "unspooled", "the cine-files", "mubi podcast", "little gold men",
        "indiewire's filmmaker toolkit", "the director's cut", "film at lincoln center podcast", "the business", "someone else's movie", "the curzon film podcast",
        "script apart", "team deakins", "the important cinema club", "faculty of horror", "the evolution of horror", "the treatment", "slate's spoiler specials",
        "now playing", "kermode", "the empire film podcast", "truth & movies", "maltin on movies", "the plot thickens", "the kingcast", "wrong reel",
        "show me the meaning", "deep cut", "cut and splice", "verbal diorama", "criterioncast", "first impressions: thinking aloud about film", "eros + massacre",
        "the last thing i saw", "the film stage show", "filmwax radio", "the a24 podcast", "the bechdel cast", "switchblade sisters", "how did this get made",
        "the flop house", "we hate movies", "this had oscar buzz", "soundtracking", "the q&a with jeff goldsmith", "the movies that made me", "the film programme",
        "ecran large", "middle class film class", "all the right movies", "her head in films", "dear movies, i love you", "the cinematography podcast",
        "the filmmakers podcast",
    ].map(normal)
    private static let genres: Set<String> = ["tv & film", "film reviews", "film history", "film interviews", "tv reviews", "after shows"]
    private static let stems = [
        "film", "cinem", "cine", "cinephil", "cinefil", "movie", "kino", "pelicul", "screen", "celluloid", "reel", "picture", "projector", "criterion", "letterbox",
        "widescreen", "matinee", "flick", "кино", "фильм", "синема", "سينما", "فيلم", "أفلام",
    ].map(normal)
    private static let sequels: Set<String> = [
        "chapter", "part", "pt", "ii", "iii", "iv", "2", "3", "4", "two", "three", "four", "returns", "reloaded", "revolutions", "resurrections", "begins", "again",
        "redux", "episode", "volume", "vol", "forever", "rises", "awakens", "legacy", "origins", "capitulo", "capitolo", "parte", "partie", "teil", "deel", "segunda",
        "segundo", "deux", "trois", "zwei", "drei", "due", "tre", "dos", "tres",
    ]
    private static let common: Set<String> = [
        "her", "him", "it", "us", "we", "me", "you", "up", "down", "out", "in", "on", "no", "yes", "go", "if", "she", "he", "they", "them", "the", "and", "or", "but",
        "so", "home", "heat", "love", "life", "room", "big", "gone", "away", "drive", "alien", "time", "man", "men", "women", "woman", "boy", "girl", "king", "queen",
        "son", "father", "mother", "brother", "sister", "friends", "one", "two", "dog", "cat", "car", "gun", "war", "sun", "moon", "star", "stars", "water", "fire",
        "earth", "air", "light", "dark", "night", "day", "end", "start", "after", "before", "now", "then", "here", "there", "this", "that", "what", "who", "when", "why",
        "how", "all", "some", "none", "new", "old",
    ]

    private static func flat(_ s: String) -> [Unicode.Scalar] {
        Array(String(String.UnicodeScalarView(s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !$0.properties.isDiacritic })).lowercased().unicodeScalars)
    }

    private static func isWord(_ u: Unicode.Scalar) -> Bool {
        switch u.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    private struct Token { var word: String; var start: Int; var end: Int }

    private static func tokens(_ t: [Unicode.Scalar]) -> [Token] {
        var out: [Token] = [], i = 0
        while i < t.count {
            guard isWord(t[i]) else { i += 1; continue }
            let start = i
            while i < t.count, isWord(t[i]) { i += 1 }
            out.append(Token(word: String(String.UnicodeScalarView(t[start..<i])), start: start, end: i))
        }
        return out
    }

    private static func words(_ s: String) -> [String] { tokens(flat(s)).map(\.word) }
    static func normal(_ s: String) -> String { words(s).joined(separator: " ") }

    /// So short or ordinary that finding its words proves nothing.
    static func isRisky(_ title: String) -> Bool {
        let w = words(title)
        return w.joined().utf16.count <= 4 || (w.count <= 2 && w.allSatisfy(common.contains))
    }

    private struct Site { var before: Unicode.Scalar?; var after: Unicode.Scalar?; var colon: Bool; var next: [String]; var quoted: Bool }

    private static func sites(_ track: String, _ title: String) -> [Site] {
        let needle = words(title), text = flat(track), all = tokens(text)
        guard !needle.isEmpty, all.count >= needle.count else { return [] }
        var out: [Site] = [], i = 0
        while i + needle.count <= all.count {
            guard zip(needle, all[i...]).allSatisfy({ $0 == $1.word }) else { i += 1; continue }
            let start = all[i].start, end = all[i + needle.count - 1].end
            let before = start > 0 ? text[start - 1] : nil, after = end < text.count ? text[end] : nil
            out.append(Site(before: before, after: after, colon: text[end...].first { !$0.properties.isWhitespace } == ":", next: all[(i + needle.count)...].prefix(3).map(\.word),
                            quoted: before.map { "\"'‘“«".unicodeScalars.contains($0) } ?? false && after.map { "\"'’”»".unicodeScalars.contains($0) } ?? false))
            i += needle.count
        }
        return out
    }

    private static func isMark(_ u: Unicode.Scalar?, or others: String) -> Bool {
        guard let u else { return true }
        switch u.properties.generalCategory {
        case .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .dashPunctuation: return true
        default: return others.unicodeScalars.contains(u)
        }
    }

    private static func isAbout(_ s: Site, risky: Bool, year: String?, surnames: Set<String>, known: Bool) -> Bool {
        let next = s.next.first
        if s.after == nil || s.after == " ", let next {
            if sequels.contains(next) { return false }
            if next.wholeMatch(of: /(19|20)\d\d/) != nil, next != year { return false }
        }
        if s.colon { return !risky && !(next.map(sequels.contains) ?? false) && known }
        if !risky || s.quoted || (year != nil && next == year) { return true }
        let opens = isMark(s.before, or: "\"'|:,.#/")
        return opens && (isMark(s.after, or: "\"'|,.!?;/&+") || s.next.contains(where: surnames.contains))
    }

    static func kept(_ raw: [JSON.Object], titles: [String], year: Int?, directors: [String]) -> [PodcastTalk] {
        let needles = titles.map(\.trimmed).filter { !$0.isEmpty }, surnames = Set(directors.flatMap(words).filter { $0.utf16.count >= 4 }), year = year.map(String.init)
        var found: [(score: Int, date: String, show: String, audio: String, talk: PodcastTalk)] = []
        for e in raw {
            guard let audio = e.content("episodeUrl")?.trimmed.nilIfBlank, let track = e.content("trackName"), let show = e.content("collectionName"),
                  (e.content("episodeContentType") ?? "audio") == "audio", let ms = e["trackTimeMillis"]?.looseInt, ms >= 600_000 else { continue }
            let name = normal(show)
            let listed = curated.contains { name == $0 || name.startsWith($0 + " ") }
            let byGenre = (e.array("genres") ?? []).contains { genres.contains(($0["name"].content ?? "").lowercased()) }
            let byName = words(show).contains { w in stems.contains { w.startsWith($0) } }
            guard listed || byGenre || byName else { continue }
            let said = Set(words(track)), blob = said.union(words("\(e.content("description") ?? "") \(e.content("shortDescription") ?? "")"))
            let inTrack = !surnames.isDisjoint(with: said), anywhere = inTrack || !surnames.isDisjoint(with: blob), dated = year.map(blob.contains) ?? false
            var accepted = false, quoted = false
            search: for n in needles {
                let risky = isRisky(n)
                for s in sites(track, n) {
                    if s.quoted { quoted = true }
                    if isAbout(s, risky: risky, year: year, surnames: surnames, known: anywhere || dated) { accepted = true; break search }
                }
            }
            guard accepted else { continue }
            let score = (listed ? 8 : 0) + (byGenre ? 2 : 0) + (byName ? 2 : 0) + (inTrack ? 3 : anywhere ? 1 : 0) + (dated ? 1 : 0) + (quoted ? 2 : 0) + (ms >= 1_200_000 ? 1 : 0)
            let date = e.content("releaseDate") ?? ""
            found.append((score, date, name, audio, PodcastTalk(
                id: "podcast:\(e.content("trackId") ?? e.content("episodeGuid") ?? audio)", title: track, show: show, page: e.content("trackViewUrl"),
                artwork: e.content("artworkUrl160") ?? e.content("artworkUrl600") ?? e.content("artworkUrl60"), minutes: Int((Double(ms) / 60_000).rounded()),
                year: Int(date.prefix(4)).flatMap { $0 > 1900 ? $0 : nil })))
        }
        var seen = Set<String>(), per: [String: Int] = [:], out: [PodcastTalk] = []
        for f in found.stableSorted(by: { $0.score != $1.score ? $0.score > $1.score : $0.date > $1.date }) {
            let key = "\(f.show)|\(normal(f.talk.title))"
            guard !seen.contains(key), !seen.contains(f.audio) else { continue }
            seen.formUnion([key, f.audio])
            guard per[f.show, default: 0] < 2 else { continue }
            per[f.show, default: 0] += 1
            out.append(f.talk)
            if out.count == 6 { break }
        }
        return out
    }
}
