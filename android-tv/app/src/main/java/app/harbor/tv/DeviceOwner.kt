package app.harbor.tv

import android.content.SharedPreferences

/**
 * What this TV keeps outside the profiles, and whose Harbor account that is. Nearly everything is
 * kept under a profile's id, which no other account has; the rest is put away when its account
 * leaves and comes back when that one signs in again, as on the Mac (parked-data.ts there).
 */
internal class DeviceOwner(private val prefs: SharedPreferences) {
    val current: String? get() = prefs.getString(OWNER, null)

    /** A TV already signed in when this was added: what it keeps is that account's. */
    fun settle(account: String?) {
        if (account != null && current == null) prefs.edit().putString(OWNER, account).apply()
    }

    /**
     * `account` signed in: the one before it takes its things along. What belongs to nobody (a TV
     * used with Stremio alone) stays for the newcomer. True when another account was on until now.
     */
    fun arrive(account: String): Boolean {
        val before = current
        if (before == account) return false
        if (before != null) leave()
        val e = prefs.edit().putString(OWNER, account)
        for (k in OWNED) prefs.getString(away(account, k), null)?.let { e.putString(k, it).remove(away(account, k)) }
        e.apply()
        return before != null
    }

    /** Signed out: kept for the account's return, or gone for good when the account is (`erase`). */
    fun leave(erase: Boolean = false) {
        val account = current
        val e = prefs.edit().remove(OWNER).remove(POSTERS)
        for (k in OWNED) {
            if (account != null && !erase) prefs.getString(k, null)?.let { e.putString(away(account, k), it) }
            e.remove(k)
        }
        if (erase) e.remove(LAST_PROFILE)
        e.apply()
    }

    /**
     * Choices made while the TV had no profiles go to the account's main profile, where it has
     * none of its own: tracks, speeds, sources, recent searches.
     */
    fun giveChoicesTo(main: String) {
        val all = prefs.all
        val e = prefs.edit()
        var any = false
        for ((key, value) in all) {
            val to = choiceKeyFor(key, main) ?: continue
            any = true
            e.remove(key)
            if (to in all) continue
            when (value) {
                is String -> e.putString(to, value)
                is Boolean -> e.putBoolean(to, value)
                is Float -> e.putFloat(to, value)
            }
        }
        if (any) e.apply()
    }

    companion object {
        const val STREMIO = "authKey"
        const val POSTERS = "introPosters"
        const val LAST_PROFILE = "lastProfile"
        private const val OWNER = "accountOwner"
        private val OWNED = listOf(STREMIO)
        private fun away(account: String, key: String) = "away.$account.$key"

        /** Where a key kept for no profile goes for `main`; null for every other key. */
        internal fun choiceKeyFor(key: String, main: String): String? {
            if (key == "recentSearches/-") return "recentSearches/$main"
            val parts = key.split('.')
            if (parts.size < 2 || parts[0] !in CHOICES || parts[1] != DEVICE_PROFILE) return null
            return (listOf(parts[0], main) + parts.drop(2)).joinToString(".")
        }

        private val CHOICES = setOf("autoplay", "even", "fit", "sound", "sources", "speed", "tracks")
    }
}
