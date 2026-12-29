package app.harbor.core.streams

/**
 * What the `parse-torrent-title` 3.0.1 package reads, whose handlers the stream parser relies on. Every handler
 * still runs, and still cuts the title where it matched, but only the fields the parser reads are kept.
 */
internal class PTTResult {
    var title = ""
    var year: Int? = null
    var resolution: String? = null
    var codec: String? = null
    var channels: Channels? = null
    var bitdepth: Int? = null
    var group: String? = null
    var season: Int? = null
    var episode: Int? = null
    var extended = false
    var theatrical = false
    var uncut = false
    var openmatte = false
    var hardcoded = false
    var proper = false
    var repack = false
    var remastered = false
    var unrated = false
    var criterion = false
    var audioFound = false

    sealed interface Channels {
        class Text(val text: String) : Channels
        class Number(val number: Double) : Channels
    }
}

internal object PTT {
    private enum class Field {
        none, year, resolution, extended, theatrical, uncut, openmatte, hardcoded, proper, repack,
        remastered, unrated, criterion, codec, audio, channels, bitdepth, group, season, episode,
    }

    private enum class Kind { string, lowercase, boolean, integer }

    private sealed interface Step {
        class Match(val field: Field, val rx: Rx, val kind: Kind, val value: String?, val number: Double?, val skipIfFound: Boolean) : Step
        data object CodecFix : Step
        data object ChannelsFix : Step
    }

    private fun h(
        field: Field, pattern: String, flags: String = "", kind: Kind = Kind.string, value: String? = null, number: Double? = null, skip: Boolean = false,
    ): Step = Step.Match(field, Rx(pattern, flags), kind, value, number, skip)

