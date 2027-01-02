package app.harbor.phone.look

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr

/** A grey field with a way to empty it. [search]: it looks for something, and says so with its glass and its key. */
@Composable
fun Field(
    text: String, change: (String) -> Unit, prompt: String, modifier: Modifier = Modifier, search: Boolean = true,
    focus: FocusRequester? = null, lines: Int = 1, done: () -> Unit = {}, shape: Shape = RoundedCornerShape(14.dp),
) {
    val keys = LocalFocusManager.current
    Row(
        modifier.fillMaxWidth().heightIn(min = 48.dp).background(Theme.surface, shape).padding(start = 14.dp, end = 2.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        if (search) Symbol("magnifyingglass", size = 20.dp, tint = Theme.inkMuted)
        Box(Modifier.weight(1f).padding(vertical = 10.dp)) {
            if (text.isEmpty()) Text(prompt, color = Theme.inkSubtle, style = Type.body, maxLines = lines, overflow = TextOverflow.Ellipsis)
            BasicTextField(
                text, change, Modifier.fillMaxWidth().then(if (focus != null) Modifier.focusRequester(focus) else Modifier).semantics { contentDescription = prompt },
                textStyle = Type.body.copy(color = Theme.ink), cursorBrush = SolidColor(Theme.ink), singleLine = lines == 1, maxLines = lines,
                keyboardOptions = if (search) KeyboardOptions(KeyboardCapitalization.None, false, imeAction = ImeAction.Search)
                else KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = if (lines == 1) ImeAction.Done else ImeAction.Default),
                keyboardActions = KeyboardActions(onSearch = { keys.clearFocus(); done() }, onDone = { keys.clearFocus(); done() }),
            )
        }
        if (text.isNotEmpty()) Box(Modifier.press { change("") }.size(48.dp).semantics { contentDescription = tr("Clear") }, Alignment.Center) {
            Symbol("xmark.circle.fill", size = 19.dp, tint = Theme.inkMuted)
        }
    }
}

/** One of a row of choices: white when it is the one. */
@Composable
fun Chip(words: String, on: Boolean, modifier: Modifier = Modifier, go: () -> Unit) {
    Box(modifier.press(go = go).heightIn(min = 48.dp).semantics { selected = on }, Alignment.Center) {
        Text(
            words, Modifier.background(if (on) androidx.compose.ui.graphics.Color.White else Theme.surface, pill).padding(horizontal = 16.dp, vertical = 8.dp),
            if (on) androidx.compose.ui.graphics.Color.Black else Theme.ink, style = Type.subheadline.medium,
        )
    }
}
