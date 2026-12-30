package app.harbor.core.picker

import app.harbor.core.debrid.SourceServices
import app.harbor.core.debrid.TorrentRules
import app.harbor.core.streams.AddonRanking
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.CustomStreamFilters
import app.harbor.core.streams.MediaKind
import app.harbor.core.streams.PipelineInput
import app.harbor.core.streams.ScoreOptions
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamClock
import app.harbor.core.streams.StreamModes
import app.harbor.core.streams.StreamPipeline
import app.harbor.core.streams.Tier
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.tv.addonUrl
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** What one addon said to the search for sources. */
data class AddonAnswer(
    val place: Int,
    /** The addon's own id, and its name. */
    val id: String,
    val name: String,
    val streams: List<AddonStream> = emptyList(),
    val failure: Failure? = null,
) {
    enum class Failure { timedOut, refused, unreachable }
}

/** The sources found so far as the settings rank them, with what was left out and why. */
data class FoundSources(
    /** Best first, pages elsewhere among them. */
    val all: List<ScoredStream> = emptyList(),
    val primary: ScoredStream? = null,
    /** How many came in, and why the checks let some go. */
    val raw: Int = 0,
    val dropped: List<String> = emptyList(),
    val flagged: List<FlaggedSource> = emptyList(),
    /** A filter of the settings matched nothing, so everything is shown. */
    val fellBack: Boolean = false,
    /** Before the filters of the settings narrowed it: where the source of last time is looked for. */
    val unfiltered: List<ScoredStream> = emptyList(),
    val tally: SourceTally = SourceTally(),
) {
    /** The ones that start by themselves: a page elsewhere never does. */
    val playable: List<ScoredStream> get() = all.filter { !it.stream.opensPage && !PickTrouble.isNzb(it.stream) }
}

/** A source the trust checks left out, and their reason as they gave it. */
data class FlaggedSource(val source: ScoredStream, val reason: String)

/** Asks the installed addons for sources. */
class AddonClient(private val http: HTTPClient) {
    /** `asked`: the ids of the addons that are asked; `answers` asks them once it is collected. */
    class Search internal constructor(val asked: List<String>, val answers: Flow<AddonAnswer>)

    /**
     * The addons one after another as they answer; it ends when all have, or have had their time.
     * `ahead` may have asked some already.
     */
    fun answers(addons: List<Addon>, question: SourceQuestion, choices: StreamChoices, ahead: AnswersAhead? = null): Search {
        val ranker = AddonRanking.resolveRanks(addons.map { it.ranked }, choices.priority)
        val asked = addons.withIndex().mapNotNull { (i, addon) -> question.plan(addon)?.let { Triple(i, addon, it) } }
        val answers = channelFlow {
            for ((i, addon, plan) in asked) launch {
                val place = ranker?.rank(i, addon.ranked) ?: if (choices.addonOrder) i else null
                send(
                    try {
                        val body = ahead?.take(address(addon, plan)) ?: body(addon, plan, choices)
                        AddonAnswer(i, addon.id, addon.name, RankedSources.read(body, addon, place?.toDouble()))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        val failure = if (e is TimedOut) AddonAnswer.Failure.timedOut else if (e is Unreachable) AddonAnswer.Failure.unreachable else AddonAnswer.Failure.refused
                        AddonAnswer(i, addon.id, addon.name, failure = failure)
                    },
                )
            }
        }
        return Search(asked.map { it.second.id }, answers.flowOn(Dispatchers.Default))
    }

    /** Asks the addons for a video that may be played next, and leaves what they say with `ahead`. */
    fun askAhead(addons: List<Addon>, question: SourceQuestion, choices: StreamChoices, ahead: AnswersAhead, keeps: Long? = null) {
        for (addon in addons) {
            val plan = question.plan(addon) ?: continue
            ahead.begin(address(addon, plan), keeps) { body(addon, plan, choices) }
        }
    }

    /**
     * The addons' sources for `id`, each carrying its addon's place in the profile's order. An
     * addon that hasn't answered in time gives none.
     */
    suspend fun addonStreams(addons: List<Addon>, type: String, id: String, choices: StreamChoices): List<AddonStream> =
        answers(addons, SourceQuestion(type, listOf(id)), choices).answers.toList().sortedBy { it.place }.flatMap { it.streams }

    private fun address(addon: Addon, plan: SourceQuestion.Plan): String =
        (listOf(addon.base) + plan.asks.flatMap { listOf(it.id) + it.types } + plan.others).joinToString("|")

    private class TimedOut : Exception()

    private suspend fun body(addon: Addon, plan: SourceQuestion.Plan, choices: StreamChoices): JsonElement {
        val wait = AddonRanking.wait(addon.ranked, choices.addonTimeout)

        // The connection is given a little longer, so that an addon too slow is said to be that and not unreachable.
        suspend fun ask(type: String, id: String): List<JsonElement> = withTimeoutOrNull((wait * 1000).toLong()) {
            http.getObject(addonUrl(addon.base, "stream/$type/$id.json"), patience = wait + 1)["streams"].array.orEmpty()
        } ?: throw TimedOut()

        suspend fun whole(a: SourceQuestion.Ask): List<JsonElement> {
            val first = ask(a.types[0], a.id)
            if (first.isNotEmpty() || a.types.size < 2) return first
            return coroutineScope {
                a.types.drop(1).map { type -> async { orElse(emptyList()) { ask(type, a.id) } } }.awaitAll().firstOrNull { it.isNotEmpty() }.orEmpty()
            }
        }

        var failure: Exception? = null
        var found = coroutineScope {
            plan.asks.map { a -> async { orElse(emptyList(), { failure = it }) { whole(a) } } }.awaitAll().flatten()
        }
        // An addon may list a show under one of its other numbers only.
        if (found.isEmpty() && failure == null) {
            for (id in plan.others) {
                found = orElse(emptyList(), { failure = it }) { ask(plan.asks[0].types[0], id) }
                if (found.isNotEmpty()) break
            }
        }
        failure?.let { if (found.isEmpty()) throw it }
        return JsonObject(mapOf("streams" to JsonArray(found)))
    }

