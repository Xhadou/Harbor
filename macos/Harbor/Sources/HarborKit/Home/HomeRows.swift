import Foundation

// The one thing the app takes from the Mac's `home` document (its homeRows): whether a row says
// which addon it comes from. The document is the Mac's own arrangement of Home, so a change
// here keeps every other field as it came.

/// The Mac's name for it, off unless it is on.
public let addonNamesKey = "addonNames"

public func addonNamesOn(_ home: JSON.Object?) -> Bool { home?[addonNamesKey]?.looseBool ?? false }

/// The Mac's homeRows for a profile that has none synced yet (settings/defaults.ts).
public let homeRows: JSON.Object = [
    "order": [], "hidden": [], "renamed": .object(JSON.Object()),
    "numerals": [], "heroSource": .null, "customSources": [],
    "listRows": [], "playButtonSquare": false, "secondaryMoreInfo": false,
    "cwTop": false, addonNamesKey: false,
]

/// What stands beside a row's name, as the Mac has it: nothing where the name says it already.
public func addonLabel(title: String, addon: String?) -> String? {
    guard let a = addon?.trimmed, !a.isEmpty, !title.containsIgnoringCase(a) else { return nil }
    return a
}
