import HarborKit

// The rows about the window and the keys that work all over the app (window-options.tsx, hotkeys-panel.tsx).
extension SettingsCatalog {
    static let fullScreen = SettingsSection(title: trKey("Fullscreen"), rows: [
        SettingsRow(id: "fullscreenMode", label: trKey("What fullscreen does"), control: .menu { _ in
            [SettingsOption(value: "fullscreen", label: trKey("True fullscreen")), SettingsOption(value: "maximized", label: trKey("Maximize"))]
        }, get: { .string(FullScreenKind(setting: $0.setting("fullscreenMode")?.string).rawValue) }, says: {
            FullScreenKind(setting: $0.setting("fullscreenMode")?.string) == .real ? tr("Covers everything. The menu bar and the Dock are hidden.")
                : tr("Fills the screen, but the title bar, the menu bar and the Dock stay.")
        }),
        toggle("keepFullscreenOnExit", trKey("Stay in fullscreen after closing the player"), trKey("Keep Harbor fullscreen when you close the player.")),
        toggle("fullscreenRestorePosition", trKey("Restore window position after fullscreen"),
               trKey("Return the window to its previous position. Turn off to center it instead.")),
    ])

    static let sleepInBar = toggle("navbarSleepTimer", trKey("Sleep timer in the top bar"),
                                   trKey("Add a timer beside Downloads. Pause playback after a set time or number of episodes."))

    static let smoothScroll = toggle("smoothScroll", trKey("Smooth scrolling"),
                                     trKey("Eases mouse-wheel scrolling instead of jumping line by line. Turn off if you prefer an instant response or notice any lag."))

    static let keyboardMoves = SettingsSection(title: trKey("Navigation"), subtitle: trKey("Move focus with the arrow keys and Return."), rows: [
        toggle("tvNavigation", trKey("Keyboard navigation"),
               trKey("Use the arrow keys and Enter to move focus through Harbor. Turn this off to keep arrow keys free and disable focus navigation everywhere.")),
        SettingsRow(id: "playerTvNavigation", label: trKey("Keyboard navigation in the player"),
                    desc: trKey("Use arrows and Select/Space to move focus between player controls. Turn this off to keep arrows for seeking and Space for play/pause."),
                    says: { $0.flag("tvNavigation") ? nil : tr("Turn on keyboard navigation above to use it in the player.") }, rests: { !$0.flag("tvNavigation") }),
        toggle("tabHotkeys", trKey("Switch sections with Control"), trKey("Control-Tab goes to the next section, Control-Shift-Tab to the one before, and Control-1 to 9 opens one.")),
    ])
}
