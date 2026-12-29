package app.harbor.core.streams

/** The spoken languages a source names, by word, by flag emoji and by two-letter code. */
internal object StreamLanguages {
    /** Each language with what stands for it. */
    private fun byCode(vararg languages: Pair<String, String>): Map<String, String> =
        languages.flatMap { (language, codes) -> codes.split(' ').map { it to language } }.toMap()

    private val tokens = byCode(
        "English" to "ENG ENGLISH",
        "Italian" to "ITA ITALIAN",
        "Russian" to "RUS RUSSIAN",
        "Hindi" to "HIN HINDI",
        "Spanish" to "ESP SPA SPANISH CASTELLANO",
        "Spanish (Latin America)" to "LAT LATINO LATAM",
        "Korean" to "KOR KOREAN",
        "Japanese" to "JPN JAPANESE JAP",
        "Chinese" to "CHN CHI CHINESE ZHO MAN MANDARIN CANTONESE",
        "Portuguese" to "POR PORTUGUESE PTBR DUBLADO",
        "German" to "GER GERMAN DEU",
        "French" to "FRA FRENCH FRE VFF VFQ VOSTFR",
        "Turkish" to "TUR TURKISH",
        "Arabic" to "ARA ARABIC",
        "Tamil" to "TAM TAMIL",
        "Telugu" to "TEL TELUGU",
        "Czech" to "CES CZECH CZE",
        "Danish" to "DAN DANISH",
        "Finnish" to "FIN FINNISH",
        "Hebrew" to "HEB HEBREW",
        "Hungarian" to "HUN HUNGARIAN",
        "Dutch" to "NLD DUTCH DUT",
        "Norwegian" to "NOR NORWEGIAN",
        "Polish" to "POL POLISH",
        "Romanian" to "RON ROMANIAN ROM",
        "Swedish" to "SWE SWEDISH",
        "Thai" to "THA THAI",
        "Ukrainian" to "UKR UKRAINIAN",
        "Vietnamese" to "VIE VIETNAMESE",
    )

    private val flagLanguages = byCode(
        "English" to "US GB CA AU NZ IE",
        "Spanish" to "ES MX AR CO PE CL",
        "Italian" to "IT",
        "German" to "DE AT CH",
        "French" to "FR BE LU",
        "Japanese" to "JP",
        "Korean" to "KR KP",
        "Chinese" to "CN HK TW SG",
        "Portuguese" to "PT BR",
        "Russian" to "RU BY",
        "Hindi" to "IN PK",
        "Arabic" to "SA AE EG IQ JO KW LB MA QA SY TN",
        "Hebrew" to "IL",
        "Turkish" to "TR",
        "Dutch" to "NL",
        "Norwegian" to "NO",
        "Polish" to "PL",
        "Romanian" to "RO MD",
        "Swedish" to "SE",
        "Danish" to "DK",
        "Finnish" to "FI",
        "Czech" to "CZ",
        "Hungarian" to "HU",
        "Thai" to "TH",
        "Ukrainian" to "UA",
        "Vietnamese" to "VN",
        "Greek" to "GR",
        "Indonesian" to "ID",
        "Malay" to "MY",
        "Tagalog" to "PH",
        "Persian" to "IR",
    )

    private val pairLanguages = byCode(
        "English" to "EN GB US CA AU NZ",
        "Spanish" to "ES MX",
        "Italian" to "IT",
        "German" to "DE",
        "French" to "FR",
        "Portuguese" to "PT BR",
        "Russian" to "RU",
        "Japanese" to "JA JP",
        "Korean" to "KO KR",
        "Chinese" to "ZH CN TW HK",
        "Hindi" to "HI",
        "Arabic" to "AR SA AE EG",
        "Turkish" to "TR",
        "Dutch" to "NL",
        "Polish" to "PL",
        "Romanian" to "RO",
        "Swedish" to "SV SE",
        "Danish" to "DA",
        "Finnish" to "FI",
        "Czech" to "CS CZ",
        "Hungarian" to "HU",
        "Thai" to "TH",
        "Ukrainian" to "UK UA",
        "Vietnamese" to "VI",
        "Hebrew" to "IL HE",
        "Greek" to "GR",
        "Indonesian" to "ID",
        "Malay" to "MY",
        "Tagalog" to "PH",
        "Persian" to "IR FA",
    )

    private val languageWords = Rx(
        """\b(ENG(?:LISH)?|ITA(?:LIAN)?|RUS(?:SIAN)?|HIN(?:DI)?|ESP|SPA(?:NISH)?|LAT(?:INO|AM)?|CASTELLANO|KOR(?:EAN)?|JPN|JAPANESE|JAP|CHN|CHI(?:NESE)?|ZHO|MAN(?:DARIN)?|CANTONESE|POR(?:TUGUESE)?|PTBR|DUBLADO|GER(?:MAN)?|DEU|FRA|FRENCH|FRE|VFF|VFQ|VOSTFR|TUR(?:KISH)?|ARA(?:BIC)?|TAM(?:IL)?|TEL(?:UGU)?|CES|CZECH|CZE|DAN(?:ISH)?|FIN(?:NISH)?|HEB(?:REW)?|HUN(?:GARIAN)?|NLD|DUTCH|DUT|NOR(?:WEGIAN)?|POL(?:ISH)?|RON|ROM|ROMANIAN|SWE(?:DISH)?|THA|THAI|UKR(?:AINIAN)?|VIE(?:TNAMESE)?|MULTI|DUAL)\b""",
        "i",
    )
    private val flagPair = Rx("""[\u{1F1E6}-\u{1F1FF}][\u{1F1E6}-\u{1F1FF}]""", "u")
    private val isoPair = Rx(
        """(?:^|[\.\-_\s\[(])(EN|FR|ES|IT|DE|PT|RU|JA|JP|KO|KR|ZH|CN|HI|AR|TR|NL|PL|RO|SV|SE|DA|FI|CS|CZ|HU|TH|UK|UA|VI|GB|US|MX|BR|CA|AU|NZ|TW|HK|IL|HE|SA|AE|EG|GR|ID|MY|PH|IR|FA)(?:[\.\-_\s\])]|$)""",
    )

    fun parse(text: Hay): List<String> {
        val out = LinkedHashSet<String>()
        for (m in languageWords.allMatches(text)) {
            val word = JS.uppercased(m[1]!!)
            if (word == "MULTI" || word == "DUAL") out += "Multi" else tokens[word]?.let(out::add)
        }
        if (!text.ascii) {
            for (m in flagPair.allMatches(text)) {
                val a = text.text.codePointAt(m.start) - 0x1F1E6
                val b = text.text.codePointAt(m.start + 2) - 0x1F1E6
                flagLanguages["${'A' + a}${'A' + b}"]?.let(out::add)
            }
        }
        for (m in isoPair.allMatches(text)) pairLanguages[m[1]]?.let(out::add)
        val concrete = out.filter { it != "Multi" }
        return if (concrete.size == 1 || "Multi" !in out && concrete.isEmpty()) concrete else listOf("Multi") + concrete
    }
}
