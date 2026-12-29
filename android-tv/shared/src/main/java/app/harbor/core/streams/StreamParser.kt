package app.harbor.core.streams

/**
 * Reads what a source is from the text an addon wrote for it: the quality, the codecs, the size, whether a
 * debrid service holds it, and which episode it is.
 */
object StreamParser {
    fun parse(stream: AddonStream): ParsedStream {
        val filenameLine = StreamFilename.line(stream)
        val text = Hay(listOf(filenameLine, stream.title, stream.description, stream.name).filter { !it.isNullOrEmpty() }.joinToString(" "))
        val lineHay = Hay(filenameLine)
        val nameHay = if (filenameLine.isEmpty()) text else lineHay
        val ptt = PTT.parse(nameHay)

        // The package can return "[" as the title of a bracket-prefixed Arabic release.
        val nativeScriptTitle = if (lineHay.ascii) null else arabicRun.firstMatch(lineHay)?.get(0)?.let(JS::trim)?.takeIf { it.isNotEmpty() }
        val resolution = mapResolution(ptt.resolution)
        val source = detectSource(text)
        val size = parseSize(text, stream.behaviorHints?.videoSize)
        val span = EpisodeSpan.parse(nameHay)
        val episode = span?.episode ?: ptt.episode

        return ParsedStream(
            stream = stream,
            parsedTitle = if (nativeScriptTitle != null && ptt.title.length < 3) nativeScriptTitle else ptt.title,
            episodeTitle = episodeTitle(filenameLine, ptt.season, ptt.episode),
            resolution = resolution,
            hdrFormat = detectHdr(text),
            codec = mapCodec(ptt.codec ?: ""),
            source = source,
            audio = parseAudio(text, ptt),
            audioLanguages = StreamLanguages.parse(text),
            size = size,
            seeders = parseSeeders(text),
            cached = StreamCacheFlags.parse(text, stream.behaviorHints?.bingeGroup, stream.addonName, stream.url),
            container = parseContainer(stream.behaviorHints?.filename, lineHay, text),
            releaseGroup = ptt.group,
            releaseGroupNormalized = ptt.group?.takeIf { it.isNotEmpty() }?.let(::normalizedGroup),
            remux = remuxRx.test(text),
            edition = parseEdition(text, ptt),
            year = ptt.year,
            yearRange = parseYearRange(text),
            season = span?.season ?: ptt.season,
            episode = episode,
            episodeEnd = span?.episodeEnd ?: episode,
            seasonPack = parseSeasonPack(text, ptt, nameHay),
            discIndex = discRx.firstMatch(text)?.get(1)?.toDouble(),
            repackIteration = parseRepackIteration(text, ptt),
            proper = ptt.proper,
            hardcoded = hardcodedRx.test(text) || ptt.hardcoded,
            animeHash = animeHashRx.firstMatch(text)?.get(1)?.let(JS::uppercased),
            scamScore = scamScore(source, resolution, size),
        )
    }

    internal fun normalizedGroup(group: String): String = JS.uppercased(group).filter { it in 'A'..'Z' || it in '0'..'9' }

    private val arabicRun = Rx("""[\p{Script=Arabic}][\p{Script=Arabic}\p{M}\s\u200c\u200d'-]*""", "u")
    private val remuxRx = Rx("""\bRemux\b""", "i")
    private val hardcodedRx = Rx("""\b(HC|HARDCODED|HARDSUB)\b""", "i")
    private val discRx = Rx("""\bDISC\s*(\d+)\b""", "i")
    private val repackRx = Rx("""\bREPACK(\d+)?\b""", "i")
    private val animeHashRx = Rx("""\[([0-9A-F]{8})\]""", "i")

    // Resolution, codec, HDR, source

    internal fun mapResolution(r: String?): Resolution {
        val lower = JS.lowercased(r ?: "")
        return when {
            "2160" in lower || lower == "4k" || lower == "uhd" -> Resolution.k4
            "1080" in lower -> Resolution.p1080
            "720" in lower -> Resolution.p720
            "480" in lower -> Resolution.p480
            else -> Resolution.sd
        }
    }

    internal fun mapCodec(c: String): Codec {
        val lower = JS.lowercased(c)
        return when {
            "265" in lower || lower == "hevc" -> Codec.hevc
            "264" in lower || lower == "avc" -> Codec.avc
            "av1" in lower -> Codec.av1
            "vp9" in lower -> Codec.vp9
            "mpeg" in lower -> Codec.mpeg2
            else -> Codec.other
        }
    }

