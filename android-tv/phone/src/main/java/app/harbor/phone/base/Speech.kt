package app.harbor.phone.base

import android.content.Context
import android.content.SharedPreferences
import app.harbor.core.base.Words
import app.harbor.core.base.folder
import java.util.Locale

/** The language Harbor speaks: the profile's, as last known on this phone; before there is one, the phone's own. */
object Speech {
    private lateinit var prefs: SharedPreferences

    fun begin(context: Context) {
        prefs = context.getSharedPreferences("speech", Context.MODE_PRIVATE)
        Words.language = prefs.getString("language", null) ?: Locale.getDefault().language
        Words.source = context.assets.folder("Strings")
    }

    fun speak(code: String) {
        val known = Words.normalize(code)
        prefs.edit().putString("language", known).apply()
        Words.language = known
    }
}
