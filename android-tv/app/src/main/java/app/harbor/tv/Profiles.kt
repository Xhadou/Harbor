package app.harbor.tv

import android.content.SharedPreferences
import java.security.MessageDigest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** A Harbor profile as the sync server carries it (the plain, readable `profiles` section). */
data class TvProfile(val syncId: String, val name: String, val avatar: String?, val color: String, val isPrimary: Boolean) {
    /** Avatars are bundled with the app, the same files the Mac uses. */
    val avatarUri: String? get() = avatar?.takeIf { it.startsWith("/") }?.let { "file:///android_asset$it" }
}

/** Harbor's account server: the same sign-in and `profiles` roster the Mac app uses. */
class HarborAccount(private val prefs: SharedPreferences) {
    private val api = "https://harborcommunity.site/themes/api"
    private var token: String? = prefs.getString("harborToken", null)
    private var refresh: String? = prefs.getString("harborRefresh", null)

    val signedIn: Boolean get() = token != null
    val username: String? get() = prefs.getString("harborUser", null)

    suspend fun signIn(username: String, password: String) {
        val body = buildJsonObject { put("username", username); put("password", password) }.toString()
        val (code, text) = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            val req = Request.Builder().url("$api/identity/api/login")
                .header("User-Agent", "Mozilla/5.0 (Linux; Android 9) Harbor")
                .post(body.toRequestBody("application/json".toMediaType())).build()
            Net.client.newCall(req).execute().use { it.code to it.body!!.string() }
        }
        val d = runCatching { Parser.parseToJsonElement(text).jsonObject }.getOrNull() ?: error("Harbor answered $code")
        val t = d["token"]?.jsonPrimitive?.contentOrNull ?: error("${d["error"]?.jsonPrimitive?.contentOrNull ?: "Could not sign in to Harbor"} (HTTP $code)")
        token = t
        refresh = d["refresh"]?.jsonPrimitive?.contentOrNull
        prefs.edit().putString("harborToken", t).putString("harborRefresh", refresh)
            .putString("harborUser", d["user"]?.jsonObject?.get("username")?.jsonPrimitive?.contentOrNull ?: username).apply()
    }

    fun signOut() {
        token = null; refresh = null
        prefs.edit().remove("harborToken").remove("harborRefresh").remove("harborUser").remove("roster").apply()
    }

    private suspend fun renew(): Boolean {
        val r = refresh ?: return false
        val d = runCatching {
            Parser.parseToJsonElement(Net.post("$api/identity/api/token/refresh", buildJsonObject { put("refresh", r) }.toString())).jsonObject
        }.getOrNull() ?: return false
        val t = d["token"]?.jsonPrimitive?.contentOrNull ?: return false
        token = t
        refresh = d["refresh"]?.jsonPrimitive?.contentOrNull ?: r
        prefs.edit().putString("harborToken", t).putString("harborRefresh", refresh).apply()
        return true
    }

    private suspend fun authedGet(url: String): String = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        suspend fun once(): okhttp3.Response = Net.client.newCall(Request.Builder().url(url).header("Authorization", "Bearer $token").build()).execute()
        var r = once()
        if (r.code == 401 && renew()) { r.close(); r = once() }
        r.use { check(it.isSuccessful) { "Harbor answered ${it.code}" }; it.body!!.string() }
    }

    /** The household's profiles, newest from the server; the last good copy is kept for offline launches. */
    suspend fun roster(): List<TvProfile> {
        val state = Parser.parseToJsonElement(authedGet("$api/sync/v1/state")).jsonObject
        val docs = state["docs"]?.jsonArray ?: error("Harbor sent an unexpected answer")
        val doc = docs.firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == "account:profiles" }
        val list = parseRoster(doc?.jsonObject?.get("value"))
        prefs.edit().putString("roster", encodeRoster(list)).apply()
        return list
    }

    fun cachedRoster(): List<TvProfile> = runCatching { parseRoster(Parser.parseToJsonElement(prefs.getString("roster", "")!!)) }.getOrDefault(emptyList())

    private fun parseRoster(v: kotlinx.serialization.json.JsonElement?): List<TvProfile> {
        val arr: JsonArray = when (v) {
            is JsonObject -> v["profiles"]?.jsonArray
            is JsonArray -> v
            else -> null
        } ?: return emptyList()
        return arr.mapNotNull {
            val o = it.jsonObject
            if (o["deletedAt"]?.jsonPrimitive?.contentOrNull?.let { d -> d != "null" } == true) return@mapNotNull null
            TvProfile(
                syncId = o["syncId"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null,
                name = o["name"]?.jsonPrimitive?.contentOrNull ?: "Profile",
                avatar = o["avatar"]?.jsonPrimitive?.contentOrNull?.takeIf { a -> a != "null" },
                color = o["color"]?.jsonPrimitive?.contentOrNull ?: "#888888",
                isPrimary = o["isPrimary"]?.jsonPrimitive?.contentOrNull == "true",
            )
        }
    }

    private fun encodeRoster(list: List<TvProfile>): String = buildJsonArray {
        list.forEach { p -> add(buildJsonObject { put("syncId", p.syncId); put("name", p.name); p.avatar?.let { put("avatar", it) }; put("color", p.color); put("isPrimary", p.isPrimary) }) }
    }.toString()
}

/** A profile PIN lives on this TV only: the server never carries one (see profile-sync/types.ts). */
class PinStore(private val prefs: SharedPreferences) {
    private fun hash(id: String, pin: String): String =
        MessageDigest.getInstance("SHA-256").digest("harbor-tv|$id|$pin".toByteArray()).joinToString("") { "%02x".format(it) }
    fun has(id: String) = prefs.contains("pin.$id")
    fun check(id: String, pin: String) = prefs.getString("pin.$id", null) == hash(id, pin)
    fun set(id: String, pin: String) = prefs.edit().putString("pin.$id", hash(id, pin)).apply()
    fun clear(id: String) = prefs.edit().remove("pin.$id").apply()
}
