package app.harbor.phone.base

import android.content.Intent
import app.harbor.tv.Net
import java.io.IOException
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor

/**
 * Services on this computer in place of the real ones, for trying the app out:
 * `am start -n app.harbor.phone/.MainActivity -e standins "v3-cinemeta.strem.io=http://10.0.2.2:9000,…"`.
 * With any given, whatever isn't named is refused, so nothing real is asked by mistake. Read once, before the model is made.
 */
object Standins {
    private var taken = false

    fun take(intent: Intent?) {
        val said = intent?.getStringExtra("standins") ?: return
        if (taken) return
        taken = true
        val places = said.split(',').mapNotNull { p -> p.split('=', limit = 2).takeIf { it.size == 2 }?.let { (host, to) -> host.trim() to to.trim().toHttpUrl() } }.toMap()
        Net.client = Net.client.newBuilder().addInterceptor(Interceptor { chain ->
            val asked = chain.request()
            val own = places.values.any { it.host == asked.url.host }
            val to = places[asked.url.host] ?: if (own) null else throw IOException("no stand-in for ${asked.url.host}")
            chain.proceed(if (to == null) asked else asked.newBuilder().url(asked.url.newBuilder().scheme(to.scheme).host(to.host).port(to.port).build()).build())
        }).build()
    }
}
