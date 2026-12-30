package app.harbor.phone.base

import android.content.Intent

/** A released app asks the real services only. */
object Standins { fun take(intent: Intent?) {} }