    private fun <T> List<Pair<Rx, T>>.first(text: Hay): T? = firstOrNull { it.first.test(text) }?.second

    private val hdrFormats = listOf(
        Rx("""\bDV[+\-\s.]?HDR10\+?\b|\bDoVi[+\-\s.]?HDR10\+?\b|\bDolby[\.\s]?Vision[+\-\s.]?HDR10\+?\b""", "i") to HDRFormat.dvHDR10,
        Rx("""\bDV\b|\bDoVi\b|\bDolby[\.\s]?Vision\b""", "i") to HDRFormat.dv,
        Rx("""\bHDR10\+\b""", "i") to HDRFormat.hdr10Plus,
        Rx("""\bHLG\b""", "i") to HDRFormat.hlg,
        Rx("""\bHDR10?\b|\bHDR\b""", "i") to HDRFormat.hdr10,
    )

    internal fun detectHdr(text: Hay): HDRFormat? = hdrFormats.first(text)

    private val sourceRx = listOf(
        Rx("""\bHC[\s._\-]?(?:HDRip|HD[\s._\-]?Rip|CAM(?:Rip)?)\b""", "i") to Source.cam,
        Rx("""\b(?:HD|Clean|New|HQ|TS)[\s._\-]?CAM(?:Rip)?\b|\bCAM(?:Rip)?\b""", "i") to Source.cam,
        Rx("""\bHD[\s._\-]?TS\b|\bHDTS\b""", "i") to Source.hdts,
        Rx("""\bTELESYNC\b|\bTS[\s._\-]?Rip\b|\bPDVDRip\b|\bTS\b(?=[\s._\-]\d{3,4}[pi]\b)|(?<=\b(?:19|20)\d{2}[\s._\-])TS\b""", "i") to Source.ts,
        Rx("""\bTELECINE\b|\bHD[\s._\-]?TC\b|\bTC\b(?=[\s._\-]\d{3,4}[pi]\b)|(?<=\b(?:19|20)\d{2}[\s._\-])TC\b""", "i") to Source.tc,
        Rx("""\bSCREENER\b|\bDVDSCR\b|\bDVDScreener\b|\bBDSCR\b|\bWEB[\s._\-]?SCR\b|\bSCR\b""", "i") to Source.scr,
        Rx("""\bRemux\b""", "i") to Source.remux,
        Rx("""\bBluRay\b|\bBDRip\b|\bBRRip\b""", "i") to Source.bluRay,
        Rx("""\bWEB[\.\-]?DL\b""", "i") to Source.webDL,
        Rx("""\bWEBRip\b|\bWEB-Rip\b""", "i") to Source.webRip,
        Rx("""\bHDRip\b""", "i") to Source.hdRip,
        Rx("""\bDVDRip\b""", "i") to Source.dvdRip,
        Rx("""\bHDTV\b""", "i") to Source.hdtv,
        Rx("""\bWEB\b""", "i") to Source.webDL,
    )

    internal fun detectSource(text: Hay): Source = sourceRx.first(text) ?: Source.other

    // Audio

    private val audioCodecRx = listOf(
        Rx("""\bTrueHD\b""", "i") to AudioCodec.trueHD,
        Rx("""\bDTS-HD\.?MA\b|\bDTS\.?HD\.?MA\b""", "i") to AudioCodec.dtsHDMA,
        Rx("""\bDTS\b""", "i") to AudioCodec.dts,
        Rx("""\bDDP?5?\.?1\+?\b|\bE-?AC3\b|\bDD\+\b""", "i") to AudioCodec.ddPlus,
        Rx("""\bAC3\b""", "i") to AudioCodec.ac3,
        Rx("""\bAAC\b""", "i") to AudioCodec.aac,
        Rx("""\bFLAC\b""", "i") to AudioCodec.flac,
        Rx("""\bOpus\b""", "i") to AudioCodec.opus,
        Rx("""\bAtmos\b""", "i") to AudioCodec.atmos,
    )
    private val channelsRx = Rx("""\b(7\.1|5\.1|6\.1|2\.1|2\.0)\b""")
    private val bitDepthRx = Rx("""\b(8|10|12)\s*bit\b""", "i")

    internal fun parseAudio(text: Hay, ptt: PTTResult): AudioInfo = AudioInfo(
        codec = audioCodecRx.first(text) ?: AudioCodec.other,
        channels = channelsRx.firstMatch(text)?.let { mapChannels(it[1]!!) } ?: normalizeChannels(ptt.channels),
        bitDepth = bitDepthRx.firstMatch(text)?.let { it[1]!!.toInt() } ?: ptt.bitdepth?.takeIf { it in 1..64 },
    )

