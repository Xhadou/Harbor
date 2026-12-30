package app.harbor.phone.base

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.app.NotificationCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.harbor.core.base.tr
import app.harbor.core.library.KidsGate
import app.harbor.core.library.LocalStore
import app.harbor.core.library.Reminder
import app.harbor.core.library.ReminderDesk
import app.harbor.phone.R
import app.harbor.phone.look.Art
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Says
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.tv.Meta
import app.harbor.tv.Video
import app.harbor.tv.isoMs
import app.harbor.tv.keptFor
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** One notice the phone is to give: an episode or a season that comes out later. */
@Serializable
data class PlannedNotice(val id: String, val show: String, val title: String, val words: String, val at: Long, val sounds: Boolean, val profile: String = "", val age: Int? = null)

object ReminderPlan {
    /** So many are planned; the rest once some of these have been given. */
    const val MOST = 48
    /** An addon that knows only the day says midnight; nobody is woken for that. */
    const val MORNING = 9

    /** What this reminder is for among what is still to come. Several out at the same moment are one notice. */
    fun notices(r: Reminder, videos: List<Video>, now: Long = System.currentTimeMillis(), zone: ZoneId = ZoneId.systemDefault()): List<PlannedNotice> =
        videos.mapNotNull { v -> v.released?.let { moment(it, zone) }?.takeIf { it > now }?.let { v to it } }
            .groupBy({ it.second }, { it.first }).entries.sortedBy { it.key }.mapNotNull { (at, all) ->
                val episodes = all.filter { it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
                val first = episodes.firstOrNull() ?: return@mapNotNull null
                val opens = episodes.firstOrNull { it.episode == 1 }
                val words = when {
                    r.seasons && opens != null -> tr("Season {n} has started", "n" to opens.season)
                    !r.episodes -> return@mapNotNull null
                    episodes.size == 1 -> tr("S{s} E{e} is out now", "s" to first.season, "e" to first.episode)
                    else -> tr("{n} new episodes are out", "n" to episodes.size)
                }
                PlannedNotice("${r.id}|${first.season}x${first.episode}", r.id, r.name, words, at, r.tone != Reminder.Tone.silent)
            }

    /** The nearest of them all. */
    fun nearest(all: List<PlannedNotice>): List<PlannedNotice> = all.sortedBy { it.at }.take(MOST)

    private fun moment(iso: String, zone: ZoneId): Long? {
        if ("T00:00:00" !in iso && 'T' in iso) isoMs(iso).takeIf { it > 0 }?.let { return it }
        val day = runCatching { LocalDate.parse(iso.take(10)) }.getOrNull() ?: return null
        return day.atTime(MORNING, 0).atZone(zone).toInstant().toEpochMilli()
    }
}

/** What waits to be given, written down so that it can be planned again after a restart. */
class NoticeBook(private val store: LocalStore) {
    private val serializer = ListSerializer(PlannedNotice.serializer())

    val all: List<PlannedNotice>
        get() = store.string(KEY)?.let { runCatching { Json.decodeFromString(serializer, it) }.getOrNull() }.orEmpty()

    fun keep(list: List<PlannedNotice>) = if (list.isEmpty()) store.remove(KEY) else store.set(Json.encodeToString(serializer, list), KEY)

    /** [next] in place of those that wait, but for the shows in [keeping], of which nothing could be learned just now. */
    fun replace(next: List<PlannedNotice>, profile: String, keeping: Set<String>, age: Int? = null): List<PlannedNotice> {
        val stay = all.filter { it.profile == profile && it.age == age && it.show in keeping }
        return ReminderPlan.nearest(next.map { it.copy(profile = profile, age = age) } + stay).also(::keep)
    }

    /** The one that is due, taken out. */
    fun take(id: String): PlannedNotice? = all.firstOrNull { it.id == id }?.also { n -> keep(all.filter { it.id != n.id }) }

