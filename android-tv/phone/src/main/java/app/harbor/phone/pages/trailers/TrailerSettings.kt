package app.harbor.phone.pages.trailers

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.look.InkSwitch
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.pages.LocalMe
import app.harbor.tv.TrailerMode

/** The lines trailers have in Settings, on the page that holds playback. */
@Composable
fun TrailerSettings(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val profile = LocalMe.current?.profile?.syncId
    val mode = TrailerChoice.mode(context, profile)
    Column(modifier.fillMaxWidth().padding(horizontal = Theme.inset)) {
        MenuButton(
            { TrailerMode.entries.map { m -> MenuItem.Deed(m.words, on = m == mode) { TrailerChoice.set(context, profile, m) } } },
            tr("Trailers while browsing"), Modifier.fillMaxWidth(),
        ) {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(vertical = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Text(tr("Trailers while browsing"), Modifier.weight(1f), style = Type.body)
                Text(mode.words, color = Theme.inkMuted, style = Type.body)
            }
        }
        if (mode != TrailerMode.Off) {
            val mobile = TrailerChoice.mobile(context, profile)
            Row(
                Modifier.fillMaxWidth().toggleable(mobile, role = Role.Switch) { TrailerChoice.setMobile(context, profile, it) }.heightIn(min = 48.dp).padding(vertical = 6.dp),
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
            ) {
                Text(tr("Also on mobile data"), Modifier.weight(1f), style = Type.body)
                InkSwitch(mobile, change = null)
            }
        }
    }
}
