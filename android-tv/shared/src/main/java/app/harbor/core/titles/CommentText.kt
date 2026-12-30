package app.harbor.core.titles

import java.net.URI

/**
 * What someone wrote, as runs of text. AniList sends HTML by strangers: only its words, its emphasis and
 * its http links are taken over, a picture or a video becomes a link to it, and nothing else of it is kept.
 */
data class CommentText(val runs: List<Run>) {
    data class Run(
        val text: String, val bold: Boolean = false, val italic: Boolean = false, val struck: Boolean = false,
        val code: Boolean = false, val quoted: Boolean = false, val spoiler: Boolean = false, val link: String? = null,
    )

    val plain: String get() = runs.joinToString("") { it.text }
    val hidesSome: Boolean get() = runs.any { it.spoiler }

    companion object {
        /** Trakt's words are plain but for what stands between [spoiler] and [/spoiler]. */
        fun plain(words: String): CommentText {
            val t = words.trim()
            val out = mutableListOf<Run>()
            var at = 0
            for (m in Regex("\\[spoiler](.*?)\\[/spoiler]", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)).findAll(t)) {
                if (at < m.range.first) out.add(Run(t.substring(at, m.range.first)))
                if (m.groupValues[1].isNotEmpty()) out.add(Run(m.groupValues[1], spoiler = true))
                at = m.range.last + 1
            }
            if (at < t.length || out.isEmpty()) out.add(Run(t.substring(at)))
            return CommentText(out)
        }

        fun html(html: String): CommentText {
            val out = mutableListOf<Run>()
            val open = mutableListOf<Pair<String, Run>>()
            var now = Run("")
            var skipping: String? = null
            var at = 0

            fun breaks(n: Int) {
                if (out.isEmpty()) return
                val ending = out.last().text.reversed().takeWhile { it == '\n' }.length
                if (ending < n) out.add(now.copy(text = "\n".repeat(n - ending), link = null))
            }
            fun say(raw: String) {
                if (skipping != null) return
                var t = unescaped(raw).replace(Regex("[ \\t\\r\\n]+"), " ")
                if (out.isEmpty() || out.last().text.lastOrNull()?.isWhitespace() == true) t = t.trimStart(' ')
                if (t.isEmpty()) return
                val r = now.copy(text = t)
                if (out.isNotEmpty() && out.last().copy(text = "") == r.copy(text = "")) out[out.lastIndex] = out.last().copy(text = out.last().text + t)
                else out.add(r)
            }
            fun link(address: String?): String? {
                val a = address?.let { unescaped(it).trim() } ?: return null
                val u = runCatching { URI(a) }.getOrNull() ?: return null
                return a.takeIf { u.scheme?.lowercase() in listOf("http", "https") && !u.host.isNullOrEmpty() }
            }

            while (true) {
                val lt = html.indexOf('<', at)
                if (lt < 0) break
                say(html.substring(at, lt))
                val gt = html.indexOf('>', lt)
                if (gt < 0) { at = html.length; break }
                val tag = html.substring(lt + 1, gt)
                at = gt + 1
                val closing = tag.startsWith("/")
                val name = tag.trimStart('/').takeWhile { it.isLetterOrDigit() }.lowercase()
                val s = skipping
                if (s != null) {
                    if (closing && name == s) skipping = null
                    continue
                }
                if (name in listOf("script", "style", "svg", "iframe", "object", "form")) {
                    if (!closing && !tag.endsWith("/")) skipping = name
                    continue
                }
                when (name) {
                    "br" -> { out.add(now.copy(text = "\n", link = null)); continue }
                    "img", "video", "source" -> {
                        val to = if (closing) null else link(attribute("src", tag))
                        if (to != null) {
                            val space = if (out.lastOrNull()?.text?.lastOrNull()?.isWhitespace() == false) " " else ""
                            out.add(now.copy(text = space + to, link = to))
                        }
                        continue
                    }
                    "p", "div", "blockquote", "ul", "ol", "pre", "h1", "h2", "h3", "h4", "h5", "center" -> breaks(if (name == "div") 1 else 2)
                    "li" -> { breaks(1); if (!closing) say("• "); continue }
                    "hr" -> { breaks(2); continue }
                }
                if (closing) {
                    val i = open.indexOfLast { it.first == name }
                    if (i >= 0) {
                        now = open[i].second
                        while (open.size > i) open.removeAt(open.lastIndex)
                    }
                } else if (!tag.endsWith("/")) {
                    open.add(name to now)
                    now = when (name) {
                        "b", "strong", "h1", "h2", "h3", "h4", "h5" -> now.copy(bold = true)
                        "i", "em" -> now.copy(italic = true)
                        "del", "s", "strike" -> now.copy(struck = true)
                        "code", "pre" -> now.copy(code = true)
                        "blockquote" -> now.copy(quoted = true)
                        "a" -> now.copy(link = link(attribute("href", tag)))
                        "span" -> if (attribute("class", tag)?.contains("spoiler") == true) now.copy(spoiler = true) else now
                        else -> now
                    }
                }
            }
            say(html.substring(at))
            while (out.isNotEmpty() && out.last().text.isBlank()) out.removeAt(out.lastIndex)
            if (out.isNotEmpty()) out[out.lastIndex] = out.last().copy(text = out.last().text.trimEnd())
            return CommentText(out)
        }

        private fun attribute(name: String, tag: String): String? {
            val m = Regex("\\s$name\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", RegexOption.IGNORE_CASE).find(tag) ?: return null
            return (1..3).firstNotNullOfOrNull { m.groups[it]?.value }
        }

        private val names = mapOf(
            "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ", "hellip" to "…", "mdash" to "—",
            "ndash" to "–", "lsquo" to "‘", "rsquo" to "’", "ldquo" to "“", "rdquo" to "”",
        )

        fun unescaped(s: String): String {
            if ('&' !in s) return s
            return Regex("&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);").replace(s) { m ->
                val e = m.groupValues[1]
                if (!e.startsWith("#")) return@replace names[e] ?: m.value
                val hex = e.getOrNull(1)?.lowercaseChar() == 'x'
                val code = e.drop(if (hex) 2 else 1).toIntOrNull(if (hex) 16 else 10)
                if (code != null && Character.isValidCodePoint(code) && code !in 0xD800..0xDFFF) String(Character.toChars(code)) else ""
            }
        }
    }
}
