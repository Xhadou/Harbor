package app.harbor.tv

import app.harbor.core.base.tr
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject

/**
 * What Account & profiles changes: the household's profiles on the roster, what other profiles
 * may do, and a Harbor account made on the TV. One change at a time; what went wrong is in [note].
 */
class AccountEdits internal constructor(private val model: AppModel, private val prefs: SharedPreferences) {
    /** Why the last change didn't go through, in the words to show. */
    var note by mutableStateOf<String?>(null)
    var working by mutableStateOf(false)
        private set
    /** A new account is being made, or its recovery key is still to be written down. */
    val busy: Boolean get() = working || recovery != null
    /** Counts failed answers, so a page asking again starts afresh. */
    var attempt by mutableIntStateOf(0)
        private set
    /** The new account's recovery key, shown once after it is made; "" when the service sent none. */
    var recovery by mutableStateOf<String?>(null)
        private set
    /** The username last tried for a new account, kept for the next try. */
    var lastUsername by mutableStateOf("")
        private set
    private var seen by mutableIntStateOf(0)

    // ------------------------------------------------------------ who may do what

    private fun primary(): TvProfile? = model.profiles.firstOrNull { it.isPrimary }

    private fun localKey() = "privileges.${model.harbor.accountId}"

    /**
     * The primary's privileges for the others. Its settings document says, once it carries them;
     * until then what was last set on this TV, since the Mac keeps them on the machine they were set on.
     */
    fun privileges(): SecondaryPrivileges {
        seen
        val synced = primary()?.let { model.profileSettings.read(it.syncId) }
        if (synced?.get(SecondaryPrivileges.SETTING) is JsonObject) return SecondaryPrivileges.from(synced)
        val local = prefs.getString(localKey(), null)?.let { runCatching { Parser.parseToJsonElement(it) as? JsonObject }.getOrNull() }
        return SecondaryPrivileges.from(local?.let { JsonObject(mapOf(SecondaryPrivileges.SETTING to it)) })
    }

    fun allows(what: Capability): Boolean = Permissions.allows(model.active, privileges(), what)

    /** Whether the profile that is on sees `topic` in Settings. */
    fun topicShown(topic: SettingsTopic): Boolean = Permissions.topicShown(model.active, privileges(), topic)

    fun setPrivilege(field: String, on: Boolean) {
        val main = primary() ?: return
        if (!allows(Capability.Permissions)) return
        val stored = model.profileSettings.read(main.syncId)?.get(SecondaryPrivileges.SETTING) as? JsonObject
        val next = privileges().with(field, on).toJson(stored)
        prefs.edit().putString(localKey(), next.toString()).apply()
        seen++
        note = null
        model.viewModelScope.launch {
            val saved = runCatching { model.profileSettings.write(main.syncId, mapOf(SecondaryPrivileges.SETTING to next)) }.getOrDefault(false)
            if (!saved) android.util.Log.w("HarborTV", "privileges kept on this TV only")
            seen++
        }
    }

    // ------------------------------------------------------------ profiles

    /** Sends `edit` (the roster and the time) and adopts what was sent; `after` once it is in. */
    fun change(edit: (JsonObject, Long) -> JsonObject?, after: () -> Unit = {}) {
        if (working) return
        working = true
        note = null
        model.viewModelScope.launch {
            runCatching { model.harbor.editRoster { edit(it, System.currentTimeMillis()) } }
                .onSuccess { list ->
                    if (list == null) {
                        note = tr("Couldn't change that profile. It may have changed on another device.")
                        attempt++
                    } else {
                        adopt(list)
                        after()
                    }
                }
                .onFailure {
                    note = (it as? HarborException)?.message ?: tr("Couldn't save the change. Try again.")
                    attempt++
                }
            working = false
        }
    }

    private fun adopt(list: List<TvProfile>) {
        model.profiles = list
        model.active = model.active?.let { a -> list.firstOrNull { it.syncId == a.syncId } ?: a }
    }

    fun add(name: String, after: () -> Unit) {
        val id = newSyncId()
        val colour = freeColour(model.profiles.map { it.color })
        change({ v, now -> addProfile(v, id, name, colour, null, now) }, after)
    }

    fun remove(p: TvProfile, after: () -> Unit) {
        if (!allows(Capability.OtherProfiles)) return
        val active = model.active?.syncId
        val heir = loginHeir(model.profiles, p.syncId)
        fun remove(done: () -> Unit = {}) = change({ v, now -> removeProfile(v, p.syncId, active, heir, now) }) {
            model.forgetProfiles(setOf(p.syncId))
            done()
            after()
        }
        if (heir == null) return remove()
        // Others use the Stremio login this profile holds. It is sealed for the one taking it over
        // first: with the profile gone, nothing else on the account would hold it.
        if (model.vault.status() == VaultStatus.Locked) {
            note = "Others use ${p.name}'s Stremio account. Unlock ${model.host.thisDevice} first, so it can be passed on"
            attempt++
            return
        }
        val login = model.vault.stremioLogin(p.syncId)
        if (working) return
        if (login == null) {
            // No Stremio account: the addons the others use are the ones Harbor keeps with this profile.
            val addons = model.vault.addons(p.syncId)
            if (addons.isEmpty()) return remove()
            working = true
            note = null
            model.viewModelScope.launch {
                val passed = runCatching { model.vault.recordAddons(heir, emptyList(), addons) }.getOrDefault(false)
                working = false
                if (passed) return@launch remove()
                note = "Couldn't pass on ${p.name}'s addons. Try again."
                attempt++
            }
            return
        }
        working = true
        note = null
        model.viewModelScope.launch {
            val sealed = runCatching { model.vault.writeStremio(heir, login.first, login.second) }.getOrDefault(false)
            working = false
            if (!sealed) {
                note = "Couldn't pass on ${p.name}'s Stremio account. Try again."
                attempt++
                return@launch
            }
            remove { model.loginPassedOn(heir, login.first) }
        }
    }