    private companion object { const val KEY = "reminders.planned" }
}

/** Where notices are handed over; the phone's alarms, but in tests. */
interface NoticeBox {
    /** The profile whose notices wait there and the age they were planned for, also from before the app was last closed. */
    fun whose(): Pair<String, Int?>?
    fun put(all: List<PlannedNotice>, profile: String, keeping: Set<String>, age: Int?)
    /** Planned and given ones alike. */
    fun empty()
}

/**
 * Plans the reminders of the profile that is in, ahead: the app isn't running when an episode comes out. Whoever else
 * comes in, or nobody, the ones there are taken back. [find] gives a show's episodes, null where they can't be had.
 */
class RemindersAhead(private val scope: CoroutineScope, private val box: NoticeBox, private val find: suspend (Reminder) -> List<Video>?) {
    private var planning: Job? = null
    private var planned = 0L
    /** New dates may be known by now, and more than the nearest could be planned. */
    val stale: Boolean get() = System.currentTimeMillis() - planned > 6 * 3_600_000L
    private val known = HashMap<String, List<Video>>()

    /** [age]: a child's, whose [find] gives only what it may see. */
    fun plan(who: String?, age: Int?, all: List<Reminder>): Job {
        val before = planning
        before?.cancel()
        return scope.launch {
            before?.join()
            if (who == null || all.isEmpty()) return@launch box.empty()
            // Another's go at once; one's own stay until the next are known.
            if (box.whose()?.let { it != who to age } == true) box.empty()
            val out = ArrayList<PlannedNotice>()
            val silent = HashSet<String>()
            for (r in all) {
                val found = find(r)
                // Another came in while it was asked: nothing of this one is planned any more.
                ensureActive()
                found?.let { known[r.id] = it }
                val videos = known[r.id]
                if (videos != null) out += ReminderPlan.notices(r, videos) else silent += r.id
            }
            box.put(ReminderPlan.nearest(out), who, silent, age)
            planned = System.currentTimeMillis()
        }.also { planning = it }
    }
}

/** What a tap on a reminder leads to. */
enum class ReminderTap {
    open, askPin, nothing;

    companion object {
        const val SHOW = "harbor.reminder.show"
        const val PROFILE = "harbor.reminder.profile"

        /** [locked]: its profile asks for its PIN first. [over]: it is a child's, and the title is over its age. */
        fun of(there: Boolean, locked: Boolean, over: Boolean): ReminderTap = when {
            !there || over -> nothing
            locked -> askPin
            else -> open
        }
    }
}

/** A show's episodes as [gate]'s viewer may hear of them: none of a show over the age, null where that can't be told. */
suspend fun episodesFor(gate: KidsGate, id: String, type: String, videos: suspend () -> List<Video>?): List<Video>? {
    val may = try {
        gate.knows(id, type)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        return null
    }
    return if (may) videos() else emptyList()
}

/**
 * A tapped reminder, held until its profile is in; whoever else comes in finds only Harbor open. One that was in
 * already is asked for its PIN, where it has one; one that comes in has just typed it.
 */
class ReminderDoor(
    private val scope: CoroutineScope,
    private val locked: (String) -> Boolean,
    private val over: suspend (show: String) -> Boolean,
    private val ask: (profile: String, then: () -> Unit) -> Unit,
    private val open: (show: String) -> Unit,
) {
    private var waiting: Pair<String, String>? = null

    /** [on]: the profile that is in, null while nobody is. */
    fun tapped(show: String, profile: String, on: String?) {
        waiting = show to profile
        came(on, wasIn = true)
    }

    fun came(on: String?, wasIn: Boolean = false) {
        val (show, profile) = waiting ?: return
        if (on == null) return
        waiting = null
        if (on != profile) return
        scope.launch {
            when (ReminderTap.of(there = true, locked = wasIn && locked(profile), over = over(show))) {
                ReminderTap.open -> open(show)
                ReminderTap.askPin -> ask(profile) { open(show) }
                ReminderTap.nothing -> {}
            }
        }
    }
}

/** What stays on the phone, in one file of preferences. */
class PrefsStore(context: Context, name: String) : LocalStore {
    private val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    override fun string(key: String): String? = prefs.getString(key, null)
    override fun set(value: String, key: String) = prefs.edit().putString(key, value).apply()
    override fun remove(key: String) = prefs.edit().remove(key).apply()

