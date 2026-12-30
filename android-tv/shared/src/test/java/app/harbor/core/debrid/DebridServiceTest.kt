package app.harbor.core.debrid

import app.harbor.core.Fixtures
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DebridServiceTest {
    // Every key its own, as the libraries read last are kept by it.
    private fun rd(http: DebridHttp, key: String = "k", pause: DebridPause = quick) = RealDebrid(key, http, pause)
    private fun tb(http: DebridHttp, key: String = "k") = TorBox(key, http, quick)
    private fun ad(http: DebridHttp, key: String = "k") = AllDebrid(key, http, quick)
    private fun pm(http: DebridHttp, key: String = "k") = Premiumize(key, http)
    private fun dl(http: DebridHttp, key: String = "k") = DebridLinkService(key, http, quick)

    // Real-Debrid

    private val rdFiles = """[{"id":1,"path":"/Show.S01E01.mkv","bytes":900,"selected":0},{"id":2,"path":"/Show.S01E02.mkv","bytes":800,"selected":1},{"id":3,"path":"/a.txt","bytes":1,"selected":0}]"""

    @Test fun realDebridSelectsTheEpisodesFileAndUnrestrictsItsLink() {
        val talk = Talk(mapOf(
            "POST /rest/1.0/torrents/addMagnet" to listOf(answer(201, """{"id":"T1"}""")),
            "GET /rest/1.0/torrents/info/T1" to listOf(
                answer(200, """{"status":"waiting_files_selection","files":$rdFiles,"links":[]}"""),
                answer(200, """{"status":"downloaded","files":$rdFiles,"links":["https://real-debrid.com/d/X"]}"""),
            ),
            "POST /rest/1.0/torrents/selectFiles/T1" to listOf(answer(204)),
            "POST /rest/1.0/unrestrict/link" to listOf(answer(200, """{"download":"https://dl.test/f.mkv","filename":"f.mkv","filesize":800}""")),
        ))
        val link = talk.asks { rd(it).link(hash, 0, EpisodeHint(1, 2)) }
        assertEquals(DebridLink("https://dl.test/f.mkv", "f.mkv", 800.0), link)
        assertEquals("https://api.real-debrid.com/rest/1.0/torrents/addMagnet", talk.sent.first().url)
        assertEquals("magnet=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash", talk.sent.first().body)
        assertEquals("application/x-www-form-urlencoded", talk.sent.first().headers["content-type"])
        assertEquals("files=2", talk.sent.first { "selectFiles" in it.url }.body)
        assertEquals("link=https%3A%2F%2Freal-debrid.com%2Fd%2FX", talk.sent.last().body)
        assertTrue(talk.sent.all { it.headers["authorization"] == "Bearer k" && it.headers["accept"] == "application/json" && "=k" !in it.url })
    }

    @Test fun realDebridTakesWhatIsNotHeldOffTheAccountAgain() {
        val talk = talk(
            "POST /rest/1.0/torrents/addMagnet" to """{"id":"T1"}""",
            "GET /rest/1.0/torrents/info/T1" to """{"status":"downloading","progress":3,"files":[]}""",
        )
        assertEquals("not-cached", talk.asks { code { rd(it).link(hash, null, null) } })
        assertEquals("DELETE /rest/1.0/torrents/delete/T1", talk.paths.last())
    }

    @Test fun realDebridTakesATorrentOffWhenNobodyWaitsForItAnyMore() {
        val talk = talk(
            "POST /rest/1.0/torrents/addMagnet" to """{"id":"T1"}""",
            "GET /rest/1.0/torrents/info/T1" to """{"status":"magnet_conversion","files":$rdFiles}""",
            "POST /rest/1.0/torrents/selectFiles/T1" to "{}",
        )
        talk.asks { http ->
            val waits = CompletableDeferred<Unit>()
            val pause = DebridPause { waits.complete(Unit); awaitCancellation() }
            var got: Any? = null
            val job = launch { got = runCatching { rd(http, pause = pause).link(hash, null, null) }.exceptionOrNull() }
            waits.await()
            job.cancelAndJoin()
            assertTrue(got is kotlinx.coroutines.CancellationException)
        }
        assertEquals("DELETE /rest/1.0/torrents/delete/T1", talk.paths.last())
    }

    @Test fun realDebridSaysWhyItRefuses() {
        val cases = listOf(
            Triple(403, """{"error":"permission_denied: premium only"}""", "not-premium"), Triple(401, """{"error":"bad_token"}""", "unauthorized"),
            Triple(402, "", "not-premium"), Triple(509, "", "traffic-limit"), Triple(429, "", "rate-limited"), Triple(503, "", "upstream-unavailable"),
            Triple(404, """{"error":"unknown_ressource"}""", "unknown_ressource"), Triple(500, "<html>", "http-500"), Triple(200, "<html>", "parse-error"),
        )
        for ((status, body, want) in cases) {
            assertEquals(want, Talk(mapOf("GET /rest/1.0/user" to listOf(answer(status, body)))).asks { code { rd(it).account() } })
        }
        assertEquals("network-error", runBlocking { code { rd(unreachable()).account() } })
    }

    @Test fun realDebridReadsAnAccount() {
        val talk = talk("GET /rest/1.0/user" to """{"username":"me","email":"a@b.c","premium":1000,"expiration":"2027-01-02T03:04:05.000Z"}""")
        assertEquals(DebridAccount(DebridSlug.rd, "me", "a@b.c", true, 1_798_859_045), talk.asks { rd(it).account() })
    }

    @Test fun realDebridReadsItsLibraryPageByPageAndKeepsIt() {
        val page = List(100) { """{"id":"$it","hash":"AB$it","filename":"F$it","bytes":5,"status":"${if (it == 0) "downloading" else "downloaded"}"}""" }.joinToString(",", "[", "]")
        val talk = Talk(mapOf("GET /rest/1.0/torrents" to listOf(answer(200, page), answer(503))))
        talk.asks { http ->
            val all = rd(http, "library-rd").library()
            assertEquals(99, all.size)
            assertEquals(DebridEntry(DebridSlug.rd, "1", "ab1", "F1", 5.0), all.first())
            assertEquals(all, rd(http, "library-rd").library())
        }
        assertEquals(listOf("limit=100&page=1", "limit=100&page=2"), talk.sent.map { it.url.substringAfter('?') })
    }

    @Test fun aLibraryIsKeptForFiveMinutesAndByItsKey() {
        var now = 0L
        val cache = DebridLibraryCache { now }
        val list = listOf(DebridEntry(DebridSlug.rd, "1", "a", "A"))
        cache.set(DebridSlug.rd, "one", list)
        assertNull(cache.get(DebridSlug.rd, "two"))
        assertNull(cache.get(DebridSlug.tb, "one"))
        now = 299_999
        assertEquals(list, cache.get(DebridSlug.rd, "one"))
        now = 300_000
        assertNull(cache.get(DebridSlug.rd, "one"))
    }

    // TorBox

    private fun torrent(id: Int, state: String, ready: Boolean) =
        """{"id":$id,"hash":"${hash.uppercase()}","name":"Film","download_state":"$state","download_finished":$ready,"progress":0,"files":[{"id":4,"name":"Film/film.mkv","short_name":"film.mkv","size":5000}]}"""

    @Test fun torBoxUsesTheCopyInTheAccountAndDropsTheOthers() {
        val talk = Talk(mapOf(
            "GET /v1/api/torrents/mylist" to listOf(
                answer(200, """{"success":true,"data":[${torrent(9, "downloading", false)},${torrent(7, "cached", true)}]}"""),
                answer(200, """{"success":true,"data":${torrent(7, "cached", true)}}"""),
            ),
            "GET /v1/api/torrents/requestdl" to listOf(answer(200, """{"success":true,"data":"https://dl.test/x"}""")),
            "POST /v1/api/torrents/controltorrent" to listOf(answer(200, """{"success":true}""")),
        ))
        talk.asks { http ->
            assertEquals(DebridLink("https://dl.test/x", "Film/film.mkv", 5000.0), tb(http, "k&").link(hash, null, null))
            withTimeout(5.seconds) { while ("POST /v1/api/torrents/controltorrent" !in talk.paths) delay(10) }
        }
        assertFalse("POST /v1/api/torrents/createtorrent" in talk.paths)
        assertEquals("https://api.torbox.app/v1/api/torrents/requestdl?token=k%26&torrent_id=7&file_id=4&zip_link=false", talk.sent.first { "requestdl" in it.url }.url)
        val gone = talk.sent.first { "controltorrent" in it.url }
        assertEquals("""{"torrent_id":9,"operation":"delete"}""", gone.body)
        assertEquals("application/json; charset=utf-8", gone.headers["content-type"])
    }

    @Test fun torBoxAddsAgainWhatIsGoneFromTheAccount() {
        val talk = Talk(mapOf(
            "GET /v1/api/torrents/mylist" to listOf(
                answer(200, """{"data":[${torrent(7, "cached", true)}]}"""), answer(200, """{"data":null}"""), answer(200, """{"data":null}"""), answer(200, """{"data":${torrent(8, "cached", true)}}"""),
            ),
            "POST /v1/api/torrents/createtorrent" to listOf(answer(200, """{"data":{"torrent_id":8}}""")),
            "GET /v1/api/torrents/requestdl" to listOf(answer(200, """{"data":"https://dl.test/y"}""")),
        ))
        assertEquals("https://dl.test/y", talk.asks { tb(it).link(hash.uppercase(), null, null) }.url)
        assertEquals("magnet=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash&allow_zip=false&as_queued=false", talk.sent.first { it.method == "POST" }.body)
    }

    @Test fun torBoxQueuesOnlyWhatItDoesNotHave() {
        val empty = talk("GET /v1/api/torrents/mylist" to """{"success":true,"data":[]}""", "POST /v1/api/torrents/createtorrent" to """{"success":true,"data":{"queued_id":3}}""")
        empty.asks { tb(it).queue(hash) }
        assertEquals("magnet=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash&allow_zip=false&as_queued=true", empty.sent.last().body)
        val has = talk("GET /v1/api/torrents/mylist" to """{"success":true,"data":[${torrent(9, "downloading", false)}]}""")
        has.asks { tb(it).queue(hash) }
        assertEquals(listOf("GET /v1/api/torrents/mylist"), has.paths)
    }

    @Test fun torBoxReadsBothShapesOfItsCacheAnswer() {
        val other = "cd".repeat(20)
        for (data in listOf("""{"$hash":{"name":"x"},"$other":false}""", """[{"hash":"${hash.uppercase()}"},{"hash":"ffff"}]""")) {
            val talk = talk("GET /v1/api/torrents/checkcached" to """{"success":true,"data":$data}""")
            assertEquals(setOf(hash), talk.asks { tb(it).cached(listOf(hash, other)) })
            assertEquals("https://api.torbox.app/v1/api/torrents/checkcached?hash=$hash&hash=$other&format=object&list_files=false", talk.sent.single().url)
        }
    }

    @Test fun oneBatchThatFailsSaysNothing() {
        val hashes = List(30) { "%040x".format(it) }
        val talk = Talk(mapOf("GET /v1/api/torrents/checkcached" to listOf(answer(500), answer(200, hashes.joinToString(",", """{"data":[""", "]}") { """{"hash":"$it"}""" }))))
        assertTrue(talk.asks { tb(it).cached(hashes) }.size in listOf(5, 25))
        assertEquals(2, talk.sent.size)
    }

    // AllDebrid, Premiumize, Debrid-Link

    @Test fun allDebridNeverTakesAnotherTorrentsLink() {
        val talk = talk(
            "POST /v4/magnet/upload" to """{"status":"success","data":{"magnets":[{"id":5}]}}""",
            "POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":[{"id":4,"statusCode":4,"files":[{"n":"b.mkv","s":9,"l":"https://ad/bad"}]},{"id":5,"statusCode":4,"files":[{"n":"g.mkv","s":9,"l":"https://ad/good"}]}]}}""",
            "GET /v4/link/unlock" to """{"status":"success","data":{"link":"https://dl.test/g","filename":"g.mkv","filesize":9}}""",
        )
        assertEquals("https://dl.test/g", talk.asks { ad(it).link(hash, null, null) }.url)
        assertEquals("magnets%5B%5D=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash", talk.sent.first().body)
        assertEquals("https://api.alldebrid.com/v4/link/unlock?link=https%3A%2F%2Fad%2Fgood&agent=Harbor", talk.sent.last().url)
        assertEquals("https://api.alldebrid.com/v4.1/magnet/status?agent=Harbor" to "id=5", talk.sent[1].url to talk.sent[1].body)
        assertEquals(3, talk.sent.size)
        val bad = talk("GET /v4/user" to """{"status":"error","error":{"code":"AUTH_BAD_APIKEY"}}""")
        assertEquals("AUTH_BAD_APIKEY", bad.asks { code { ad(it).account() } })
        assertEquals("https://api.alldebrid.com/v4/user?agent=Harbor", bad.sent.single().url)
    }

    /** A season in folders, and its files asked for apart where the torrent itself came without them. */
    @Test fun allDebridFindsTheEpisodeInTheFolders() {
        val upload = "POST /v4/magnet/upload" to """{"status":"success","data":{"magnets":[{"id":5}]}}"""
        val talk = talk(
            upload,
            "POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":{"id":5,"statusCode":4}}}""",
            "POST /v4/magnet/files" to """{"status":"success","data":{"magnets":[{"id":"4","files":[{"n":"Show.S01E02.mkv","s":9,"l":"https://ad/bad"}]},{"id":"5","files":[{"n":"Show","e":[{"n":"Show.S01E01.mkv","s":7,"l":"https://ad/1"},{"n":"More","e":[{"n":"Show.S01E02.mkv","s":8,"l":"https://ad/2"}]}]},{"n":"a.txt","s":1,"l":"https://ad/t"}]}]}}""",
            "GET /v4/link/unlock" to """{"status":"success","data":{"link":"https://dl.test/2","filename":"2.mkv","filesize":8}}""",
        )
        assertEquals("https://dl.test/2", talk.asks { ad(it).link(hash, null, EpisodeHint(1, 2)) }.url)
        assertTrue("link=https%3A%2F%2Fad%2F2&" in talk.sent.last().url)
        assertEquals("id%5B%5D=5", talk.sent.single { "/magnet/files" in it.url }.body)
        val gone = talk(
            upload,
            "POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":[{"id":5,"statusCode":4}]}}""",
            "POST /v4/magnet/files" to """{"status":"success","data":{"magnets":[{"id":"5","error":{"code":"MAGNET_INVALID_ID","message":"x"}}]}}""",
        )
        assertEquals("MAGNET_INVALID_ID", gone.asks { code { ad(it).link(hash, null, null) } })
    }

    @Test fun allDebridsLibraryKnowsTheFilesOfWhatIsReady() {
        val talk = talk(
            "POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":[{"id":1,"filename":"Film","size":9,"hash":"ABCD","statusCode":4},{"id":2,"filename":"Coming","statusCode":1},{"id":3,"filename":"Show","size":15,"statusCode":4}]}}""",
            "POST /v4/magnet/files" to """{"status":"success","data":{"magnets":[{"id":"3","files":[{"n":"Show","e":[{"n":"1.mkv","s":7,"l":"l1"},{"n":"2.mkv","s":8,"l":"l2"}]}]},{"id":"1","files":[{"n":"film.mkv","s":9,"l":"l0"}]}]}}""",
        )
        assertEquals(
            listOf(
                DebridEntry(DebridSlug.ad, "1", "abcd", "Film", 9.0, listOf(DebridEntry.File("l0", "film.mkv", 9.0))),
                DebridEntry(DebridSlug.ad, "3", "", "Show", 15.0, listOf(DebridEntry.File("l1", "1.mkv", 7.0), DebridEntry.File("l2", "2.mkv", 8.0))),
            ),
            talk.asks { ad(it, "library-key").library() },
        )
        assertEquals("id%5B%5D=1&id%5B%5D=3", talk.sent.last().body)
        // Nothing there is nothing to ask the files of.
        val none = talk("POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":[]}}""")
        assertEquals(emptyList<DebridEntry>(), none.asks { ad(it, "another-library-key").library() })
        assertEquals(1, none.sent.size)
    }

    @Test fun allDebridWaitsForADelayedLink() {
        val talk = Talk(mapOf(
            "POST /v4/magnet/upload" to listOf(answer(200, """{"status":"success","data":{"magnets":[{"id":5}]}}""")),
            "POST /v4.1/magnet/status" to listOf(answer(200, """{"status":"success","data":{"magnets":{"id":5,"statusCode":4,"files":[{"n":"g.mkv","l":"https://ad/good"}]}}}""")),
            "GET /v4/link/unlock" to listOf(answer(200, """{"status":"success","data":{"delayed":12}}""")),
            "GET /v4/link/delayed" to listOf(answer(200, """{"status":"success","data":{"status":1}}"""), answer(200, """{"status":"success","data":{"status":2,"link":"https://dl.test/late"}}""")),
        ))
        assertEquals("https://dl.test/late", talk.asks { ad(it).link(hash, null, null) }.url)
        assertEquals("https://api.alldebrid.com/v4/link/delayed?id=12&agent=Harbor", talk.sent.last().url)
    }

    @Test fun premiumizePlaysItsOwnCopyWhenThatIsReady() {
        val talk = talk("POST /api/transfer/directdl" to """{"status":"success","content":[{"path":"F/a.txt","size":"99999","link":"https://dl.test/t"},{"path":"F/a.mkv","size":"700","link":"https://dl.test/a","stream_link":"https://dl.test/s","transcode_status":"finished"}]}""")
        assertEquals(DebridLink("https://dl.test/s", "a.mkv", 700.0), talk.asks { pm(it).link(hash, null, null) })
        assertEquals("https://www.premiumize.me/api/transfer/directdl?apikey=k", talk.sent.single().url)
        assertEquals("src=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash", talk.sent.single().body)
        assertEquals("not-cached", talk("POST /api/transfer/directdl" to """{"status":"success","content":[]}""").asks { code { pm(it).link(hash, null, null) } })
        assertEquals("unauthorized", talk("GET /api/account/info" to """{"status":"error","message":"Not_logged_in"}""").asks { code { pm(it).account() } })
        val cache = talk("GET /api/cache/check" to """{"status":"success","response":[false,true]}""")
        assertEquals(setOf("bb"), cache.asks { pm(it).cached(listOf("AA", "BB")) })
        assertEquals("https://www.premiumize.me/api/cache/check?items%5B%5D=aa&items%5B%5D=bb&apikey=k", cache.sent.single().url)
    }

    @Test fun debridLinkWaitsForItsBoxAndLeavesNothingBehind() {
        val talk = Talk(mapOf(
            "POST /api/v2/seedbox/add" to listOf(answer(200, """{"success":true,"value":{"id":"b1"}}""")),
            "GET /api/v2/seedbox/list" to listOf(
                answer(200, """{"success":true,"value":[]}"""),
                answer(200, """{"success":true,"value":[{"id":"b1","status":6,"files":[{"id":"1","name":"a.mkv","size":70,"downloadUrl":"https://dl.test/a"}]}]}"""),
            ),
        ))
        assertEquals("https://dl.test/a", talk.asks { dl(it).link(hash, null, null) }.url)
        assertEquals("url=magnet%3A%3Fxt%3Durn%3Abtih%3A$hash&async=true", talk.sent.first().body)
        assertEquals("https://debrid-link.com/api/v2/seedbox/list?ids=b1", talk.sent.last().url)
        val slow = talk("POST /api/v2/seedbox/add" to """{"success":true,"value":{"id":"b1"}}""", "GET /api/v2/seedbox/list" to """{"success":true,"value":[{"id":"b1","status":2,"downloadPercent":4}]}""")
        assertEquals("not-cached", slow.asks { code { dl(it).link(hash, null, null) } })
        assertEquals("DELETE /api/v2/seedbox/b1/remove", slow.paths.last())
    }

    @Test fun debridLinkSaysWhatItHolds() {
        val talk = talk("GET /api/v2/seedbox/cached" to """{"success":true,"value":{"aa":{"name":"x"},"cc":[]}}""")
        assertEquals(setOf("aa", "cc"), talk.asks { dl(it).cached(listOf("AA", "bb", "cc")) })
        assertEquals("https://debrid-link.com/api/v2/seedbox/cached?url=aa%2Cbb%2Ccc", talk.sent.single().url)
    }

    // All five

    private val all = DebridSlug.entries.map { slug -> { http: DebridHttp, key: String -> slug.service(key, http, quick) } }
    private val users = listOf("/rest/1.0/user", "/v1/api/user/me", "/v4/user", "/api/account/info", "/api/v2/account/infos")
    private val pack = """[{"id":1,"path":"P/Show.S01E01.mkv","name":"P/Show.S01E01.mkv","filename":"Show.S01E01.mkv","bytes":900,"size":900,"selected":0,"link":"https://dl.test/1","downloadUrl":"https://dl.test/1"},
        {"id":2,"path":"P/Show.S01E02.mkv","name":"P/Show.S01E02.mkv","filename":"Show.S01E02.mkv","bytes":800,"size":800,"selected":1,"link":"https://dl.test/2","downloadUrl":"https://dl.test/2"}]"""

    @Test fun theEpisodesFileComesOutOfASeason() {
        val answers = arrayOf(
            "POST /rest/1.0/torrents/addMagnet" to """{"id":"T"}""", "GET /rest/1.0/torrents/info/T" to """{"status":"downloaded","files":$pack,"links":["https://dl.test/2"]}""",
            "POST /rest/1.0/unrestrict/link" to """{"download":"https://dl.test/2"}""",
            "GET /v1/api/torrents/mylist" to """{"data":{"id":3,"download_finished":true,"files":$pack}}""", "POST /v1/api/torrents/createtorrent" to """{"data":{"torrent_id":3}}""",
            "GET /v1/api/torrents/requestdl" to """{"data":"https://dl.test/2"}""",
            "POST /v4/magnet/upload" to """{"status":"success","data":{"magnets":[{"id":5}]}}""", "POST /v4.1/magnet/status" to """{"status":"success","data":{"magnets":[{"id":5,"statusCode":4,"files":[{"n":"P","e":[{"n":"Show.S01E01.mkv","s":900,"l":"https://dl.test/1"},{"n":"Show.S01E02.mkv","s":800,"l":"https://dl.test/2"}]}]}]}}""",
            "GET /v4/link/unlock" to """{"status":"success","data":{"link":"https://dl.test/2"}}""",
            "POST /api/transfer/directdl" to """{"status":"success","content":$pack}""",
            "POST /api/v2/seedbox/add" to """{"value":{"id":"b"}}""", "GET /api/v2/seedbox/list" to """{"value":[{"id":"b","status":6,"files":$pack}]}""",
        )
        for (made in all) {
            val talk = talk(*answers)
            val (name, link) = talk.asks { http -> made(http, "k").let { it.name to it.link(hash, 0, EpisodeHint(1, 2)) } }
            assertEquals(name, "https://dl.test/2", link.url)
            if (name == "TorBox") assertTrue(talk.sent.any { "file_id=2" in it.url })
            if (name == "AllDebrid") assertTrue(talk.sent.last().url.contains("link=https%3A%2F%2Fdl.test%2F2&"))
            assertEquals(name, "episode-unconfirmed", talk(*answers).asks { http -> code { made(http, "k").link(hash, 0, EpisodeHint(1, 9)) } })
        }
    }

    private val sentences = DebridWords::key

    @Test fun aWrongKeyAUsedUpAccountAndABusyServiceAreSaidInWords() {
        val wrong = "Your debrid key was rejected. Check it in Settings."
        val over = "Your debrid subscription has expired."
        val busy = "The debrid service is rate-limiting us. Try again in a moment."
        val down = "The debrid service returned a server error and is temporarily unavailable. Try again in a moment or pick another source."
        // By service: what it answers to a wrong key, and to an account that ran out.
        val said = listOf(
            answer(401, """{"error":"bad_token"}""") to answer(403, """{"error":"need premium"}"""),
            answer(403, """{"error":"BAD_TOKEN"}""") to answer(402),
            answer(200, """{"status":"error","error":{"code":"AUTH_BAD_APIKEY"}}""") to answer(200, """{"status":"error","error":{"code":"MUST_BE_PREMIUM"}}"""),
            answer(200, """{"status":"error","message":"Invalid API key"}""") to answer(200, """{"status":"error","message":"Account expired"}"""),
            answer(401, """{"error":"badToken"}""") to answer(403, """{"error":"premiumOnly"}"""),
        )
        all.forEachIndexed { i, made ->
            fun told(a: okhttp3.mockwebserver.MockResponse) = Talk(mapOf("GET ${users[i]}" to listOf(a))).asks { http -> sentences(code { made(http, "k").account() }!!) }
            assertEquals(users[i], wrong, told(said[i].first))
            assertEquals(users[i], over, told(said[i].second))
            assertEquals(users[i], busy, told(answer(429)))
            assertEquals(users[i], down, told(answer(503)))
            assertEquals(users[i], down, told(answer(502, "<html>")))
            assertEquals(users[i], "Check your connection and try again.", sentences(runBlocking { code { made(unreachable(), "k").account() } }!!))
        }
        assertEquals("Check your connection and try again.", DebridDesk.Trouble(DebridSlug.rd, "network-error").words)
    }

    @Test fun allDebridsReasonCountsWhateverItsStatus() {
        fun told(status: Int, code: String) = talk1(status, """{"status":"error","error":{"code":"$code"}}""").asks { code { ad(it).account() } }!!
        assertEquals("AUTH_BAD_APIKEY", told(401, "AUTH_BAD_APIKEY"))
        assertEquals("Your debrid subscription has expired.", sentences(told(403, "FREE_TRIAL_LIMIT_REACHED")))
        assertEquals("AllDebrid is temporarily unavailable (server error).", DebridDesk.Trouble(DebridSlug.ad, told(503, "MAINTENANCE")).words)
        // Forbidden alone may be the network or the country, and not the key.
        assertEquals("http-403", sentences(talk1(403, "<html>").asks { code { ad(it).account() } }!!))
    }

    private fun talk1(status: Int, body: String) = Talk(mapOf("GET /v4/user" to listOf(answer(status, body))))

    @Test fun anEncryptedRequestIsNotLedOnToAnOpenOne() {
        val open = "http://a.test/".toHttpUrl()
        val closed = "https://a.test/".toHttpUrl()
        assertTrue(DebridHttp.mayLead(open, closed) && DebridHttp.mayLead(open, open) && DebridHttp.mayLead(closed, closed))
        assertFalse(DebridHttp.mayLead(closed, open))
    }

    @Test fun aWrongKeyIsToldOfEveryLibrary() {
        val refused = answer(401, """{"error":"x"}""")
        all.forEachIndexed { i, made ->
            val lists = listOf("GET /rest/1.0/torrents", "GET /v1/api/torrents/mylist", "POST /v4.1/magnet/status", "GET /api/transfer/list", "GET /api/v2/seedbox/list")
            val trouble = Talk(mapOf(lists[i] to listOf(refused))).asks { http -> DebridDesk(listOf(made(http, "wrong-$i"))).libraries().troubles.single() }
            assertEquals("${DebridSlug.entries[i].serviceName} rejected your API key.", trouble.words)
        }
    }

    @Test fun nothingThatFailsRepeatsAKeyOrALink() {
        val key = "S3CRETKEY"
        val echo = """{"status":"error","error":"no $key for https://dl.test/$key/film.mkv","detail":"$key magnet:?xt=$key","message":"$key","code":"$key"}"""
        val coded = """{"status":"error","error":{"code":"$key https://dl.test/x"}}"""
        all.forEachIndexed { i, made ->
            for (a in listOf(answer(200, echo), answer(400, echo), answer(401, echo), answer(500, echo), answer(200, coded), answer(400, "<html>$key"))) {
                val f = Talk(mapOf("GET ${users[i]}" to listOf(a))).asks { http -> runCatching { made(http, key).account() }.exceptionOrNull() }
                if (f != null) assertSilent(f, key)
            }
            assertSilent(runBlocking { runCatching { made(unreachable(), key).account() }.exceptionOrNull()!! }, key)
            // Characters that no header can hold.
            val odd = "$key\nX: ü"
            val f = Talk(mapOf("GET ${users[i]}" to listOf(answer(401)))).asks { http -> runCatching { made(http, odd).account() }.exceptionOrNull()!! }
            assertSilent(f, key)
            assertEquals(users[i], "Your debrid key was rejected. Check it in Settings.", sentences((f as DebridFailure).code))
        }
        val link = DebridLink("https://dl.test/$key", "f", 1.0)
        val entry = DebridEntry(DebridSlug.ad, "1", "h", "n", files = listOf(DebridEntry.File("https://dl.test/$key", "f.mkv")))
        val refused = DebridDesk.Refused(listOf(DebridDesk.Tried(DebridSlug.rd, "https://dl.test/$key")))
        for (it in listOf(link, entry, DebridDesk.Linked(link, DebridSlug.rd), DebridDesk.Trouble(DebridSlug.rd, key), refused, refused.message)) {
            assertFalse("$it", key in "$it")
        }
    }

    private fun assertSilent(f: Throwable, key: String) {
        val all = f.stackTraceToString() + f.message + f + (f as DebridFailure).code
        assertFalse(all, key in all || "dl.test" in all)
        assertNull(f.cause)
    }

    @Test fun whoStopsWaitingIsNotHeldUp() {
        val talk = Talk(mapOf("GET /rest/1.0/user" to listOf(answer(200, "{}").setSocketPolicy(SocketPolicy.NO_RESPONSE))))
        talk.asks { http ->
            assertNull(withTimeoutOrNull(300) { rd(http).account() })
            // The request itself is over too, long before its own time is.
            withTimeout(5.seconds) { while (talk.running > 0) delay(10) }
        }
        val cache = Talk(mapOf("GET /v1/api/torrents/checkcached" to listOf(answer(200, "{}").setSocketPolicy(SocketPolicy.NO_RESPONSE))))
        assertNull(cache.asks { http -> withTimeoutOrNull(300) { tb(http).cached(listOf(hash)) } })
    }

    @Test fun keysHaveTheirPlaceInTheSettings() {
        assertEquals(listOf("rdKey", "tbKey", "adKey", "pmKey", "dlKey"), DebridSlug.entries.map { it.keyField })
    }

    @Test fun valuesAreWrittenAsTheMacWritesThem() {
        assertEquals("a%20b%2Bc%26%C3%BC*", "a b+c&ü*".queryEncoded)
        assertEquals("a%5B%5D=b%20c%2B%25*'".replace("'", "%27"), formEncoded(listOf("a[]" to "b c+%*'")))
    }

    // The library beside the addons' sources

    @Test fun libraryStreamsAsTheReleasedAppFindsThem() {
        val all = Fixtures.json("debrid-library")
        val entries = all["entries"].list!!.map { e ->
            DebridEntry(DebridSlug.rd, e["id"].text!!, e["hash"].text!!, e["name"].text!!, files = e["files"].list?.map { DebridEntry.File(it["id"].text!!, it["name"].text!!) })
        }
        val cases = all["cases"].list!!
        assertEquals(9, cases.size)
        for (c in cases) {
            val q = c["query"]
            val query = DebridLibrary.Query(q["type"].text == "movie", q["title"].text!!, q["year"].looseInt?.toInt(), q["season"].looseInt?.toInt(), q["episode"].looseInt?.toInt())
            val want = c["streams"].list!!.map(AddonStream::of)
            assertEquals("$q", want, runBlocking { DebridLibrary.streams(entries, query) })
        }
    }

    @Test fun anAnimeListingAsksByEpisodeAlone() {
        assertEquals(DebridLibrary.Query(false, "A", 2020, null, 3), DebridLibrary.Query.asked("series", "kitsu:1", "A", 2020, 1, 3))
        assertEquals(DebridLibrary.Query(false, "A", 2020, 1, 3), DebridLibrary.Query.asked("series", "tt1", "A", 2020, 1, 3))
    }
}
