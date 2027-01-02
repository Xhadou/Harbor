import HarborKit
import SwiftUI

/// A title's poster, which opens its page; held, it has what can be done with the title.
struct PosterCard: View {
    let title: TitleRef
    /// The row it stands in: the page grows out of this very card, not of the title's other ones.
    let row: String
    /// Nil where the place around it says how wide.
    var width: CGFloat?
    /// Its number in a row that counts, which is read out before the name.
    var place: Int?
    /// A line under it: the year of a prize, its place in a long list.
    var note: String?
    /// Keeps room for that line without one: another card of its row has it, and a row is as high as its first card.
    var lined = false
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom
    @Environment(\.cardLook) private var look
    @Environment(\.opensDeck) private var deck

    private var source: String { "\(row)|\(title.id)" }

    var body: some View {
        let under = [note, look.tick && app.browse?.isWatched(title) == true ? tr("Watched") : nil].compactMap { $0 }
        Button { if let deck, Way.shared.deals(deck, at: title.id) { return }; Way.shared.open(title, from: source) } label: {
            VStack(alignment: .leading, spacing: 6) {
                PosterArt(title: title, side: (width ?? 130) * 1.5)
                    .aspectRatio(2 / 3, contentMode: .fit).frame(width: width, height: width.map { $0 * 1.5 })
                    .clipShape(.rect(cornerRadius: Theme.poster)).contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.poster))
                    .growsPage(source, zoom)
                    .opensCard(title, from: deck)
                if place == nil, lined || !under.isEmpty { Text(verbatim: under.isEmpty ? " " : under.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.5).frame(width: width, alignment: .leading) }
            }
        }
        .buttonStyle(.sinks)
        .contextMenu { TitleMenu(title: title) }
        .accessibilityLabel(place.map { "\($0). \(title.name)" } ?? title.name).accessibilityValue(under.joined(separator: ", "))
    }
}

extension View {
    /// Says where on the screen this picture of a title is, for a card to grow out of it.
    @ViewBuilder func opensCard(_ title: TitleRef, from deck: DeckSource?, wide: Bool = false) -> some View {
        if let deck {
            let key = "\(deck.row)|\(title.id)"
            onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Way.shared.posters[key] = CardOrigin(frame: $0, wide: wide) }
                .onDisappear { Way.shared.posters[key] = nil }
        } else { self }
    }
}

/// The poster in the language Settings ask artwork in, or the title's own.
struct PosterArt: View {
    let title: TitleRef
    let side: CGFloat
    @Environment(AppModel.self) private var app
    @State private var own: String?

    var body: some View {
        let known = app.browse?.localArt?.known[title.id] ?? nil
        Art(url: own ?? known ?? title.poster, or: title.poster, side: side, without: title.name)
            .task(id: title.id) {
                guard known == nil, let art = app.browse?.localArt, LocalArt.covers(title.id), art.known[title.id] == nil else { return }
                own = await art.poster(title)
            }
    }
}

/// One of the ten most watched, with its number before it.
struct RankedCard: View {
    let title: TitleRef
    let place: Int
    let row: String
    let width: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: -width * 0.13) {
            Text(verbatim: "\(place)").font(.system(size: width * 0.8, weight: .black)).tracking(-width * 0.05).monospacedDigit().accessibilityHidden(true)
                .foregroundStyle(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                .frame(height: width * 0.62)
            PosterCard(title: title, row: row, width: width, place: place)
        }
    }
}

/// A lying picture with words on its lower edge, or under it where the words are set very large.
struct WideCard<Words: View>: View {
    let url: String?
    var or: String?
    var logo: TitleMark?
    let width: CGFloat
    let source: String
    @ViewBuilder let words: () -> Words
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.zoom) private var zoom

    var body: some View {
        let under = size.isAccessibilitySize
        VStack(alignment: .leading, spacing: 8) {
            Art(url: url, or: or, side: width)
                .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0), .init(color: .black.opacity(0.2), location: 0.5), .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay { logo }
                .overlay(alignment: .bottomLeading) { if !under { words().foregroundStyle(.white).padding(12) } }
                .frame(width: width, height: (width * 9 / 16).rounded())
                .clipShape(.rect(cornerRadius: Theme.card)).contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.card))
                .growsPage(source, zoom)
            if under { words().foregroundStyle(Theme.ink) }
        }
        .frame(width: width, alignment: .leading)
    }
}

