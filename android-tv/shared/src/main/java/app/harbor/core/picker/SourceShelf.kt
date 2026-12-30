package app.harbor.core.picker

import app.harbor.core.debrid.SourceServices
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug

/** The sources found for the last videos: opened again within half an hour they are there at once (picker-cache.ts). */
class SourceShelf(private val now: () -> Long = System::currentTimeMillis) {
    /** What a search ended with, before the settings rank it. */
    data class Kept(
        /** By the addon's place. */
        val streams: Map<Int, List<AddonStream>>,
        val services: SourceServices,
        val failures: List<AddonAnswer>,
        val asked: List<String>,
    ) {
        internal val isEmpty: Boolean get() = services.library.isEmpty() && streams.values.all { it.isEmpty() }
    }

    /** Everything that would make the same search come out otherwise. */
    @ConsistentCopyVisibility
    data class Terms internal constructor(
        private val question: SourceQuestion, private val addons: List<String>, private val ranks: List<String>, private val services: List<DebridSlug>,
        private val addonOrder: Boolean,
    ) {
        constructor(question: SourceQuestion, addons: List<Addon>, services: List<DebridSlug>, choices: StreamChoices) :
            this(question, addons.map { "${it.id}|${it.base}" }, choices.priority, services, choices.addonOrder)
    }

    private class Entry(val kept: Kept, val terms: Terms, val at: Long)

    /** Oldest first. */
    private val all = LinkedHashMap<String, Entry>()

    @Synchronized fun put(kept: Kept, video: String, terms: Terms) {
        if (kept.isEmpty) return
        val now = now()
        all.values.removeAll { now - it.at > keeps }
        all.remove(video)
        all[video] = Entry(kept, terms, now)
        if (all.size > most) all.remove(all.keys.first())
    }

    @Synchronized fun get(video: String, terms: Terms): Kept? = all[video]?.takeIf { it.terms == terms && now() - it.at <= keeps }?.kept
    @Synchronized fun drop(video: String) { all.remove(video) }
    @Synchronized fun clear() = all.clear()
    val count: Int @Synchronized get() = now().let { now -> all.values.count { now - it.at <= keeps } }

    private companion object {
        const val most = 80
        const val keeps = 30 * 60 * 1000L
    }
}
