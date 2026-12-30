package app.harbor.core.streams

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import java.util.TimeZone

// Reading the files scripts/native-stream-goldens.mjs wrote from what the TypeScript produced.

operator fun JsonElement.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)
operator fun JsonElement.get(index: Int): JsonElement? = (this as? JsonArray)?.getOrNull(index)
internal fun JsonElement?.list(): List<JsonElement> = this!!.jsonArray
internal fun JsonElement?.texts(): List<String> = list().map { it.string!! }
internal fun JsonElement?.ints(): List<Int> = list().map { it.int!! }
internal fun JsonElement?.doubles(): List<Double> = list().map { it.double!! }

/** Collects what differs, so one run shows them all. */
class Differences {
    private val found = mutableListOf<String>()
    var checked = 0
        private set

    fun check(what: String, got: Any?, want: Any?) {
        checked++
        if (got != want) found += "$what: expected $want, got $got"
    }

    fun add(problem: String) {
        found += problem
    }

    fun none() {
        if (found.isNotEmpty()) throw AssertionError("${found.size} differ:\n" + found.take(12).joinToString("\n"))
    }
}

object Golden {
    /** Android 9 has no Georgian capitals yet: Unicode got them the year it came out. */
    fun unknown(text: String): Boolean = Character.getType(0x1C90) == Character.UNASSIGNED.toInt() && text.any { it in '\u1C90'..'\u1CBF' }

    /** The fixed moment the goldens were made at, and the zone: UTC. */
    val clock = StreamClock(1_797_940_800_000, 2026, TimeZone.getTimeZone("UTC"))

    /** The stream a golden entry describes: its addon is given by position in the file's table. */
    fun stream(j: JsonElement, addons: List<JsonElement>): AddonStream {
        val s = AddonStream.of(j)
        val addon = addons.getOrNull(j["a"].int ?: return s)!!
        return s.copy(addonId = addon[0].string!!, addonName = addon[1].string!!)
    }

    /** The first difference between two JSON values, or null. Numbers are compared as numbers. */
    fun difference(want: JsonElement?, got: JsonElement?, path: String = ""): String? {
        if (want is JsonObject && got is JsonObject) {
            return (want.keys + got.keys).sorted().firstNotNullOfOrNull { difference(want[it], got[it], "$path.$it") }
        }
        if (want is JsonArray && got is JsonArray && want.size == got.size) {
            return want.indices.firstNotNullOfOrNull { difference(want[it], got[it], "$path[$it]") }
        }
        val same = if (want.double != null) want.double == got.double else want == got
        return if (same) null else "$path: expected $want, got $got"
    }

    /** What the script writes for a parsed stream: only fields that differ from their default. */
    internal fun fields(p: ParsedStream): JsonObject = buildJsonObject {
        fun set(k: String, v: String?) { if (v != null) put(k, v) }
        fun set(k: String, v: Number?) { if (v != null) put(k, v) }
        fun set(k: String, v: Boolean) { if (v) put(k, true) }
        fun set(k: String, v: Map<DebridSlug, Boolean>) { if (v.isNotEmpty()) put(k, buildJsonObject { v.forEach { put(it.key.name, it.value) } }) }
        put("parsedTitle", p.parsedTitle)
        set("episodeTitle", p.episodeTitle)
        put("resolution", p.resolution.text)
        set("hdrFormat", p.hdrFormat?.text)
        put("codec", p.codec.text)
        put("source", p.source.text)
        put("audio", buildJsonObject {
            put("codec", p.audio.codec.text)
            put("channels", p.audio.channels)
            p.audio.bitDepth?.let { put("bitDepth", it) }
        })
        if (p.audioLanguages.isNotEmpty()) put("audioLanguages", buildJsonArray { p.audioLanguages.forEach { add(JsonPrimitive(it)) } })
        set("size", p.size)
        set("seeders", p.seeders)
        set("cached", p.cached)
        set("cacheVerified", p.cacheVerified)
        set("inLibrary", p.inLibrary)
        set("container", p.container?.name)
        set("releaseGroup", p.releaseGroup)
        set("releaseGroupNormalized", p.releaseGroupNormalized)
        set("remux", p.remux)
        set("edition", p.edition)
        set("year", p.year)
        p.yearRange?.let { put("yearRange", buildJsonArray { it.forEach { y -> add(JsonPrimitive(y)) } }) }
        set("season", p.season)
        set("episode", p.episode)
        set("episodeEnd", p.episodeEnd)
        set("seasonPack", p.seasonPack)
        set("discIndex", p.discIndex)
        set("repackIteration", p.repackIteration.takeIf { it != 0.0 })
        set("proper", p.proper)
        set("hardcoded", p.hardcoded)
        set("animeHash", p.animeHash)
        set("scamScore", p.scamScore.takeIf { it != 0 })
    }
}

/** The corpus the goldens refer to by position, read and parsed once. */
object CorpusFixture {
    val file: JsonElement by lazy { Fixtures.json("streams-parse") }
    val raw: List<AddonStream> by lazy { file["streams"].list().map { Golden.stream(it, file["addons"].list()) } }
    val parsed: List<ParsedStream> by lazy { raw.mapIndexed { i, s -> StreamParser.parse(s).copy(ordinal = i) } }
}
