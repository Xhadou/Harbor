package app.harbor.phone

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import app.harbor.core.base.Words
import app.harbor.core.base.folder
import app.harbor.phone.base.CardDesk
import app.harbor.phone.base.LocalBarDesk
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Way
import app.harbor.phone.look.*
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.BarSize
import app.harbor.phone.pages.CardPlaces
import app.harbor.phone.pages.Harbor
import app.harbor.phone.pages.LocalMe
import app.harbor.phone.pages.LocalStep
import app.harbor.phone.pages.MainTabs
import app.harbor.phone.pages.Me
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.PhoneBar
import app.harbor.phone.pages.Steps
import app.harbor.phone.sources.LocalSources
import app.harbor.tv.Meta
import app.harbor.tv.TvProfile
import java.io.File

/** The look without an account: `adb shell am start -n app.harbor.phone/.GalleryActivity --es page hero`, or title, rows, controls, tabs, grows (cards that open a page), sources (MadeSources); `--es lang ar`. */
class GalleryActivity : HarborActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(0), SystemBarStyle.dark(0))
        pace = intent.getFloatExtra("pace", 1f)
        Words.language = intent.getStringExtra("lang") ?: "en"
        Words.source = assets.folder("Strings")
        val page = intent.getStringExtra("page") ?: "hero"
        val made = Made(cacheDir)
        setContent(harborComposition()) {
            val way = remember { Way() }
            val desk = remember { GalleryDesk() }
            val sources = remember { if (page.startsWith("sources")) MadeSources(page) else null }
            val center = remember { sources?.center(lifecycleScope) }
            LaunchedEffect(Unit) { way.sources = sources?.request(made.titles[0]) }
            CompositionLocalProvider(LocalSources provides center, LocalMe provides Me(TvProfile("a", "Mira", null, "#7a5cd6", true)) {}, LocalCardDesk provides desk) {
                Harbor(way) { if (page == "tabs" || sources != null) MainTabs() else if (page == "grows") Grown(way, made) else Gallery(page, made) }
            }
        }
    }
}

@Composable
private fun Grown(way: Way, made: Made) {
    val places = remember { CardPlaces() }
    val steps = way.way(PhoneTab.Home)
    CompositionLocalProvider(LocalGrows provides places) {
        Steps(steps, places, true, { way.back() }) { step ->
            CompositionLocalProvider(LocalStep provides step, LocalInFront provides (step?.id == steps.lastOrNull()?.id)) { Gallery(if (step == null) "hero" else "title", made) }
        }
    }
}

private class GalleryDesk : CardDesk() {
    val saved = mutableStateSetOf<String>()
    val seen = mutableStateSetOf("t2")
    override fun isSaved(title: Meta) = title.id in saved
    override fun save(title: Meta, on: Boolean) { if (on) saved += title.id else { saved -= title.id; Says.offer("Removed from watchlist", "bookmark.slash") { saved += title.id } } }
    override fun isWatched(title: Meta) = title.id in seen
    override fun mark(title: Meta, seen: Boolean) { if (seen) this.seen += title.id else this.seen -= title.id }
}

/** Titles and pictures nobody else owns. */
private class Made(private val dir: File) {
    private val names = listOf("The Glass Harbour", "Night Ferry", "Salt and Cinder", "A Quiet Orbit", "Paper Lanterns", "The Long Tide", "Northbound", "Amber Street")
    val titles = names.mapIndexed { i, n ->
        Meta(id = "t$i", type = if (i % 3 == 1) "series" else "movie", name = n, poster = picture(i, 400, 600), background = picture(i, 1280, 720), releaseInfo = "${2011 + i}", runtime = "2h ${10 + i}min",
            genres = listOf("Adventure", "Drama"), description = "A lighthouse keeper finds a letter addressed to somebody who will not be born for another hundred years.")
    }

    private fun picture(i: Int, w: Int, h: Int): String {
        val file = File(dir, "made-$i-$w.png")
        if (!file.exists()) {
            val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); val c = Canvas(b); val p = Paint(Paint.ANTI_ALIAS_FLAG)
            fun hue(d: Float, s: Float, v: Float) = android.graphics.Color.HSVToColor(floatArrayOf((i * 47f + d) % 360, s, v))
            p.shader = LinearGradient(0f, 0f, w.toFloat(), h.toFloat(), hue(0f, .55f, .85f), hue(60f, .7f, .3f), Shader.TileMode.CLAMP)
            c.drawRect(0f, 0f, w.toFloat(), h.toFloat(), p); p.shader = null
            p.color = hue(180f, .3f, .95f); c.drawCircle(w * .68f, h * .3f, w * .12f, p)
            for (n in 0..5) { p.color = hue(20f * n, .6f, .5f - n * .06f); c.drawRect(w * n / 6f, h * (.45f + (n * 7 % 5) * .06f), w * (n + 1) / 6f, h.toFloat(), p) }
            file.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 90, it) }
        }
        return "file://${file.path}"
    }
}

