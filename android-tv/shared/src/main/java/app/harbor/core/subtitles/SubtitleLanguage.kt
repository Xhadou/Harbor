package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import java.text.Normalizer

/**
 * The languages of online subtitles, as the released app reads them (subtitles/language.ts): these codes are what the
 * providers are asked with and what their answers are matched by.
 */
object SubLang {
    private val threeToTwo: Map<String, String> = (
        "engen frefr frafr gerde deude spaes itait jpnja korko rusru porpt chizh zhozh araar hinhi thath vievi turtr polpl dutnl nldnl " +
            "swesv norno danda finfi hebhe indid cescs czecs ellel greel hunhu rumro ronro ukruk tamta telte malml kankn benbn marmr gujgu " +
            "panpa urdur orior oryor asmas nepne sinsi msams mayms filtl tgltl myamy burmy khmkm laolo fasfa perfa pusps kurku azeaz katka " +
            "geoka hyehy armhy kazkk uzbuz bulbg srpsr hrvhr bosbs slksk slosk slvsl litlt lavlv estet islis iceis glega catca euseu baqeu " +
            "glggl cymcy welcy mltmt sqisq albsq mkdmk macmk belbe swasw amham afraf hauha yoryo iboig zulzu"
        ).split(' ').associate { it.take(3) to it.drop(3) }

    private val table: List<Pair<String, String>> = (
        "en:English|es:Spanish|es-419:Spanish (Latin America)|fr:French|de:German|it:Italian|ja:Japanese|ko:Korean|zh:Chinese|ru:Russian|" +
            "pt:Portuguese|pt-br:Portuguese (Brazil)|ar:Arabic|hi:Hindi|th:Thai|vi:Vietnamese|tr:Turkish|pl:Polish|nl:Dutch|sv:Swedish|" +
            "no:Norwegian|da:Danish|fi:Finnish|he:Hebrew|id:Indonesian|cs:Czech|el:Greek|hu:Hungarian|ro:Romanian|uk:Ukrainian|ta:Tamil|" +
            "te:Telugu|ml:Malayalam|kn:Kannada|bn:Bengali|mr:Marathi|gu:Gujarati|pa:Punjabi|ur:Urdu|or:Odia|as:Assamese|ne:Nepali|si:Sinhala|" +
            "ms:Malay|tl:Filipino|my:Burmese|km:Khmer|lo:Lao|fa:Persian|ps:Pashto|ku:Kurdish|az:Azerbaijani|ka:Georgian|hy:Armenian|kk:Kazakh|" +
            "uz:Uzbek|bg:Bulgarian|sr:Serbian|hr:Croatian|bs:Bosnian|sk:Slovak|sl:Slovenian|lt:Lithuanian|lv:Latvian|et:Estonian|is:Icelandic|" +
            "ga:Irish|ca:Catalan|eu:Basque|gl:Galician|cy:Welsh|mt:Maltese|sq:Albanian|mk:Macedonian|be:Belarusian|sw:Swahili|am:Amharic|" +
            "af:Afrikaans|ha:Hausa|yo:Yoruba|ig:Igbo|zu:Zulu"
        ).split('|').map { it.substringBefore(':') to it.substringAfter(':') }
    private val names = table.toMap()

    private val latin = setOf(
        "es-419", "es-la", "lat", "latam", "latino", "latin american spanish", "spanish (latin america)", "spanish latin america",
        "español latino", "espanol latino", "español latinoamericano",
    )
    private val latinRegions = "mx ar co cl pe ve ec gt cu bo do hn py sv ni cr pa uy pr 419".split(' ').toSet()
    private val brazil = setOf(
        "pt-br", "pt_br", "pob", "por-br", "brazilian", "brazilian portuguese", "portuguese (brazil)", "portuguese brazil",
        "português (brasil)", "portugues (brasil)", "português brasil", "portugues brasil",
    )

    /** People search for their own language in their own script before they try English. */
    private val natives = listOf(
        "русский" to "ru", "español" to "es", "castellano" to "es", "français" to "fr", "deutsch" to "de", "português" to "pt",
        "italiano" to "it", "türkçe" to "tr", "polski" to "pl", "日本語" to "ja", "한국어" to "ko", "中文" to "zh", "हिन्दी" to "hi",
        "bahasa" to "id", "tiếng việt" to "vi", "עברית" to "he", "فارسی" to "fa", "українська" to "uk", "nederlands" to "nl", "svenska" to "sv",
    )

