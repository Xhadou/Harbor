package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

class LangKeyTest {
    @Test fun everySpellingOfALanguageAgrees() {
        for (c in listOf("eng", "en", "en-US", "EN_gb", "English")) assertEquals(c, "en", langKey(c))
    }

    @Test fun bibliographicCodesMatchTheirTwins() {
        assertEquals("fr", langKey("fre"))
        assertEquals("fr", langKey("fra"))
        assertEquals("de", langKey("ger"))
        assertEquals("zh", langKey("chi"))
    }

    @Test fun brazilianPortugueseStaysApart() {
        assertEquals("pt-BR", langKey("pob"))
        assertEquals("pt-BR", langKey("pt-BR"))
        assertEquals("pt", langKey("por"))
    }

    @Test fun traditionalChineseStaysApart() {
        assertEquals("zh-TW", langKey("zht"))
        assertEquals("zh-TW", langKey("zh-Hant"))
        assertEquals("zh", langKey("chi"))
        assertEquals("Chinese (Traditional)", langName("zh-TW"))
    }

    @Test fun missingLanguageIsUnknown() {
        assertEquals("und", langKey(null))
        assertEquals("und", langKey(""))
        assertEquals("und", langKey("und"))
    }
}
