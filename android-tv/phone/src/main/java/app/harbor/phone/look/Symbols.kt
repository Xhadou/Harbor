package app.harbor.phone.look

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.takeOrElse
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The iPhone's symbols by their names there, each as the rounded Material one that says the same. */
object Symbols {
    private val R = Icons.Rounded
    private val M = Icons.AutoMirrored.Rounded
    /** Drawn as lines, beside words that are quiet. */
    private val L = Icons.Outlined

    private val table: Map<String, () -> ImageVector> = mapOf(
        "alarm" to { R.Alarm },
        "antenna.radiowaves.left.and.right" to { R.SettingsInputAntenna },
        "arrow.clockwise" to { R.Refresh },
        "arrow.counterclockwise" to { R.Replay },
        "arrow.backward" to { M.ArrowBack },
        "arrow.down" to { R.ArrowDownward },
        "arrow.up" to { R.ArrowUpward },
        "arrow.down.circle" to { R.ArrowCircleDown },
        "arrow.down.circle.dotted" to { R.Downloading },
        "arrow.down.circle.fill" to { R.ArrowCircleDown },
        "arrow.down.to.line" to { R.VerticalAlignBottom },
        "arrow.forward" to { M.ArrowForward },
        "arrow.left.arrow.right" to { R.SwapHoriz },
        "arrow.triangle.2.circlepath" to { R.Sync },
        "arrow.trianglehead.swap" to { R.SwapHoriz },
        "arrow.up.arrow.down" to { R.SwapVert },
        "arrow.up.forward" to { R.ArrowOutward },
        "arrow.uturn.backward" to { M.Undo },
        "arrow.right.circle" to { M.ArrowForward },
        "aspectratio" to { R.AspectRatio },
        "backward.fill" to { R.SkipPrevious },
        "bell" to { R.NotificationsNone },
        "bell.fill" to { R.Notifications },
        "bell.slash" to { R.NotificationsOff },
        "bolt" to { R.Bolt },
        "book" to { M.MenuBook },
        "bookmark" to { R.BookmarkBorder },
        "bookmark.fill" to { R.Bookmark },
        "bookmark.slash" to { R.BookmarkRemove },
        "bubble.left" to { R.ChatBubbleOutline },
        "building.2" to { R.Apartment },
        "calendar" to { R.CalendarMonth },
        "camera" to { R.PhotoCamera },
        "captions.bubble" to { R.ClosedCaption },
        "chart.pie" to { R.DataUsage },
        "checklist" to { R.Checklist },
        "checkmark" to { R.Check },
        "checkmark.circle" to { R.CheckCircleOutline },
        "checkmark.circle.fill" to { R.CheckCircle },
        "chevron.backward" to { M.ArrowBackIos },
        "chevron.down" to { R.ExpandMore },
        "chevron.before" to { M.KeyboardArrowLeft },
        "chevron.forward" to { M.KeyboardArrowRight },
        "chevron.up" to { R.ExpandLess },
        "chevron.up.chevron.down" to { R.UnfoldMore },
        "clock" to { R.Schedule },
        "clock.arrow.circlepath" to { R.History },
        "clock.badge.xmark" to { R.HistoryToggleOff },
        "delete.backward" to { M.Backspace },
        "doc" to { R.Description },
        "doc.on.doc" to { R.ContentCopy },
        "ellipsis" to { R.MoreHoriz },
        "envelope" to { R.Mail },
        "exclamationmark.circle" to { R.ErrorOutline },
        "exclamationmark.triangle" to { R.WarningAmber },
        "eye" to { R.Visibility },
        "eye.slash" to { R.VisibilityOff },
        "eye.line" to { L.Visibility },
        "eye.slash.line" to { L.VisibilityOff },
        "faceid" to { R.Fingerprint },
        "touchid" to { R.Fingerprint },
        "film" to { R.Movie },
        "film.stack" to { R.VideoLibrary },
        "folder" to { R.Folder },
        "forward.fill" to { R.SkipNext },
        "gearshape" to { R.Settings },
        "globe" to { R.Public },
        "gobackward.10" to { R.Replay10 },
        "goforward.10" to { R.Forward10 },
        "hand.thumbsup" to { R.ThumbUp },
        "heart" to { R.FavoriteBorder },
        "heart.fill" to { R.Favorite },
        "house.fill" to { R.Home },
        "icloud.and.arrow.down" to { R.CloudDownload },
        "info.circle" to { R.Info },
        "internaldrive" to { R.Storage },
        "iphone" to { R.Smartphone },
        "iphone.and.arrow.forward" to { R.PhonelinkSetup },
        "key" to { R.Key },
        "key.fill" to { R.Key },
        "key.slash" to { R.KeyOff },
        "laurel.leading" to { R.EmojiEvents },
        "line.3.horizontal" to { R.DragHandle },
        "line.3.horizontal.decrease" to { R.FilterList },
        "link" to { R.Link },
        "list.bullet" to { M.FormatListBulleted },
        "list.star" to { R.Star },
        "lock" to { R.Lock },
        "lock.fill" to { R.Lock },
        "lock.open" to { R.LockOpen },
        "magnifyingglass" to { R.Search },
        "minus.circle" to { R.RemoveCircleOutline },
        "moon" to { R.Bedtime },
        "nosign" to { R.Block },
        "paintbrush" to { R.Palette },
        "pause" to { R.Pause },
        "pause.fill" to { R.Pause },
        "pause.circle" to { R.PauseCircleOutline },
        "pencil" to { R.Edit },
        "pencil.line" to { L.Edit },
        "person.2" to { R.Group },
        "person.badge.key" to { R.ManageAccounts },
        "person.badge.plus" to { R.PersonAdd },
        "person.crop.circle.badge.questionmark" to { R.PersonSearch },
        "person.fill" to { R.Person },
        "photo" to { R.Photo },
        "pin" to { R.PushPin },
        "pip.enter" to { R.PictureInPictureAlt },
        "play" to { R.PlayArrow },
        "play.fill" to { R.PlayArrow },
        "play.circle" to { R.PlayCircleOutline },
        "play.rectangle" to { R.Slideshow },
        "plus" to { R.Add },
        "plus.circle" to { R.AddCircleOutline },
        "plus.rectangle.on.rectangle" to { R.LibraryAdd },
        "puzzlepiece.extension" to { R.Extension },
        "rectangle.grid.1x2" to { R.ViewAgenda },
        "rectangle.portrait.and.arrow.right" to { M.Logout },
        "rectangle.slash" to { R.HideImage },
        "rectangle.stack" to { R.CollectionsBookmark },
        "rectangle.stack.badge.plus" to { R.LibraryAdd },
        "safari" to { R.Explore },
        "safari.fill" to { R.Explore },
        "shuffle" to { R.Shuffle },
        "slider.horizontal.3" to { R.Tune },
        "speaker.wave.2" to { M.VolumeUp },
        "speaker.wave.2.fill" to { M.VolumeUp },
        "speaker.slash" to { M.VolumeOff },
        "speaker.slash.fill" to { M.VolumeOff },
        "speedometer" to { R.Speed },
        "square.and.arrow.up" to { R.IosShare },
        "square.grid.2x2" to { R.GridView },
        "square.stack" to { R.Layers },
        "square.stack.fill" to { R.VideoLibrary },
        "square.stack.3d.down.right" to { R.Layers },
        "star" to { R.StarBorder },
        "star.fill" to { R.Star },
        "sun.max" to { R.LightMode },
        "text.bubble" to { R.ChatBubbleOutline },
        "timer" to { R.Timer },
        "tv" to { R.Tv },
        "laptopcomputer" to { R.LaptopMac },
        "desktopcomputer" to { R.DesktopWindows },
        "trash" to { R.DeleteOutline },
        "waveform" to { R.GraphicEq },
        "wifi.exclamationmark" to { R.SignalWifiStatusbarConnectedNoInternet4 },
        "wifi.slash" to { R.WifiOff },
        "xmark" to { R.Close },
        "xmark.circle" to { R.HighlightOff },
        "xmark.circle.fill" to { R.Cancel },
    )

    val names: Set<String> get() = table.keys

    /** An unknown name is a slip in the code: it shows as a question mark, and `SymbolsTest` finds it. */
    operator fun get(name: String): ImageVector = (table[name] ?: { M.Help })()
}

/** A symbol by the iPhone's name for it; `label` is what TalkBack says, null where the words beside it say it. */
@Composable
fun Symbol(name: String, modifier: Modifier = Modifier, size: Dp = 22.dp, tint: Color = Color.Unspecified, label: String? = null) {
    Icon(Symbols[name], label, modifier.size(size), tint.takeOrElse { LocalContentColor.current })
}
