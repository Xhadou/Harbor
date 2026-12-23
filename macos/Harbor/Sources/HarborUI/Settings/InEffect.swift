import HarborKit
import SwiftUI

// What the profile's settings mean for Play, the sources and the title pages.

extension AppModel {
    func asked(_ r: SourcesRequest) -> StreamChoices.Asked {
        let video = r.title.isMovie ? nil : seasonEpisode(r.title.id, r.videoId)
        return .init(type: r.title.type, id: r.title.id, name: r.title.name, year: r.title.releaseInfo.flatMap { Int($0.prefix(4)) },
                     genres: r.title.genres, season: r.episode?.season ?? video?.season, episode: r.episode?.episode ?? video?.episode)
    }

    /// Play on a title, an episode or a Continue Watching card: the source the settings pick, or the list.
    func launch(_ request: SourcesRequest, carriesOn: Bool = false) {
        // In a party the source is the host's, so a copy at home isn't it.
        let here = !request.download && !extras.party.joined
        let saved = here ? extras.downloads.saved(title: request.title.id, video: request.videoId) : nil
        if let saved, playsFirst == .local { return extras.downloads.play(saved) }
        let online: @MainActor () -> Void = { [self] in
            if let saved, playbackPlace == .homeServer { return extras.downloads.play(saved) }
            var r = request
            r.auto = saved != nil && playsFirst == .ask ? nil : autoPick(r)
            showSources(r)
        }
        if here { atHome(request, carriesOn: carriesOn, else: online) } else { online() }
    }

    private func autoPick(_ r: SourcesRequest) -> AutoPick? {
        let last = lastSource(r.title)
        var pick = AutoPick(best: flag("instantPlay"))
        if let last {
            pick.last = flag("rememberLastStream") && last.videoId == r.videoId
            if flag("seasonSourceLock"), !r.title.isMovie, let was = seasonEpisode(r.title.id, last.videoId), let now = asked(r).season { pick.season = was.season == now }
        }
        return pick.last || pick.season || pick.best ? pick : nil
    }

    /// The source to start by itself; nil shows the list.
    /// In a party the nearest to the host's goes before what was played last.
    func pick(_ auto: AutoPick, from ranked: [ScoredStream], title: TitleRef, host: RoomSource? = nil) -> ScoredStream? {
        if let near = host?.nearest(ranked).first, host?.closeness(near.parsed) != nil { return mayStart(near.parsed) ? near : nil }
        let pick = (auto.last || auto.season ? carryOn(ranked, last: lastSource(title)) : nil) ?? (auto.best ? ranked.first : nil)
        return pick.flatMap { mayStart($0.parsed) ? $0 : nil }
    }

    /// Tells the trackers the profile is signed in to what plays, one after another in order.
    func scrobblers(for r: PlaybackRequest) -> [Scrobbler] {
        guard let p = active, let target = ScrobbleTarget.of(type: r.title.type, id: r.title.id, videoId: r.videoId, imdb: r.meta?.imdbId, aired: r.episode?.aired) else { return [] }
        let trackers = trackers
        return extras.lists.watcher(r) + (extras.sites.keeper(r).map { [Scrobbler(places: $0)] } ?? []) + [Tracker.trakt, .simkl].compactMap { t in
            guard center.connections[t]?.connected == true, t != .simkl || flag("simklScrobbleEnabled") else { return nil }
            return Scrobbler(point: point(r.title.id), resyncs: t == .trakt) { [weak self] action, progress in
                let before = self?.telling[t]
                self?.telling[t] = Task {
                    await before?.value
                    await trackers.scrobble(p.syncId, t, action: action, target: target, progress: progress)
                }
            }
        }
    }

    // MARK: Spoilers (spoilers.ts)

    struct Mask: Equatable { var still = false, title = false, words = false }

    /// What stays hidden of an episode until it has been watched.
    func mask(watched: Bool, next: Bool) -> Mask {
        guard flag("hideSpoilers"), !watched, !(next && flag("spoilerSkipNext")) else { return Mask() }
        return Mask(still: flag("spoilerHideThumbnails"), title: flag("spoilerHideTitles"), words: flag("spoilerHideDescriptions"))
    }

    func scale(_ key: String) -> CGFloat { CGFloat(min(max(setting(key)?.looseDouble ?? 1, 0.8), 1.6)) }
}

/// How cards and rows are written, as the profile's settings have it.
struct CardLook: Equatable {
    var words = true
    var tick = true
    var titleScale: CGFloat = 1
    var rowScale: CGFloat = 1
    var radius: CGFloat = Theme.cardRadius
    var rules = CardRules()
    var wideRules = CardRules()
    /// Rows of titles are wide pictures with the title's logo on them.
    var wide = false
    var logo: LogoPlace? = .bottomStart
    /// A poster that is rested on opens into its wide picture and trailer.
    var previews = true
    var effects = CardEffects()
    /// How dark the gradient behind the featured title is, and whether its picture is the largest there is.
    var heroShadow = 1.0
    var fullHero = true
    var quality = PosterQuality.high

    enum LogoPlace: String { case center, bottomStart, bottomEnd }

    /// The room under a poster for its name and a line below.
    var wordsHeight: CGFloat { words ? CardSizes.words + max(0, titleScale - 1) * 20 : 0 }
    /// A poster with what stands under it.
    func height(poster: CGFloat) -> CGFloat { poster + (words ? 8 + wordsHeight : 0) }
}

extension AppModel {
    var cardLook: CardLook {
        let s = settings
        return CardLook(words: !flag("hidePosterTitles"), tick: flag("showWatchedBadge"), titleScale: scale("cardTitleScale"), rowScale: scale("rowTitleScale"),
                        radius: CGFloat(PosterShape(s).radius), rules: CardRules(s), wideRules: CardRules(s, wide: true), wide: s?["rowCardStyle"]?.string == "tv",
                        logo: s?["tvCardLogoPos"]?.string.map { CardLook.LogoPlace(rawValue: $0) } ?? .bottomStart, previews: flag("cardPreviews") || flag("posterBackdropExpansion"),
                        effects: CardEffects(dims: flag("posterFocusedCard"), dock: flag("posterDockMagnification"), dockSeconds: PosterDock.seconds(s?["posterDockTransitionMs"]?.looseDouble)),
                        heroShadow: min(1, max(0, (setting("heroShadow")?.looseDouble ?? 100) / 100)), fullHero: flag("heroFullQuality"),
                        quality: s?["posterQuality"]?.string.flatMap(PosterQuality.init) ?? .high)
    }
}

extension EnvironmentValues {
    @Entry var cardLook = CardLook()
}

extension View {
    /// Out of focus until the pointer is over it.
    func hidden(_ on: Bool, radius: CGFloat) -> some View {
        blur(radius: on ? radius : 0).animation(Motion.quick, value: on)
    }
}
