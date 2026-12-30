package app.harbor.phone

import android.content.SharedPreferences
import app.harbor.phone.base.KeyKeeper
import app.harbor.phone.base.LostKey
import app.harbor.phone.base.Sealed
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SealedTest {
    private class Keeper : KeyKeeper {
        var lost = false
        override fun seal(key: ByteArray) = ByteArray(key.size) { (key[it].toInt() xor 0x5A).toByte() }
        override fun open(sealed: ByteArray) = if (lost) throw LostKey() else seal(sealed)
    }

    /** Preferences in memory, standing in for the file. */
    private class File(val held: MutableMap<String, Any?> = linkedMapOf()) : SharedPreferences {
        override fun getAll(): MutableMap<String, *> = held.toMutableMap()
        override fun getString(key: String?, defValue: String?) = held[key] as String? ?: defValue
        override fun getStringSet(key: String?, defValues: MutableSet<String>?) = defValues
        override fun getInt(key: String?, defValue: Int) = defValue
        override fun getLong(key: String?, defValue: Long) = defValue
        override fun getFloat(key: String?, defValue: Float) = defValue
        override fun getBoolean(key: String?, defValue: Boolean) = defValue
        override fun contains(key: String?) = key in held
        override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
        override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
        override fun edit() = object : SharedPreferences.Editor {
            private val todo = mutableListOf<() -> Unit>()
            override fun putString(key: String?, value: String?) = apply { todo += { held[key!!] = value } }
            override fun putStringSet(key: String?, values: MutableSet<String>?) = error("sealed as text")
            override fun putInt(key: String?, value: Int) = error("sealed as text")
            override fun putLong(key: String?, value: Long) = error("sealed as text")
            override fun putFloat(key: String?, value: Float) = error("sealed as text")
            override fun putBoolean(key: String?, value: Boolean) = error("sealed as text")
            override fun remove(key: String?) = apply { todo += { held.remove(key) } }
            override fun clear() = apply { todo.add(0) { held.clear() } }
            override fun commit(): Boolean { todo.forEach { it() }; return true }
            override fun apply() { commit() }
        }
    }

    @Test fun `what is kept can't be read in the file and is there again after a start`() {
        val file = File(); val keeper = Keeper()
        Sealed(file, keeper).edit().putString("token", "harbour-secret").putBoolean("on", true).putInt("n", 7).putLong("at", 5_000_000_000).putFloat("f", 1.5f)
            .putStringSet("ids", mutableSetOf("a:1", "", "ü")).apply()
        assertFalse(file.held.values.any { "harbour-secret" in it.toString() })
        val again = Sealed(file, keeper)
        assertEquals("harbour-secret", again.getString("token", null))
        assertTrue(again.getBoolean("on", false))
        assertEquals(7, again.getInt("n", 0))
        assertEquals(5_000_000_000, again.getLong("at", 0))
        assertEquals(1.5f, again.getFloat("f", 0f))
        assertEquals(setOf("a:1", "", "ü"), again.getStringSet("ids", null))
    }

    @Test fun `a lost key empties it, and it works again`() {
        val file = File(); val keeper = Keeper()
        Sealed(file, keeper).edit().putString("token", "x").apply()
        keeper.lost = true
        val empty = Sealed(file, keeper)
        assertNull(empty.getString("token", null))
        assertFalse("token" in file.held)
        empty.edit().putString("token", "y").apply()
        keeper.lost = false
        assertEquals("y", Sealed(file, keeper).getString("token", null))
    }

    @Test fun `a value put in another's place isn't read`() {
        val file = File(); val keeper = Keeper()
        Sealed(file, keeper).edit().putString("a", "1").putString("b", "2").apply()
        file.held["a"] = file.held["b"]
        assertNull(Sealed(file, keeper).getString("a", null))
    }

    @Test fun `emptied, removed and told of`() {
        val file = File(); val kept = Sealed(file, Keeper())
        val told = mutableListOf<String?>()
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, k -> told += k }
        kept.registerOnSharedPreferenceChangeListener(listener)
        kept.edit().putString("a", "1").putString("b", "2").apply()
        kept.edit().remove("a").apply()
        assertEquals(listOf("a", "b", "a"), told)
        kept.edit().clear().putString("c", "3").apply()
        assertEquals(mapOf("c" to "3"), kept.all)
    }
}