    private fun normalizeChannels(raw: PTTResult.Channels?): Int {
        val text = when (raw) {
            is PTTResult.Channels.Text -> JS.trim(raw.text)
            is PTTResult.Channels.Number -> JS.string(raw.number)
            null -> ""
        }
        channelsRx.firstMatch(text)?.let { return mapChannels(it[1]!!) }
        return JS.parseInt(text)?.takeIf { it > 0 && it <= 32 }?.toInt() ?: 2
    }

    private fun mapChannels(label: String): Int = when (label) {
        "7.1" -> 8
        "6.1" -> 7
        "5.1" -> 6
        "2.1" -> 3
        else -> 2
    }

    // Size, seeders, container

    private val containerRx = Rx("""\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)\b""", "i")

    // Thousands separators ("1,024 MB", "1.234,56 GB") and comma decimals ("2,91Gb") must not be read as
    // the digits after the separator. A dot with no comma decimal stays a decimal point.
    private const val sizeSource =
        """((?<!\d)\d{1,3}(?:\.\d{3})+,\d{1,2}|(?<!\d)\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+|,\d{1,2})?)\s*(GB|MB|TB|GiB|MiB|TiB)\b"""
    private val sizeRx = Rx(sizeSource, "i")
    private val markedSizeRx = Rx("""\u{1F4BE}\s*$sizeSource""", "iu")
    private val seedersRx = Rx("""(?:\u{1F465}|\u{1F464}|S:|seeds?:?|\bS\s*=\s*)\s*(\d+)""", "i")
    private val commaThousands = Rx(""",\d{3}""")

    internal fun parseContainer(hint: String?, line: Hay, text: Hay): Container? {
        val m = hint?.let { containerRx.firstMatch(it) } ?: containerRx.firstMatch(line) ?: containerRx.firstMatch(text) ?: return null
        return Container.valueOf(JS.lowercased(m[1]!!))
    }

    private fun sizeNumber(raw: String): Double {
        val plain = when {
            '.' in raw && raw.indexOf(',') > raw.indexOf('.') -> raw.replace(".", "").replace(',', '.')
            commaThousands.test(raw) -> raw.replace(",", "")
            else -> raw.replace(',', '.')
        }
        return plain.toDoubleOrNull() ?: Double.NaN
    }

    internal fun parseSize(text: Hay, hint: Double?): Double? {
        if (hint != null && hint > 0) return hint
        val m = (if (text.ascii) null else markedSizeRx.firstMatch(text)) ?: sizeRx.firstMatch(text) ?: return null
        val unit = when (m[2]!![0]) {
            't', 'T' -> 1_099_511_627_776.0
            'g', 'G' -> 1_073_741_824.0
            else -> 1_048_576.0
        }
        return JS.round(sizeNumber(m[1]!!) * unit)
    }

    internal fun parseSeeders(text: Hay): Double? = seedersRx.firstMatch(text)?.get(1)?.toDouble()

    // Episode title, edition, packs

    private val qualityStop = Rx(
        """\.(?:480p|576p|720p|1080p|1440p|2160p|4k|uhd|hdr|hdr10|dv|dovi|bluray|bdrip|brrip|web[\.\-]?dl|webrip|hdrip|hdtv|remux|cam|ts|hdts|tc|scr|x264|x265|hevc|avc|h\.?264|h\.?265|av1|aac|ac3|ddp?|eac3|dts|truehd|atmos|flac|opus|10bit|8bit|repack|proper|extended|directors?|imax|hybrid|hdr10\+|repack\d?|multi|dual|dubbed|sub|subbed|complete|amzn|nf|hulu|max|atvp|dsnp)""",
        "i",
    )
    private val leadingSeparators = Rx("""^[\.\-_\s]+""")
    private val separators = Rx("""[\.\-_]+""")
    private val spaces = Rx("""\s+""")
    private val boringEpisodeTitle = Rx("""^(?:e\d+|episode|hdtv|webrip)$""", "i")

