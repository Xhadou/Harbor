import Foundation

/// What the primary lets the household's other profiles do: the Mac's secondary-profile
/// privileges (src/lib/settings/types.ts `SecondaryProfilePrivileges`, defaults.ts
/// `DEFAULT_SECONDARY_PRIVILEGES`, read as profiles/privileges.ts reads them). Kept under
/// `setting` in the primary's settings document.
public struct SecondaryPrivileges: Hashable, Sendable {
    private var values: [String: Bool]

    public init(_ values: [String: Bool]) { self.values = values }

    public subscript(_ field: String) -> Bool { values[field] ?? false }

    public func with(_ field: String, _ on: Bool) -> SecondaryPrivileges {
        var v = values
        v[field] = on
        return SecondaryPrivileges(v)
    }

    /// Every field, over `kept` (what was stored, so a field a newer device added stays).
    public func json(kept: JSON.Object? = nil) -> JSON.Object {
        (kept ?? JSON.Object()).setting(Self.fields.map { ($0, JSON.bool(self[$0])) })
    }

    public static let setting = "secondaryPrivileges"
    public static let fields = ["canAddProfiles", "canManageStartup", "canViewAccountProvider", "canViewHarborAccount", "canViewProviderAccount", "canSignOutRoot"]
    /// All off: another profile changes only its own profile and preferences.
    public static let `default` = SecondaryPrivileges(Dictionary(uniqueKeysWithValues: fields.map { ($0, false) }))

    /// From a settings document: its stored fields over the defaults; a field of the wrong type is its default.
    public static func from(_ settings: JSON.Object?) -> SecondaryPrivileges {
        guard let stored = settings?[setting]?.object else { return .default }
        return SecondaryPrivileges(Dictionary(uniqueKeysWithValues: fields.map { ($0, stored[$0]?.bool ?? false) }))
    }
}

/// Something in Settings that only some profiles may do.
public enum Capability: CaseIterable, Sendable {
    /// Its own name, colour, picture and PIN.
    case ownProfile
    /// Another profile's, and kids profiles and their limits.
    case otherProfiles
    case addProfiles
    /// The Harbor account: signing out, signing in, making one.
    case harborAccount
    /// Deleting the Harbor account, everyone's profiles with it.
    case deleteAccount
    /// The Stremio account the primary signed in with, and its addons.
    case stremioAccount
    /// Signing this device out of its Stremio account.
    case signOutStremio
    /// When Harbor asks who is watching.
    case profilePrompt
    /// Stremio or Nuvio.
    case accountProvider
    /// What other profiles may do.
    case permissions
}

public enum SettingsTopic: CaseIterable, Sendable {
    case account, playback, languages, addons, connections, thisTv

    public var label: String {
        switch self {
        case .account: "Account & profiles"
        case .playback: "Playback"
        case .languages: "Languages & subtitles"
        case .addons: "Addons & sources"
        case .connections: "Connections & keys"
        case .thisTv: "This TV"
        }
    }

    public var note: String {
        switch self {
        case .account: "Profiles, your Harbor account and the Stremio login each profile uses"
        case .playback: "What plays next, skipping, and how the picture and sound start"
        case .languages: "The languages Harbor looks for, and how subtitles look"
        case .addons: "Where titles and sources come from, and which sources come first"
        case .connections: "Services that keep track of what you watch, and the keys Harbor uses"
        case .thisTv: "How Harbor looks and moves on this TV, and its updates"
        }
    }
}

public enum Permissions {
    /// Whether `profile` may do `what`. The primary may do everything, a kid profile nothing in
    /// Settings, and any other profile what the primary allows. With no Harbor profiles (`nil`)
    /// there is one person on the device.
    public static func allows(_ profile: Profile?, _ privileges: SecondaryPrivileges, _ what: Capability) -> Bool {
        guard let profile, !profile.isPrimary else { return true }
        if profile.kid { return false }
        switch what {
        case .ownProfile: return true
        case .otherProfiles, .permissions, .deleteAccount: return false
        case .addProfiles: return privileges["canAddProfiles"]
        case .harborAccount: return privileges["canViewHarborAccount"]
        case .stremioAccount: return privileges["canViewProviderAccount"]
        case .signOutStremio: return privileges["canSignOutRoot"]
        case .profilePrompt: return privileges["canManageStartup"]
        case .accountProvider: return privileges["canViewAccountProvider"]
        }
    }

    /// Whether `profile` sees `topic` in Settings. A kid profile sees none. Addons belong to a
    /// Stremio account: a profile on the primary's sees them only when it may manage that account.
    public static func topicShown(_ profile: Profile?, _ privileges: SecondaryPrivileges, _ topic: SettingsTopic) -> Bool {
        guard let profile, !profile.isPrimary else { return true }
        if profile.kid { return false }
        switch topic {
        case .addons: return profile.shareWith == nil || allows(profile, privileges, .stremioAccount)
        default: return true
        }
    }
}
