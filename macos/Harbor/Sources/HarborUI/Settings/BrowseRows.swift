import HarborKit
import SwiftUI

// The rows for what Browse shows: where the viewer is, the language titles come in, what the
// library holds. The ones only TMDB answers to are there while the profile has a key for it.

extension SettingsCatalog {
    private static let hasTmdb: @MainActor (AppModel) -> Bool = { $0.browse?.hasKey == true }

    static let regionSection = SettingsSection(title: trKey("Region & language"), rows: [
        SettingsRow(id: "region", label: trKey("Where you watch from"),
                    desc: trKey("Sets streaming availability and the Now Playing release window. Pick a country and Harbor offers to match the interface, metadata, subtitle, and audio languages to it."),
                    control: .pick(trKey("Search countries...")) { _ in Region.all.map { .init(value: $0, label: Region.name($0), note: nil, mark: Flags.region($0)) } },
                    set: { model, v in if let code = v.text { model.watchFrom(code) } }),
    ], shown: hasTmdb)

    static let titleLanguageSection = SettingsSection(
        title: trKey("Titles and descriptions"), subtitle: trKey("The language TMDB serves show and film text in. Separate from the interface language above."), rows: [
            SettingsRow(id: "tmdbLanguage", label: trKey("Language"), control: .menu { model in
                // A country's own form ("de-AT") is offered where the region set it.
                let now = model.setting("tmdbLanguage")?.text ?? ""
                let own = now.isEmpty || titleLanguages.contains { $0.0 == now } ? [] : [SettingsOption(value: .string(now), label: Locale(identifier: now).localizedString(forIdentifier: now) ?? now, plain: true)]
                return [SettingsOption(value: "", label: trKey("English (default)"))] + own + titleLanguages.map { SettingsOption(value: .string($0.0), label: $0.1, plain: true) }
            }),
            SettingsRow(id: "translateTitles", label: trKey("Translate titles"),
                        desc: trKey("Show translated names in the language selected above. Turn off to keep original titles.")),
            SettingsRow(id: "translateDescriptions", label: trKey("Translate overviews"),
                        desc: trKey("Translate plot descriptions and taglines into the language above. Turn off to keep English overviews."),
                        shown: { !($0.setting("tmdbLanguage")?.text ?? "").isEmpty }),
        ], shown: hasTmdb)

    static let animeNamesSection = SettingsSection(rows: [
        SettingsRow(id: "animeTitleLanguage", label: trKey("Anime Title Language"),
                    desc: trKey("Preferred language for anime titles shown on cards, in the picker, and in your Discord presence."),
                    control: .menu { _ in [("english", trKey("English")), ("romaji", trKey("Romaji")), ("native", trKey("Native/Japanese"))].map { SettingsOption(value: .string($0.0), label: $0.1) } }),
    ])

    static let artworkSection = SettingsSection(
        title: trKey("Artwork"), subtitle: trKey("Posters, logos, and title art load in the first available language from this list. \"Original\" uses the title's own language. Needs a TMDB key."),
        rows: [SettingsRow(id: "tmdbImageLangs", label: trKey("Artwork"))], view: .languages("tmdbImageLangs", original: true), shown: hasTmdb)

    static let homeLanguagesSection = SettingsSection(
        title: trKey("Home catalogs"), subtitle: trKey("Only show titles in these original languages on the Home rows. Leave all off to show everything."),
        rows: [SettingsRow(id: "homeLanguages", label: trKey("Home catalogs"))], view: .homeLanguages, shown: hasTmdb)

    static let heroSection = SettingsSection(title: trKey("Home hero"), rows: [
        SettingsRow(id: "heroFeed", label: trKey("Featured source"),
                    desc: trKey("What fills the hero. Trending is a fresh top list from Harbor, refreshed through the day. Classic uses your own Home rows."),
                    control: .menu { model in
                        // Trakt answers only someone signed in there.
                        let now = model.setting("heroFeed")?.string
                        return [("trending", trKey("Trending")), ("trakt", "Trakt"), ("simkl", "Simkl"), ("classic", trKey("Classic"))]
                            .filter { $0.0 != "trakt" || now == "trakt" || model.browse?.lists.connected.contains(.trakt) == true }
                            .map { SettingsOption(value: .string($0.0), label: $0.1) }
                    }),
        SettingsRow(id: "hideWatchedInHero", label: trKey("Hide watched titles in the featured hero"),
                    desc: trKey("Watched movies and shows you've made progress on are skipped in the featured hero and replaced with the next unwatched pick from the same row. Uses your local watch history, Trakt, and Simkl.")),
    ])

