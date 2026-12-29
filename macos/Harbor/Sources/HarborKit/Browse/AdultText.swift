import Foundation

/// The Mac's adult filter (addons-store/adult-filter.ts): what a name says, with its usual
/// disguises undone ("p0rn"). The words are that file's.
enum AdultText {
    static func matches(_ fields: String?...) -> Bool { matches(fields) }

    static func matches(_ fields: [String?]) -> Bool {
        let plain = fields.map { plain($0 ?? "") }
        let run = plain.map { $0.filter { $0.isLetter } }.joined(separator: " ")
        if inside.contains(where: run.contains) { return true }
        return plain.contains { $0.split(separator: " ").contains { words.contains(String($0)) } }
    }

    /// Lowercase ASCII letters and digits, everything else a space.
    private static func plain(_ s: String) -> String {
        var out = ""
        for u in s.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars where !(0x300...0x36F).contains(u.value) {
            let c = Character(u)
            let letter = disguise[c] ?? c
            out.append(letter.isASCII && (letter.isLetter || letter.isNumber) ? letter : " ")
        }
        return out
    }

    private static let disguise: [Character: Character] = [
        "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s", "!": "i",
    ]

    /// Anywhere, even run together with other words.
    private static let inside = """
        porn pornhub pornography porno porntv xhamster xnxx xvideos redtube youporn spankbang brazzers naughtyamerica bangbros realitykings evilangel
        digitalplayground fakehub playboy penthouse hustler rule34 rule35 hentai ahegao doujin doujinshi ecchi futanari futa yiff lewd smut fapping milf gilf
        dilf shemale ladyboy tranny femdom dominatrix bondage bdsm fetish fetlife kink kinky raunchy vulgar obscene softcore hardcore uncensored explicit
        chaturbate myfreecams stripchat bongacams livejasmin camsoda flirt4free camgirl camgirls camboy camboys camshow camshows webcamshow webcamshows
        onlyfans fansly manyvids clips4sale iwantclips modelhub incall outcall blowjob handjob footjob cumshot creampie cumming ejaculation ejaculate stripper
        stripping striptease lapdance lustful horny javhd thicc boobs boobies titties nipples asshole buttplug dildo vibrator deepthroat gangbang threesome
        foursome orgy orgies rimjob scat watersports incest stepmom stepsis stepbro barelylegal teenporn milfporn amateurporn
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Only as a word of its own.
    private static let words = Set("""
        xxx nsfw sex sexy sexual erotic erotica nude nudes nudity naked topless ass anal anus tit tits boob cum cums jizz fuck fucker fucking fucked pussy
        pussies vagina vulva clit clitoris dick cock cocks penis balls fap wank jerk jerkoff stroke edging milf horny kinky lewd smut jav escort escorts slut
        sluts whore whores bitch bitches
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
