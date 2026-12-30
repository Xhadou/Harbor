package app.harbor.core.subtitles

import app.harbor.tv.Addon
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Looking for subtitles as the profile set it up (Settings > Subtitles > Sources). `key` reads one of the profile's
 * sealed values. `standIn` is for test runs, which never ask the real services. `work`: where answers and files are read.
 */
class SubtitleSearching(
    private val settings: () -> JsonObject,
    private val key: (String) -> String?,
    addons: () -> List<Addon>,
    standIn: String? = null,
    private val work: CoroutineDispatcher = Dispatchers.Default,
) {
    val http: SubtitleHTTP = OkHttpSubtitleHTTP(standIn)
    private val allAddons = addons
    private val memory = SubtitleProviderMemory()

    val keys: SubtitleKeys get() = SubtitleKeys(subdl = key("subdlApiKey"), subsource = key("subsourceApiKey"), openSubtitles = key("opensubtitlesApiKey"))
    val online: OnlineSubtitles get() = OnlineSubtitles(SubtitleSourcePrefs.of(settings(), keys), memory, http, work)

    /** Fetches one it found: out of its archive, in UTF-8, with its provider's key where it takes one. */
    val download: SubtitleDownload get() = SubtitleDownload(http, keys, work)
    val addons: List<Addon> get() = allAddons().filter { it.has("subtitles") }

    /** The languages subtitles are wanted in, best first. */
    val langs: List<String>
        get() = (settings()["preferredSubLangs"] as? JsonArray).orEmpty()
            .mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }.map(SubLang::normalize).filter { it.isNotEmpty() }
}
