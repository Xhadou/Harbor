package app.harbor.tv

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** What was opened of the vault stays open while it is the same document, the same key and the same profile. */
class VaultOpenedTest {
    private val raw = ByteArray(32) { it.toByte() }
    private val service = FakeService()
    private val prefs = FakePrefs().apply { map["harborUserId"] = "acct"; map["vaultKey.acct"] = VaultCrypto.toBase64(raw) }
    private val vault = Vault(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), service)

    private fun write(id: String, key: String) = runBlocking { vault.writeSealedSetting(id, "tmdbKey", key) }

    @Test fun readTwiceItIsOpenedOnce() {
        write("p1", "one")
        val first = vault.open("p1", "vault")
        assertNotNull(first)
        assertSame(first, vault.open("p1", "vault"))
    }

    @Test fun aWriteAndAPullBringTheNewOne() {
        write("p1", "one")
        assertEquals("one", vault.sealedSetting("p1", "tmdbKey"))
        write("p1", "two")
        assertEquals("two", vault.sealedSetting("p1", "tmdbKey"))
        val elsewhere = Vault(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), service)
        runBlocking { elsewhere.ingest(service.state()); elsewhere.writeSealedSetting("p1", "tmdbKey", "three"); vault.ingest(service.state()) }
        assertEquals("three", vault.sealedSetting("p1", "tmdbKey"))
    }

    @Test fun aPullThatChangesAnotherLeavesItOpen() {
        write("p1", "one"); write("p2", "two")
        runBlocking { vault.ingest(service.state()) }
        val first = vault.open("p1", "vault")
        val elsewhere = Vault(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), service)
        runBlocking { elsewhere.writeSealedSetting("p2", "tmdbKey", "three"); vault.ingest(service.state()) }
        assertSame(first, vault.open("p1", "vault"))
        assertEquals("three", vault.sealedSetting("p2", "tmdbKey"))
    }

    @Test fun letGoItIsOpenedAnew() {
        write("p1", "one")
        val first = vault.open("p1", "vault")
        vault.closeOpened()
        val again = vault.open("p1", "vault")
        assertNotSame(first, again)
        assertEquals(first, again)
    }

    @Test fun withoutTheKeyOrTheAccountNothingStaysOpen() {
        write("p1", "one")
        assertNotNull(vault.open("p1", "vault"))
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { 7 })
        assertNull(vault.open("p1", "vault"))
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(raw)
        assertNotNull(vault.open("p1", "vault"))
        vault.forget()
        assertNull(vault.open("p1", "vault"))
    }
}
