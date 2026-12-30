package app.harbor.core.downloads

import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Where this phone keeps its saved films and the list of them: a folder of the app's own, which the app keeps out of
 * every backup. It goes with the account's other things when somebody else signs in, and with the account when that is
 * deleted. `write`: where the list is written, one after the other; it comes with every change of a download.
 */
class DownloadPlace(val folder: File, private val write: (() -> Unit) -> Unit = { it() }) {
    private val list = File(folder, "list.json")
    /** A list that made no sense, kept for whoever can read it. */
    private val aside = File(folder, "list-unread.json")
    private val json = Json { ignoreUnknownKeys = true }
    private val items = ListSerializer(DownloadItem.serializer())

    /** The list is there and can't be read for now. */
    class Shut : Exception("shut")

    /** A file is written down by its name alone. `now`: what was saved while the list couldn't be read, and isn't in it. Throws `Shut`. */
    fun kept(now: List<DownloadItem> = emptyList()): List<DownloadItem> {
        if (!list.exists()) return emptyList()
        val text = runCatching { list.readText() }.getOrNull() ?: throw Shut()
        val read = runCatching { json.decodeFromString(items, text) }.getOrNull() ?: run {
            putAside()
            return emptyList()
        }
        // One of nobody's could be neither seen nor deleted.
        val all = read.filter { it.owner != null }
        sweep(all + now)
        return all.map { finished(it.copy(path = File(folder, it.path).path)) }
    }

    /** Its file came whole, and Harbor ended before that was written down: a file has its name only once it is whole. */
    private fun finished(d: DownloadItem): DownloadItem {
        val file = File(d.path)
        if (!d.active || !file.isFile || File(d.partPath).exists() || (d.total != null && d.total != file.length())) return d
        return d.copy(status = DownloadItem.Status.done, received = file.length(), total = file.length(), error = null, brought = null)
    }

    fun keep(all: List<DownloadItem>) = write {
        folder.mkdirs()
        val short = all.map { it.copy(path = File(it.path).name) }
        val next = File(folder, "list.json.next")
        runCatching {
            next.writeText(json.encodeToString(items, short))
            Files.move(next.toPath(), list.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
        }
    }

    private fun putAside() {
        aside.delete()
        list.renameTo(aside)
        aside.setLastModified(System.currentTimeMillis())
    }

    private fun known(all: List<DownloadItem>): Set<String> =
        all.flatMap { listOf(File(it.path).name, File(it.partPath).name) }.toSet() + list.name + aside.name

    private fun strays(all: List<DownloadItem>): List<File> {
        val known = known(all)
        return folder.listFiles().orEmpty().filter { it.name !in known }
    }

    /** Files no download stands for any more. What lay here before a list that made no sense may be somebody's film, and stays. */
    private fun sweep(all: List<DownloadItem>) {
        val since = if (aside.exists()) aside.lastModified() else 0
        for (f in strays(all)) if (f.lastModified() > since) f.delete()
    }

    /** A file no list says anything of but its name. */
    data class LeftFile(val name: String, val files: List<File>, val bytes: Long)

    /** The files of a list that made no sense, each with what is there of the rest of it, by name. */
    fun left(all: List<DownloadItem>): List<LeftFile> {
        if (!aside.exists()) return emptyList()
        return strays(all).groupBy { it.name.removeSuffix(".part") }
            .map { (name, files) -> LeftFile(name, files, files.sumOf { it.length() }) }.sortedBy { it.name.lowercase() }
    }

    /** With the last of them the list goes too: it stands for nothing any more. */
    fun forgetAside(all: List<DownloadItem>) {
        if (left(all).isEmpty()) aside.delete()
    }
}