/// Somewhere to go, as a picture with its name in type on it: a kind of title, a prize, a list, a film series.
struct NameTile: View {
    let name: String
    var note: String?
    let art: String?
    /// Where the first leads to nothing.
    var or: String?
    /// Nil where the place around it says how wide.
    var width: CGFloat?
    var height: CGFloat?
    let source: String
    /// The picture says it already.
    var names = true
    var font = Font.headline
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        room
            .overlay { Art(url: art, or: or, side: width ?? 200) }
            .overlay { if names { LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0), .init(color: .black.opacity(0.25), location: 0.45), .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom) } }
            .overlay(alignment: .bottomLeading) {
                if names {
                    VStack(alignment: .leading, spacing: 2) {
                        if let note, !size.isAccessibilitySize { Text(verbatim: note).font(.caption.weight(.medium)).opacity(0.75).lineLimit(1) }
                        Text(verbatim: name).font(font).lineLimit(2).minimumScaleFactor(0.6)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .foregroundStyle(.white).multilineTextAlignment(.leading).padding(12)
                }
            }
            .clipShape(.rect(cornerRadius: Theme.card)).growsPage(source, zoom)
            .accessibilityElement(children: .ignore).accessibilityLabel([name, note].compactMap { $0 }.joined(separator: ", "))
    }

    /// In a row the height is said outright: a sideways row offers none, and a shape that only fits what it is offered comes to nothing.
    @ViewBuilder private var room: some View {
        if let width { let by = size.isAccessibilitySize ? 1.4 : 1; Color.clear.frame(width: width * by, height: (height ?? (width * 9 / 16).rounded()) * by) }
        else if let height { Color.clear.frame(height: height) }
        else { Color.clear.aspectRatio(16 / 9, contentMode: .fit) }
    }
}

/// A card that plays: the title's lettering on its picture, which goes over into a soft band of itself with one line of
/// words, and at the line's end what else can be done. Set very large, the line stands under the picture.
private struct PlayCard<Line: View, Deeds: View>: View {
    let title: TitleRef
    let url: String?
    let or: String?
    var logo: String?
    let width: CGFloat
    let source: String
    /// The line as VoiceOver reads it.
    let said: String
    var ratio = CardSize.againHeight
    let go: () -> Void
    @ViewBuilder let line: () -> Line
    @ViewBuilder let deeds: () -> Deeds
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.zoom) private var zoom
    @State private var sunk = false

    var body: some View {
        let under = size.isAccessibilitySize, shape = RoundedRectangle(cornerRadius: Theme.poster)
        VStack(alignment: .leading, spacing: 4) {
            Button(action: go) {
                Art(url: url, or: or, side: width, melts: true)
                    .overlay(alignment: .bottom) { TitleMark(title, logo: logo, width: width * 0.62, height: width * 0.24, font: .title3.bold()).padding(.bottom, width * 0.17) }
                    .overlay(alignment: .bottomLeading) { if !under { line().frame(height: 36).padding(.leading, 13).padding(.trailing, 44) } }
                    .frame(width: width, height: (width * ratio).rounded())
                    .clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.15), lineWidth: 0.5) }
                    // The picture is wider than the card, and would be pressed through its neighbour's edge.
                    .contentShape(shape).growsPage(source, zoom)
            }
            .buttonStyle(Tells(sunk: $sunk)).accessibilityLabel(title.name).accessibilityValue(said)
            .overlay(alignment: .bottomTrailing) { if !under { more } }
            .contentShape(.contextMenuPreview, shape)
            .contextMenu { deeds() }
            if under { HStack(alignment: .top, spacing: 0) { line(); Spacer(minLength: 0); more } }
        }
        .frame(width: width, alignment: .leading)
        .scaleEffect(sunk ? 0.96 : 1).animation(Motion.press, value: sunk).holdsStill(pressed: sunk)
    }

    /// Beside the card's own button and not in it: this one never plays.
    private var more: some View {
        Menu { deeds() } label: {
            Image(systemName: "ellipsis").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8)).frame(height: 36)
                .padding(.trailing, 14).frame(width: 52, height: 44, alignment: .bottomTrailing).contentShape(.rect)
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityLabel("\(tr("More")), \(title.name)")
    }
}