    private val steps: List<Step> = listOf(
        // Year
        h(Field.year, """[^a-zA-Z0-9](?!^)[([]?((?:19[0-9]|20[012])[0-9])[)\]]?""", "", Kind.integer),
        // Resolution
        h(Field.resolution, """([0-9]{3,4}[pi])""", "i", Kind.lowercase),
        h(Field.resolution, """\b(4k)""", "i", Kind.lowercase),
        h(Field.resolution, """FHD|\b1080\b""", "i", value = "1080p"),
        h(Field.resolution, """UHD""", "i", value = "4k"),
        h(Field.extended, """EXTENDED(?:[\s.]CUT)?""", "i", Kind.boolean),
        h(Field.theatrical, """Theatrical(?:[. ]Cut)?""", "", Kind.boolean),
        h(Field.uncut, """.+\bUNCUT\b""", "i", Kind.boolean),
        h(Field.openmatte, """OPEN[. ]MATTE""", "i", Kind.boolean),
        h(Field.none, """\bDS4K\b""", "i"),
        h(Field.none, """\bhybrid(\b|\d)""", "i"),
        h(Field.none, """CONVERT"""),
        h(Field.hardcoded, """HC|HARDCODED""", "", Kind.boolean),
        h(Field.none, """REMUX""", "i"),
        h(Field.proper, """\b(?:REAL.)?PROPER\b""", "i", Kind.boolean),
        h(Field.repack, """REPACK|RERIP""", "i", Kind.boolean),
        h(Field.none, """\b[iI]NTERNAL\b"""),
        h(Field.none, """\bRetail\b""", "i"),
        h(Field.remastered, """\bRemaster(?:ed)?\b""", "i", Kind.boolean),
        h(Field.unrated, """\bunrated|uncensored\b""", "i", Kind.boolean),
        h(Field.none, """(?<=\b[12]\d{3}\b).*(\b|\.)\b(Extras?|Bonus|Extended[ ._-]Clip|Special Feature[s]?)\b""", "i"),
        h(Field.criterion, """\bCriterion\b""", "", Kind.boolean),
        h(Field.none, """(?:\b|[Dd](?:vd|VD))(R[0-9])"""),
        h(Field.none, """\b(MKV|AVI|MP4)\b""", "i"),
        // Source
        h(Field.none, """\b(?:HD-?)?CAM\b"""),
        h(Field.none, """\b(?:HD-?)?T(?:ELE)?S(?:YNC)?\b""", "i"),
        h(Field.none, """\bHD-?Rip\b""", "i"),
        h(Field.none, """\bBRRip\b""", "i"),
        h(Field.none, """\bBDRip|BluRayRip\b""", "i"),
        h(Field.none, """\bDVDRip\b""", "i"),
        h(Field.none, """\bDVD(?:R[0-9])?\b""", "i"),
        h(Field.none, """\bDVDscr\b""", "i"),
        h(Field.none, """\b(?:HD-?)?TVRip\b""", "i"),
        h(Field.none, """\bTC\b"""),
        h(Field.none, """\bPPVRip\b""", "i"),
        h(Field.none, """\bR5\b""", "i"),
        h(Field.none, """\bVHSSCR\b""", "i"),
        h(Field.none, """((?:\bBlu-?Ray)|((?:\b|\d)BR))\b""", "i"),
        h(Field.none, """\bWEB(?:-?DL)?\b(?!-?RIP)""", "i"),
        h(Field.none, """\bWEB-?Rip\b""", "i"),
        h(Field.none, """\b(?:DL|WEB|BD|BR)MUX\b""", "i"),
        h(Field.none, """\b(DivX|XviD)\b"""),
        h(Field.none, """HDTV""", "i"),
        h(Field.none, """\bIMAX[. -]Enhanced\b""", "i"),
        h(Field.none, """\bIMAX\b""", "i"),
        h(Field.none, """\bHDDVD\b""", "i"),
        h(Field.none, """\bNTSC\b""", "i"),
        h(Field.none, """\bPAL\b""", "i"),
        // Service
        h(Field.none, """\bAMZN|Amazon\b""", "i"),
        h(Field.none, """\bAUBC\b""", "i"),
        h(Field.none, """\bATVP\b""", "i"),
        h(Field.none, """\bBNGE\b""", "i"),
        h(Field.none, """\bDLWP\b""", "i"),
        h(Field.none, """\bDSCP\b""", "i"),
        h(Field.none, """\bDSNP\b""", "i"),
        h(Field.none, """\bFDNG\b""", "i"),
        h(Field.none, """\bHULU\b""", "i"),
        h(Field.none, """\bH?MAX\b"""),
        h(Field.none, """\b(?<!DTS-HD[\s\-\.])MA\b""", "i"),
        h(Field.none, """\b(NFLX|NF|Netflix)\b""", "i"),
        h(Field.none, """\biT(?:unes)\b"""),
        h(Field.none, """\bPCOK\b""", "i"),
        h(Field.none, """\bROKU\b""", "i"),
        h(Field.none, """\bSKST\b""", "i"),
        h(Field.none, """\bSTAN\b""", "i"),
        // Codec
        h(Field.codec, """h[-. ]?265|hevc""", "i", value = "h265"),
        h(Field.codec, """h[-. ]?264|avc""", "i", value = "h264"),
        h(Field.codec, """dvix|mpeg2|divx|xvid|x[-. ]?26[45]""", "i", Kind.lowercase),
        Step.CodecFix,
        // Color
        h(Field.none, """\bHDR(?:10)?\b""", "i"),
        h(Field.none, """\bSDR\b""", "i"),
        h(Field.none, """\b(?:DV|DoVi|Dolby\sVision)\b""", "i"),
        // Audio
        h(Field.audio, """\bATMOS\b|DA\d""", "i", value = "atmos"),
        h(Field.audio, """MD|MP3|mp3|FLAC|TrueHD""", "", Kind.lowercase),
        h(Field.audio, """\bDD-EX(\b|\d)""", "i", value = "dd-ex"),
        h(Field.audio, """\bDD(?:\+|P)|EAC-?3""", "i", value = "ddp"),
        h(Field.audio, """\b(DD(?!-EX)(?:\b|\d)|AC-?3)""", "i", value = "dd"),
        h(Field.audio, """AAC(?:[. ]?2[. ]0)?""", "", value = "aac"),
        h(Field.audio, """DTS-ES""", "", Kind.lowercase),
        h(Field.audio, """DTS-HD[\s-.]?(MA|Master Audio)""", "", value = "dts-hd-ma"),
        h(Field.audio, """DTS(?:[- ]?HD)""", "", value = "dts-hd", skip = true),
        h(Field.audio, """DTS""", "", value = "dts", skip = true),
        // Channels
        h(Field.channels, """\d+[.\s](?:1|0)\b""", "i"),
        h(Field.channels, """2(?:ch)""", "", number = 2.0),
        h(Field.channels, """6(?:ch)""", "", number = 5.1),
        h(Field.channels, """8(?:ch)""", "", number = 7.1),
        Step.ChannelsFix,
        // Bit depth, sample rate
        h(Field.bitdepth, """\b(8|10|12|16|24)[-\s.]?bits?\b""", "i", Kind.integer),
        h(Field.none, """\b((?:\d+)(?:\.\d+)?)[-\s.]?kHz?\b""", "i"),
        // Group, encoder
        h(Field.group, """-[ ([]*(?:\w+[ \][)]+)?(\w+(?:\.\w+)?(?<!\.mkv|\.mp4))[)\]]?(?:\.(?:mkv|mp4))?$""", "i"),
        h(Field.none, """-[ ([]*(?:(\w+)[ \][)]+)\w+(?:\.\w+)?(?<!\.mkv|\.mp4)[)\]]?(?:\.(?:mkv|mp4))?$""", "i"),
        // Season
        h(Field.season, """([0-9]{1,2})xall""", "i", Kind.integer),
        h(Field.season, """S([0-9]{1,2}) ?E[0-9]{1,2}""", "i", Kind.integer),
        h(Field.season, """([0-9]{1,2})x[0-9]{1,2}""", "", Kind.integer),
        h(Field.season, """(?:Saison|Season)[. _-]?([0-9]{1,2})""", "i", Kind.integer),
        h(Field.season, """\bS([0-9]{1,2})(?![0-9])""", "i", Kind.integer),
        // Episode
        h(Field.episode, """S[0-9]{1,2} ?E([0-9]{1,5})""", "i", Kind.integer),
        h(Field.episode, """[0-9]{1,2}x([0-9]{1,5})""", "", Kind.integer),
        h(Field.episode, """[ée]p(?:isode)?[. _-]?([0-9]{1,5})""", "i", Kind.integer),
        // Language
        h(Field.none, """\bMULTi(?:Lang|-audio|-VF2)?\b""", "i"),
        h(Field.none, """Dual(?:[- ]Audio)?|[ .]DL[ .]""", "i"),
        h(Field.none, """\bRUS\b""", "i"),
        h(Field.none, """\bUKR\b""", "i"),
        h(Field.none, """\bJPN\b""", "i"),
        h(Field.none, """\bENG(?:LISH)?\b""", "i"),
        h(Field.none, """\bNL\b"""),
        h(Field.none, """\bNORDiC\b"""),
        h(Field.none, """\bViETNAM\b"""),
        h(Field.none, """\bFLEMISH\b"""),
        h(Field.none, """\bGERMAN\b""", "i"),
        h(Field.none, """\bDUBBED\b"""),
        h(Field.none, """\bNORDIC\b"""),
        h(Field.none, """\bRoSubbed\b""", "i"),
        h(Field.none, """\b(ITA(?:LIAN)?|iTA(?:LiAN)?)\b"""),
        h(Field.none, """\bFR(?:ENCH)?\b"""),
        h(Field.none, """\bTruefrench|VF(?:[FI])\b""", "i"),
        h(Field.none, """\bVOST(?:(?:F(?:R)?)|A)?|SUBFRENCH\b""", "i"),
    )

