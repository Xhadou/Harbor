package app.harbor.tv

/** What a typed PIN came to. */
sealed interface PinAnswer {
    data object Right : PinAnswer
    data object Wrong : PinAnswer
    /** Too many wrong ones: this long until the next try. */
    data class Wait(val ms: Long) : PinAnswer
}

/**
 * The household's PINs as Settings and the picker use them. A child's one PIN, the parent's, is kept
 * as two (kid-pin.ts): the way out, and the way in when it is asked for there. One from before the
 * profile became a child's is the parent's too.
 */
class ProfilePins internal constructor(private val store: PinStore, private val guard: PinGuard, private val vault: Vault) {
    /** The newer of what is known here and what the vault says. */
    private fun parentEntry(id: String): SharedPin? {
        val here = store.entry(PinStore.parent(id))
        return vault.sharedParentPin(id)?.takeIf { it.newerThan(here) } ?: here
    }

    /** Whether the way in asks for a PIN. */
    fun has(p: TvProfile): Boolean = store.has(p.syncId)

    /** What the parent PIN is checked against; null when nothing holds the profile. */
    internal fun parentHash(p: TvProfile): String? {
        if (!p.kid) return null
        // Read before the vault's, so whatever shows it hears of a change.
        val own = store.has(p.syncId)
        return parentEntry(p.syncId)?.hash ?: if (own) store.entry(p.syncId)?.hash else null
    }

    fun hasParent(p: TvProfile): Boolean = p.kid && (parentHash(p) != null || has(p))

    /** A PIN to change or take off, whichever kind the profile has. */
    fun hasAny(p: TvProfile): Boolean = has(p) || hasParent(p)

    /** Set for a grown-up's profile, or a child's parent PIN; a child's way in follows it. [send] after any change. */
    fun set(p: TvProfile, pin: String) {
        if (!p.kid) return store.set(p.syncId, pin)
        adopt(p.syncId)
        store.set(PinStore.parent(p.syncId), pin)
        if (has(p)) store.keep(p.syncId, pinHash(pin))
    }

    fun clear(p: TvProfile) {
        guard.forget(p.syncId, parent = false)
        guard.forget(p.syncId, parent = true)
        if (!p.kid) return store.clear(p.syncId)
        val own = has(p)
        adopt(p.syncId)
        store.clear(PinStore.parent(p.syncId))
        if (own) store.clear(p.syncId)
    }

    /** Whether a child's PIN is asked for on the way in too. */
    fun setOpens(p: TvProfile, on: Boolean) {
        adopt(p.syncId)
        val parent = PinStore.parent(p.syncId)
        val hash = (store.entry(parent) ?: store.entry(p.syncId))?.hash ?: return
        if (on == has(p)) return
        // A PIN from before the profile became a child's is the parent's from now on.
        if (!store.has(parent)) store.keep(parent, hash)
        store.keep(p.syncId, if (on) hash else null)
    }

    /** Checks a typed PIN against the wait the wrong tries have earned. */
    fun prove(p: TvProfile, typed: String): PinAnswer {
        val parent = hasParent(p)
        val id = p.syncId
        guard.waitMs(id, parent).let { if (it > 0) return PinAnswer.Wait(it) }
        val hash = if (parent) parentHash(p) else null
        if (guard.guard(id, parent) { if (hash != null) hash == pinHash(typed) else store.check(id, typed) }) return PinAnswer.Right
        return guard.waitMs(id, parent).let { if (it > 0) PinAnswer.Wait(it) else PinAnswer.Wrong }
    }

    /** What the vaults say, where it is newer than what is known here. */
    fun take(profiles: List<TvProfile>) = profiles.forEach { p ->
        vault.pin(p.syncId)?.let { store.take(p.syncId, it) }
        adopt(p.syncId)
    }

    private fun adopt(id: String) { vault.sharedParentPin(id)?.let { store.take(PinStore.parent(id), it) } }

    private fun own(p: TvProfile) = store.entry(p.syncId)?.takeIf { it.newerThan(vault.pin(p.syncId)) }
    private fun parent(p: TvProfile) = store.entry(PinStore.parent(p.syncId))?.takeIf { it.newerThan(vault.sharedParentPin(p.syncId)) }

    /** The profiles with a PIN changed here that hasn't reached their vault. */
    fun waiting(profiles: List<TvProfile>): List<TvProfile> = profiles.filter { own(it) != null || parent(it) != null }

    /** Sends what was changed here and hasn't reached the vaults. True when nothing is left. */
    suspend fun send(profiles: List<TvProfile>): Boolean {
        var through = true
        for (p in profiles) {
            val own = own(p)
            val parent = parent(p)
            if (own == null && parent == null) continue
            through = quietly { vault.writeKidPins(p.syncId, parent, own) } && through
        }
        return through
    }
}