/// Leaves it to what the button stands on to sink with it.
private struct Tells: ButtonStyle {
    @Binding var sunk: Bool
    func makeBody(configuration: Configuration) -> some View { configuration.label.onChange(of: configuration.isPressed) { _, now in sunk = now } }
}

/// The line in a card's band: a sign, how far, and the words.
private struct BandLine: View {
    let symbol: String
    var progress: Double?
    let words: String
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let big = size.isAccessibilitySize
        HStack(alignment: big ? .firstTextBaseline : .center, spacing: 6) {
            Image(systemName: symbol).font(.caption)
            if let progress {
                Capsule().fill(.white.opacity(0.28)).frame(width: 26, height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(4, 26 * progress)) }
            }
            Text(verbatim: words).font(.footnote).lineLimit(big ? 3 : 1).minimumScaleFactor(big ? 1 : 0.85).multilineTextAlignment(.leading)
        }
        .foregroundStyle(.white.opacity(0.82))
    }
}

/// A Continue Watching card: goes on with the film; its page is in the menu.
struct ContinueCard: View {
    let item: ContinueItem
    let width: CGFloat
    /// Its height to its width.
    var ratio = CardSize.againHeight
    @Environment(AppModel.self) private var app

    private var source: String { "continue|\(item.title.id)" }

    var body: some View {
        let may = app.mayPlay(item), own = app.continuePicture(item)
        PlayCard(title: item.title, url: own ?? Portraits.shared.wide(item.title, app.browse), or: item.title.backdrop, logo: app.extras.continued.fact(item)?.logo, width: width, source: source,
                 said: item.line(episode: app.extras.continued.fact(item)?.episode, now: .now), ratio: ratio) {
            if may { app.resume(item) } else { Way.shared.next(from: source); app.openContinued(item) }
        } line: {
            TimelineView(.everyMinute) { BandLine(symbol: item.airs == nil ? "play.fill" : "clock", progress: part, words: item.line(episode: nil, now: $0.date)) }
        } deeds: {
            ContinueDeeds(item: item)
        }
        .seeksArt(of: own == nil ? item.title : nil)
    }

    /// Nil where nothing of it was seen: the next episode, or one that isn't out.
    private var part: Double? { item.progress > 0 && item.upNext != true && item.airs == nil ? item.progress : nil }
}

/// What can be done with something left part-way.
struct ContinueDeeds: View {
    let item: ContinueItem
    @Environment(AppModel.self) private var app

    var body: some View {
        let may = app.mayPlay(item), source = "continue|\(item.title.id)"
        Button(item.progress > 0 && item.upNext != true ? tr("Resume") : tr("Play"), systemImage: "play") { app.resume(item) }.disabled(!may)
        Button(tr("Choose another source"), systemImage: "list.bullet") { app.chooseSource(item) }.disabled(!may)
        Button(tr("View details"), systemImage: "info.circle") { Way.shared.next(from: source); app.openContinued(item) }
        Divider()
        TitleMenu(title: item.title, plays: false)
        Divider()
        Button(tr("Remove from Continue Watching"), systemImage: "minus.circle", role: .destructive) { app.removeFromContinue(item) }
    }
}

/// An episode that came out since its show was last watched: plays it.
struct NewEpisodeCard: View {
    let episode: NewEpisode
    let width: CGFloat
    @Environment(AppModel.self) private var app

    private var source: String { "new-episodes|\(episode.key)" }
    private var line: String { tr("S{s} E{e}", ["s": episode.season, "e": episode.episode]) + (episode.title.isEmpty ? "" : " · \(episode.title)") }

