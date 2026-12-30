package app.harbor.core.base

import android.content.res.AssetManager
import java.io.InputStream

/** A file the app brings along, by name. Throws where there is none. */
typealias FileSource = (name: String) -> InputStream

/** The files of one folder of the app's assets. */
fun AssetManager.folder(path: String): FileSource = { open("$path/$it") }
