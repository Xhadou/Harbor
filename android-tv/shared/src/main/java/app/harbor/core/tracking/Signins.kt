package app.harbor.core.tracking

import app.harbor.tv.Trackers

/** The sign-ins kept beside the trackers' (Letterboxd), as text, under the Mac's key. Tests stand in their own. */
interface Signins {
    /** The one the profile uses: its own, or the primary's. */
    fun signin(profile: String, key: String): String?
    fun source(profile: String, key: String): String
    fun keep(owner: String, key: String, value: String?, quiet: Boolean = false)

    /** Signing in here is choosing one's own. */
    fun connectOwn(profile: String, key: String, value: String)
}

class TrackerSignins(private val trackers: Trackers) : Signins {
    override fun signin(profile: String, key: String): String? = trackers.signin(profile, key)
    override fun source(profile: String, key: String): String = trackers.source(profile, key)
    override fun keep(owner: String, key: String, value: String?, quiet: Boolean) = trackers.keep(owner, key, value, quiet)
    override fun connectOwn(profile: String, key: String, value: String) = trackers.connectOwn(profile, key, value)
}
