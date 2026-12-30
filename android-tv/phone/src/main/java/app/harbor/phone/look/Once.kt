package app.harbor.phone.look

import androidx.compose.foundation.gestures.FlingBehavior
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.lazy.LazyColumn as AnyColumn
import androidx.compose.foundation.lazy.LazyRow as AnyRow

/**
 * Compose ends the app where two rows of a list have one key, and what the lists hold comes from addons,
 * trackers and people's own names. Here a key that was given already becomes another one, so the row stands
 * twice instead. Every list of the phone goes through this ([LazyColumn] and [LazyRow] below).
 */
internal class Once(private val under: LazyListScope) : LazyListScope by under {
    private val given = HashSet<Any>()

    private fun own(key: Any): Any {
        if (given.add(key)) return key
        var n = 2
        while (!given.add("$key again $n")) n++
        return "$key again $n"
    }

    override fun item(key: Any?, contentType: Any?, content: @Composable LazyItemScope.() -> Unit) =
        under.item(key?.let(::own), contentType, content)

    override fun items(count: Int, key: ((Int) -> Any)?, contentType: (Int) -> Any?, itemContent: @Composable LazyItemScope.(Int) -> Unit) {
        val keys = key?.let { of -> List(count) { own(of(it)) } }
        under.items(count, keys?.let { it::get }, contentType, itemContent)
    }

    override fun stickyHeader(key: Any?, contentType: Any?, content: @Composable LazyItemScope.(Int) -> Unit) =
        under.stickyHeader(key?.let(::own), contentType, content)
}

/** Compose's own, for whose rows a key may come twice. */
@Composable
fun LazyColumn(
    modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), contentPadding: PaddingValues = PaddingValues(0.dp),
    verticalArrangement: Arrangement.Vertical = Arrangement.Top, horizontalAlignment: Alignment.Horizontal = Alignment.Start,
    flingBehavior: FlingBehavior = ScrollableDefaults.flingBehavior(), userScrollEnabled: Boolean = true, content: LazyListScope.() -> Unit,
) = AnyColumn(modifier, state, contentPadding, false, verticalArrangement, horizontalAlignment, flingBehavior, userScrollEnabled) { Once(this).content() }

/** Compose's own, for whose cards a key may come twice. */
@Composable
fun LazyRow(
    modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), contentPadding: PaddingValues = PaddingValues(0.dp),
    horizontalArrangement: Arrangement.Horizontal = Arrangement.Start, verticalAlignment: Alignment.Vertical = Alignment.Top,
    flingBehavior: FlingBehavior = ScrollableDefaults.flingBehavior(), userScrollEnabled: Boolean = true, content: LazyListScope.() -> Unit,
) = AnyRow(modifier, state, contentPadding, false, horizontalArrangement, verticalAlignment, flingBehavior, userScrollEnabled) { Once(this).content() }
