import HarborKit
import SwiftUI

// Appearance: what a card says and how it is drawn, the big picture on Home, the title pages'
// episodes (cards-tab.tsx, poster-card-section.tsx, home-tab.tsx, detail-tab.tsx).

extension SettingsCatalog {
    private static let isWide: @MainActor (AppModel) -> Bool = { $0.setting("rowCardStyle")?.string == "tv" }

    /// A setting the wide cards have of their own (`tvCardOptions`): read from and written to the
    /// set of the style the rows are in.
    private static func card(_ row: SettingsRow, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }) -> SettingsRow {
        var row = row
        let id = row.id
        row.shown = shown
        row.get = { m in isWide(m) ? m.setting("tvCardOptions")?.object?[id] ?? m.setting(id) : m.setting(id) }
        row.set = { m, v in
            guard isWide(m) else { return m.change(id, v) }
            var own = m.setting("tvCardOptions")?.object ?? [:]
            own[id] = v
            m.change("tvCardOptions", .object(own))
        }
        return row
    }

    @MainActor private static func cardValue(_ m: AppModel, _ id: String) -> JSON? {
        isWide(m) ? m.setting("tvCardOptions")?.object?[id] ?? m.setting(id) : m.setting(id)
    }

    static let cardTags = SettingsSection(title: trKey("On the card"), rows: [
        card(toggle("showCardBadges", trKey("Show tags on cards"), trKey("The New, In Cinema, Rerun. Turn off for a cleaner grid. Score chips are separate, below."))),
        card(segments("cardAwardDisplay", trKey("Award display mode"), trKey("Choose how award wins appear on cards."), [
            ("tabs", trKey("Award tabs")), ("badge", trKey("Award badge")), ("none", trKey("No award")),
        ])),
        card(segments("awardTabPosition", trKey("Award tab position"), trKey("Where the award's tab sits on the poster."), [
            ("above", trKey("Above ratings")), ("below", trKey("Below ratings")), ("top", trKey("Top of card")),
        ]), shown: { cardValue($0, "cardAwardDisplay")?.string == "tabs" }),
        card(toggle("top10Ribbon", trKey("Top 10 ribbon"), trKey("Mark Top 10 titles with a corner ribbon. Bookmarks move down when they share its corner."))),
        card(segments("top10RibbonSide", trKey("Ribbon corner"), trKey("Which top corner of the poster the ribbon folds over."), [("left", trKey("Top left")), ("right", trKey("Top right"))]),
             shown: { cardValue($0, "top10Ribbon")?.bool == true }),
        card(menu("watchlistBadge", trKey("Watchlist bookmark"), trKey("Pick which corner of the poster the bookmark sits in."), [
            ("topStart", trKey("Top left")), ("topEnd", trKey("Top right")), ("bottomStart", trKey("Bottom left")), ("bottomEnd", trKey("Bottom right")), ("off", trKey("Off")),
        ])),
        card(toggle("showWatchedBadge", trKey("Watched badge"), trKey("Puts a check on titles you have already finished."))),
        card(toggle("showLocalLibraryBadge", trKey("Show an “on disk” badge on cards"),
                    trKey("Marks movies and shows across Home, the catalogs, and detail pages when a matching file already exists in your local library."))),
        card(toggle("showDubBadge", trKey("Show DUB badge on anime cards"), trKey("Flags anime with an English dub. Also tags dub / sub / dual on stream sources."))),
    ])

    private static let scoreRows = [
        ("showImdbBadge", "IMDb"), ("showTmdbBadge", "TMDB"), ("showSimklBadge", "Simkl"), ("showRtBadge", "Rotten Tomatoes"), ("showPopcornBadge", trKey("Rotten Tomatoes Audience")),
        ("showMetacriticBadge", "Metacritic"), ("showLetterboxdBadge", "Letterboxd"), ("showMdblistBadge", "MDBList"), ("showTraktBadge", "Trakt"), ("showMalBadge", "MyAnimeList"),
    ].map { card(toggle($0.0, $0.1)) }
    private static let animeScore = card(segments("animeCardRating", trKey("Anime card rating source"), trKey("Pick which score anime cards show. IMDb falls back to MAL when a title has no IMDb rating yet."),
                                                  [("mal", trKey("MAL")), ("imdb", "IMDb")]), shown: { cardValue($0, "showMalBadge")?.bool != false })

    static let cardScores = SettingsSection(title: trKey("Scores"), subtitle: trKey("Choose which ratings appear on cards and detail pages. Locked card ratings need a provider key in Metadata."),
                                            rows: scoreRows + [animeScore], view: .made { AnyView(ScoresPart(model: $0, rows: scoreRows, anime: animeScore)) })

    static let cardTitles = SettingsSection(title: trKey("Titles"), rows: [
        toggle("hidePosterTitles", trKey("Hide titles under posters"), trKey("Cleaner grid when your poster service already prints the title on the artwork.")),
    ] + pictureScores)

    /// Under a name one score is said, as on a title's row; on the picture there may be several.
    private static let pictureScores: [SettingsRow] = {
        let bare: @MainActor (AppModel) -> Bool = { $0.flag("hidePosterTitles") }
        var most = segments("cardBadgeLimit", trKey("Max scores per card"), trKey("Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on."),
                            [(1, "1"), (2, "2"), (3, "3"), (4, "4"), (5, "5"), (6, "6")])
        most.shown = { bare($0) && !isWide($0) }
        most.says = { m in tr("Caps how many score chips a poster shows. Extras drop off the end of the chip. You have {n} turned on.", ["n": CardRules(m.settings).scores.count]) }
        return [
            card(segments("badgePlacement", trKey("Score position"), trKey("Which end of the poster the score chip rides on."), [("top", trKey("Top")), ("bottom", trKey("Bottom"))]), shown: bare),
            most,
            card(toggle("scaleScoreStack", trKey("Scale TV score badges"), trKey("Shrink the score stack when several ratings are enabled.")), shown: { bare($0) && isWide($0) }),
        ]
    }()

    static let cardPreviews = SettingsSection(title: trKey("Card previews"), rows: [
        toggle("cardPreviews", trKey("Card previews"), trKey("Rest the pointer on a poster and it opens in its row, with its trailer, Play and More info.")),
    ])

    static let cardStyle = SettingsSection(title: trKey("Poster card style"), rows: [
        segments("rowCardStyle", trKey("Row card style"), trKey("TV shows wide art cards with the logo on them. Poster is the classic grid."), [("poster", trKey("Poster")), ("tv", trKey("Wide"))]),
        menu("tvCardLogoPos", trKey("Logo position"), trKey("Where the logo sits on a wide card."), [
            ("bottomStart", trKey("Start")), ("center", trKey("Center")), ("bottomEnd", trKey("End")), ("off", trKey("Off")),
        ], shown: isWide),
        menu("posterScale", trKey("Poster size"), trKey("How large every poster card is drawn across Home and search."), PosterShape.sizes.map { (.number($0.value == 1 ? "1" : "\($0.value)"), $0.name) }),
        slider("posterRadius", trKey("Corner radius"), trKey("How rounded the corners of every poster card are."), 0...40, step: 2, unit: .points),
        segments("posterQuality", trKey("Quality"),
                 trKey("High is sized to your screen and looks identical to full res on far less memory. Balanced saves the most. Maximum keeps original resolution."),
                 [("balanced", trKey("Balanced")), ("high", trKey("High")), ("max", trKey("Maximum"))]),
        segments("posterEffect", trKey("Load effect"), trKey("Blur up looks smoothest. Fade is lighter on older devices. Instant turns it off."),
                 [("blur", trKey("Blur up")), ("fade", trKey("Fade")), ("off", trKey("Instant"))]),
    ])

    static let cardBehaviour = SettingsSection(title: trKey("Card behaviour"), rows: [
        toggle("posterFocusedCard", trKey("Focused Card"), trKey("Emphasize the selected card across the page while gently darkening and blurring the other cards.")),
        toggle("posterBackdropExpansion", trKey("Expanding Cards"), trKey("Expand poster cards during keyboard or remote navigation across poster rows, using preloaded wide artwork.")),
        toggle("posterDockMagnification", trKey("Poster dock magnification"), trKey("Gently magnify nearby posters as you move across a poster row.")),
        slider("posterDockTransitionMs", trKey("Animation speed"), trKey("How long a poster takes to grow and settle as the pointer passes it."), 250...1500, step: 50, unit: .milliseconds,
               shown: { $0.flag("posterDockMagnification") }),
    ])

    static let heroPicture = SettingsSection(rows: [
        slider("heroShadow", trKey("Home hero shadow"), trKey("How dark the gradient behind the featured title on Home is. 100% is the classic look."), 0...100, step: 5, unit: .wholePercent),
        toggle("heroFullQuality", trKey("Full quality hero image"),
               trKey("Load the highest-resolution artwork for the featured hero, the detail page hero, and unblurred stream picker backgrounds. Uses more bandwidth and video memory.")),
    ])

    static let episodeCards = SettingsSection(title: trKey("Episode cards"), rows: [
        toggle("showEpisodeRating", trKey("Show IMDb rating on episodes"),
               trKey("Shows each episode's rating. Add your free OMDb API key for real IMDb scores; without it, ratings fall back to TMDB.")),
        toggle("showEpisodeDescription", trKey("Show episode description"), trKey("Shows the episode synopsis on the cards. Turn it off to hide it.")),
        segments("episodeCardScale", trKey("Card size"), trKey("How big episode cards are in the strip and grid layouts. Bigger cards show larger artwork."),
                 [(1, trKey("Default")), (.number("1.2"), trKey("Large")), (.number("1.45"), trKey("Extra large"))]),
        toggle("hdEpisodeImages", trKey("High-quality episode images"), trKey("Use sharper artwork for large cards. Uses more data and may load more slowly.")),
    ])

    static let episodeBrowsing = SettingsSection(title: trKey("Browsing"), rows: [
        toggle("episodeAutoScroll", trKey("Open shows at the next episode"), trKey("A show's page scrolls to the episode you are on, or the first one you have not watched.")),
        toggle("episodeHiding", trKey("Hide and skip episodes"),
               trKey("Adds a Hide option when you right-click an episode. Hidden episodes disappear from the list and are skipped by Up Next. A Show hidden toggle on each show lets you bring them back.")),
        toggle("episodeArcGroups", trKey("Group episodes by story arc"), trKey("Browse by story arc on supported shows, such as One Piece. Requires a TMDB key.")),
    ])
}
