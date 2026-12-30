package app.harbor.phone.base

import app.harbor.tv.AppModel
import app.harbor.tv.TvProfile

/** Whether Settings open for the profile that is on: at once, after its PIN, or never. */
enum class SettingsDoor {
    Open, Pin, Shut;

    companion object {
        /** `held`: tabs of it are locked, and its PIN wasn't typed for them since it came in. */
        fun of(p: TvProfile?, held: Boolean): SettingsDoor = if (p == null || p.kid) Shut else if (held) Pin else Open
    }
}

/** The profile that is on has tabs locked, and nobody has typed its PIN for them yet. */
val AppModel.tabsHeld: Boolean get() = app.harbor.tv.Place.entries.any { it.lockKey != null && !shown(it) } || holds("calendar")
