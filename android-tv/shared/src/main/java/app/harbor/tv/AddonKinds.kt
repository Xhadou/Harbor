package app.harbor.tv

import kotlinx.serialization.json.JsonObject

/** What an addon is for, and which others are like it (addons-store/store.ts, recommend.ts). */
enum class AddonKind(val rawValue: String) {
    Adult("adult"), Anime("anime"), LiveTv("live-tv"), Sports("sports"), Subtitles("subtitles"), Streams("streams"), Metadata("metadata"), Tools("tools");

    companion object {
        private val ANIME_WORDS = Regex("""\banime\b|\bkitsu\b|\bmal\b|\bjikan\b|\bmyanimelist\b|\banidb\b|\banilist\b|\bmanga\b""", RegexOption.IGNORE_CASE)
        private val SPORTS_WORDS = Regex(
            """\bsports?\b|\bnfl\b|\bnba\b|\bnhl\b|\bmlb\b|\bsoccer\b|\bfootball\b|\bf1\b|\bformula\s*1\b|\bcricket\b|\bbasketball\b|\bufc\b|\bmma\b|\bwwe\b|\bdazn\b|\besports?\b|\bsporttv\b|\bdaddylive\b""",
            RegexOption.IGNORE_CASE,
        )
        private val LIVE_WORDS = Regex("""\biptv\b|\blive\s*tv\b|\bchannel\b|\bm3u\b|\bplutotv\b|\bpluto\.tv\b|\busatv\b|\bota\b|\bbroadcast\b""", RegexOption.IGNORE_CASE)

        fun of(a: JsonObject): AddonKind {
            val m = a.addonObj("manifest") ?: JsonObject(emptyMap())
            if (AddonManager.isAdult(a)) return Adult
            if (m.isEmpty()) return Tools
            val text = listOf(m.addonText("name"), m.addonText("description"), m.addonText("id"), AddonManager.urlOf(a))
                .joinToString(" ") { it.orEmpty() }.lowercase()
            val types = m.addonStrings("types").orEmpty()
            val ids = m.addonStrings("idPrefixes").orEmpty()
            val has = AddonManager.resources(a).toSet()
            val titles = "catalog" in has || "meta" in has
            return when {
                (titles || "stream" in has) &&
                    (ids.any { it.startsWith("kitsu") || it.startsWith("mal") || it.startsWith("anidb") } || ANIME_WORDS.containsMatchIn(text)) -> Anime
                LIVE_WORDS.containsMatchIn(text) || "tv" in types || "channel" in types -> LiveTv
                SPORTS_WORDS.containsMatchIn(text) -> Sports
                "subtitles" in has -> Subtitles
                "stream" in has -> Streams
                titles -> Metadata
                else -> Tools
            }
        }
    }
}

/** Addons like the one looked at, and others for a profile's taste. */
object AddonAdvice {
    private val EXTRAS = listOf(
        Regex("""\[[^\]]*\]"""), Regex("""\|.*$"""),
        Regex("""\b(rd|tb|ad|premiumize|debrid|elfhosted|community|official|free|paid|sponsored|by\s+\S+)\b"""),
    )

    /** A name without what its hosts add to it, so one addon on three hosts counts once. */
    fun plainName(name: String?): String =
        EXTRAS.fold(name.orEmpty().lowercase()) { text, r -> r.replace(text, "") }.filter { it in 'a'..'z' || it in '0'..'9' }

    private fun key(a: JsonObject): String = AddonManager.idOf(a) ?: AddonManager.urlOf(a) ?: ""

    private fun name(a: JsonObject) = plainName(a.addonObj("manifest")?.addonText("name"))

    private fun distinct(list: List<JsonObject>): List<JsonObject> = list.distinctBy { a -> name(a).ifEmpty { key(a) } }

    // Stable: equals stay in the order they came.
    private fun ranked(list: List<JsonObject>, score: (JsonObject) -> Int): List<JsonObject> =
        list.map { it to score(it) }.sortedByDescending { it.second }.map { it.first }

    private fun others(target: JsonObject, all: List<JsonObject>): List<JsonObject> {
        val me = key(target)
        val mine = name(target)
        val adult = AddonManager.isAdult(target)
        return all.filter { a -> a.addonObj("manifest") != null && key(a) != me && AddonManager.isAdult(a) == adult && (mine.isEmpty() || name(a) != mine) }
    }

    fun related(target: JsonObject, all: List<JsonObject>, limit: Int = 8): List<JsonObject> {
        val kind = AddonKind.of(target)
        val types = target.addonObj("manifest")?.addonStrings("types").orEmpty().toSet()
        val gives = AddonManager.resources(target).toSet()
        val near = others(target, all).map { it to (AddonKind.of(it) == kind) }
        fun score(a: JsonObject) = a.addonObj("manifest")?.addonStrings("types").orEmpty().count { it in types } * 4 +
            AddonManager.resources(a).count { it in gives } * 3
        val same = distinct(ranked(near.filter { it.second }.map { it.first }, ::score))
        if (same.size >= limit) return same.take(limit)
        return distinct(same + ranked(near.filter { !it.second }.map { it.first }, ::score)).take(limit)
    }

    fun recommended(target: JsonObject, all: List<JsonObject>, installed: Set<String>, except: Set<String>, limit: Int = 8): List<JsonObject> {
        val taste = all.filter { key(it) in installed }.map { AddonKind.of(it) }.toSet()
        val kind = AddonKind.of(target)
        val left = others(target, all).filter { key(it) !in installed && key(it) !in except }
        return distinct(ranked(left) { a ->
            val k = AddonKind.of(a)
            (if (k in taste) 30 else 0) + (if (k == kind) 20 else 0)
        }).take(limit)
    }
}
