package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.tv.addonUrl
import java.text.Collator
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The AIOStatus addon among the profile's own (`AddonRanking.isStatusOnly`). Its address may hold keys. */
class StatusAddon(val name: String, val base: String, val catalogs: List<Catalog> = emptyList()) {
    class Catalog(val type: String, val id: String, val browsable: Boolean = true)
}

/** How long the viewer's subscriptions still run, as their AIOStatus addon tells it (streams/aiostatus.ts). */
data class ServiceHealth(val addon: String, val services: List<Service>) {
    enum class Status { active, expiring, expired, unknown }

    data class Service(
        val id: String,
        val name: String,
        val slug: DebridSlug? = null,
        val status: Status = Status.unknown,
        val daysLeft: Int? = null,
        val quotaUsedPercent: Int? = null,
        /** The addon's own line about it. */
        val line: String = "",
    )

    operator fun get(slug: DebridSlug): Service? = services.firstOrNull { it.slug == slug }
    val troubled: Int get() = services.count { it.status == Status.expiring || it.status == Status.expired }

    companion object {
        private suspend fun DebridHttp.getObject(url: String): JsonObject? = try {
            send(DebridRequest("GET", url, emptyMap())).takeIf { it.ok }?.json.obj
        } catch (_: DebridFailure) {
            null
        }

        /** Null without such an addon. */
        suspend fun read(addon: StatusAddon?, http: DebridHttp): ServiceHealth? {
            if (addon == null) return null
            class Found(val id: String, val name: String?, val type: String)
            val catalogs = if (addon.catalogs.isEmpty()) listOf(StatusAddon.Catalog("other", "debridstatus_catalog")) else addon.catalogs.filter { it.browsable }
            val found = mutableListOf<Found>()
            for (c in catalogs) {
                val body = http.getObject(addonUrl(addon.base, "catalog/${c.type.queryEncoded}/${c.id.queryEncoded}.json")) ?: continue
                for (m in body["metas"].list.orEmpty()) {
                    val id = m["id"].text
                    if (!id.isNullOrEmpty() && found.none { it.id == id }) found += Found(id, m["name"].text?.trim(), c.type)
                }
            }
            val services = coroutineScope {
                found.map { m ->
                    async {
                        http.getObject(addonUrl(addon.base, "stream/${m.type.queryEncoded}/${m.id.queryEncoded}.json"))?.get("streams")[0]?.let {
                            parse(it, m.id).copy(name = m.name?.ifEmpty { null } ?: m.id.replace(prefix, ""), slug = slugOf(m.id))
                        }
                    }
                }.awaitAll().filterNotNull()
            }.sortedWith(compareBy(Collator.getInstance()) { it.name }).toMutableList()
            if (services.none { it.slug != null }) {
                // Some say it as sources of any title at all.
                for (path in listOf("movie/tt0111161", "series/tt0944947")) {
                    var any = false
                    for (stream in http.getObject(addonUrl(addon.base, "stream/$path.json"))?.get("streams").list.orEmpty()) {
                        val slug = named(textOf(stream))
                        if (slug == null || services.any { it.slug == slug }) continue
                        services += parse(stream, "ds:${slug.name}").copy(name = slug.serviceName, slug = slug)
                        any = true
                    }
                    if (any) break
                }
            }
            return ServiceHealth(addon.name, services)
        }

        private val prefix = Regex("^[A-Za-z]+:")

        private fun textOf(s: JsonElement) = "${s["name"].text.orEmpty()}\n${s["title"].text.orEmpty()}\n${s["description"].text.orEmpty()}"

        private fun slugOf(id: String): DebridSlug? = when (id.removePrefix("ds:").lowercase()) {
            "premiumize" -> DebridSlug.pm
            "realdebrid", "real-debrid", "rd" -> DebridSlug.rd
            "torbox" -> DebridSlug.tb
            "alldebrid", "all-debrid", "ad" -> DebridSlug.ad
            "debridlink", "debrid-link", "dl" -> DebridSlug.dl
            else -> null
        }

        private val names = listOf(
            Regex("\\bpremiumize\\b") to DebridSlug.pm, Regex("\\breal[\\s-]?debrid\\b") to DebridSlug.rd, Regex("\\btorbox\\b") to DebridSlug.tb,
            Regex("\\ball[\\s-]?debrid\\b") to DebridSlug.ad, Regex("\\bdebrid[\\s-]?link\\b") to DebridSlug.dl,
        )

        private fun named(text: String): DebridSlug? = text.lowercase().let { t -> names.firstOrNull { it.first.containsMatchIn(t) }?.second }

        private fun words(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)
        private val daysLeft = words("Days?\\s+left[\\s:]+(-?[0-9]+)")
        private val leftDays = words("(-?[0-9]{1,4})\\s*days?\\s+(?:left|remaining)")
        private val percent = Regex("([0-9]{1,3})\\s*%")
        private val expired = words("[\uD83D\uDD34\u26D4\u2717\u274C]|\\bEXPIRED\\b|\\bINACTIVE\\b|\\bSUSPENDED\\b|NOT[\\s_-]*PREMIUM")
        private val expiring = words("\uD83D\uDFE1|\\bEXPIRING\\b")
        private val active = words("[\uD83D\uDFE2\u2705]|\\bACTIVE\\b|\\bPREMIUM\\b")
        private val lines = Regex("\\r\\n|[\\n\\r\\u000B\\u000C\\u0085\\u2028\\u2029]")

        internal fun parse(stream: JsonElement, id: String): Service {
            val text = textOf(stream)
            // Years ahead is some other number: Premiumize's points, say.
            val days = (daysLeft.find(text) ?: leftDays.find(text))?.groupValues?.get(1)?.toIntOrNull()?.takeIf { it in 0..2000 }
            val status = when {
                expired.containsMatchIn(text) -> Status.expired
                expiring.containsMatchIn(text) || (days != null && days <= 7) -> Status.expiring
                active.containsMatchIn(text) || days != null -> Status.active
                else -> Status.unknown
            }
            val line = listOf(stream["name"].text, stream["title"].text).firstNotNullOfOrNull { t -> t?.split(lines)?.firstOrNull { it.trim().length > 2 } }
            return Service(id, id, null, status, days, percent.find(text)?.groupValues?.get(1)?.toIntOrNull(), line ?: text.trim().take(100))
        }
    }
}
