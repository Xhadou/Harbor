package app.harbor.tv

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StremioLoginsTest {
    @Test fun onlyStremiosOwnWordsAreShown() {
        assertEquals("Wrong passphrase", stremioProblem(StremioRefused("Wrong passphrase")))
        val quoting = runCatching { Parser.parseToJsonElement("""{"result":{"authKey":"made-up-key",,}}""") }.exceptionOrNull()!!
        for (e in listOf(quoting, StremioRefused(""), java.io.IOException("Unable to resolve host"), NullPointerException()))
            assertEquals("Something went wrong. Try again.", stremioProblem(e))
    }

    @Test fun aLockedVaultIsNotAMissingConnection() = runBlocking {
        assertNull(vaultProblem { true })
        assertEquals("This device needs your key", vaultProblem { false })
        assertEquals(networkFailure().message, vaultProblem { throw networkFailure() })
        assertEquals("Couldn't reach Harbor. Check your connection and try again.", vaultProblem { throw IllegalStateException("made-up-key") })
    }

    @Test fun aSignOutTakesTheLoginTypedHereAlong() {
        assertTrue("the same login", typedLoginGoes("k", "k", "sam", "sam", "nora"))
        assertTrue("the only one it has", typedLoginGoes("k", null, "sam", "sam", "sam"))
        assertTrue("the primary's is sealed again from it", typedLoginGoes("k", "newer", "sam", "sam", "sam"))
        assertFalse("another's stays", typedLoginGoes("k", "own", "nora", "nora", "sam"))
        assertFalse("one that uses another's has none to end", typedLoginGoes("k", null, "nora", "sam", "sam"))
        assertFalse(typedLoginGoes(null, null, "sam", "sam", "sam"))
    }
}
