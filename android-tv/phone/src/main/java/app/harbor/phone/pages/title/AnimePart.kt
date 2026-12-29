package app.harbor.phone.pages.title

import android.text.format.DateFormat
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.titles.AnimeDetails
import app.harbor.core.titles.TitleState
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.PosterCard
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.WeakHashMap
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** What was answered, per desk, so a part scrolled away and back asks for nothing. */
private val kept = WeakHashMap<TitleDesk, HashMap<String, AnimeDetails>>()
private val asking = Mutex()

@Composable
internal fun rememberAnime(state: TitleState): AnimeDetails? {
    val desk = LocalTitles.current
    val id = state.meta.id
    val anime by produceState(kept[desk]?.get(id), desk, id, state.arrived, state.extras == null) {
        value = asking.withLock {
            val known = kept.getOrPut(desk) { HashMap() }
            known[id] ?: desk.anime(state.meta, desk.facts(state.meta))?.also { known[id] = it }
        }
    }
    return anime
}

/** "Episode 7 airs Saturday, Jan 2, 6:30 PM", under a show's season. */
@Composable
internal fun NextAiring(state: TitleState) {
    val next = rememberAnime(state)?.next?.takeIf { it.at > System.currentTimeMillis() } ?: return
    val locale = Locale.forLanguageTag(Words.current.language)
    val whenever = SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "EEEEMMMdjm"), locale).format(Date(next.at))
    Text(tr("Episode {n} airs {when}", "n" to next.episode, "when" to whenever), Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.footnote)
}

internal fun LazyListScope.animeCharacters(anime: AnimeDetails?) {
    val all = anime?.characters.orEmpty()
    if (all.isNotEmpty()) item("characters") {
        Shelf(tr("Characters · {n}", "n" to all.size), all, { it.id }) { _, c -> Portrait(c.name, c.role?.let { Words.current.text(it) }, c.photo) }
    }
}

internal fun LazyListScope.animeRelated(anime: AnimeDetails?, of: String) {
    val all = anime?.related.orEmpty().distinctBy { it.meta.id }
    if (all.isNotEmpty()) item("relatedAnime") {
        val card = CardSize.poster(LocalPageWidth.current)
        Shelf(tr("Related Anime"), all, { it.meta.id }) { _, r ->
            Column(Modifier.width(card), Arrangement.spacedBy(6.dp)) {
                PosterCard(r.meta, "related $of", width = card)
                Text(
                    TitleLine.joined(Words.current.text(r.relation), if (r.upcoming) tr("Upcoming") else null),
                    color = Theme.inkMuted, style = Type.caption, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
