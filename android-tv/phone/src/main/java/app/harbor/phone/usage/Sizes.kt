package app.harbor.phone.usage

import android.content.Context
import android.content.res.Configuration
import android.icu.text.MeasureFormat
import android.icu.text.NumberFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import android.text.format.Formatter
import app.harbor.core.base.Words
import java.util.Locale

/** Sizes as Android writes them, in the app's language: the phone may be set to another. */
internal object Sizes {
    private val language get() = Locale.forLanguageTag(Words.current.language)

    fun of(context: Context): (Long) -> String {
        val own = context.createConfigurationContext(Configuration(context.resources.configuration).apply { setLocale(language) })
        // Bytes alone are "octet(s)" to Android in some languages.
        val few = NumberFormat.getNumberInstance(language).apply { maximumFractionDigits = 1 }
        val small = MeasureFormat.getInstance(language, MeasureFormat.FormatWidth.SHORT, few)
        return { n -> if (n < 900) small.format(Measure(n / 1_000.0, MeasureUnit.KILOBYTE)) else Formatter.formatShortFileSize(own, n) }
    }

    /** A round number of gigabytes. */
    fun gigabytes(n: Int): String = MeasureFormat.getInstance(language, MeasureFormat.FormatWidth.SHORT).format(Measure(n, MeasureUnit.GIGABYTE))
}
