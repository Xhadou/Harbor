package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.net.Inet6Address
import java.net.InetAddress

/**
 * Where a subtitle may come from (subtitles/provider-url.ts, provider-auth.ts). Providers and add-ons answer with
 * addresses of their choosing, so one that points into the viewer's own network is dropped, unless it is the very
 * add-on the viewer runs there.
 */
object SubtitleAddress {
    fun ipv4(host: String): List<Int>? {
        val p = host.split('.')
        if (p.size != 4 || !p.all { s -> s.length in 1..3 && s.all { it in '0'..'9' } }) return null
        val o = p.map { it.toInt() }
        return o.takeIf { all -> all.all { it <= 255 } }
    }

    private fun isPublicV4(o: List<Int>): Boolean {
        val (a, b, c) = o
        return when {
            a == 0 || a == 10 || a == 127 || a >= 224 -> false
            a == 100 -> b !in 64..127
            a == 169 -> b != 254
            a == 172 -> b !in 16..31
            a == 192 -> !(b == 168 || b == 0 || (b == 88 && c == 99))
            a == 198 -> !(b == 18 || b == 19 || (b == 51 && c == 100))
            a == 203 -> !(b == 0 && c == 113)
            else -> true
        }
    }

    /** Eight groups. Only ever given a literal, so nothing is looked up. */
    fun ipv6(host: String): List<Int>? {
        val v = bare(host)
        if (':' !in v || '%' in v || !v.all { it in "0123456789abcdef:." }) return null
        val a = runCatching { InetAddress.getByName(v) }.getOrNull() ?: return null
        val b = a.address.map { it.toInt() and 0xFF }
        // Java hands a mapped address back as the four of IPv4.
        val all = if (a is Inet6Address) b else List(10) { 0 } + listOf(0xFF, 0xFF) + b
        return List(8) { all[it * 2] * 256 + all[it * 2 + 1] }
    }

    private fun isPublicV6(s: List<Int>): Boolean {
        if (s.take(5).all { it == 0 } && s[5] == 0xFFFF) return isPublicV4(listOf(s[6] shr 8, s[6] and 0xFF, s[7] shr 8, s[7] and 0xFF))
        if (s[0] and 0xE000 != 0x2000 || s[0] == 0x2002) return false
        return !(s[0] == 0x2001 && (s[1] == 0x0DB8 || s[1] < 0x0200))
    }

    fun bare(host: String): String = JS.lowercased(host).removePrefix("[").removeSuffix("]")

    fun isPublic(host: String): Boolean {
        val h = bare(host).removeSuffix(".")
        if (h.isEmpty() || h == "localhost") return false
        if (listOf(".localhost", ".local", ".lan", ".internal", ".home.arpa").any(h::endsWith)) return false
        ipv4(h)?.let { return isPublicV4(it) }
        if (':' in h) return ipv6(h)?.let(::isPublicV6) ?: false
        return true
    }

    /** An http or https address with a host and no name or password in it. */
    private fun parts(raw: String): HttpUrl? {
        val scheme = raw.substringBefore("://", "").lowercase()
        if (scheme != "http" && scheme != "https") return null
        val authority = raw.substringAfter("://").takeWhile { it != '/' && it != '?' && it != '#' }
        if (authority.isEmpty() || '@' in authority || '\\' in authority) return null
        return raw.toHttpUrlOrNull()
    }

    fun isSafe(raw: String): Boolean = parts(raw)?.let { isPublic(it.host) } ?: false

    private fun isLocal(host: String): Boolean {
        val h = bare(host)
        if (h == "localhost" || h.endsWith(".localhost")) return true
        ipv4(h)?.let { o ->
            return o[0] == 0 || o[0] == 127 || o[0] == 10 || (o[0] == 169 && o[1] == 254) || (o[0] == 172 && o[1] in 16..31) || (o[0] == 192 && o[1] == 168)
        }
        val s = ipv6(h) ?: return false
        return isLoopback(h) || s[0] and 0xFFC0 == 0xFE80 || s[0] and 0xFE00 == 0xFC00
    }

    private fun isLoopback(host: String): Boolean {
        val h = bare(host)
        if (h == "localhost" || h.endsWith(".localhost")) return true
        ipv4(h)?.let { return it[0] == 127 }
        val s = ipv6(h) ?: return false
        return (s.take(7).all { it == 0 } && s[7] <= 1) || (s.take(5).all { it == 0 } && s[5] == 0xFFFF && s[6] shr 8 == 127)
    }

    /** Served by the same origin as the add-on the viewer installed from their own network. localhost, 127.x and ::1 count as one. */
    fun isLocalAddon(raw: String, addon: String): Boolean {
        val u = parts(raw) ?: return false
        val b = addon.toHttpUrlOrNull() ?: return false
        if (!isLocal(b.host) || u.scheme != b.scheme || u.port != b.port) return false
        return (isLoopback(u.host) && isLoopback(b.host)) || bare(u.host) == bare(b.host)
    }

    /** The one origin a provider's key is ever sent to. */
    fun isExactly(host: String, raw: String): Boolean {
        val u = parts(raw) ?: return false
        return u.scheme == "https" && u.host == host && u.port == 443
    }
}

/** The viewer's own keys for the providers that need one (Settings › Subtitles › Sources). Never printed. */
class SubtitleKeys(subdl: String? = null, subsource: String? = null, openSubtitles: String? = null) {
    val subdl: String? = clean(subdl)
    val subsource: String? = clean(subsource)
    val openSubtitles: String? = clean(openSubtitles)

    private fun clean(s: String?): String? = s?.let(JS::trim)?.takeIf { it.isNotEmpty() }

    override fun toString() = "SubtitleKeys"
    override fun equals(other: Any?) = other is SubtitleKeys && other.subdl == subdl && other.subsource == subsource && other.openSubtitles == openSubtitles
    override fun hashCode() = listOf(subdl, subsource, openSubtitles).hashCode()

    /** The request with its provider's key, which never goes to any other address. */
    fun signed(url: String, headers: Map<String, String>): SubtitleRequest {
        val h = LinkedHashMap(headers)
        var u = url
        if (subsource != null && SubtitleAddress.isExactly(SUBSOURCE_HOST, url)) h["X-API-Key"] = subsource
        if (subdl != null && SubtitleAddress.isExactly(SUBDL_HOST, url)) {
            val given = url.toHttpUrlOrNull()?.queryParameterNames.orEmpty().any { it.equals("api_key", true) }
            if (!given) {
                val at = url.indexOf('#').let { if (it < 0) url.length else it }
                val head = url.substring(0, at)
                u = head + (if ('?' in head) "&" else "?") + "api_key=" + encodeComponent(subdl) + url.substring(at)
            }
        }
        return SubtitleRequest(u, h)
    }

    companion object {
        const val SUBSOURCE_HOST = "api.subsource.net"
        const val SUBDL_HOST = "api.subdl.com"
    }
}

/** `encodeURIComponent`. */
internal fun encodeComponent(s: String): String = buildString {
    for (b in s.toByteArray()) {
        val c = (b.toInt() and 0xFF).toChar()
        if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c in "-_.!~*'()") append(c) else append('%').append(HEX[b.toInt() shr 4 and 15]).append(HEX[b.toInt() and 15])
    }
}

private const val HEX = "0123456789ABCDEF"
