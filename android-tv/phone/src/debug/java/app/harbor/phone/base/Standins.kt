package app.harbor.phone.base

import android.app.Application
import android.content.Intent
import android.net.TrafficStats
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.phone.pace
import app.harbor.phone.usage.UsageDesk
import app.harbor.phone.usage.UsageFile
import app.harbor.tv.Net
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.OkHttpClient

/**
 * Services on this computer in place of the real ones, for trying the app out:
 * `am start -n app.harbor.phone/.MainActivity -e standins "v3-cinemeta.strem.io=http://10.0.2.2:9000,…"`.
 * `*=http://10.0.2.2:9107` sends every host there, which finds the one that was meant in `X-Host` (phone/standin/service.py).
 * `-e pins "<syncId>=1234,…"` gives profiles a PIN, as if one had come from another device.
 * `--ef pace 10` makes every movement ten times as long.
 * `-e count true` holds what Harbor counts against Android's own number for it, in the log.
 * With any given, whatever isn't named is refused, so nothing real is asked by mistake. Read once, before the model is made.
 */
object Standins {
    private var taken = false
    @Volatile private var places: Map<String, HttpUrl> = emptyMap()

    fun take(app: Application, intent: Intent?) {
        intent?.getFloatExtra("pace", 1f)?.let { pace = it }
        if (intent?.getStringExtra("count") == "true") compare(app)
        intent?.getStringExtra("pins")?.split(',')?.forEach { p ->
            val (id, pin) = p.split('=').takeIf { it.size == 2 } ?: return@forEach
            val hash = MessageDigest.getInstance("SHA-256").digest("harbor-profile-v1|$pin".toByteArray()).joinToString("") { "%02x".format(it) }
            Secrets.preferences(app).edit().putString("sharedPin.$id", "${System.currentTimeMillis()}|$hash").apply()
        }
        val said = intent?.getStringExtra("standins") ?: return
        if (taken) return
        taken = true
        places = said.split(',').mapNotNull { p -> p.split('=', limit = 2).takeIf { it.size == 2 }?.let { (host, to) -> host.trim() to to.trim().toHttpUrl() } }.toMap()
        // They stand for the internet, and count as it does.
        Meter.shared.near = places.values.mapTo(HashSet()) { it.host }
        Net.client = join(Net.client.newBuilder()).build()
    }

    private var compares = false

    /** Every two seconds, since this was asked: what came and went by the book, and by Android. */
    fun compare(app: Application) {
        if (compares) return
        compares = true
        val desk = UsageDesk.get(app)
        val main = Handler(Looper.getMainLooper())
        fun book() = desk.run { look(); book.sum(UsageBook.Period.all, today) }
        // The desk may not have read it yet.
        val kept = UsageFile(File(app.filesDir, "usage.json")) { }.read()?.sum(UsageBook.Period.all, desk.today) ?: UsageBook.Sum()
        fun android() = TrafficStats.getUidRxBytes(Process.myUid()) to TrafficStats.getUidTxBytes(Process.myUid())
        val mine = if (desk.book.lines.isEmpty()) kept else book(); val its = android()
        main.postDelayed(object : Runnable {
            override fun run() {
                val b = book(); val a = android()
                val came = b.received - mine.received; val all = a.first - its.first
                Log.i("Count", "came $came of $all (%.2f%%), sent ${b.sent - mine.sent} of ${a.second - its.second}, ${b.kinds}".format(if (all > 0) came * 100.0 / all else 100.0))
                main.postDelayed(this, 2_000)
            }
        }, 2_000)
    }

    /** Goes the same way as the model's own requests; one made before the places were named finds them all the same. */
    fun join(b: OkHttpClient.Builder): OkHttpClient.Builder = b.addInterceptor(Interceptor { chain ->
        val asked = chain.request()
        val at = places.ifEmpty { return@Interceptor chain.proceed(asked) }
        val own = at.values.any { it.host == asked.url.host }
        val to = at[asked.url.host] ?: if (own) null else at["*"] ?: throw IOException("no stand-in for ${asked.url.host}")
        chain.proceed(if (to == null) asked else asked.newBuilder().header("X-Host", asked.url.host).url(asked.url.newBuilder().scheme(to.scheme).host(to.host).port(to.port).build()).build())
    })
}
