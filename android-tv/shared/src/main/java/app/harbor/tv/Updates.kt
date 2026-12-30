package app.harbor.tv

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import okhttp3.Request
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

/** A Harbor for TV release on GitHub that is newer than this install. */
data class TvRelease(val version: String, val notes: List<String>, val apkUrl: String, val apkBytes: Long)

sealed interface UpdateStatus {
    data object Idle : UpdateStatus
    data class Downloading(val done: Long, val total: Long) : UpdateStatus
    /** Android has to be told once that Harbor may install apps; [refused]: back from its page without that. */
    data class NeedsPermission(val refused: Boolean = false) : UpdateStatus
    data object Installing : UpdateStatus
    /** [byHand]: this TV keeps Harbor from installing, so what is left is its web browser. */
    data class Failed(val message: String, val byHand: Boolean = false) : UpdateStatus
}

/*
 * Some TVs have no page to allow installs on, or one that allows nothing. There the update goes on
 * all the same, since Android can ask about it itself; and when that comes to nothing, the TV's web
 * browser, which got Harbor onto it in the first place, gets the new version too.
 */

internal fun byHand(host: AppHost) =
    UpdateStatus.Failed("${host.thisDeviceFirst} doesn't let Harbor update itself. Get the new version in ${host.theDevice}'s web browser and install it from there.", byHand = true)

/** After the browser was asked for: the address too, in case it didn't open or didn't download. */
fun byHandAddress(host: AppHost, opened: Boolean) =
    UpdateStatus.Failed("In ${host.theDevice}'s web browser, open github.com/Xhadou/Harbor/releases and install the newest ${host.appName} .apk.", byHand = opened)

/** What the card says of an install Android ended with `status`; `said` is Android's own reason. */
fun afterInstall(host: AppHost, status: Int, allowed: Boolean, said: String?): UpdateStatus = when {
    // Not allowed, a refusal may be the TV's own and not the person's: saying nothing would lead nowhere.
    !allowed || status == PackageInstaller.STATUS_FAILURE_BLOCKED -> byHand(host)
    status == PackageInstaller.STATUS_FAILURE_ABORTED -> UpdateStatus.Idle
    else -> UpdateStatus.Failed(said?.takeIf { it.isNotBlank() } ?: "Android didn't install the update.")
}

/** Each app is released on the fork under tags of its own ([ReleaseChannel]), so none picks up another's. */
object Updates {
    internal const val API = "https://api.github.com/repos/Xhadou/Harbor/releases?per_page=100"
    private val VERSION = Regex("^(\\d+)\\.(\\d+)\\.(\\d+)")

    fun currentVersion(context: Context): String =
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull() ?: "0.0.0"

    private fun parts(v: String): List<Int>? = VERSION.find(v)?.groupValues?.drop(1)?.map { it.toInt() }

    private fun newer(a: List<Int>, b: List<Int>): Boolean {
        for (i in 0..2) if (a[i] != b[i]) return a[i] > b[i]
        return false
    }

    /** The app's newest release above [current], or null. Parsed off the main thread. */
    suspend fun latest(channel: ReleaseChannel, current: String): TvRelease? {
        parts(current) ?: return null
        val body = Net.get(API)
        return withContext(Dispatchers.Default) { newest(channel, current, body) }
    }

