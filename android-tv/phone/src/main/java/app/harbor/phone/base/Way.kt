package app.harbor.phone.base

import app.harbor.core.home.Because
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.phone.player.PlaybackRequest
import app.harbor.tv.Meta

/** What a press on Search in the bar does: its page as it was left, or its field with the keyboard up. */
enum class SearchPress {
    Page, Field;

    companion object {
        /** Whoever scrolled down and goes for the glass wants to type; so does whoever presses it on its own page. */
        fun of(from: PhoneTab, deep: Boolean, shrunk: Boolean): SearchPress = if (shrunk || (from == PhoneTab.Search && !deep)) Field else Page
    }
}

/** Where in the app someone is: the tab, how far each tab was gone into, and what lies over them. */
class Way {
    var tab by mutableStateOf(PhoneTab.Home)
        private set
    private val ways = mutableStateMapOf<PhoneTab, List<Step>>()
    val steps: Map<PhoneTab, List<Step>> get() = ways

    /** Goes up for a tab whose first page is to go to its top. */
    val tops = mutableStateMapOf<PhoneTab, Int>()

    /** Search is to put the caret in its field; it does so and takes this back. */
    var wantsKeys by mutableStateOf(false)
    /** Settings, over whatever is open. */
    var settings by mutableStateOf<SettingsOpening?>(null)
    /** The sources of a video, over whatever is open. */
    var sources by mutableStateOf<SourcesRequest?>(null)
    var editing by mutableStateOf<CollectionDraft?>(null)
    /** A row's titles as swipeable cards over the open tab. */
    var deck by mutableStateOf<CardDeck?>(null)
    var deckSource: DeckSource? = null
        private set
    val posters = Posters()

    /** False where the title isn't among the row's any more. */
    fun deals(source: DeckSource, id: String): Boolean {
        deck = CardDeck.of(source.titles(), id, source.row) ?: return false
        deckSource = source
        return true
    }
    fun closeDeck() { deck = null; deckSource = null }
    private var up by mutableStateOf<PlaybackRequest?>(null)
    /** The film whose page is up. Whoever takes the page away ends the film with it. */
    var film: PlaybackRequest?
        get() = up
        set(next) { val was = up; up = next; if (was != null && next == null) filmGone?.invoke(was) }
    /** Ends the film of a page that has gone: it would go on sounding with nothing to stop it by. */
    var filmGone: ((PlaybackRequest) -> Unit)? = null

    /** Begins a video as the profile's settings say (`SourceCenter.launch`); without it its sources are listed. */
    var launches: ((SourcesRequest) -> Unit)? = null
    fun launch(request: SourcesRequest) { launches?.invoke(request) ?: run { sources = request } }

    /** Told of a tab's history whenever another one is in use: `AppModel.showStack` keeps the same. */
    var follows: ((PhoneTab, List<Step>) -> Unit)? = null

    /** Something lies over the tabs. */
    val covered: Boolean get() = film != null || sources != null || settings != null || editing != null

    val front: Step? get() = ways[tab]?.lastOrNull()

    fun way(of: PhoneTab): List<Step> = ways[of].orEmpty()

    /** The page the model is about to open grows out of this card. */
    private var from: String? = null
    fun next(from: String?) { this.from = from }

    /** Home, with nothing open: what one profile had open is never another's. */
    fun startOver() {
        ways.clear(); tops.clear(); tab = PhoneTab.Home
        wantsKeys = false; settings = null; sources = null; editing = null; film = null; from = null
        closeDeck()
        told()
    }

    /** A tab in the bar was pressed: another one as it was left; the open one goes to its first page, then to its top. */
    fun press(next: PhoneTab, shrunk: Boolean = false) {
        closeDeck()
        if (next == PhoneTab.Search) {
            val press = SearchPress.of(tab, way(PhoneTab.Search).isNotEmpty(), shrunk)
            val here = tab == PhoneTab.Search
            tab = PhoneTab.Search
            if (press == SearchPress.Field || here) ways.remove(PhoneTab.Search)
            if (press == SearchPress.Field) wantsKeys = true
        } else if (next != tab) tab = next
        else if (way(next).isNotEmpty()) ways.remove(next)
        else tops[next] = (tops[next] ?: 0) + 1
        told()
    }