    fun forget(profiles: Set<String>) = prefs.edit().let { e -> prefs.all.keys.filter { keptFor(it, profiles) }.forEach(e::remove); e.apply() }
}

/** The phone's alarms, not to the minute: nothing here needs that, and no permission is asked for it. */
class AlarmNotices(private val context: Context) : NoticeBox {
    private val book = NoticeBook(PrefsStore(context, "notices"))
    private val alarms get() = context.getSystemService(AlarmManager::class.java)

    override fun whose(): Pair<String, Int?>? = book.all.firstOrNull()?.let { it.profile to it.age }

    override fun put(all: List<PlannedNotice>, profile: String, keeping: Set<String>, age: Int?) {
        book.all.forEach { alarms?.cancel(pending(it.id)) }
        schedule(book.replace(all, profile, keeping, age))
    }

    override fun empty() {
        book.all.forEach { alarms?.cancel(pending(it.id)) }
        book.keep(emptyList())
        context.getSystemService(NotificationManager::class.java)?.let { m -> m.activeNotifications.filter { it.tag == TAG }.forEach { m.cancel(TAG, it.id) } }
        boot(false)
    }

    /** Sets the alarms of what is written down; also after a restart, which forgets them. */
    fun schedule(list: List<PlannedNotice> = book.all) {
        list.forEach { alarms?.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at, pending(it.id)) }
        boot(list.isNotEmpty())
    }

    /** An alarm went off. */
    fun give(id: String) {
        val n = book.take(id) ?: return
        if (book.all.isEmpty()) boot(false)
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(NotificationChannel(TAG, tr("Reminders"), NotificationManager.IMPORTANCE_DEFAULT))
        val opens = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.setData(Uri.fromParts("harbor-reminder", n.id, null))?.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            ?.putExtra(ReminderTap.SHOW, n.show)?.putExtra(ReminderTap.PROFILE, n.profile)
        val notice = NotificationCompat.Builder(context, TAG)
            .setSmallIcon(R.drawable.ic_notice).setContentTitle(n.title).setContentText(n.words).setAutoCancel(true).setGroup(n.show).setSilent(!n.sounds)
            .setContentIntent(opens?.let { PendingIntent.getActivity(context, n.id.hashCode(), it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE) })
            .build()
        if (allowed(context)) manager.notify(TAG, n.id.hashCode(), notice)
    }

    private fun pending(id: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, ReminderAlarm::class.java).setData(Uri.fromParts("harbor-reminder", id, null)),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun boot(on: Boolean) = context.packageManager?.setComponentEnabledSetting(
        ComponentName(context, ReminderBoot::class.java),
        if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP,
    )

    companion object {
        private const val TAG = "reminders"

        fun allowed(context: Context): Boolean = context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true

        /** Harbor's own page of notices in the phone's settings. */
        fun openSettings(context: Context) = context.startActivity(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }
}

class ReminderAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        intent.data?.schemeSpecificPart?.let { AlarmNotices(context).give(it) }
    }
}

class ReminderBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) AlarmNotices(context).schedule()
    }
}

/** "Remind me" in a show's menu, wherever the show stands. */
class ReminderMenu(
    private val desk: ReminderDesk,
    /** Android says no, whatever is planned. */
    private val refused: () -> Boolean = { false }, private val settings: () -> Unit = {},
    private val ask: (then: () -> Unit) -> Unit,
) {
    /** Also where it was set under the show's other number. */
    fun known(t: Meta): Reminder? = desk.state.value.all.let { it[t.id] ?: t.imdb_id?.let(it::get) }
    fun isOn(t: Meta): Boolean = known(t) != null
    fun words(t: Meta): String = if (isOn(t)) tr("Reminder on") else tr("Remind me")
    fun item(t: Meta): MenuItem = MenuItem.Deed(words(t), if (isOn(t)) "bell.fill" else "bell") { press(t) }

    fun press(t: Meta) {
        val on = known(t)
        if (on != null) {
            desk.remove(on.id)
            Says.say(tr("Reminder removed"), "alarm")
        } else ask {
            desk.set(Reminder(t.imdb_id ?: t.id, t.name, t.poster))
            if (refused()) Says.offer(tr("Notifications are off for Harbor"), "bell.slash", tr("Open Settings"), settings)
            else Says.say(tr("Reminder set"), "alarm")
        }
    }
}

