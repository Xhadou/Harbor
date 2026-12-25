import Testing
@testable import HarborKit

struct PermissionsTests {
    private let primary = Profile(syncId: "main", name: "Mum", color: "#7dd3fc", isPrimary: true)
    private let sharing = Profile(syncId: "dev", name: "Dev", color: "#60a5fa", isPrimary: false, shareWith: "main")
    private let ownLogin = Profile(syncId: "ana", name: "Ana", color: "#a78bfa", isPrimary: false)
    private let kid = Profile(syncId: "rosa", name: "Rosa", color: "#f472b6", isPrimary: false, shareWith: "main", kid: true)

    @Test func secondaryHidesManagement() {
        let p = SecondaryPrivileges.default
        for c in [Capability.addProfiles, .harborAccount, .stremioAccount, .signOutStremio, .otherProfiles, .permissions] {
            #expect(!Permissions.allows(sharing, p, c), "\(c)")
        }
        // Its own profile is always its own to change.
        #expect(Permissions.allows(sharing, p, .ownProfile))
        // Addons that belong to the primary's Stremio login are the primary's.
        #expect(!Permissions.topicShown(sharing, p, .addons))
        #expect(Permissions.topicShown(ownLogin, p, .addons))
        #expect(Permissions.topicShown(sharing, p, .account))
        #expect(Permissions.topicShown(sharing, p, .playback))

        // What the primary allows, it may.
        let allowed = p.with("canAddProfiles", true).with("canViewHarborAccount", true).with("canViewProviderAccount", true)
        #expect(Permissions.allows(sharing, allowed, .addProfiles))
        #expect(Permissions.allows(sharing, allowed, .harborAccount))
        #expect(Permissions.topicShown(sharing, allowed, .addons))
        // Some things stay the primary's whatever is allowed.
        #expect(!Permissions.allows(sharing, allowed, .permissions))
        #expect(!Permissions.allows(sharing, allowed, .otherProfiles))
        #expect(!Permissions.allows(sharing, allowed, .deleteAccount))

        // A kid profile has no Settings at all.
        let all = SecondaryPrivileges(Dictionary(uniqueKeysWithValues: SecondaryPrivileges.fields.map { ($0, true) }))
        for t in SettingsTopic.allCases { #expect(!Permissions.topicShown(kid, all, t), "\(t)") }
        for c in Capability.allCases { #expect(!Permissions.allows(kid, all, c), "\(c)") }
    }

    @Test func primarySeesAll() {
        let p = SecondaryPrivileges.default
        for c in Capability.allCases { #expect(Permissions.allows(primary, p, c), "\(c)") }
        for t in SettingsTopic.allCases { #expect(Permissions.topicShown(primary, p, t), "\(t)") }
        // A device without Harbor profiles has one person on it, who sees everything.
        for c in Capability.allCases { #expect(Permissions.allows(nil, p, c), "\(c)") }
    }

    @Test func defaultsMatchMac() throws {
        // src/lib/settings/types.ts SecondaryProfilePrivileges, src/lib/settings/defaults.ts DEFAULT_SECONDARY_PRIVILEGES.
        #expect(SecondaryPrivileges.fields == ["canAddProfiles", "canManageStartup", "canViewAccountProvider", "canViewHarborAccount", "canViewProviderAccount", "canSignOutRoot"])
        #expect(SecondaryPrivileges.setting == "secondaryPrivileges")
        for f in SecondaryPrivileges.fields { #expect(!SecondaryPrivileges.default[f], "\(f)") }
        #expect(SecondaryPrivileges.default == SecondaryPrivileges.from(nil))

        // As getSecondaryPrivileges: the stored fields over the defaults; a wrong type is a default.
        let doc = try JSON(parsing: #"{"theme":"dark","secondaryPrivileges":{"canAddProfiles":true,"canSignOutRoot":"yes","later":true}}"#).object!
        let read = SecondaryPrivileges.from(doc)
        #expect(read["canAddProfiles"])
        #expect(!read["canSignOutRoot"])
        #expect(!read["canViewHarborAccount"])

        // Written back whole, with every field, and what this build doesn't know kept.
        let written = read.with("canViewHarborAccount", true).json(kept: doc["secondaryPrivileges"]!.object)
        #expect(written["canViewHarborAccount"]?.text == "true")
        #expect(written["canAddProfiles"]?.text == "true")
        #expect(written["canManageStartup"]?.text == "false")
        #expect(written["later"]?.text == "true")
    }
}
