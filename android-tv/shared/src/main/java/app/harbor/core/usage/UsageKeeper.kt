package app.harbor.core.usage

import android.app.Activity
import android.app.Application
import android.content.Context
import android.os.Bundle
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/** The book as a file of this device alone: in no account, backup, report or log. */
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

    companion object {
        private val form = Json { ignoreUnknownKeys = true }

        /** The app's own, written by a thread of its own. */
        fun of(context: Context) =
            UsageFile(File(context.filesDir, "usage.json"), Executors.newSingleThreadExecutor { r -> Thread(r, "usage").apply { isDaemon = true } })
    }
}

/** Keeps the book of what is fetched. Used on the main thread. */
open class UsageKeeper(private val file: UsageFile, private val meter: Meter, private val now: () -> Long = System::currentTimeMillis) {
    var today by mutableStateOf(UsageBook.day(now()))
        private set
    var book by mutableStateOf(UsageBook(today))
        protected set
    protected var ready = false
        private set
    protected var unwritten = false
    /** Harbor is on the screen. */
    var front = false
        set(on) { field = on; if (on) seen() else save() }

    /** Harbor came to the screen. */
    protected open fun seen() {}
    /** The book holds all that came until now. */
    protected open fun looked() {}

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
        looked()
    }

    fun save() {
        look()
        if (!unwritten) return
        unwritten = false
        file.write(book)
    }

    fun reset() { look(); change(book.reset(today)) }

    fun forget(profiles: Set<String>) { look(); change(profiles.fold(book) { b, p -> b.forget(p) }) }

    protected fun change(to: UsageBook) { book = to; unwritten = true; save() }

    /** With the process: from here on everything counts. What came is written down every half minute, and when Harbor leaves the screen. */
    fun follow(app: Application) {
        meter.on = true
        CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch {
            open(withContext(Dispatchers.IO) { file.read() })
            while (true) { delay(EVERY); save() }
        }
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            private var shown = 0
            override fun onActivityStarted(a: Activity) { shown++; front = true }
            override fun onActivityStopped(a: Activity) { shown--; if (shown == 0) front = false }
            override fun onActivityCreated(a: Activity, b: Bundle?) {}
            override fun onActivityResumed(a: Activity) {}
            override fun onActivityPaused(a: Activity) {}
            override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: Activity) {}
        })
    }

    private companion object { const val EVERY = 30_000L }
}