    var body: some View {
        let still = episodeStill(episode.still, sharp: true)
        PlayCard(title: episode.show, url: still ?? Portraits.shared.wide(episode.show, app.browse), or: episode.show.backdrop, width: width, source: source, said: line) { app.play(episode) } line: {
            BandLine(symbol: "play.fill", words: line)
        } deeds: {
            NewEpisodeDeeds(episode: episode)
        }
        .seeksArt(of: still == nil ? episode.show : nil)
    }
}

/// What can be done with a new episode.
struct NewEpisodeDeeds: View {
    let episode: NewEpisode
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(tr("Play"), systemImage: "play") { app.play(episode) }
        Button(tr("View details"), systemImage: "info.circle") { Way.shared.next(from: "new-episodes|\(episode.key)"); app.openEpisode(episode, from: nil) }
        TrailerDeed(title: episode.show)
        Divider()
        Button(tr("Dismiss"), systemImage: "xmark") { app.dismissEpisodes([episode.key]) }
        if app.newEpisodes.count > 1 { Button(tr("Dismiss all"), systemImage: "xmark.circle") { app.dismissEpisodes(app.newEpisodes.map(\.key)) } }
    }
}

/// What can be done with a title, wherever its card stands.
struct TitleMenu: View {
    let title: TitleRef
    var plays = true
    @Environment(AppModel.self) private var app

    var body: some View {
        if plays { Button(app.playWord(title), systemImage: "play") { app.playTitle(title) } }
        TrailerDeed(title: title)
        if let b = app.browse, !b.isKid {
            let saved = b.isSaved(title)
            Button(saved ? tr("Remove from watchlist") : tr("Add to watchlist"), systemImage: saved ? "bookmark.slash" : "bookmark") { if saved { app.takeOff(title) } else { app.save(title, true) } }
            if title.isMovie {
                let seen = b.isWatched(title)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { app.markFilm(title, !seen) }
            } else {
                let _ = app.askSeen(title)
                let seen = b.showsSeen[title.id] ?? false
                Button(seen ? tr("Mark released episodes as unwatched") : tr("Mark released episodes as watched"), systemImage: seen ? "eye.slash" : "eye") { app.markShow(title, !seen) }
            }
            Menu(tr("Add to collection"), systemImage: "rectangle.stack.badge.plus") {
                Button(tr("New collection"), systemImage: "plus") { app.make(adding: title) }
                ForEach(b.mine) { c in
                    let there = c.contains(title.id)
                    Toggle(c.name, isOn: Binding { there } set: { if $0 { app.put(title, in: c, true) } else { app.takeOut(title.id, of: c) } })
                }
            }
            ShareLink(item: SharedTitle(type: title.type, id: title.id).address) { Label(tr("Share"), systemImage: "square.and.arrow.up") }
        }
    }
}

extension View {
    /// The page this card opens grows out of it, and shrinks back into it.
    @ViewBuilder func growsPage(_ id: String, _ zoom: Namespace.ID?) -> some View {
        if let zoom { matchedTransitionSource(id: id, in: zoom) } else { self }
    }
}

/// An award's own mark inside a wreath of its colour, as the Mac draws it; an anime ceremony has its own logo.
struct AwardMark: View {
    let award: Award
    let size: CGFloat

    private var logo: UIImage? {
        let file = award.logo.hasSuffix(".svg") ? award.logo.dropLast(4) + ".png" : award.logo[...]
        return BundledArt.image("awards/\(file)")
    }

    var body: some View {
        let height = size * 0.841
        ZStack {
            if award.isAnime {
                // Kitto's logo is black lettering.
                if let logo { Image(uiImage: logo).resizable().renderingMode(award.type == "animation_kobe" ? .template : .original).scaledToFit().foregroundStyle(Theme.ink) }
            } else {
                if let wreath = BundledArt.image("laurel.png") {
                    Image(uiImage: wreath).resizable().renderingMode(.template).foregroundStyle(Color(css: award.tint))
                }
                if let logo { Image(uiImage: logo).resizable().scaledToFit().frame(width: size * 0.44, height: size * 0.46).offset(y: -size * 0.07) }
            }
        }
        .frame(width: size, height: height).accessibilityHidden(true)
    }
}