@Composable
private fun Gallery(page: String, made: Made) {
    val t = made.titles
    val way = LocalWay.current
    val bar = LocalBarDesk.current
    val width = LocalPageWidth.current
    var tab by remember { mutableStateOf(PhoneTab.Home) }
    var sheet by remember { mutableStateOf(false) }
    val foot = BarSize.foot()
    Behind(Modifier, {
        CompositionLocalProvider(LocalBarRoom provides foot + BarSize.high) {
            when (page) {
                "title" -> PageFrame(t[0].name, art = true, until = 330.dp, end = { BarGroup { BarAct("square.and.arrow.up", "Share") {}; BarAct("ellipsis", "More") {} } }) {
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                            Banner(t[0].background, minOf(600.dp, width * 1.32f)) {
                                Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) { TitleMark(t[0], width = 270.dp, height = 100.dp); HeroFacts(t[0]); MainButton("Play", symbol = "play.fill") {} }
                            }
                            Row(Modifier.padding(horizontal = 12.dp)) {
                                ActLabel("plus", "Watchlist", Modifier.weight(1f)) {}; ActLabel("list.bullet", "Sources", Modifier.weight(1f)) { sheet = true }; ActLabel("arrow.down", "Download", Modifier.weight(1f)) {}
                            }
                        }
                    }
                    item { Text(t[0].description.orEmpty(), Modifier.padding(horizontal = Theme.inset), style = Type.body) }
                    item { TitleShelf("like", "More like this", t, more = {}) }
                }
                "rows" -> PageFrame("Library", again = { kotlinx.coroutines.delay(1500) }) {
                    item { ListHead("Watchlist") { Text("8 titles") } }
                    item { Column { t.take(3).forEachIndexed { i, m -> TitleRow(m, "list", progress = if (i == 1) 0.4f else null, trailing = if (i == 0) "bookmark" else null) }; LineWaiting() } }
                    titleWall("wall", t, 3, going = true)
                }
                "controls" -> PageFrame("Controls") {
                    item { Row(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(10.dp)) { MainButton("Play", wide = false, symbol = "play.fill") {}; RoundButton("plus", "Add") { Says.say("Added to watchlist", "bookmark") } } }
                    item { Row(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(10.dp)) { GlassButton("Try again") {}; GlassButton("Ask") { Says.ask(Question("Remove from history?", "Where you were in it is forgotten too.", "Remove", danger = true)) } } }
                    item { Row(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { var on by remember { mutableStateOf(true) }; InkSwitch(on) { on = it }; InkSwitch(!on) { on = !it }; Working(); GlassButton("Sheet") { sheet = true } } }
                    item { Row(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(16.dp)) { for ((n, c) in listOf("Mira" to "#7a5cd6", "Jon" to "#2f8f83")) Face(TvProfile(n, n, null, c, false), size = 72.dp); Face(TvProfile("x", "x", "/avatars/harbor_cat_01.webp", "#333333", false), size = 72.dp) } }
                    item { Column(Modifier.padding(horizontal = Theme.inset)) { for (s in listOf(Type.largeTitle, Type.title2, Type.title3, Type.headline, Type.body, Type.subheadline, Type.footnote, Type.caption)) Text("The Glass Harbour", style = s) } }
                    item { Failed(Failure.Unreachable) {} }
                    item { Missing("Couldn't load more.") {} }
                    items(Symbols.names.chunked(8).size) { n -> Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.SpaceBetween) { Symbols.names.chunked(8)[n].forEach { Symbol(it) } } }
                }
                else -> PageFrame("Home", art = true, until = heroHeight(780.dp) - 256.dp, again = { kotlinx.coroutines.delay(1500) }) {
                    item { HeroPager(t.take(5), heroHeight(780.dp)) }
                    item {
                        Shelf("Continue Watching", t.take(4), { it.id }, more = {}) { i, m ->
                            ContinueCard(PlayShown(m, listOf("1 h 12 min left", "S2 E5 · 24 min left", "S1 E3", "Out on Friday")[i], m.background, progress = if (i < 2) 0.35f else null, symbol = if (i == 3) "clock" else "play.fill", source = "c|${m.id}"), CardSize.continues(width), menu = { titleMenu(m, CardDesk()) }) { way.open(m, "c|${m.id}") }
                        }
                    }
                    item { TitleShelf("popular", "Popular", t.reversed(), more = {}) }
                    item { TitleShelf("top", "Top 10 today", t, ranked = true) }
                    item { Shelf("Collections", t, { it.id }) { _, m -> NameTile(m.name, m.background, "n|${m.id}", note = "5 films", width = CardSize.wide(width) * 0.82f) {} } }
                    item { ShelfWaiting(null) }
                }
            }
        }
    }) {
        SaysLayer(Modifier.align(Alignment.BottomCenter).padding(bottom = foot + BarSize.high + 12.dp))
        PhoneBar(tab, bar, Modifier.align(Alignment.BottomCenter).padding(bottom = foot)) { n, _ -> tab = n; bar.opens() }
    }
    HarborSheet(sheet, { sheet = false }) { SheetHead("Sources", { sheet = false }); repeat(4) { TitleRow(t[it], "sheet") } }
}
