package app.harbor.phone.downloads

import app.harbor.core.downloads.DownloadNet
import app.harbor.core.downloads.DownloadRoom
import app.harbor.core.downloads.FetchRequest
import app.harbor.core.downloads.FetchStep
import app.harbor.core.downloads.FetchTries
import app.harbor.core.downloads.FetchTrouble
import app.harbor.core.downloads.FetchesFiles
import app.harbor.core.downloads.FileInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

/**
 * Brings a file with OkHttp. What is there stands in `<name>.part` and is gone on from where the server takes a range.
 * Holds back on the mobile network unless it is allowed, keeps three per server, and leaves the phone its 500 MB.
 */
class OkHttpFetcher(
    private val way: () -> DownloadNet.Way,
    private val mobile: () -> Boolean,
    private val free: (File) -> Long,
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(30, TimeUnit.SECONDS).readTimeout(FetchesFiles.SILENCE_SECONDS.toLong(), TimeUnit.SECONDS).build(),
    private val rest: suspend (Long) -> Unit = { delay(it) },
) : FetchesFiles {
    private class Handle {
        @Volatile var stopped = false
        @Volatile var call: Call? = null
    }

    private val handles = ConcurrentHashMap<String, Handle>()
    private val hosts = ConcurrentHashMap<String, Semaphore>()

    private fun held() = DownloadNet.wait(way(), mobile()) != null

    override fun start(request: FetchRequest): Flow<FetchStep> {
        val h = Handle()
        handles[request.id] = h
        return flow {
            try {
                bring(request, h)
            } finally {
                handles.remove(request.id, h)
            }
        }.flowOn(Dispatchers.IO)
    }

    private suspend fun FlowCollector<FetchStep>.bring(request: FetchRequest, h: Handle) {
        val part = File(request.destination + ".part")
        val host = hosts.getOrPut(request.url.substringAfter("://").takeWhile { it !in "/?#" }.substringAfterLast('@').lowercase()) { Semaphore(FetchesFiles.PER_HOST) }
        var tries = FetchTries()
        while (true) {
            while (!h.stopped && held()) rest(500)
            var slot = false
            while (!h.stopped && !slot) {
                slot = host.tryAcquire()
                if (!slot) rest(200)
            }
            var heard = false
            var ranged = false
            var pause = 0L
            try {
                if (h.stopped) break
                attempt(request, h, part) { heard = true; ranged = it }
                return
            } catch (e: IOException) {
                if (h.stopped) break
                // Gone over to the mobile network: no fault of the source.
                if (held()) continue
                tries = tries.got(part.length())
                when (val next = tries.broke(heard, ranged)) {
                    is FetchTries.Next.GiveUp -> throw next.why
                    is FetchTries.Next.Again -> {
                        tries = next.tries
                        pause = next.afterSeconds
                    }
                }
            } finally {
                if (slot) host.release()
            }
            var waited = 0L
            while (!h.stopped && waited < pause * 1000) {
                rest(200)
                waited += 200
            }
        }
        emit(FetchStep.Cancelled(part.length()))
    }

    private suspend fun FlowCollector<FetchStep>.attempt(request: FetchRequest, h: Handle, part: File, answered: (ranged: Boolean) -> Unit) {
        val have = part.length()
        val asked = Request.Builder().url(request.url)
        for ((k, v) in request.headers) asked.header(k, v)
        if (request.headers.keys.none { it.equals("User-Agent", true) }) asked.header("User-Agent", FetchesFiles.BROWSER)
        asked.header("Accept-Encoding", "identity")
        if (have > 0) asked.header("Range", "bytes=$have-")
        val call = client.newCall(asked.build())
        h.call = call
        if (h.stopped) call.cancel()
        call.execute().use { r ->
            val range = r.header("Content-Range")
            val whole = range?.substringAfter('/')?.toLongOrNull()
            answered(false)
            if (have > 0 && r.code == 416) {
                if (whole == have) return finish(part, request.destination)
                part.delete()
                throw IOException("range")
            }
            val on = have > 0 && r.code == 206 && range?.substringAfter("bytes ")?.substringBefore('-')?.toLongOrNull() == have
            if (r.code == 206 && have > 0 && !on) {
                part.delete()
                throw IOException("range")
            }
            val body = r.body ?: throw IOException("empty")
            val length = body.contentLength().takeIf { it >= 0 }
            val base = if (on) have else 0L
            val total = if (on) whole ?: length?.plus(have) else length
            val ranged = on || r.header("Accept-Ranges") == "bytes"
            answered(ranged)
            if (!r.isSuccessful) throw FetchTrouble.of(r.code, null, 0, ByteArray(0)) ?: FetchTrouble.Refused(r.code)
            val source = body.source()
            if (!on) {
                val head = source.peek().let { it.request(16); it.buffer.snapshot().let { b -> b.substring(0, minOf(16, b.size)).toByteArray() } }
                FetchTrouble.of(r.code, r.header("Content-Type"), total ?: Long.MAX_VALUE, head)?.let { throw it }
            }
            val folder = part.absoluteFile.parentFile ?: throw FetchTrouble.Disk()
            folder.mkdirs()
            if (!DownloadRoom.holds((total ?: base) - base, free(folder))) throw FetchTrouble.NoRoom()
            emit(FetchStep.Started(base, total))
            var got = base
            var checked = base
            var told = 0L
            val buffer = ByteArray(1 shl 16)
            val out = try {
                FileOutputStream(part, on)
            } catch (_: IOException) {
                throw FetchTrouble.Disk()
            }
            out.use {
                while (true) {
                    val n = source.read(buffer)
                    if (n < 0) break
                    if (h.stopped || held()) throw IOException("stopped")
                    try {
                        out.write(buffer, 0, n)
                    } catch (_: IOException) {
                        throw if (free(folder) < DownloadRoom.RESERVE) FetchTrouble.NoRoom() else FetchTrouble.Disk()
                    }
                    got += n
                    if (got - checked >= 4L shl 20) {
                        checked = got
                        if (free(folder) < DownloadRoom.RESERVE) throw FetchTrouble.NoRoom()
                    }
                    val now = System.nanoTime() / 1_000_000
                    if (now - told >= 200) {
                        told = now
                        emit(FetchStep.Received(got, total))
                    }
                }
            }
            if (total != null && got < total) throw IOException("short")
            finish(part, request.destination)
        }
    }

    private suspend fun FlowCollector<FetchStep>.finish(part: File, destination: String) {
        val got = part.length()
        try {
            Files.move(part.toPath(), File(destination).toPath(), StandardCopyOption.REPLACE_EXISTING)
        } catch (_: IOException) {
            throw FetchTrouble.Disk()
        }
        emit(FetchStep.Finished(got))
    }

    /** Nothing goes on by itself: the fetch lives in the app's process, and is asked for again from its part. */
    override suspend fun resume(id: String, file: String, wanted: () -> Boolean): Flow<FetchStep>? = null

    override fun pause(id: String) {
        val h = handles[id] ?: return
        h.stopped = true
        h.call?.cancel()
    }

    override fun cancel(id: String) = pause(id)

    override suspend fun info(file: String): FileInfo = withContext(Dispatchers.IO) {
        val f = File(file)
        FileInfo(f.exists(), f.isFile, f.canonicalPath)
    }

    override suspend fun delete(file: String) = withContext(Dispatchers.IO) {
        val f = File(file)
        if (f.isFile && !f.delete()) throw IOException("delete")
    }
}