    /**
     * The account's first profile, named after the account, for an account with none. One that
     * has profiles after all (a roster that didn't arrive) gets nothing added: its own are taken.
     */
    fun firstProfile() {
        val name = model.harbor.username ?: return
        change({ v, now -> if (parseRoster(v).isNotEmpty()) v else addProfile(v, newSyncId(), name, freeColour(emptyList()), null, now) })
    }

    // ------------------------------------------------------------ a new Harbor account

    fun createAccount(username: String, password: String, again: String, answer: (GateAnswer) -> Unit = {}) {
        if (working) return answer(GateAnswer.Ignored)
        val name = username.trim()
        lastUsername = name
        signupProblem(name, password, again)?.let { note = it.why; attempt++; return answer(it) }
        working = true
        note = null
        model.viewModelScope.launch {
            var came: GateAnswer = GateAnswer.SignedIn
            try {
                model.finishLeaving()
                val made = model.harbor.register(name, password)
                model.arrived()
                model.vault.rememberPasswordKey(made.wrapKey)
                // As the Mac's first pull after sign-up: a new vault key, locked with the password.
                model.harbor.accountId?.let { account ->
                    runCatching {
                        val doc = withContext(Dispatchers.Default) {
                            vaultKeysDoc(VaultCrypto.newVaultKey(), made.wrapKey, account, VaultCrypto.randomCode(VaultCrypto.RECOVERY_CODE_LENGTH))
                        }
                        model.harbor.createVaultKeys(doc)
                    }.onFailure { android.util.Log.w("HarborTV", "vault not set up at sign-up: ${it.javaClass.simpleName}") }
                }
                // Who's watching needs someone on the new account; the name can be changed in Settings.
                runCatching { model.harbor.editRoster { v -> if (parseRoster(v).isNotEmpty()) null else addProfile(v, newSyncId(), name, freeColour(emptyList()), null, System.currentTimeMillis()) } }
                    .onSuccess { list -> list?.let(::adopt) }
                    .onFailure { android.util.Log.w("HarborTV", "first profile not made: ${it.javaClass.simpleName}") }
                recovery = made.recoveryCode.orEmpty()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                note = (e as? HarborException)?.message ?: tr("Couldn't make the account. Try again.")
                attempt++
                came = GateAnswer.Refused(note.orEmpty(), (e as? HarborException)?.about)
            }
            working = false
            answer(came)
        }
    }

    /** After [recover]: the password is changed and the old recovery key used up, but the next one never came. */
    var recoveryLost by mutableStateOf(false)
        private set

    /**
     * A new password for an account whose old one is forgotten, proved by its recovery key, and in with
     * it. The account's next recovery key is then in [recovery], as after making one.
     */
    fun recover(username: String, key: String, password: String, again: String, answer: (GateAnswer) -> Unit = {}) {
        if (working) return answer(GateAnswer.Ignored)
        val name = username.trim()
        lastUsername = name
        signupProblem(name, password, again)?.let { note = it.why; attempt++; return answer(it) }
        working = true
        note = null
        model.viewModelScope.launch {
            var came: GateAnswer = GateAnswer.SignedIn
            try {
                model.finishLeaving()
                val made = model.harbor.recover(name, key, password)
                model.arrived()
                model.vault.rememberPasswordKey(made.wrapKey)
                recovery = made.recoveryCode
                recoveryLost = made.recoveryCode == null
                // The pull locks the vault with the new password, where this device holds its key.
                if (recoveryLost) finishSignup() else model.refreshRoster()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                note = (e as? HarborException)?.message ?: tr("Something went wrong. Try again.")
                attempt++
                came = GateAnswer.Refused(note.orEmpty(), (e as? HarborException)?.about)
            }
            working = false
            answer(came)
        }
    }

    /** Deletes the Harbor account for good, and with it what this TV keeps for its profiles. */
    fun deleteAccount(password: String) {
        if (working || !allows(Capability.DeleteAccount)) return
        working = true
        note = null
        model.viewModelScope.launch {
            try {
                model.harbor.deleteAccount(password)
                // The account's id too: what is kept for the account itself goes with its profiles.
                val gone = model.profiles.map { it.syncId }.toSet() + setOfNotNull(model.harbor.accountId)
                // Out of the profile first: leaving it writes some of what is then cleared.
                model.signOutHarbor(announce = false, erase = true)
                model.forgetProfiles(gone)
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                note = (e as? HarborException)?.let(::passwordMessage) ?: tr("Couldn't delete the account. Try again.")
                attempt++
            }
            working = false
        }
    }

    /** After the recovery key was shown: the new account's profiles, as after a sign-in. */
    fun finishSignup() {
        recovery = null
        note = null
        model.stack.clear()
        model.stack.add(Screen.Who)
        model.refreshRoster()
    }
}