    private val byName: Map<String, String> = buildMap {
        for ((code, name) in table) put(name.lowercase(java.util.Locale.ROOT), code)
        for ((k, v) in listOf("jp" to "ja", "mandarin" to "zh", "cantonese" to "zh", "العربية" to "ar", "عربي" to "ar")) put(k, v)
        for ((native, code) in natives) {
            put(native, code)
            // The plain letters too, for a keyboard without the accents.
            put(plain(native), code)
        }
    }

    private fun plain(s: String): String {
        val out = StringBuilder()
        var latinBefore = false
        for (c in Normalizer.normalize(s, Normalizer.Form.NFD)) {
            val type = Character.getType(c).toByte()
            val mark = type == Character.NON_SPACING_MARK || type == Character.COMBINING_SPACING_MARK || type == Character.ENCLOSING_MARK
            if (mark && latinBefore) continue
            latinBefore = Character.UnicodeScript.of(c.code) == Character.UnicodeScript.LATIN
            out.append(c)
        }
        return out.toString()
    }

    fun normalize(input: String?): String {
        if (input.isNullOrEmpty()) return ""
        val raw = JS.lowercased(JS.trim(input))
        if (raw == "in") return "id"
        if (raw in latin) return "es-419"
        if (raw in brazil) return "pt-br"
        if (raw.length == 2 && raw.all { it in 'a'..'z' }) return raw
        if (raw.length == 3) threeToTwo[raw]?.let { return it }
        byName[raw]?.let { return it }
        if ('-' in raw || '_' in raw) {
            val parts = raw.split('-', '_')
            val head = parts[0]
            val region = parts[1]
            val code = if (head.length == 2) head else threeToTwo[head] ?: byName[head]
            if (code == "es" && region in latinRegions) return "es-419"
            if (code == "pt" && region == "br") return "pt-br"
            if (code != null) return code
        }
        return raw
    }

    fun name(code: String): String = names[normalize(code)] ?: JS.uppercased(code)
    fun isKnown(code: String?): Boolean = code != null && normalize(code) in names
    fun base(code: String): String = code.substringBefore('-')

    private val offer = Rx("""^make\s+[\p{L}\p{N}][\p{L}\p{N}\s().,'&+/-]*$""", "iu")

    /** An add-on that translates on demand lists its offer ("Make Hindi") where a language goes. */
    fun isOffer(raw: String?): Boolean {
        val label = JS.trim(raw ?: "")
        return label.isNotEmpty() && !isKnown(label) && offer.test(label)
    }

    private val implausible = Rx("""[=<>{}[\]|\\]|\berror\b|\binvalid\b|\btimed?\s*out\b|\bfailed\b|\brequest\b""", "i")
    fun isPlausible(raw: String?): Boolean {
        val s = JS.trim(raw ?: "")
        if (s.isEmpty() || implausible.test(s)) return false
        return s.length <= 24 || (s.length <= 64 && offer.test(s))
    }

    /** Higher for a language nearer the front of `preferred`; -1 for one that isn't in it. */
    fun score(lang: String, preferred: List<String>): Int {
        if (preferred.isEmpty()) return 0
        val n = normalize(lang)
        val all = preferred.map(::normalize)
        all.indexOf(n).let { if (it >= 0) return (all.size - it) * 2 }
        all.indexOfFirst { base(it) == base(n) }.let { if (it >= 0) return (all.size - it) * 2 - 1 }
        return -1
    }

    private val make = Rx("""^make\s+""", "i")
    private val brackets = Rx("""\s*\([^()]*\)\s*$""")

    /** The language an offer ("Make Hindi (AI)") would make; null where it names none. */
    fun offered(raw: String?): String? {
        val label = JS.trim(raw ?: "")
        for (start in listOf(make.replaceFirst(label, ""), label)) {
            var candidate = start
            while (candidate.isNotEmpty()) {
                val code = normalize(candidate)
                if (isKnown(code)) return code
                val shorter = JS.trim(brackets.replaceFirst(candidate, ""))
                if (shorter == candidate) break
                candidate = shorter
            }
        }
        return null
    }
}
