package app.harbor.core.tracking

import app.harbor.tv.Trackers

/** The sign-ins kept beside the trackers' (Letterboxd's old one), as text, under the Mac's key. Tests stand in their own. */
interface Signins {
    /** The one this profile itself has; never the primary's. */
    fun kept(profile: String, key: String): String?
    fun keep(owner: String, key: String, value: String?, quiet: Boolean = false)
}

class TrackerSignins(private val trackers: Trackers) : Signins {
    override fun kept(profile: String, key: String): String? = trackers.kept(profile, key)
    override fun keep(owner: String, key: String, value: String?, quiet: Boolean) = trackers.keep(owner, key, value, quiet)
}