    /** A page out of the card it was pressed on, in the tab that is open. */
    fun open(page: Page, from: String? = this.from) {
        this.from = null
        settings = null
        // Opened from the cards, it takes them with it, to be there again on the way back.
        ways[tab] = way(tab) + Step(page, from, deck = deck, source = deckSource)
        closeDeck()
        told()
    }

    fun open(title: Meta, from: String?) = open(Page.Title(title), from)

    /** One of the places, wherever it is: from Settings, a notification, an empty page. */
    fun turn(to: PhoneTab, page: Page? = null) {
        settings = null
        closeDeck()
        tab = to
        if (page == null) ways.remove(to) else ways[to] = listOf(Step(page))
        told()
    }

    /** The page on top turns out to be another. False where something else is on top by now. */
    fun turn(page: Page, into: Page): Boolean {
        val top = front?.takeIf { it.page == page } ?: return false
        ways[tab] = way(tab).dropLast(1) + Step(into, top.from, deck = top.deck, source = top.source)
        told()
        return true
    }

    /** Back from this page, where it is the one that is open. */
    fun leave(page: Page) { if (front?.page == page) back() }

    /** What a PIN holds from now on is left, with all that was opened from there. */
    private fun namesATitle(page: Page) = page is Page.Grid && (page.list as? ListPage.Home)?.id == Because.KEY

    fun leave(held: (Page) -> Boolean) {
        // What the cards hold isn't asked one by one: they go.
        closeDeck()
        for ((t, way) in ways.toMap()) ways[t] = way.map { it.copy(deck = null, source = null) }
        for ((t, way) in ways.toMap()) way.indexOfFirst { held(it.page) || namesATitle(it.page) }.takeIf { it >= 0 }?.let { ways[t] = way.take(it) }
        told()
    }

    /** What the back gesture has to close before the app: what lies over the tabs, the page, then any tab but Home. */
    val canGoBack: Boolean get() = covered || deck != null || way(tab).isNotEmpty() || tab != PhoneTab.Home

    /** False: there is nothing left to close, and the app is left. */
    fun back(): Boolean {
        when {
            film != null -> film = null
            sources != null -> sources = null
            editing != null -> editing = null
            settings != null -> settings = null
            // One that is drawn up goes back to its card first.
            (deck?.lift ?: 0f) > CardLift.NUDGE -> deck = deck?.copy(lift = 0f, full = false)
            deck != null -> closeDeck()
            way(tab).isNotEmpty() -> {
                val left = way(tab).last()
                ways[tab] = way(tab).dropLast(1)
                deck = left.deck
                deckSource = left.source
                told()
            }
            tab != PhoneTab.Home -> { tab = PhoneTab.Home; told() }
            else -> return false
        }
        return true
    }

    private fun told() { follows?.invoke(tab, way(tab)) }
}

/** What a PIN can hold a page under (lockable-tabs.ts); null for one that is no place of its own. A film series is films. */
internal val Page.lockKey: String?
    get() = when (this) {
        is Page.OfFeed -> feed.lockKey
        is Page.Grid -> (list as? ListPage.Row)?.feed?.lockKey
        is Page.Saga -> Feed.Movies.lockKey
        Page.Catalogues -> "catalogs"
        Page.Calendar -> "calendar"
        else -> null
    }

private val PAGE_LOCKS = Feed.entries.mapNotNull { it.lockKey } + listOf("catalogs", "calendar")

/** Leaves the pages a PIN holds from now on, as long as it runs. */
internal suspend fun followLocks(way: Way, held: (String) -> Boolean) =
    snapshotFlow { PAGE_LOCKS.filterTo(HashSet(), held) }.collect { now -> if (now.isNotEmpty()) way.leave { it.lockKey in now } }

val LocalWay = staticCompositionLocalOf { Way() }
