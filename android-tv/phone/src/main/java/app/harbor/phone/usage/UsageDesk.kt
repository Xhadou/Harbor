package app.harbor.phone.usage

import android.annotation.SuppressLint
import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.usage.Meter
import app.harbor.core.usage.MobileLimit
import app.harbor.core.usage.Sizes
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.UsageKeeper
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.Says
import app.harbor.phone.player.FilmKeeper

typealias UsageFile = app.harbor.core.usage.UsageFile

/** Keeps the book of what is fetched, and holds the month's mobile data against the viewer's limit. Used on the main thread. */
class UsageDesk internal constructor(
    file: UsageFile, private val prefs: SharedPreferences, meter: Meter,
    private val mobile: () -> Boolean, private val size: (Long) -> String, now: () -> Long = System::currentTimeMillis,
) : UsageKeeper(file, meter, now) {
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

    /** A word of it is only said while somebody sees it. */
    override fun seen() = tell()
    override fun looked() = weigh()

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

        @SuppressLint("StaticFieldLeak") // The application's context.
        private var one: UsageDesk? = null

        fun get(context: Context): UsageDesk = one ?: context.applicationContext.let { app ->
            UsageDesk(
                UsageFile.of(app),
                app.getSharedPreferences("device", Context.MODE_PRIVATE), Meter.shared, { Networks.mobile.value }, { Sizes.of(app)(it) },
            ).also { one = it }
        }

        /** With the process: from here on everything counts. */
        fun begin(app: Application) {
            Networks.follow(app)
            Meter.shared.isMobile = Networks::isMobile
            val desk = get(app)
            desk.says = { words -> FilmKeeper.film?.takeIf { !it.closed }?.say(words) ?: Says.say(words, "antenna.radiowaves.left.and.right") }
            desk.turned = { PhoneDownloads.get(app).limitTurned() }
            desk.follow(app)
        }
    }
}
