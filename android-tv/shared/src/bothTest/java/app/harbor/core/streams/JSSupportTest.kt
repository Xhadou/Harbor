package app.harbor.core.streams

import app.harbor.core.Fixtures
import org.junit.Test
import java.util.TimeZone

class JSSupportTest {
    private val g = Fixtures.json("streams-js")

    @Test fun numbersPrintAndRoundAsJavaScriptDoes() {
        val d = Differences()
        for (row in g["numbers"].list()) {
            val n = row["n"].double!!
            d.check("String($n)", JS.string(n), row["s"].string)
            d.check("round($n)", JS.string(JS.round(n)), row["r"].text)
            for (digits in 0..3) d.check("toFixed$digits($n)", JS.toFixed(n, digits), row["f$digits"].string)
        }
        d.none()
    }

    @Test fun parseIntAndFloatReadPrefixes() {
        val d = Differences()
        for (row in g["parse"].list()) {
            val s = row["str"].string!!
            d.check("parseInt($s)", JS.parseInt(s), row["i"].double)
            // A golden of null is NaN, or an infinity, which JSON cannot hold.
            d.check("parseFloat($s)", JS.parseFloat(s)?.takeIf { it.isFinite() }, row["f"].double)
        }
        d.none()
    }

    @Test fun datesParseAsTheEngineDoes() {
        val d = Differences()
        for (row in g["dates"].list()) d.check("Date.parse(${row["d"]})", JS.parseDate(row["d"].string!!, TimeZone.getTimeZone("UTC")), row["t"].double)
        d.none()
    }

    @Test fun caseMappingAndTrimFollowJavaScript() {
        val d = Differences()
        for (row in g["lowerUpper"].list()) {
            val t = row["t"].string!!
            if (Golden.unknown(t + row["l"].string + row["u"].string)) continue
            d.check("lower($t)", JS.lowercased(t), row["l"].string)
            d.check("upper($t)", JS.uppercased(t), row["u"].string)
        }
        for (row in g["trims"].list()) d.check("trim(${row["t"]})", JS.trim(row["t"].string!!), row["r"].string)
        d.none()
    }
}
