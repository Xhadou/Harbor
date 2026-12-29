package app.harbor.core.browse

import java.text.Normalizer

/** The Mac's adult filter: what a name says, with its usual disguises undone ("p0rn"). */
object AdultText {
    fun matches(vararg fields: String?): Boolean = matches(fields.toList())

    fun matches(fields: List<String?>): Boolean {
        val plain = fields.map { plain(it.orEmpty()) }
        val run = plain.joinToString(" ") { p -> p.filter { it.isLetter() } }
        if (inside.any { it in run }) return true
        return plain.any { p -> p.split(' ').any { it in words } }
    }

    /** Lowercase ASCII letters and digits, everything else a space. */
    private fun plain(s: String): String {
        val out = StringBuilder()
        val apart = Normalizer.normalize(s, Normalizer.Form.NFKD).lowercase()
        var i = 0
        while (i < apart.length) {
            val u = apart.codePointAt(i)
            i += Character.charCount(u)
            if (u in 0x300..0x36F) continue
            val c = if (u < 128) disguise[u.toChar()] ?: u.toChar() else ' '
            out.append(if (c in 'a'..'z' || c in '0'..'9') c else ' ')
        }
        return out.toString()
    }

    private val disguise = mapOf('0' to 'o', '1' to 'i', '3' to 'e', '4' to 'a', '5' to 's', '7' to 't', '8' to 'b', '@' to 'a', '$' to 's', '!' to 'i')

    /** Anywhere, even run together with other words. */
    private val inside = """
        porn pornhub pornography porno porntv xhamster xnxx xvideos redtube youporn spankbang brazzers naughtyamerica bangbros realitykings evilangel
        digitalplayground fakehub playboy penthouse hustler rule34 rule35 hentai ahegao doujin doujinshi ecchi futanari futa yiff lewd smut fapping milf gilf
        dilf shemale ladyboy tranny femdom dominatrix bondage bdsm fetish fetlife kink kinky raunchy vulgar obscene softcore hardcore uncensored explicit
        chaturbate myfreecams stripchat bongacams livejasmin camsoda flirt4free camgirl camgirls camboy camboys camshow camshows webcamshow webcamshows
        onlyfans fansly manyvids clips4sale iwantclips modelhub incall outcall blowjob handjob footjob cumshot creampie cumming ejaculation ejaculate stripper
        stripping striptease lapdance lustful horny javhd thicc boobs boobies titties nipples asshole buttplug dildo vibrator deepthroat gangbang threesome
        foursome orgy orgies rimjob scat watersports incest stepmom stepsis stepbro barelylegal teenporn milfporn amateurporn
        """.split(Regex("\\s+")).filter { it.isNotEmpty() }

    /** Only as a word of its own. */
    private val words = """
        xxx nsfw sex sexy sexual erotic erotica nude nudes nudity naked topless ass anal anus tit tits boob cum cums jizz fuck fucker fucking fucked pussy
        pussies vagina vulva clit clitoris dick cock cocks penis balls fap wank jerk jerkoff stroke edging milf horny kinky lewd smut jav escort escorts slut
        sluts whore whores bitch bitches
        """.split(Regex("\\s+")).filter { it.isNotEmpty() }.toSet()
}
