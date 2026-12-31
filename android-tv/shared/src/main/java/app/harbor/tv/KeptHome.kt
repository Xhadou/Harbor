package app.harbor.tv

import app.harbor.core.picker.sha256
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.net.URLEncoder

/**
 * Home as a profile last saw it, drawn while the new one is asked for. It belongs to the login it was
 * read with, and a child's to the age it was put together for: with another it isn't shown.
 */
@Serializable
internal class KeptHome(
    val login: String,
    val kid: Boolean,
    val age: Int?,
    val going: List<LibItem>,
    val rows: List<Row>,
    val hero: List<Meta> = emptyList(),
    val fresh: List<NewEpisode> = emptyList(),
    val soon: List<NewEpisode> = emptyList(),
    @SerialName("v") private val form: Int = 0,
) {
    fun fits(p: TvProfile, key: String?): Boolean = form == FORM && login == mark(key) && kid == p.kid && (!kid || age == p.age)

    companion object {
        /** Goes up when what is kept is read another way. */
        private const val FORM = 1
        /** The rows go on to the right once they are read anew; nobody is that far by then. */
        private const val MOST = 40

        /** Tells one login from another without holding it. */
        private fun mark(key: String?): String = key?.let { sha256(it).take(16) }.orEmpty()

        fun of(p: TvProfile, key: String?, going: List<LibItem>, rows: List<Row>, hero: List<Meta>, fresh: List<NewEpisode>, soon: List<NewEpisode>) = KeptHome(
            mark(key), p.kid, p.age, going.take(MOST), rows.map { it.copy(items = it.items.take(MOST)) }, hero, fresh.take(MOST), soon.take(MOST), FORM,
        )
    }
}

/** One file for each profile, in a folder the system may empty. Not for the main thread. */
internal class HomeStore(private val folder: File) {
    private val json = Json { ignoreUnknownKeys = true }
    private fun file(profile: String) = File(folder, URLEncoder.encode(profile, "UTF-8") + ".json")

    /** One that can't be read is as good as none: the new one is on its way. */
    @Synchronized fun read(profile: String): KeptHome? =
        file(profile).takeIf { it.isFile }?.let { f -> runCatching { json.decodeFromString<KeptHome>(f.readText()) }.getOrNull() }

    @Synchronized fun write(profile: String, home: KeptHome) {
        runCatching {
            folder.mkdirs()
            val new = File(folder, "new")
            new.writeText(json.encodeToString(KeptHome.serializer(), home))
            check(new.renameTo(file(profile)))
        }
    }

    @Synchronized fun forget(profiles: Set<String>) { profiles.forEach { file(it).delete() } }

    @Synchronized fun clear() { folder.listFiles()?.forEach { it.delete() } }
}