    static let strictSection = SettingsSection(rows: [
        SettingsRow(id: "addonOnlyMetadata", label: trKey("Disable built-in metadata"),
                    desc: trKey("Use installed addons and providers you configured. Disable Harbor's keyless built-in metadata and fallbacks.")),
    ])

    static let sourceOrderSection = SettingsSection(
        title: trKey("Metadata source priority"), subtitle: trKey("Choose which addons and configured providers supply each section. The first source with a value wins."),
        rows: [SettingsRow(id: "metadataSources", label: trKey("Metadata source priority"))], view: .metaSources, shown: { $0.flag("addonOnlyMetadata") })

    static let discoverySection = SettingsSection(title: trKey("Discover"), rows: [
        SettingsRow(id: "feedLocaleBias", label: trKey("Favour titles from where you are"), desc: trKey("Films and shows from your region and in your languages come first on Discover.")),
    ], shown: hasTmdb)

    static let searchSection = SettingsSection(title: trKey("Titles and descriptions"), rows: [
        SettingsRow(id: "searchTmdbTopMatch", label: trKey("Use TMDB for Top Match in search"),
                    desc: trKey("Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results."), shown: hasTmdb),
    ] + builtIn)

    /// What Harbor asks by itself, without a key.
    private static let builtIn: [SettingsRow] = {
        let strict: @MainActor (AppModel) -> Bool = { $0.flag("addonOnlyMetadata") }
        let cinemeta = trKey("Cinemeta supplies titles and descriptions. Turn it off when an installed metadata addon supplies them instead.")
        return [
            SettingsRow(id: "cinemetaEnabled", label: trKey("Use Cinemeta for title metadata"), desc: cinemeta, says: { m in
                if strict(m) { return tr("Controlled by disabled built-in metadata") }
                guard !m.flag("cinemetaEnabled"), !m.addons.contains(where: { $0.base != Stremio.cinemeta && $0.has("meta") }) else { return nil }
                return tr(cinemeta) + "\n" + tr("No metadata addon detected. Harbor is falling back to Cinemeta so titles still load, but turn this back on unless you are installing one.")
            }, rests: strict),
            SettingsRow(id: "imdbApiFallback", label: trKey("Use free IMDb data without a TMDB key"),
                        desc: trKey("With no TMDB key, the About panel pulls cast, crew, and title info from a free IMDb source. TMDB is still used whenever a key is set."),
                        says: { strict($0) ? tr("Controlled by disabled built-in metadata") : nil }, rests: strict),
        ]
    }()

    static let librarySection = SettingsSection(group: trKey("Library"), rows: [
        SettingsRow(id: "libraryPerProfile", label: trKey("Keep each profile's library separate"),
                    desc: trKey("Profiles that share this Stremio account each get their own watchlist, watched marks and Continue Watching. Everything already in the account stays with the main profile. Stremio's own apps still show the whole library."),
                    get: { .bool(LibraryShare.separates($0.settings)) },
                    // The mark beside it says the choice was made, not left over from an older default.
                    set: { $0.change(["libraryPerProfile": $1, "_libraryPerProfileV1": true]) }),
    ], shown: { $0.isMain && $0.sharesStremio })

    static let savedOnly = SettingsRow(
        id: "libraryBookmarkedOnly", label: trKey("Watchlist shows only saved titles"),
        desc: trKey("Keep the Library Watchlist tab limited to titles you added in Stremio. Turn this off to also include anything Stremio auto-added when you pressed play."),
        shown: { $0.hasStremioLogin })

