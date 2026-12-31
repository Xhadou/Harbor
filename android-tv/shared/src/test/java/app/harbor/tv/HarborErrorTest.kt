package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HarborErrorTest {
    @Test fun rateLimitedReadsAsWords() {
        val e = apiFailure(429, """{"error":"rate_limited"}""")
        assertEquals("Too many attempts in a row. Wait a minute, then try again.", e.message)
        assertEquals("rate_limited", e.code)
    }

    @Test fun badCredentialsReadsAsWords() {
        val e = apiFailure(401, """{"error":"bad_credentials"}""")
        assertEquals("That username and password don't match. Check both and try again.", e.message)
    }

    @Test fun thePasswordIsSentOnlyToAnAccountThatNeedsItOnce() = kotlinx.coroutines.runBlocking {
        val sent = mutableListOf<Boolean>()
        withPasswordUpgrade { sent += it }
        assertEquals(listOf(false), sent)
        sent.clear()
        withPasswordUpgrade { sent += it; if (!it) throw apiFailure(409, """{"error":"password_upgrade"}""") }
        assertEquals(listOf(false, true), sent)
        sent.clear()
        val refused = runCatching { withPasswordUpgrade<Unit> { sent += it; throw apiFailure(403, """{"error":"bad_credentials"}""") } }
        assertEquals("bad_credentials", (refused.exceptionOrNull() as HarborException).code)
        assertEquals(listOf(false), sent)
    }

    @Test fun aRefusalSaysWhichAnswerItIsAbout() {
        fun about(code: String, reason: String? = null) = apiFailure(400, """{"error":"$code"${reason?.let { ",\"message\":\"$it\"" }.orEmpty()}}""").about
        for (reason in listOf("too-short", "invalid", "reserved", "taken", "profanity", "max-length")) assertEquals(reason, TypedPart.Name, about("validation", reason))
        assertEquals(TypedPart.Name, about("username_taken")); assertEquals(TypedPart.Name, about("blocked_text"))
        assertEquals(TypedPart.Password, about("password_too_short")); assertEquals(TypedPart.Password, about("validation", "password_too_short"))
        assertEquals(TypedPart.Key, about("recovery_invalid"))
        for (none in listOf("bad_credentials", "rate_limited", "validation", "mystery_code")) assertNull(none, about(none))
        assertNull(networkFailure().about)
    }

    @Test fun neverShowsTheStatusNumber() {
        for ((status, body) in listOf(429 to "", 500 to "oops", 401 to "{}", 418 to """{"error":"mystery_code"}""")) {
            val m = apiFailure(status, body).message!!
            assertFalse(m, m.contains("HTTP"))
            assertFalse(m, m.contains(status.toString()))
            assertFalse(m, m.contains("mystery_code"))
        }
    }

    @Test fun cloudflareHtmlPageIsNotParsedAsJson() {
        val html = "<!DOCTYPE html><html><head><title>Error 1015</title></head><body>You are being rate limited</body></html>"
        assertEquals(accountMessage("rate_limited", null, 429), apiFailure(429, html).message)
        assertEquals("Harbor isn't answering right now. Try again in a moment.", apiFailure(502, html).message)
        assertEquals("Harbor isn't answering right now. Try again in a moment.", apiFailure(522, html).message)
        assertEquals("Something went wrong. Try again.", apiFailure(403, html).message)
    }

    @Test fun jsonThatIsNotAnObjectDoesNotCrash() {
        assertEquals("Something went wrong. Try again.", apiFailure(400, "[1,2]").message)
        assertEquals("Something went wrong. Try again.", apiFailure(400, "null").message)
        assertEquals("Something went wrong. Try again.", apiFailure(400, "").message)
    }

    @Test fun anErrorFieldThatIsNotAStringFallsBackToTheStatus() {
        assertEquals("Too many attempts in a row. Wait a minute, then try again.", apiFailure(429, """{"error":{"code":1}}""").message)
        assertEquals("Something went wrong. Try again.", apiFailure(400, """{"error":[1],"message":{"a":1}}""").message)
    }

    @Test fun validationUsesItsReason() {
        assertEquals("Your password needs to be at least 8 characters.", apiFailure(422, """{"error":"validation","message":"password_too_short"}""").message)
        assertEquals("That name is too short. Use at least 3 characters.", apiFailure(422, """{"error":"validation","message":"too-short"}""").message)
        assertEquals("Please check the details you entered and try again.", apiFailure(422, """{"error":"validation","message":"???"}""").message)
    }

    @Test fun serviceCodesTheMacMapsAreMappedHere() {
        assertEquals("This account has been suspended. Reach out to support if you think that's wrong.", accountMessage("banned", null, 403))
        assertEquals("That username is already taken. Try a different one.", accountMessage("username_taken", null, 409))
        assertEquals("Please sign in again to continue.", accountMessage("auth_required", null, 401))
        assertEquals("Your session expired. Sign in again.", accountMessage("refresh_invalid", null, 401))
        assertEquals("That username and recovery key don't match.", accountMessage("recovery_invalid", null, 401))
    }

    @Test fun aPageAskingOnlyForThePasswordSpeaksOnlyOfThePassword() {
        assertEquals("That password isn't right. Try again.", passwordMessage(apiFailure(403, """{"error":"bad_credentials"}""")))
        assertEquals("Couldn't reach Harbor. Check your connection and try again.", passwordMessage(networkFailure()))
    }

    @Test fun anUnknownCodeFallsBackToTheStatus() {
        assertEquals("Please sign in again to continue.", apiFailure(401, """{"error":"unauthorized"}""").message)
        assertEquals("That is too much to sync. Older entries were dropped, but it still did not fit.", apiFailure(413, """{"error":"Document too large.","key":"x"}""").message)
        assertEquals("Something went wrong. Try again.", apiFailure(400, """{"error":"nope"}""").message)
    }

    @Test fun onlyPassingTroubleIsWorthTryingAgain() {
        assertTrue(apiFailure(429, "").retryable)
        assertTrue(apiFailure(503, "<html/>").retryable)
        assertTrue(networkFailure().retryable)
        assertFalse(apiFailure(413, "").retryable)
        assertFalse(apiFailure(422, "").retryable)
        assertFalse(apiFailure(401, "").retryable)
        assertNull(networkFailure().code.takeIf { it != "network" })
        assertEquals("Couldn't reach Harbor. Check your connection and try again.", networkFailure().message)
    }

    @Test fun theLogHearsOfTheKindAndNeverTheWords() {
        assertEquals("HTTP 403", HttpError(403).forLog())
        assertEquals("401 bad_credentials", HarborException(401, "bad_credentials", "https://a.example/key").forLog())
        assertEquals("IllegalStateException", IllegalStateException("https://a.example/secret-key/stream.json").forLog())
    }

    @Test fun onlyAPictureWithoutAKeyIsToldToOtherApps() {
        val open = "https://images.metahub.space/poster/small/tt1/img"
        assertEquals(open, openPicture("https://api.ratingposterdb.com/key/imdb/poster-default/tt1.jpg", null, open))
        assertNull(openPicture("$open?key=k", "http://images.metahub.space/poster/small/tt1/img", "https://me:pw@image.tmdb.org/a.jpg", "not an address"))
    }
}