/** Permission to notify is asked with the first reminder; whatever the answer, the reminder is kept. */
@Composable
fun rememberReminderMenu(desk: ReminderDesk): ReminderMenu {
    val context = LocalContext.current
    val waiting = remember { arrayOfNulls<() -> Unit>(1) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { waiting[0]?.invoke(); waiting[0] = null }
    return remember(desk, launcher) {
        ReminderMenu(desk, { !AlarmNotices.allowed(context) }, { AlarmNotices.openSettings(context) }) { then ->
            if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                waiting[0] = then
                launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else then()
        }
    }
}

/** The shows the profile is told about. */
@Composable
fun RemindersSheet(desk: ReminderDesk, done: () -> Unit) {
    val context = LocalContext.current
    val state by desk.state.collectAsState()
    val list = state.list
    var allowed by remember { mutableStateOf(true) }
    LifecycleResumeEffect(Unit) { allowed = AlarmNotices.allowed(context); onPauseOrDispose { } }
    SheetHead(tr("Reminders"), done)
    LazyColumn(Modifier.fillMaxWidth()) {
        if (!allowed && list.isNotEmpty()) item("refused") {
            Column(Modifier.padding(horizontal = Theme.inset, vertical = 8.dp), Arrangement.spacedBy(10.dp)) {
                Text(tr("Notifications are off for Harbor"), style = Type.headline)
                Text(tr("Your phone won't show your reminders until you allow them in its settings."), color = Theme.inkMuted, style = Type.subheadline)
                GlassButton(tr("Open Settings")) { AlarmNotices.openSettings(context) }
            }
        }
        if (list.isEmpty()) item("none") {
            Nothing("bell", tr("No reminders yet"), text = tr("Swipe a show in the calendar, or choose Remind me on its page, and you'll hear when an episode is out."))
        }
        items(list.size, { list[it].id }) { Line(desk, list[it]) }
        item("foot") { Box(Modifier.padding(bottom = 40.dp)) }
    }
}

@Composable
private fun Line(desk: ReminderDesk, r: Reminder) = Row(
    Modifier.fillMaxWidth().padding(start = Theme.inset, end = 8.dp, top = 6.dp, bottom = 6.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
) {
    Box(Modifier.size(48.dp, 72.dp).clip(RoundedCornerShape(6.dp))) { Art(r.poster, 72.dp, Modifier.size(48.dp, 72.dp), without = r.name) }
    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
        Text(r.name, style = Type.headline, maxLines = 2)
        Text(listOfNotNull(if (r.episodes) tr("Episodes") else tr("New seasons"), if (r.tone == Reminder.Tone.silent) tr("Silent") else null).joinToString(" · "), color = Theme.inkMuted, style = Type.footnote)
    }
    MenuButton({
        listOf(
            MenuItem.Deed(tr("Every episode"), on = r.episodes) { desk.set(r.copy(episodes = !r.episodes, seasons = r.seasons || r.episodes)) },
            MenuItem.Deed(tr("New seasons"), on = r.seasons) { desk.set(r.copy(seasons = !r.seasons, episodes = r.episodes || r.seasons)) },
            MenuItem.Deed(tr("Sound"), on = r.tone != Reminder.Tone.silent) { desk.set(r.copy(tone = if (r.tone == Reminder.Tone.silent) Reminder.Tone.chime else Reminder.Tone.silent)) },
            MenuItem.Line,
            MenuItem.Deed(tr("Remove"), "trash", danger = true) { desk.remove(r.id); Says.say(tr("Reminder removed"), "alarm") },
        )
    }, "${tr("Options")}, ${r.name}", Modifier.size(48.dp)) { Symbol("ellipsis", tint = Theme.inkMuted) }
}