    private static let titleLanguages = [
        ("es-ES", "Español (España)"), ("es-MX", "Español (Latinoamérica)"), ("fr-FR", "Français"), ("de-DE", "Deutsch"), ("it-IT", "Italiano"),
        ("pt-BR", "Português (Brasil)"), ("pt-PT", "Português (Portugal)"), ("ja-JP", "日本語"), ("ko-KR", "한국어"), ("zh-CN", "中文 (简体)"), ("ar-SA", "العربية"),
        ("tr-TR", "Türkçe"), ("ru-RU", "Русский"), ("hi-IN", "हिन्दी"), ("pl-PL", "Polski"), ("nl-NL", "Nederlands"), ("uk-UA", "Українська"),
    ]
}

/// The countries to watch from, and the languages that go with each (locale-map.ts).
enum Region {
    static let all = ["US", "CA", "GB", "IE", "AU", "NZ", "DE", "FR", "ES", "IT", "NL", "SE", "NO", "DK", "FI", "PL", "PT", "BR", "MX", "AR", "CL", "CO",
                      "JP", "KR", "IN", "ID", "TH", "PH", "SG", "MY", "TW", "HK", "TR", "AE", "SA", "ZA"]

    @MainActor static func name(_ code: String) -> String { Locale(identifier: Words.current.language).localizedString(forRegionCode: code) ?? code }

    struct Languages: Equatable {
        var app: String
        var titles: String
        var audio: String
        var subtitles: String
    }

    /// Nil where English is right already.
    static func languages(_ code: String) -> Languages? {
        func one(_ app: String, _ name: String, _ titles: String? = nil) -> Languages { Languages(app: app, titles: titles ?? "\(app)-\(code)", audio: name, subtitles: name) }
        switch code {
        case "AE", "SA": return one("ar", "Arabic")
        case "MX", "AR", "CL", "CO": return Languages(app: "es", titles: "es-\(code)", audio: "Spanish", subtitles: "Spanish (Latin America)")
        case "ES": return one("es", "Spanish")
        case "BR": return Languages(app: "pt", titles: "pt-BR", audio: "Portuguese", subtitles: "Portuguese (Brazil)")
        case "PT": return one("pt", "Portuguese")
        case "DE": return one("de", "German")
        case "FR": return one("fr", "French")
        case "IT": return one("it", "Italian")
        case "PL": return one("pl", "Polish")
        case "JP": return one("ja", "Japanese")
        case "KR": return one("ko", "Korean")
        case "IN": return one("hi", "Hindi")
        case "ID": return one("id", "Indonesian")
        case "TR": return one("tr", "Turkish")
        default: return nil
        }
    }
}

extension AppModel {
    /// Someone else here uses the primary's Stremio login.
    var sharesStremio: Bool {
        guard let main = primary, active.map({ holder($0) == main.syncId }) == true, hasStremioLogin else { return false }
        return profiles.contains { $0.syncId != main.syncId && holder($0) == main.syncId }
    }

    /// Another country, and the offer to have its language throughout.
    func watchFrom(_ code: String) {
        guard code != setting("region")?.text else { return }
        change("region", .string(code))
        guard let l = Region.languages(code), l.app != language, let native = Words.languages.first(where: { $0.code == l.app })?.nativeLabel else { return }
        let model = self
        center.confirm(tr("Switch Harbor to {language}?", ["language": native]), tr("This sets the interface, metadata, subtitle, and audio languages to match."),
                       tr("Apply {language}", ["language": native]), danger: false, dismiss: tr("Just change region")) {
            @MainActor func first(_ name: String, _ field: String) -> JSON {
                .array(([name] + (model.setting(field)?.array ?? []).compactMap(\.text).filter { $0 != name }).map(JSON.string))
            }
            model.change([
                "uiLanguage": .string(l.app), "tmdbLanguage": .string(l.titles), "preferredLanguages": first(l.audio, "preferredLanguages"),
                "preferredSubLangs": first(l.subtitles, "preferredSubLangs"), "preferredAudioLangs": first(l.audio, "preferredAudioLangs"),
            ])
        }
    }
}
