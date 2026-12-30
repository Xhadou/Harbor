package app.harbor.core.data

import app.harbor.core.base.FileSource
import app.harbor.core.browse.PrizeBook
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.decodeFromStream
import java.lang.ref.SoftReference
import java.text.Collator
import kotlin.coroutines.cancellation.CancellationException

/**
 * The files the app brings along: the lists critics and libraries keep, the awards, the studios
 * and networks. They are the released app's own (android-tv/words copies them), read when a page
 * first needs them. A file that is not there, or cannot be read, lists nothing.
 */
class BundledFiles(private val source: FileSource) {
    @OptIn(ExperimentalSerializationApi::class)
    internal inline fun <reified T> decode(name: String): T? =
        try {
            open(name).buffered().use { json.decodeFromStream<T>(it) }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }

    internal fun open(name: String) = source(name)

    internal companion object {
        val json = Json { ignoreUnknownKeys = true }
    }
}

private fun tmdbImage(path: String, width: String) = "https://image.tmdb.org/t/p/$width$path"

/**
 * A list someone keeps (lib/curated): a newspaper's hundred, a festival's winners, a library's
 * registry. Its first titles come with it, the rest from [BundledLists.items].
 */
data class CuratedList(
    private val seed: Seed,
    val count: Int,
    /** The day it was last read from its source: "2026-09-26". */
    val snapshot: String,
    val head: List<Item>,
    private val spines: Map<String, Int>,
) {
    @Serializable
    enum class Ordering {
        @SerialName("ranked") Ranked,
        @SerialName("spine") Spine,
        @SerialName("unordered") Unordered,
        @SerialName("awarded") Awarded,
    }

    @Serializable
    data class Source(val name: String, val url: String)

    @Serializable
    data class Item(
        val imdb: String,
        val title: String,
        val rank: Int? = null,
        val year: Int? = null,
        /** The year it was given the prize. */
        val awardYear: Int? = null,
        val type: String? = null,
        val note: String? = null,
    )

    /** A film about the list. */
    @Serializable
    data class Companion(val youtubeId: String, val title: String, val forRank: Int? = null)

    @Serializable
    data class Seed(
        val id: String,
        val title: String,
        val curator: String,
        val blurb: String,
        val ordering: Ordering,
        val kind: String,
        val source: Source? = null,
        val logo: String? = null,
        val discoverRow: Boolean? = null,
        val brand: String? = null,
        val prose: Boolean? = null,
        val publishedYear: Int? = null,
        val companion: CuratedList.Companion? = null,
        val badge: String? = null,
    )

    val id: String get() = seed.id
    val title: String get() = seed.title
    val curator: String get() = seed.curator
    val blurb: String get() = seed.blurb
    val ordering: Ordering get() = seed.ordering
    val source: Source? get() = seed.source

    /** A file in "Lists/logos", to be drawn in one colour. */
    val logo: String? get() = seed.logo

    /** Shown as a row of its titles on Discover; the others share a row of tiles. */
    val isRow: Boolean get() = seed.discoverRow == true

    /** Each title comes with a text of its own. */
    val isProse: Boolean get() = seed.prose == true
    val published: Int? get() = seed.publishedYear
    val isOfShows: Boolean get() = seed.kind == "series"
    val companion: CuratedList.Companion? get() = seed.companion

    /** What a title that won the list's prize is said to have: "Golden Shell". */
    val badge: String? get() = seed.badge
    val isRegistry: Boolean get() = id == "national-film-registry"
    fun spine(imdb: String): Int? = spines[imdb]

    fun type(item: Item): String = item.type ?: if (isOfShows) "series" else "movie"

    /** The artwork is Stremio's, which has some for every IMDb title. */
    fun poster(item: Item): String = "https://images.metahub.space/poster/small/${item.imdb}/img"

    val backdrops: List<String> get() = head.map { backdrop(it.imdb) }

    /** registry.ts `cardBadge`: the place, the spine number, or the year of the prize. */
    fun badge(item: Item): String? = when (ordering) {
        Ordering.Ranked -> item.rank?.toString()
        Ordering.Spine -> spines[item.imdb]?.toString()
        Ordering.Awarded -> item.awardYear?.toString()
        Ordering.Unordered -> null
    }

    enum class Sort { Order, Title, Newest, Oldest }

    // Named, as the film about a list already has the usual name.
    companion object Statics {
        fun backdrop(imdb: String): String = "https://images.metahub.space/background/medium/$imdb/img"

        /** list-grid.tsx `sortItems`. */
        fun sorted(items: List<Item>, sort: Sort): List<Item> = when (sort) {
            Sort.Order -> items
            Sort.Title -> {
                val collator = Collator.getInstance()
                items.sortedWith { a, b -> collator.compare(a.title, b.title) }
            }
            Sort.Newest -> items.sortedByDescending { it.year ?: 0 }
            Sort.Oldest -> items.sortedBy { it.year ?: 0 }
        }
    }
}

