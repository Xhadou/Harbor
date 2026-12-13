package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

/** The same reference values as tests/account-password-keys.test.ts: the TV and the Mac must agree. */
class PasswordKeysTest {
    @Test fun matchesWhatTheMacDerives() {
        val keys = passwordKeys(" Test.User ", "correct horse é")
        assertEquals("JCyMjx65pVmUOKHVIXkkczwVQOmYM-0l0ifN0YeBY0Y", keys.authKey)
        assertEquals("mK3S3FyvnMmtLrNrYht5prZMNp75JnKLSVC6KNXNRjI=", VaultCrypto.toBase64(keys.wrapKey))
    }

    @Test fun aCombiningAccentIsTheSamePassword() {
        assertEquals(passwordKeys("test.user", "correct horse \u00e9").authKey, passwordKeys("test.user", "correct horse e\u0301").authKey)
    }
}