    /** The same of a list already fetched, where the other apps' releases stand between ours. */
    fun newest(channel: ReleaseChannel, current: String, body: String): TvRelease? {
        val now = parts(current) ?: return null
        return Parser.parseToJsonElement(body).jsonArray.mapNotNull { el ->
            val o = el.jsonObject
            if (o["draft"]?.jsonPrimitive?.booleanOrNull == true || o["prerelease"]?.jsonPrimitive?.booleanOrNull == true) return@mapNotNull null
            val tag = o["tag_name"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val version = channel.tag.matchEntire(tag)?.groupValues?.drop(1)?.map { it.toInt() } ?: return@mapNotNull null
            if (!newer(version, now)) return@mapNotNull null
            val apk = o["assets"]?.jsonArray?.map { it.jsonObject }
                ?.firstOrNull { it["name"]?.jsonPrimitive?.contentOrNull?.let(channel.asset::matches) == true } ?: return@mapNotNull null
            val url = apk["browser_download_url"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            version to TvRelease(
                version = version.joinToString("."),
                notes = notes(o["body"]?.jsonPrimitive?.contentOrNull.orEmpty()),
                apkUrl = url,
                apkBytes = apk["size"]?.jsonPrimitive?.longOrNull ?: 0L,
            )
        }.maxWithOrNull { a, b -> if (newer(a.first, b.first)) 1 else if (newer(b.first, a.first)) -1 else 0 }?.second
    }

    /** Up to three bullet points from the release body, read from across the room. */
    private fun notes(body: String): List<String> {
        val lines = body.lines().map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }
        val bullets = lines.filter { it.startsWith("- ") || it.startsWith("* ") }.map { it.drop(2).trim() }
        return (bullets.ifEmpty { lines }).map { it.replace(Regex("\\*\\*|__|`"), "") }.take(3)
    }

    suspend fun download(context: Context, channel: ReleaseChannel, release: TvRelease, onProgress: (Long, Long) -> Unit): File = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "updates").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, "${channel.filePrefix}${release.version}.apk")
        Net.client.newCall(Request.Builder().url(release.apkUrl).build()).execute().use { res ->
            check(res.isSuccessful) { "HTTP ${res.code}" }
            val body = res.body!!
            val total = body.contentLength().takeIf { it > 0 } ?: release.apkBytes
            body.byteStream().use { input ->
                file.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    var done = 0L
                    var reported = 0L
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        done += n
                        // Every 256 KB is enough for a progress line and keeps the UI from recomposing per read.
                        if (done - reported >= 256 * 1024) { reported = done; onProgress(done, total) }
                    }
                    onProgress(done, total)
                }
            }
        }
        file
    }

    fun canInstall(context: Context): Boolean =
        context.packageManager.canRequestPackageInstalls()

    /**
     * Opens the system page that allows Harbor to install apps: Harbor's own, else the list of all
     * apps, else the security settings, whichever this TV has. False when it has none of them.
     */
    fun askInstallPermission(context: Context): Boolean = sequenceOf(
        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")),
        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES),
        Intent(Settings.ACTION_SECURITY_SETTINGS),
    ).any { opens(context, it) }

    /** The APK in the TV's web browser, which downloads and installs it. False when nothing opened. */
    fun openInBrowser(context: Context, release: TvRelease): Boolean = opens(context, Intent(Intent.ACTION_VIEW, Uri.parse(release.apkUrl)))

    fun opens(context: Context, intent: Intent): Boolean =
        runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess

    /** The APK's own compile profile, repacked as the file Android reads beside an APK; null if it has none. */
    fun dexMetadata(apk: File): ByteArray? = ZipFile(apk).use { zip ->
        val parts = listOf("prof", "profm").mapNotNull { ext -> zip.getEntry("assets/dexopt/baseline.$ext")?.let { ext to it } }
        if (parts.none { it.first == "prof" }) return null
        val bytes = ByteArrayOutputStream()
        ZipOutputStream(bytes).use { out ->
            parts.forEach { (ext, entry) ->
                out.putNextEntry(ZipEntry("primary.$ext"))
                zip.getInputStream(entry).use { it.copyTo(out) }
            }
        }
        bytes.toByteArray()
    }

    /**
     * Hands the APK to Android's installer. The result comes back as a [ReleaseChannel.installAction] broadcast that
     * AppModel listens for. Not an activity intent: on Android 9 the installer is still on top when it
     * answers, so an activity intent stacked a second MainActivity with a fresh model over the first.
     */
    fun install(context: Context, channel: ReleaseChannel, apk: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        if (channel.ownPackageOnly) params.setAppPackageName(context.packageName)
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            fun write(name: String, size: Long, input: InputStream) = input.use {
                session.openWrite(name, 0, size).use { out ->
                    it.copyTo(out)
                    session.fsync(out)
                }
            }
            write("base.apk", apk.length(), apk.inputStream())
            // Android 9 to 11 compile the new version from this profile as they install it. Without
            // it an update runs uncompiled until the TV's idle-time pass, which on a slow TV is
            // the difference between stalls of 0.3 s and of 0.08 s. Newer Androids want another format.
            if (Build.VERSION.SDK_INT in 28..30) dexMetadata(apk)?.let { write("base.dm", it.size.toLong(), it.inputStream()) }
            val intent = Intent(channel.installAction).setPackage(context.packageName)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            session.commit(PendingIntent.getBroadcast(context, id, intent, flags).intentSender)
        }
    }
}
