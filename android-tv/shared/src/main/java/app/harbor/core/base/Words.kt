package app.harbor.core.base

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromStream
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.floor

/**
 * The words the app shows, in the language the person picked in Harbor (not the phone's).
 * A port of the Mac's Words.swift: the key is the English text, `{name}` is filled in, and a table
 * may hold `key#one`, `key#few` and `key#many` beside the plain key.
 */
object Words {
    data class Language(
        val code: String,
        /** Its name in English, which is also the key of its translated name. */
        val label: String,
        val nativeLabel: String,
    ) {
        val isRightToLeft: Boolean get() = code == "ar"
    }

    /** Every language, in the order the current app lists them. */
    val languages = listOf(
        Language("en", trKey("English"), "English"),
        Language("ar", trKey("Arabic"), "العربية"),
        Language("zh", trKey("Chinese (Simplified)"), "简体中文"),
        Language("fr", trKey("French"), "Français"),
        Language("de", trKey("German"), "Deutsch"),
        Language("hi", trKey("Hindi"), "हिन्दी"),
        Language("id", trKey("Indonesian"), "Bahasa Indonesia"),
        Language("it", trKey("Italian"), "Italiano"),
        Language("ja", trKey("Japanese"), "日本語"),
        Language("ko", trKey("Korean"), "한국어"),
        Language("pl", trKey("Polish"), "Polski"),
        Language("pt", trKey("Portuguese (Brazil)"), "Português"),
        Language("ru", trKey("Russian"), "Русский"),
        Language("es", trKey("Spanish"), "Español"),
        Language("tr", trKey("Turkish"), "Türkçe"),
        Language("vi", trKey("Vietnamese"), "Tiếng Việt"),
    )

    /** `pt-BR` and `PT_br` are `pt`; anything Harbor has no words for is English. */
    fun normalize(code: String?): String {
        val first = code.orEmpty().trim().lowercase().split('-', '_').firstOrNull { it.isNotEmpty() }
        return languages.firstOrNull { it.code == first }?.code ?: "en"
    }

    /** One language's words, with English behind them. */
    class Table(val language: String, private val table: Map<String, String>, private val english: Map<String, String>) {
        fun text(key: String, vars: Map<String, Any> = emptyMap()): String {
            var out = template(key, vars)
            for ((name, value) in vars) out = out.replace("{$name}", value.toString())
            return out
        }

        private fun template(key: String, vars: Map<String, Any>): String {
            if (language != "en") {
                val form = count(key, vars)?.let { pluralForm(language, it) }
                if (form != null) table["$key#$form"]?.let { return it }
            }
            return table[key] ?: english[key] ?: key
        }

        /** The first `{placeholder}` of the key that holds a number decides the plural. */
        private fun count(key: String, vars: Map<String, Any>): Double? {
            if (vars.isEmpty()) return null
            return placeholders(key).firstNotNullOfOrNull { name ->
                (vars[name] as? Number)?.toDouble()?.takeIf { it.isFinite() }
            }
        }

        companion object {
            /** Reads `en.json` and the language's own table. A missing table leaves English. */
            @OptIn(ExperimentalSerializationApi::class)
            fun read(language: String, source: FileSource): Table {
                fun words(code: String): Map<String, String> = try {
                    source("$code.json").buffered().use { Json.decodeFromStream<Map<String, String>>(it) }
                } catch (_: Exception) {
                    emptyMap()
                }
                val english = words("en")
                return Table(language, if (language == "en") english else words(language), english)
            }
        }
    }

    fun pluralForm(language: String, n: Double): String? {
        val whole = floor(n) == n
        val abs = abs(n)
        val mod10 = abs % 10
        val mod100 = abs % 100
        val slavicFew = mod10 in 2.0..4.0 && mod100 !in 12.0..14.0
        return when (language) {
            "de", "es", "it" -> if (whole && abs == 1.0) "one" else "many"
            "fr", "hi", "pt" -> if (whole && abs <= 1) "one" else "many"
            "ar" -> when {
                !whole -> "many"
                abs == 1.0 -> "one"
                mod100 in 2.0..10.0 -> "few"
                else -> "many"
            }
            "pl" -> when {
                !whole -> "many"
                abs == 1.0 -> "one"
                slavicFew -> "few"
                else -> "many"
            }
            "ru" -> when {
                !whole -> "many"
                mod10 == 1.0 && mod100 != 11.0 -> "one"
                slavicFew -> "few"
                else -> "many"
            }
            "id", "ja", "ko", "tr", "vi", "zh" -> "many"
            else -> null
        }
    }

    private val none = Table("en", emptyMap(), emptyMap())
    private val ready = MutableStateFlow(none)

    /** The words in use. A screen that redraws when this changes follows the language. */
    val shown: StateFlow<Table> = ready.asStateFlow()

    val current: Table get() = ready.value

    private val background: Executor = Executors.newSingleThreadExecutor { Thread(it, "words").apply { isDaemon = true } }
    internal var loader: Executor = background
    private var asked = 0

    /**
     * Where the tables are: `assets.folder("Strings")`. Set once, as the app starts, after
     * [language]: the table is read there and then, so `tr` is right from the next line on.
     */
    @Volatile
    var source: FileSource? = null
        @Synchronized set(value) {
            field = value
            asked++
            if (value != null) ready.value = Table.read(language, value)
        }

    /** The picked language. A later choice is read off the caller's thread; till then the last table stays. */
    @Volatile
    var language: String = "en"
        @Synchronized set(value) {
            val code = normalize(value)
            if (code == field) return
            field = code
            load()
        }

    /** Of the words in use, so the layout turns when they do. */
    val rightToLeft: Boolean get() = current.language == "ar"

    private fun load() {
        val source = source ?: return
        val code = language
        val mine = ++asked
        loader.execute {
            if (synchronized(this) { mine != asked }) return@execute
            val table = Table.read(code, source)
            synchronized(this) { if (mine == asked) ready.value = table }
        }
    }

    /** For tests: as before the app set anything. */
    @Synchronized
    internal fun reset() {
        source = null
        language = "en"
        asked++
        ready.value = none
        loader = background
    }
}

private val placeholder = Regex("\\{([A-Za-z0-9_]+)\\}")

private fun placeholders(key: String): Sequence<String> = placeholder.findAll(key).map { it.groupValues[1] }

/**
 * The words for `key` in the picked language: `tr("Season {n}", "n" to 2)`.
 * `scripts/native-strings.mjs` finds keys by looking for this call, so the key is a literal.
 */
fun tr(key: String, vararg values: Pair<String, Any>): String = Words.current.text(key, values.toMap())

/** Marks a key that is looked up later by a variable, so the script finds it too. */
fun trKey(key: String): String = key

/** `tr` for a count: `n` fills the key's first placeholder that `values` leaves open. */
fun trCount(key: String, n: Number, vararg values: Pair<String, Any>): String {
    val given = values.toMap()
    val open = placeholders(key).firstOrNull { it !in given } ?: "n"
    return Words.current.text(key, given + (open to n))
}
