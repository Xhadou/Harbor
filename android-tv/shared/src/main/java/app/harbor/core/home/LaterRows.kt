package app.harbor.core.home

/* Home's rows beside the curated and the addons' ones. The anime and language rows themselves are in
 * HomeRows.kt; these are the rules for where they stand. */

object LaterHome {
    fun isLater(id: String): Boolean = id == MyList.ROW || listOf("arabic-", "russian-", "anime-", "because-").any { id.startsWith(it) }
}