/** What the Library of Congress says about a film in its registry (lib/film-registry). */
@Serializable
data class RegistryNote(
    val years: String? = null,
    val note: String? = null,
    val essay: Essay? = null,
    val crew: List<Credit>? = null,
) {
    @Serializable
    data class Essay(val by: String? = null, val url: String)

    @Serializable(with = CreditAsPair::class)
    data class Credit(val role: String, val names: List<String>)
}

/** The registry's file writes a credit as `["Director", ["John Ford"]]`. */
private object CreditAsPair : KSerializer<RegistryNote.Credit> {
    private val names = ListSerializer(String.serializer())
    override val descriptor: SerialDescriptor = JsonArray.serializer().descriptor

    override fun deserialize(decoder: Decoder): RegistryNote.Credit {
        val json = decoder as JsonDecoder
        val (role, who) = json.decodeSerializableValue(JsonArray.serializer())
        return RegistryNote.Credit(
            json.json.decodeFromJsonElement(String.serializer(), role),
            json.json.decodeFromJsonElement(names, who),
        )
    }

    override fun serialize(encoder: Encoder, value: RegistryNote.Credit) = error("The registry is only read")
}

/** A studio or a network with the size of its catalogue (tmdb-brands.ts), and pictures from it. */
@Serializable
data class Brand(
    @SerialName("i") val number: Int,
    @SerialName("n") val name: String,
    @SerialName("l") private val logoPath: String? = null,
    @SerialName("c") val country: String? = null,
    @SerialName("m") private val media: String,
    @SerialName("s") private val score: Double,
    @SerialName("k") val count: Int,
    /** "1975 to 2026" */
    @SerialName("y") val span: String,
    @SerialName("r") val rating: Double? = null,
    @SerialName("g") val genreIds: List<Int>,
    @SerialName("a") private val art: List<String>,
) {
    enum class Kind { Studio, Network }

    enum class Sort { Popular, Titles, Rated, Alpha }

    /** "movie" or "tv" */
    val kind: String get() = if (media == "t") "tv" else "movie"
    val id: String get() = "$kind-$number"
    val logo: String? get() = logoPath?.let { tmdbImage(it, "w300") }
    val pictures: List<String> get() = art.map { tmdbImage(it, "w342") }

    companion object {
        /** brands.tsx: those of a country, or with the words in their name, in one of four orders. */
        fun sorted(all: List<Brand>, sort: Sort, country: String? = null, text: String = ""): List<Brand> {
            val q = text.trim().lowercase()
            val list = all.filter { (country == null || it.country == country) && (q.isEmpty() || q in it.name.lowercase()) }
            return when (sort) {
                Sort.Popular -> list
                Sort.Titles -> list.sortedByDescending { it.count }
                Sort.Rated -> list.sortedWith(compareByDescending<Brand> { it.rating ?: 0.0 }.thenByDescending { it.score })
                Sort.Alpha -> {
                    val collator = Collator.getInstance()
                    list.sortedWith { a, b -> collator.compare(a.name, b.name) }
                }
            }
        }

        /** The countries most of them are from. */
        fun countries(all: List<Brand>): List<String> =
            all.mapNotNull { it.country }.groupingBy { it }.eachCount().entries.sortedByDescending { it.value }.take(10).map { it.key }
    }
}

/** A prize with its ceremony (awards-catalog.ts, award-tiles.tsx). */
@Serializable
data class Award(
    val type: String,
    /** As its tile and as its page call it. */
    val name: String,
    val sub: String,
    val title: String,
    val shorthand: String,
    /** One of them: "Oscar". */
    val label: String,
    val founded: Int,
    val categories: List<Category>,
    val filmKeys: List<String>,
    /** "#D4AF37" */
    val tint: String,
    /** A file in "Lists/awards". */
    val logo: String,
    /** An anime prize's own file of winners. */
    val file: String? = null,
) {
    @Serializable
    data class Category(val key: String, val name: String)

    val isAnime: Boolean get() = file != null
}

/** A category of awards.json: who was put up for it and who won. */
@Serializable
data class AwardBucket(val name: String, val entries: List<Entry>) {
    @Serializable
    data class Entry(
        val year: Int,
        val title: String? = null,
        val recipients: List<String>? = null,
        val won: Boolean? = null,
        val imdb: String? = null,
    )
}