    /** What `work` gives, or `other` when it fails. Being stopped is no failure. */
    private suspend fun <T> orElse(other: T, failed: (Exception) -> Unit = {}, work: suspend () -> T): T =
        try { work() } catch (e: CancellationException) { throw e } catch (e: Exception) { failed(e); other }
}

/** Sources as the picker lists them: each answer read as the released app reads it, then ranked by StreamPipeline. */
object RankedSources {
    /** One addon's `{streams: [...]}`, each stream labelled with the addon and its place in the answer. */
    fun read(body: JsonElement, addon: Addon, priority: Double? = null): List<AddonStream> =
        body.at("streams").array.orEmpty().mapIndexedNotNull { i, raw ->
            if (raw !is JsonObject) return@mapIndexedNotNull null
            AddonStream.of(raw).copy(
                addonId = addon.id.ifEmpty { addon.base }, addonName = addon.name, addonUrl = addon.base, addonReturnIdx = i.toDouble(), addonPriority = priority,
            )
        }

    /**
     * What the app can open itself: a link, a YouTube video, and a torrent where they are switched
     * on. Not a page elsewhere.
     */
    fun playable(s: AddonStream, torrents: Boolean = false): Boolean = s.sourceKey?.let { torrents || !it.startsWith("torrent:") } == true

    /**
     * `streams` as the profile's settings rank and narrow them, best first. With a debrid service
     * every torrent is kept, as the service can fetch it. `pages`: with what opens in a browser only.
     */
    fun rank(
        streams: List<AddonStream>, asked: StreamChoices.Asked, choices: StreamChoices, torrents: TorrentRules = TorrentRules(),
        services: SourceServices = SourceServices(), pages: Boolean = false, clock: StreamClock = StreamClock.system,
    ): List<ScoredStream> = found(streams, asked, choices, torrents, services, clock = clock).let { if (pages) it.all else it.playable }

    /**
     * `streams` as the settings rank them, with everything a page to pick from asks. `services`: those the
     * profile has a key for, with what they hold; a torrent one of them holds or could fetch is shown as well.
     * It reads every source: not on the main thread.
     */
    fun found(
        streams: List<AddonStream>, asked: StreamChoices.Asked, choices: StreamChoices, torrents: TorrentRules = TorrentRules(),
        services: SourceServices = SourceServices(), mode: String? = null, unchecked: Boolean = false, clock: StreamClock = StreamClock.system,
    ): FoundSources {
        val fetched = services.slugs.isNotEmpty()
        val raw = streams.size + services.library.size
        val shown = streams.filter { it.opensPage || PickTrouble.isNzb(it) || playable(it, torrents.enabled || fetched) }
        if (shown.isEmpty() && services.library.isEmpty()) return FoundSources(raw = raw)
        val facts = asked.facts
        val result = StreamPipeline.run(
            services.library, shown,
            PipelineInput(
                trust = (if (unchecked) choices.copy(safety = StreamChoices.Safety.off) else choices).trust(asked),
                score = ScoreOptions(
                    activeDebrids = services.slugs, preferredLanguages = choices.languages.ifEmpty { null }, bandwidthMbps = choices.bandwidth,
                    releaseDate = facts?.released, mediaKind = if (asked.type == "movie") MediaKind.movie else MediaKind.series,
                    runtimeMinutes = facts?.runtime, preferAddonId = facts?.originId, preferredReleaseGroup = facts?.group, respectAddonOrder = choices.addonOrder,
                ),
                debrids = services.holdings, isAnime = facts?.isAnime ?: false, animeAbsoluteEpisode = facts?.absolute, animeEpisodeAliases = facts?.aliases,
                animeEpisodeCoordinates = facts?.coordinates, animeSplitPart = facts?.splitPart, priorityActive = choices.priority.isNotEmpty(),
            ),
            clock,
        )
        fun usable(s: ScoredStream) = !s.parsed.playsFromPeers || fetched || torrents.allows(s.parsed)
        val listed = StreamModes.filter(result.picker.all.filter(::usable), mode)
        val all = choices.narrowed(listed)
        return FoundSources(
            all = all,
            primary = result.picker.primary?.takeIf { it in all } ?: all.firstOrNull { SourceTable.isCachedAnywhere(it.parsed) } ?: all.firstOrNull(),
            raw = raw, dropped = result.rejected.map { it.reason },
            flagged = result.rejected.map { FlaggedSource(ScoredStream(it.stream, 0.0, emptyList(), Tier.rough), it.reason) }
                .filter { !it.source.stream.opensPage && usable(it.source) },
            fellBack = choices.filter != null && listed.isNotEmpty() && listed.none { CustomStreamFilters.matches(it.parsed, choices.filter) },
            unfiltered = listed, tally = SourceTally.of(services.library + streams, result.picker.all),
        )
    }
}