    /** `parse(title)` of the package. */
    fun parse(hay: Hay): PTTResult {
        val r = PTTResult()
        var endOfTitle = hay.length
        for (step in steps) {
            when (step) {
                is Step.Match -> {
                    if (step.skipIfFound && step.field == Field.audio && r.audioFound) continue
                    val m = step.rx.firstMatch(hay) ?: continue
                    if (m.end == m.start) continue
                    store(step, m, r)
                    if (m.start in 1 until endOfTitle) endOfTitle = m.start
                }
                Step.CodecFix -> r.codec = r.codec?.let { c ->
                    val i = c.indexOfFirst { it == ' ' || it == '.' || it == '-' }
                    if (i < 0) c else c.removeRange(i, i + 1)
                }
                Step.ChannelsFix -> (r.channels as? PTTResult.Channels.Text)?.let {
                    r.channels = PTTResult.Channels.Number(JS.parseFloat(it.text.replaceFirst(' ', '.')) ?: Double.NaN)
                }
            }
        }
        r.title = cleanTitle(hay.text.substring(0, endOfTitle))
        return r
    }

    private fun store(step: Step.Match, m: RxMatch, r: PTTResult) {
        if (step.field == Field.none) return
        // The first group when it matched something, else the whole match.
        val text = (if (m.groups > 1) m[1] else null)?.takeIf { it.isNotEmpty() } ?: m[0]!!
        fun number(): Int = (JS.parseInt(text) ?: 0.0).toInt()
        fun word(): String = step.value ?: if (step.kind == Kind.lowercase) JS.lowercased(text) else text
        when (step.field) {
            Field.none -> Unit
            Field.year -> r.year = r.year ?: number()
            Field.resolution -> r.resolution = r.resolution ?: word()
            Field.extended -> r.extended = true
            Field.theatrical -> r.theatrical = true
            Field.uncut -> r.uncut = true
            Field.openmatte -> r.openmatte = true
            Field.hardcoded -> r.hardcoded = true
            Field.proper -> r.proper = true
            Field.repack -> r.repack = true
            Field.remastered -> r.remastered = true
            Field.unrated -> r.unrated = true
            Field.criterion -> r.criterion = true
            Field.codec -> r.codec = r.codec ?: word()
            Field.audio -> r.audioFound = true
            Field.channels -> r.channels = r.channels ?: step.number?.let { PTTResult.Channels.Number(it) } ?: PTTResult.Channels.Text(text)
            Field.bitdepth -> r.bitdepth = r.bitdepth ?: number()
            Field.group -> r.group = r.group ?: text
            Field.season -> r.season = r.season ?: number()
            Field.episode -> r.episode = r.episode ?: number()
        }
    }

    /** The package's `cleanTitle`. */
    private fun cleanTitle(raw: String): String {
        var t = raw.trim('.')
        if (' ' !in t) t = t.replace('.', ' ')
        t = t.replace('_', ' ')
        if (t.endsWith("(")) t = t.dropLast(1) else if (t.endsWith("- ")) t = t.dropLast(2)
        return JS.trim(t)
    }
}