/** A category of an anime ceremony's own file: its winners only. */
@Serializable
data class AnimeCategory(val name: String, val winners: List<Winner>) {
    @Serializable
    data class Winner(val year: Int, val title: String)
}

data class Registry(val notes: Map<String, RegistryNote>, val years: Map<String, Int>)

/** Reads the bundled lists, away from the main thread. */
class BundledLists(private val files: BundledFiles) {
    @Serializable
    private data class Index(val lists: List<Entry>) {
        @Serializable
        data class Entry(val id: String, val count: Int, val snapshotDate: String, val head: List<CuratedList.Item>)
    }

    @Serializable
    private data class Names(
        val lists: List<CuratedList.Seed> = emptyList(),
        val awards: List<Award> = emptyList(),
        val animeAwards: List<Award> = emptyList(),
    )

    @Serializable
    private data class Whole(val items: List<CuratedList.Item>)

    @Serializable
    private data class Spines(val spines: Map<String, Int>)

    @Serializable
    private data class Notes(val entries: Map<String, RegistryNote>)

    @Serializable
    private data class Inductions(val inductions: Map<String, Int>)

    @Serializable
    private data class Brands(val studio: List<Brand>, val network: List<Brand>)

    @Serializable
    private data class AnimeFile(val categories: Map<String, AnimeCategory>)

    @Serializable
    private data class AnimeId(val id: String? = null)

    @Volatile private var names: Names? = null

    @Volatile private var known: List<CuratedList>? = null

    @Volatile private var history = SoftReference<Map<String, Map<String, AwardBucket>>>(null)
    private val reading = Mutex()

    @Volatile private var prizes: PrizeBook? = null

    private suspend fun <T> read(block: () -> T): T = withContext(Dispatchers.IO) { block() }

    private fun seeds(): Names = names ?: (files.decode<Names>("lists.json") ?: Names()).also { names = it }

    /** Every list, in the released app's order. */
    suspend fun lists(): List<CuratedList> = known ?: read {
        val entries = files.decode<Index>("index.json")?.lists.orEmpty().associateBy { it.id }
        val spines = files.decode<Spines>("criterion-spine.json")?.spines.orEmpty()
        seeds().lists.mapNotNull { seed ->
            val entry = entries[seed.id]?.takeIf { it.head.isNotEmpty() } ?: return@mapNotNull null
            val numbered = if (seed.ordering == CuratedList.Ordering.Spine) spines else emptyMap()
            CuratedList(seed, entry.count, entry.snapshotDate, entry.head, numbered)
        }.also { known = it }
    }

    /** All of a list's titles; its first ones, should its file be missing. */
    suspend fun items(list: CuratedList): List<CuratedList.Item> {
        if (list.head.size >= list.count) return list.head
        return read { files.decode<Whole>("${list.id}.json")?.items.orEmpty().ifEmpty { list.head } }
    }

    suspend fun registry(): Registry = read {
        Registry(
            files.decode<Notes>("entries.json")?.entries.orEmpty(),
            files.decode<Inductions>("inductions.json")?.inductions.orEmpty(),
        )
    }

    suspend fun awards(): List<Award> = read { seeds().awards }

    /** The five ceremonies for anime, the best known first. */
    suspend fun animeAwards(): List<Award> = read { seeds().animeAwards }

    /** awards.json, by prize and category. It is four megabytes: read once though several ask, and let go of where memory is short. */
    suspend fun awardHistory(): Map<String, Map<String, AwardBucket>> =
        history.get() ?: reading.withLock {
            history.get() ?: read { files.decode<Map<String, Map<String, AwardBucket>>>("awards.json").orEmpty() }.also { history = SoftReference(it) }
        }

    /** What it has on each title. Small, and so kept. */
    suspend fun prizes(): PrizeBook = prizes ?: awardHistory().let { all ->
        withContext(Dispatchers.Default) { PrizeBook.from(all) }.also { if (all.isNotEmpty()) prizes = it }
    }

    /** An anime prize's winners, by category; `file` is [Award.file]. */
    suspend fun animeWinners(file: String): Map<String, AnimeCategory> = read { files.decode<AnimeFile>(file)?.categories.orEmpty() }

    /** The id of an anime by its plain name, where one is known. */
    suspend fun animeAwardIds(): Map<String, String?> =
        read { files.decode<Map<String, AnimeId?>>("anime-award-ids.json").orEmpty().mapValues { it.value?.id } }

    /** The best known ones, or with `all` every one there is. */
    suspend fun brands(kind: Brand.Kind, all: Boolean = false): List<Brand> = read {
        val brands = files.decode<Brands>(if (all) "brand-index.json" else "brand-index-top.json")
        (if (kind == Brand.Kind.Studio) brands?.studio else brands?.network).orEmpty()
    }
}
