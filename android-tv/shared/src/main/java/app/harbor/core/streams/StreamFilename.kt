package app.harbor.core.streams

/** Picks the line of an addon's text that is the release's file name. */
internal object StreamFilename {
    /** What the addons decorate their lines with: people, disks, boxes, flags and the marks that join them. */
    private val decoration = setOf(
        0x1F464, 0x1F465, 0x1F4BE, 0x1F4E6, 0x26A1, 0x1F310, 0x1F4FA, 0x1F3AC, 0x1F50A, 0x1F4C5, 0x2699, 0xFE0F, 0x1F517, 0x1F4C2, 0x1F9D1,
        0x200D, 0x1F4BB, 0x1F1EC, 0x1F1E7, 0x1F1FA, 0x1F1F8, 0x1F30D, 0x1F575, 0x2642, 0x1F511,
    )

    private val providerName = Rx("""^(?:torrentio|comet|mediafusion|aiostreams|knightcrawler|jackettio|torbox)\b""", "i")
    private val bareQuality = Rx("""^(?:4k|1080p|720p|480p|sd|hd|hdr|dv|uhd)$""", "i")
    private val labelLine = Rx("""^(?:size|seeders?|peers?|languages?)\s*[:=]""", "i")
    private val libraryLine = Rx("""^\[(?:RD|TB|AD|PM|DL)\+\]\s+\S+\s+library""", "i")
    private val year = Rx("""\b(?:19|20)\d{2}\b""")
    private val resolutionP = Rx("""\b\d{3,4}p\b""", "i")
    private val resolutionName = Rx("""\b(?:4k|uhd|2160p)\b""", "i")
    private val episode = Rx("""\bS\d{1,2}E\d{1,3}\b""", "i")
    private val sourceName = Rx(
        """\b(?:Blu[\.\-]?Ray|WEB[\.\-]?DL|WEBRip|HDRip|BDRip|HDTV|REMUX|Remux|HDCAM|TELESYNC|TELECINE|CAM|HDTS|DVDRip)\b""", "i",
    )
    private val codecName = Rx("""\b(?:x264|x265|HEVC|AVC|h264|h265|AV1|MPEG2|MPEG-2)\b""", "i")
    private val containerExt = Rx("""\.(?:mkv|mp4|m4v|avi|ts)\b""", "i")

    /** The line most like a release name among the title, file name, description and name of a stream. */
    fun line(stream: AddonStream): String {
        var best = ""
        var bestScore = Int.MIN_VALUE
        for (raw in arrayOf(stream.title, stream.hintedFilename, stream.description, stream.name)) {
            if (raw.isNullOrEmpty()) continue
            for (piece in splitLines(raw)) {
                val line = JS.trim(stripDecoration(piece))
                if (line.isEmpty()) continue
                val s = score(line)
                if (s > bestScore) {
                    bestScore = s
                    best = line
                }
            }
        }
        return best
    }

    /** `text.split(/\r?\n/)`. */
    fun splitLines(text: String): List<String> {
        val parts = text.split('\n')
        return parts.mapIndexed { i, p -> if (i < parts.size - 1) p.removeSuffix("\r") else p }
    }

    private fun isDecoration(c: Int): Boolean = c < 0x10000 && JS.isWhiteSpace(c.toChar()) || c > 127 && c in decoration

    private fun stripDecoration(line: String): String {
        var start = 0
        while (start < line.length) {
            val c = line.codePointAt(start)
            if (!isDecoration(c)) break
            start += Character.charCount(c)
        }
        var end = line.length
        while (end > start) {
            val c = line.codePointBefore(end)
            if (!isDecoration(c)) break
            end -= Character.charCount(c)
        }
        return line.substring(start, end)
    }

    private fun score(line: String): Int {
        if (line.length < 8) return -100
        val h = Hay(line)
        if (providerName.test(h) || bareQuality.test(h)) return -100
        if (line.codePointAt(0).let { it > 127 && it in decoration }) return -100
        if (labelLine.test(h) || libraryLine.test(h)) return -50

        var s = 0
        var markers = 0
        fun mark(holds: Boolean, points: Int) {
            if (!holds) return
            markers++
            s += points
        }
        mark(line.count { it == '.' } >= 3, 3)
        mark(year.test(h), 2)
        mark(resolutionP.test(h) || resolutionName.test(h), 2)
        mark(episode.test(h), 3)
        mark(sourceName.test(h), 3)
        mark(codecName.test(h), 1)
        mark(containerExt.test(h), 2)
        if (markers == 0) return -20
        return if (line.length >= 20) s + 2 else s
    }
}
