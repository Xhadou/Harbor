package app.harbor.tv

/** Where a profile takes a key from, and the key. Plain, so that no log shows it. */
class KeyState(
    /** Its own rather than the primary's. */
    val own: Boolean,
    /** The key in use. */
    val value: String?,
    val primaryHas: Boolean,
)

/**
 * The household's keys, sealed in each profile's vault: a profile uses the primary's, or its own
 * once it has given or chosen one (profile-keys.ts).
 */
class ProfileKeys internal constructor(
    private val vault: Vault,
    private val trackers: () -> Trackers,
    private val profiles: () -> List<TvProfile>,
) {
    private val primary: String? get() = profiles().firstOrNull { it.isPrimary }?.syncId

    /**
     * The key `profile` uses for a service, by the setting it is in; the primary's before anybody was
     * chosen. Without a primary, any profile's, as before profiles chose.
     */
    fun inUse(profile: String?, field: String): String? {
        val main = primary ?: return profiles().firstNotNullOfOrNull { vault.sealedSetting(it.syncId, field) }
        return vault.sealedSetting(if (profile != null && trackers().source(profile, field) == "own") profile else main, field)
    }

    fun state(profile: String, field: String): KeyState = KeyState(
        own = trackers().source(profile, field) == "own", value = inUse(profile, field),
        primaryHas = primary?.let { vault.sealedSetting(it, field) } != null,
    )

    /** Saves a key typed for the profile; one that isn't the primary then uses its own. Blank takes it out. */
    suspend fun save(profile: String, field: String, value: String?): Boolean {
        val typed = value?.trim().orEmpty()
        if (!quietly { vault.writeSealedSetting(profile, field, typed.ifEmpty { null }) }) return false
        if (typed.isNotEmpty() && profile != primary) trackers().setSource(profile, field, "own")
        return true
    }

    /** `item`: a key's field, or a sign-in's name. The primary has only its own. */
    fun useOwn(profile: String, item: String, own: Boolean) {
        if (profile != primary) trackers().setSource(profile, item, if (own) "own" else "primary")
    }
}
