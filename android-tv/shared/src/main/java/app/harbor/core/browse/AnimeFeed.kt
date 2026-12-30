package app.harbor.core.browse

/**
 * The Anime page as one loader: its own rows, the addons' anime catalogues, then what the profile put
 * there itself (pinned catalogues, collections). A child's is the kids' shelves.
 */
fun Browsing.anime(
    page: AnimePage, client: CatalogueClient, addons: List<AddonCatalogue> = emptyList(), own: List<RowSpec> = emptyList(),
    seen: SeenTitles = SeenTitles(),
): RowsLoader {
    if (isKid) return kids()
    val rows = page.rows().map { r ->
        RowSpec(r.key, r.title, ranked = r.ranked, repeats = r.repeats, pages = r.pages, pool = r.pool.orEmpty(), fetch = r.load)
    }
    // An addon's row by the name of one that is here already is that row.
    val names = rows.mapTo(HashSet()) { AddonCatalogue.plainName(it.title) }
    val extra = addons.filter { names.add(AddonCatalogue.plainName(it.name)) }.map { c ->
        val pages = CataloguePages(client, c)
        RowSpec("addon:${c.key}", c.name, addon = c.addon, repeats = true) { n ->
            val got = pages.page(n)
            if (c.isAnime(got)) got.filter { !options.hideAdult || !AdultText.matches(it.name) } else emptyList()
        }
    }
    return RowsLoader(
        rows + extra + held(own), RowRules(repeats = RowRules.Repeats.Franchise, least = 1, most = 80, fullPage = 12, mostPages = 5, leastPage = 12, fill = 12),
        hero = { page.hero(seen::has) },
    )
}
