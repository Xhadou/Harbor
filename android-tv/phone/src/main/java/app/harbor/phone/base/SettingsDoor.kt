package app.harbor.phone.base

import app.harbor.tv.TvProfile

/** Whether there are Settings for whoever is on: not for a child, nor for nobody. The PIN of locked tabs is `AppModel.settingsLocked`. */
val TvProfile?.hasSettings: Boolean get() = this != null && !kid
