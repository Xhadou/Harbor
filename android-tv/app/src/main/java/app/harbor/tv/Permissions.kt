package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/**
 * What the primary lets the household's other profiles do: the Mac's secondary-profile
 * privileges (src/lib/settings/types.ts `SecondaryProfilePrivileges`, defaults.ts
 * `DEFAULT_SECONDARY_PRIVILEGES`, read as profiles/privileges.ts reads them). Kept under
 * [SETTING] in the primary's settings document.
 */
data class SecondaryPrivileges(private val values: Map<String, Boolean>) {
    operator fun get(field: String): Boolean = values[field] ?: false

    fun with(field: String, on: Boolean): SecondaryPrivileges = SecondaryPrivileges(values + (field to on))

    /** Every field, over [kept] (what was stored, so a field a newer device added stays). */
    fun toJson(kept: JsonObject? = null): JsonObject =
        JsonObject(kept.orEmpty() + FIELDS.associateWith { JsonPrimitive(this[it]) })

    companion object {
        const val SETTING = "secondaryPrivileges"
        val FIELDS = listOf("canAddProfiles", "canManageStartup", "canViewAccountProvider", "canViewHarborAccount", "canViewProviderAccount", "canSignOutRoot")
        /** All off: another profile changes only its own profile and preferences. */
        val Default = SecondaryPrivileges(FIELDS.associateWith { false })

        /** From a settings document: its stored fields over the defaults; a field of the wrong type is its default. */
        fun from(settings: JsonObject?): SecondaryPrivileges {
            val stored = settings?.get(SETTING) as? JsonObject ?: return Default
            return SecondaryPrivileges(FIELDS.associateWith { (stored[it] as? JsonPrimitive)?.takeIf { p -> !p.isString }?.booleanOrNull ?: false })
        }
    }
}

/** Something in Settings that only some profiles may do. */
enum class Capability {
    /** Its own name, colour, picture and PIN. */
    OwnProfile,
    /** Another profile's, and kids profiles and their limits. */
    OtherProfiles,
    AddProfiles,
    /** The Harbor account: signing out, signing in, making one. */
    HarborAccount,
    /** Deleting the Harbor account, everyone's profiles with it. */
    DeleteAccount,
    /** The Stremio account the primary signed in with, and its addons. */
    StremioAccount,
    /** Signing this TV out of its Stremio account. */
    SignOutStremio,
    /** When Harbor asks who is watching: the Mac's, the TV asks every launch. */
    ProfilePrompt,
    /** Stremio or Nuvio: the Mac's, the TV is Stremio only. */
    AccountProvider,
    /** What other profiles may do. */
    Permissions,
}

object Permissions {
    /**
     * Whether `profile` may do `what`. The primary may do everything, a kid profile nothing in
     * Settings, and any other profile what the primary allows. With no Harbor profiles (`null`)
     * the TV has one person on it.
     */
    fun allows(profile: TvProfile?, privileges: SecondaryPrivileges, what: Capability): Boolean {
        if (profile == null || profile.isPrimary) return true
        if (profile.kid) return false
        return when (what) {
            Capability.OwnProfile -> true
            Capability.OtherProfiles, Capability.Permissions, Capability.DeleteAccount -> false
            Capability.AddProfiles -> privileges["canAddProfiles"]
            Capability.HarborAccount -> privileges["canViewHarborAccount"]
            Capability.StremioAccount -> privileges["canViewProviderAccount"]
            Capability.SignOutStremio -> privileges["canSignOutRoot"]
            Capability.ProfilePrompt -> privileges["canManageStartup"]
            Capability.AccountProvider -> privileges["canViewAccountProvider"]
        }
    }

    /**
     * Whether `profile` sees `topic` in Settings. A kid profile sees none. Addons belong to a
     * Stremio account: a profile on the primary's sees them only when it may manage that account.
     */
    fun topicShown(profile: TvProfile?, privileges: SecondaryPrivileges, topic: SettingsTopic): Boolean {
        if (profile == null || profile.isPrimary) return true
        if (profile.kid) return false
        return when (topic) {
            SettingsTopic.Addons -> profile.shareWith == null || allows(profile, privileges, Capability.StremioAccount)
            else -> true
        }
    }
}
