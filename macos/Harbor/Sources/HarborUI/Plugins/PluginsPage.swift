import HarborKit

extension SettingsCatalog {
    static let plugins = SettingsPage(id: "plugins", label: trKey("Plugins"), symbol: "puzzlepiece.extension", under: .sources,
                                                    about: trKey("Scripts that look for streams on more sites."), tabs: [
        SettingsTab(id: "plugins", label: trKey("Plugins"), sections: [
            SettingsSection(title: trKey("Use plugins"), subtitle: trKey("Plugins look for streams on sites Harbor does not know about. Everything here was installed by you, from repositories you chose."), rows: [
                toggle("pluginsEnabled", trKey("Use plugins"), trKey("Pause or resume every plugin at once, without removing anything.")),
                toggle("pluginsGroupByRepo", trKey("Group by repository"),
                       trKey("Show one source per repository in the picker instead of one per plugin. Useful when a repository ships many small providers.")),
                toggle("pluginsBackground", trKey("Also use plugins for background checks"),
                       trKey("Let auto-download and the next-episode prefetch ask plugins too. Off keeps plugins out of background work.")),
            ]),
            SettingsSection(title: trKey("Installed plugins"), rows: [toggle("plugins.installed", trKey("Installed plugins"))], view: .plugins),
        ]),
        SettingsTab(id: "repositories", label: trKey("Repositories"), sections: [
            SettingsSection(rows: [toggle("plugins.link", trKey("Add a repository")), toggle("plugins.repos", trKey("Your repositories"))], view: .pluginRepos),
            SettingsSection(title: trKey("Checking for updates"), rows: [
                toggle("pluginsAutoCheck", trKey("Check repositories daily"),
                       trKey("Once a day, look for newer versions and show an Update button here. Harbor never installs an update by itself.")),
            ]),
        ]),
    ])
}
