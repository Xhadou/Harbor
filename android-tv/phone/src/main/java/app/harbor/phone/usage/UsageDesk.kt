package app.harbor.phone.usage

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import android.os.Bundle
import android.text.format.Formatter
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.usage.Meter
import app.harbor.core.usage.MobileLimit
import app.harbor.core.usage.UsageBook
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.Says
import app.harbor.phone.player.FilmKeeper
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/** The book as a file of this phone alone: in no account, backup, report or log. */
class UsageFile(private val file: File, private val pen: Executor) {
    /** Null where there is none yet, or one that can't be read: then a new book begins. */
    fun read(): UsageBook? = runCatching { form.decodeFromString<UsageBook>(file.readText()) }.getOrNull()

    fun write(book: UsageBook) = pen.execute {
        runCatching {
            file.absoluteFile.parentFile?.mkdirs()
            val new = File(file.path + ".new")
            new.writeText(form.encodeToString(book))
            check(new.renameTo(file))
        }
    }

    private companion object { val form = Json { ignoreUnknownKeys = true } }
}

/** Keeps the book of what is fetched, and holds the month's mobile data against the viewer's limit. Used on the main thread. */
class UsageDesk internal constructor(
    private val file: UsageFile, private val prefs: SharedPreferences, private val meter: Meter,
    private val mobile: () -> Boolean, private val size: (Long) -> String, private val now: () -> Long = System::currentTimeMillis,
) {
    var today by mutableStateOf(UsageBook.day(now()))
        private set
    var book by mutableStateOf(UsageBook(today))
        private set
    private var ready = false
    private var unwritten = false
    /** Harbor is on the screen, so that a word of it is seen. */
    var front = false
        set(on) { field = on; if (on) tell() else save() }
    var says: (String) -> Unit = {}
    /** The limit is reached, or no longer. */
    var turned: () -> Unit = {}

    var limit by mutableStateOf(MobileLimit(prefs.getInt(LIMIT, 0).takeIf { it > 0 }, MobileLimit.Then.entries.firstOrNull { it.name == prefs.getString(THEN, null) } ?: MobileLimit.Then.ask))
        private set
    val month: UsageBook.Sum get() = book.sum(UsageBook.Period.month, today)
    var state by mutableStateOf(MobileLimit.State.off)
        private set

    val onMobile: Boolean get() = mobile()
    private val over: Boolean get() = state == MobileLimit.State.over
    /** To be asked before something is played. */
    val asks: Boolean get() = over && onMobile && limit.then == MobileLimit.Then.ask
    /** What starts by itself is to be small. */
    val spares: Boolean get() = over && onMobile && limit.then == MobileLimit.Then.smaller
    /** Downloads that start by themselves wait for Wi-Fi. Asked from their threads. */
    @Volatile var holdsDownloads = false
        private set

    /** What was kept, read elsewhere. What came meanwhile is in the meter. */
    fun open(kept: UsageBook?) {
        if (ready) return
        ready = true
        if (kept != null) book = kept else unwritten = true
        look()
    }

    /** What came since is written into the book. */
    fun look() {
        if (!ready) return
        val day = UsageBook.day(now())
        val came = meter.take()
        if (day != today || came.isNotEmpty()) {
            today = day
            book = book.add(came).fold(day)
            unwritten = unwritten || came.isNotEmpty()
        }
        weigh()
    }

    fun save() {
        look()
        if (!unwritten) return
        unwritten = false
        file.write(book)
    }

    fun reset() { look(); change(book.reset(today)) }

    fun forget(profiles: Set<String>) { look(); change(profiles.fold(book) { b, p -> b.forget(p) }) }

    private fun change(to: UsageBook) { book = to; unwritten = true; save() }

    /** [gigabytes] null: none. */
    fun set(gigabytes: Int?, then: MobileLimit.Then = limit.then) {
        val other = gigabytes != limit.gigabytes
        limit = MobileLimit(gigabytes, then)
        prefs.edit().putInt(LIMIT, gigabytes ?: 0).putString(THEN, then.name).apply()
        // Another limit is another word.
        if (other) change(book.copy(toldNear = null, toldOver = null)) else weigh()
    }

    private fun weigh() {
        val was = holdsDownloads
        state = limit.state(if (limit.gigabytes == null) 0 else month.mobile)
        holdsDownloads = over
        if (was != holdsDownloads) turned()
        tell()
    }

    /** Once a month that it is near, and once that it is reached; kept for when somebody looks. */
    private fun tell() {
        if (!front || !ready) return
        val gigabytes = limit.gigabytes ?: return
        val month = today.take(7)
        if (over && book.toldOver != month) {
            book = book.copy(toldNear = month, toldOver = month)
            says(listOfNotNull(tr("Your mobile data limit is reached"), if (limit.then == MobileLimit.Then.smaller) tr("Harbor picks smaller sources until next month.") else null).joinToString("\n"))
        } else if (state == MobileLimit.State.near && book.toldNear != month) {
            book = book.copy(toldNear = month)
            says(tr("You have used {used} of {limit} mobile data this month.", "used" to size(this.month.mobile), "limit" to size(gigabytes * 1_000_000_000L)))
        } else return
        unwritten = true
    }

    companion object {
        private const val LIMIT = "usage.mobileLimitGb"
        private const val THEN = "usage.atLimit"
        private const val EVERY = 30_000L

        @SuppressLint("StaticFieldLeak") // The application's context.
        private var one: UsageDesk? = null

        fun get(context: Context): UsageDesk = one ?: context.applicationContext.let { app ->
            UsageDesk(
                UsageFile(File(app.filesDir, "usage.json"), Executors.newSingleThreadExecutor { r -> Thread(r, "usage").apply { isDaemon = true } }),
                app.getSharedPreferences("device", Context.MODE_PRIVATE), Meter.shared, { Networks.mobile.value }, { Formatter.formatShortFileSize(app, it) },
            ).also { one = it }
        }

        /** With the process: from here on everything counts. */
        fun begin(app: Application) {
            Networks.follow(app)
            Meter.shared.isMobile = Networks::isMobile
            Meter.shared.on = true
            val desk = get(app)
            desk.says = { words -> FilmKeeper.film?.takeIf { !it.closed }?.say(words) ?: Says.say(words, "antenna.radiowaves.left.and.right") }
            desk.turned = { PhoneDownloads.get(app).limitTurned() }
            CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch {
                desk.open(kotlinx.coroutines.withContext(Dispatchers.IO) { desk.file.read() })
                while (true) { delay(EVERY); desk.save() }
            }
            app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
                private var seen = 0
                override fun onActivityStarted(a: Activity) { seen++; desk.front = true }
                override fun onActivityStopped(a: Activity) { seen--; if (seen == 0) desk.front = false }
                override fun onActivityCreated(a: Activity, b: Bundle?) {}
                override fun onActivityResumed(a: Activity) {}
                override fun onActivityPaused(a: Activity) {}
                override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
                override fun onActivityDestroyed(a: Activity) {}
            })
        }
    }
}
