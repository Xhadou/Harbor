package app.harbor.core.browse

import app.harbor.core.data.AwardBucket

/**
 * What the app's file of prizes has on each title, small enough to be kept: the file itself is four
 * megabytes, and a title's page asks for one title of its thousands.
 */
class PrizeBook private constructor(private val titles: Map<String, Array<Line>>) {
    private class Line(val prize: String, val category: String, val year: Int, val won: Boolean, val people: List<String>)

    /** By prize, in the file's order: what the title won or was up for within a year of `year`. */
    fun of(title: String, year: Int?): Map<String, List<TitleAward.Entry>> {
        val out = LinkedHashMap<String, MutableList<TitleAward.Entry>>()
        for (l in titles[Awards.plain(title)].orEmpty()) {
            if (year != null && Math.abs(l.year - year) > 1) continue
            out.getOrPut(l.prize) { mutableListOf() }.add(TitleAward.Entry(l.category, l.year, l.won, l.people))
        }
        return out
    }

    companion object {
        fun from(all: Map<String, Map<String, AwardBucket>>): PrizeBook {
            val titles = HashMap<String, MutableList<Line>>()
            // The same few thousand titles and names come up again and again.
            val plain = HashMap<String, String>()
            val names = HashMap<String, String>()
            for ((prize, buckets) in all) {
                for (b in buckets.toSortedMap().values) {
                    for (e in b.entries) {
                        val t = e.title ?: continue
                        val key = plain.getOrPut(t) { Awards.plain(t) }.ifEmpty { null } ?: continue
                        val people = e.recipients?.map { names.getOrPut(it) { it } }.orEmpty()
                        titles.getOrPut(key) { mutableListOf() }.add(Line(prize, b.name, e.year, e.won != false, people))
                    }
                }
            }
            return PrizeBook(titles.mapValuesTo(HashMap(titles.size * 2)) { it.value.toTypedArray() })
        }
    }
}
