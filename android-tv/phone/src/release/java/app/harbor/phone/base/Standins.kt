package app.harbor.phone.base

import android.app.Application
import android.content.Intent
import okhttp3.OkHttpClient

/** A released app asks the real services only. */
object Standins {
    fun take(app: Application, intent: Intent?) {}
    fun join(b: OkHttpClient.Builder): OkHttpClient.Builder = b
}