    internal fun episodeTitle(filename: String, season: Int?, episode: Int?): String? {
        if (season == null || episode == null) return null
        val code = "S${pad2(season)}E${pad2(episode)}"
        val at = JS.uppercased(filename).indexOf(code)
        if (at < 0) return null
        // The index comes from the uppercased text and is applied to the original, as the source does.
        var after = leadingSeparators.replaceFirst(filename.drop(at + code.length), "")
        qualityStop.firstMatch(Hay(after))?.let { if (it.start > 0) after = after.substring(0, it.start) }
        val cleaned = JS.trim(spaces.replaceAll(separators.replaceAll(after, " "), " "))
        return cleaned.takeIf { it.length in 2..80 && !boringEpisodeTitle.test(it) }
    }

    private val editionRx = Rx(
        """\b(IMAX|EXTENDED|DIRECTORS?[.\s]?CUT|THEATRICAL|UNRATED|UNCUT|REMASTERED|RESTORATION|CRITERION|OPEN[.\s]?MATTE|HYBRID)\b""",
        "i",
    )
    private val dotsAndSpaces = Rx("""[\.\s]+""")

    internal fun parseEdition(text: Hay, ptt: PTTResult): String? = when {
        ptt.extended -> "EXTENDED"
        ptt.unrated -> "UNRATED"
        ptt.theatrical -> "THEATRICAL"
        ptt.uncut -> "UNCUT"
        ptt.remastered -> "REMASTERED"
        ptt.criterion -> "CRITERION"
        ptt.openmatte -> "OPEN MATTE"
        else -> editionRx.firstMatch(text)?.let { dotsAndSpaces.replaceAll(JS.uppercased(it[1]!!), " ") }
    }

    private val yearRangeRx = Rx("""\b(19\d\d|20\d\d)[\-\.](19\d\d|20\d\d)\b""")

    internal fun parseYearRange(text: Hay): List<Int>? {
        val m = yearRangeRx.firstMatch(text) ?: return null
        val a = m[1]!!.toInt()
        val b = m[2]!!.toInt()
        return if (b - a in 1..29) listOf(a, b) else null
    }

    private val batchRx = Rx("""\b(?:batch|season[\s\._]?pack)\b""", "i")
    private val episodeRangeRx = Rx("""\b(\d{1,4})\s*[-~]\s*(\d{1,4})\b""")
    private val packWord = Rx("""\b(complete|season[\s\.]?pack|s\d{1,2}\b(?!e))\b""", "i")

    private fun hasBatchMarker(text: Hay): Boolean {
        if (batchRx.test(text)) return true
        val m = episodeRangeRx.firstMatch(text) ?: return false
        val last = m[2]!!.toInt()
        return last - m[1]!!.toInt() >= 2 && last <= 999
    }

    internal fun parseSeasonPack(text: Hay, ptt: PTTResult, releaseName: Hay): Boolean = when {
        ptt.episode != null -> false
        ptt.season != null -> packWord.test(text)
        else -> hasBatchMarker(releaseName)
    }

    internal fun parseRepackIteration(text: Hay, ptt: PTTResult): Double {
        val m = repackRx.firstMatch(text) ?: return if (ptt.repack) 1.0 else 0.0
        return m[1]?.toDouble() ?: 1.0
    }

    internal fun scamScore(source: Source, resolution: Resolution, size: Double?): Int {
        val mib = 1_048_576.0
        val least = when (resolution) {
            Resolution.k4 -> 5 * 1024 * mib
            Resolution.p1080 -> 700 * mib
            Resolution.p720, Resolution.sd -> 250 * mib
            Resolution.p480 -> 0.0
        }
        var s = if (size != null && size < least) 3 else 0
        if (resolution == Resolution.sd && source == Source.other) s += 2
        return s
    }

    // Trusted groups

    private val trustedGroups = setOf(
        "FRDS", "FRAMESTOR", "FORM", "EVO", "RARBG", "ETHEL", "FLUX", "QXR", "MEGUSTA", "ION10", "PSA", "AMIABLE",
        "GALAXYRG", "WEBDV", "RZEROX", "SIC", "TGX", "NTB", "NTG", "TEPES", "GECKOS", "SUCCESSFULCRAB", "SUBSPLEASE",
        "ERAI", "ERAIRAWS", "JUDAS", "ASW", "EMBER", "ANE", "CLEO", "BEATRICERAWS", "AKIHITO", "VODES", "NANDESUKA",
        "SMOL", "TENRAISENSEI", "GST", "ANIMEKAIZOKU", "REINFORCE", "RAWS", "OZR", "PURGATORY", "SHK", "KOTUWA",
        "KIRION", "COMMIE", "DAMEDESUYO", "MTBB", "GJM", "SOFCJ",
    )

    fun isTrustedGroup(normalized: String?): Boolean = normalized != null && normalized in trustedGroups
}
