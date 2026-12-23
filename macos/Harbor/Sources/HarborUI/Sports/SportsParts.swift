import HarborKit
import SwiftUI

/// Names and marks shared by the pages of Sports.
enum SportsWords {
    /// Sports of people: a side is no team with a page of its own.
    static let individual: Set<String> = ["combat", "boxing", "esports", "motorsport", "golf", "tennis", "badminton", "tabletennis", "snooker", "darts", "cycling", "winter", "athletics"]
    /// Counted in sets or games won.
    static let sets: Set<String> = ["tennis", "volleyball", "badminton", "tabletennis", "pickleball"]
    /// Shown by the event's name rather than its two sides.
    static let events: Set<String> = ["combat", "boxing", "esports", "golf", "motorsport"]

    static func name(_ l: SportsLeague) -> String {
        if l.tag == "NCAAMSOCCER" { return tr("NCAA Men's {sport}", ["sport": tr("Soccer")]) }
        if l.tag == "NCAAWSOCCER" { return tr("NCAA Women's {sport}", ["sport": tr("Soccer")]) }
        let words = Words.current, shown = words.text(l.labelEn)
        if shown != l.labelEn { return shown }
        return words.language == "ar" ? l.label : words.language == "ru" ? l.labelRu ?? l.labelEn : l.labelEn
    }
    static func name(_ g: SportsGroup) -> String {
        Words.current.text(g.labelEn == "Football" ? "American football" : g.labelEn == "Aussie Rules" ? "Australian rules football" : g.labelEn)
    }
    static func league(_ g: SportsGame) -> String { SportsData.current.league(tag: g.league).map(name) ?? Esports.Title(league: g.league)?.info()?.name ?? g.league }

    static var locale: Locale { Locale(identifier: Words.current.language) }

    static func when(_ g: SportsGame, _ days: SportsDays, short: Bool = false) -> String {
        let d = days.label(g, short: short, locale: locale)
        return g.dateOnly == nil ? d : [d, tr("Time TBA")].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func soon(_ ms: Int, _ now: Int) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        return f.localizedString(fromTimeInterval: Double(max(60_000, ms - now)) / 1000)
    }
    /// "Away · Home", or the event's own name.
    static func title(_ g: SportsGame) -> String {
        g.context?.name.nilIfBlankText ?? [g.away.name, g.home.name].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func isEvent(_ g: SportsGame) -> Bool {
        g.context?.name.nilIfBlankText != nil && (g.away.name.isEmpty || events.contains(SportsData.current.group(ofTag: g.league)))
    }

    static func symbol(_ group: String) -> String {
        switch group {
        case "soccer": "soccerball"
        case "basketball": "basketball"
        case "football": "football"
        case "baseball", "softball": "baseball"
        case "hockey": "hockey.puck"
        case "combat": "figure.martial.arts"
        case "boxing": "figure.boxing"
        case "motorsport": "flag.checkered"
        case "tennis": "tennis.racket"
        case "golf": "figure.golf"
        case "rugby": "rugbyball"
        case "cricket": "cricket.ball"
        case "aussie": "figure.australian.football"
        case "lacrosse": "figure.lacrosse"
        case "volleyball": "volleyball"
        case "handball": "figure.handball"
        case "badminton": "figure.badminton"
        case "tabletennis": "figure.table.tennis"
        case "snooker": "circle.grid.3x3"
        case "darts": "target"
        case "netball": "basketball.circle"
        case "fieldhockey": "figure.field.hockey"
        case "cycling": "figure.outdoor.cycle"
        case "winter": "snowflake"
        case "athletics": "figure.track.and.field"
        case "esports": "gamecontroller"
        default: "trophy"
        }
    }
}

private extension String { var nilIfBlankText: String? { isEmpty ? nil : self } }

/// A mark loaded from where it is published, whole within its frame; the symbol or letters until it is there, and where it can't be had.
struct SportsMark<Blank: View>: View {
    let urls: [String]
    let size: CGFloat
    let plated: Bool
    @ViewBuilder let blank: () -> Blank
    @State private var image: CGImage?
    @State private var none = false
    @Environment(\.artLive) private var live

    /// A mark drawn dark gets a light plate; `plated` says it stands on one already.
    init(_ urls: [String?], size: CGFloat, plated: Bool = false, @ViewBuilder blank: @escaping () -> Blank) {
        self.urls = urls.compactMap { $0 }.filter { !$0.isEmpty }
        self.size = size; self.plated = plated; self.blank = blank
    }

    var body: some View {
        let pixels = ImageCache.bucket(size * 2)
        let ready = !live ? nil : image ?? urls.first.flatMap { ImageCache.shared.cached($0, pixels: pixels) }
        ZStack {
            if let ready {
                let plate = !plated && size <= 140 && MarkTone.isDark(ready)
                Image(decorative: ready, scale: 1).resizable().aspectRatio(contentMode: .fit).padding(plate ? size * 0.13 : 0)
                    .background { if plate { RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(.white.opacity(0.94)).frame(width: size, height: size) } }
                    .transition(image == nil ? .identity : .opacity)
            }
            else if none || urls.isEmpty { blank().transition(.opacity) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: live ? urls : nil) {
            image = nil; none = false
            guard live else { return }
            for u in urls {
                if let here = ImageCache.shared.cached(u, pixels: pixels) { image = here; return }
                let got = await ImageCache.shared.image(u, pixels: pixels)
                if Task.isCancelled { return }
                if let got { withAnimation(Motion.quick) { image = got }; return }
            }
            withAnimation(Motion.quick) { none = true }
        }
    }
}

/// Whether a mark would be lost on the app's ground: nearly all of what is drawn of it is dark, with nothing behind it.
@MainActor
private enum MarkTone {
    private static let known = NSMapTable<CGImage, NSNumber>.weakToStrongObjects()

    static func isDark(_ i: CGImage) -> Bool {
        if let k = known.object(forKey: i) { return k.boolValue }
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        var seen = 0, dark = 0
        for k in stride(from: 0, to: px.count, by: 4) where px[k + 3] > 100 {
            seen += 1
            if Int(max(px[k], px[k + 1], px[k + 2])) * 255 / Int(px[k + 3]) < 96 { dark += 1 }
        }
        let lost = seen > 0 && seen < n * n * 9 / 10 && dark * 10 > seen * 7
        known.setObject(NSNumber(value: lost), forKey: i)
        return lost
    }
}

/// A side's mark: its own, its league's, or the sport's symbol.
struct SideMark: View {
    let side: SportsSide
    var league: SportsLeague?
    let size: CGFloat
    var logo: String?

    var body: some View {
        // Two fighters or squads without a picture aren't both their league.
        let own = side.name.isEmpty ? nil : ["combat": "person.fill", "boxing": "person.fill", "esports": "shield.fill"][league?.group ?? ""]
        if own == nil, let league, league.canvas == "light", side.logo.isEmpty, logo?.isEmpty != false { LeagueMark(league: league, size: size) } else {
            SportsMark([logo, side.logo, own == nil ? league?.logo : nil], size: size) {
                Image(systemName: own ?? SportsWords.symbol(league?.group ?? "")).font(.system(size: size * 0.5, weight: .light)).foregroundStyle(Theme.inkSubtle)
            }
        }
    }
}

/// A league's mark on the ground it was drawn for, or its letters.
struct LeagueMark: View {
    let league: SportsLeague
    let size: CGFloat

    var body: some View {
        let light = league.canvas == "light", inner = light ? (size * 0.74).rounded() : size
        SportsMark([league.logo], size: inner, plated: light) {
            Text(verbatim: String(league.tag.prefix(5))).font(.system(size: max(7, min(13, size / 4)), weight: .bold)).foregroundStyle(light ? .black.opacity(0.6) : Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(width: size, height: size)
        .background { if light { RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(.white.opacity(0.94)) } }
    }
}

/// The app's own picture of a sport, behind an event that has none (sports-hero-scenery.tsx).
struct SportScene: View {
    let group: String
    var league: String?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        if let i = BundledArt.image("sports/\(SportsArt.scene(group: group, league: league)).webp") {
            Image(nsImage: i).resizable().aspectRatio(contentMode: .fill).frame(width: width, height: height).clipped().accessibilityHidden(true)
        } else { Theme.elevated.frame(width: width, height: height) }
    }
}

/// What stands behind an event: its own picture over the sport's.
struct EventArt: View {
    let game: SportsGame
    let width: CGFloat
    let height: CGFloat
    /// The league's banner, looked up where the event has no picture.
    var backdrop: String?

    var body: some View {
        let picture = game.artwork ?? game.poster ?? backdrop
        ZStack {
            SportScene(group: SportsData.current.group(ofTag: game.league), league: game.league, width: width, height: height)
            if let picture { CardPicture(picture, width: width, height: height).id(picture).transition(.opacity) }
        }
        .frame(width: width, height: height)
        .clipped()
        .animation(Motion.quick, value: picture)
    }
}

/// "LIVE" in words, or that it is an earlier answer, or that it is over.
struct GameState: View {
    let game: SportsGame

    var body: some View {
        if game.savedAt != nil { Text(tr("Saved")).foregroundStyle(Theme.inkSubtle) }
        else if game.state == .live { LiveBadge() }
        else if game.state == .post { Text(tr("Final")).foregroundStyle(Theme.inkSubtle) }
    }
}

/// A side's score by set, for the sports counted so (hub-cards.tsx).
struct SetScores: View {
    let side: SportsSide

    var body: some View {
        HStack(spacing: 7) {
            ForEach(side.periods ?? [], id: \.period) { p in
                HStack(alignment: .top, spacing: 1) {
                    Text(verbatim: p.value).foregroundStyle(p.winner == true ? Theme.ink : Theme.inkSubtle)
                    if let t = p.tiebreak { Text(verbatim: t).font(.system(size: 8)).foregroundStyle(Theme.inkSubtle) }
                }
            }
            if let c = side.currentPoint { Text(verbatim: c).foregroundStyle(Theme.ink).padding(.horizontal, 5).background(Theme.fill, in: .rect(cornerRadius: 4)) }
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
    }
}

/// A row of choices that runs on past the page's edge, and brings the picked one (`id`) into view.
struct PillLine<Content: View>: View {
    var spacing: CGFloat = 8
    var picked: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) { HStack(spacing: spacing, content: content).padding(.horizontal, Theme.pageInset) }
                .scrollIndicators(.never).defaultScrollAnchor(.leading, for: .sizeChanges)
                .onChange(of: picked) { if let picked { withAnimation(Motion.open) { proxy.scrollTo(picked, anchor: .center) } } }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in if let picked { proxy.scrollTo(picked, anchor: .center) } }
        }
    }
}

/// One sport of the filters.
struct SportPill: View {
    let label: String
    let symbol: String?
    var count: Int?
    var league: SportsLeague?
    let on: Bool
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            HStack(spacing: 7) {
                if let league { LeagueMark(league: league, size: 20) }
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                Text(label)
                if let count { Text(verbatim: "\(count)").monospacedDigit().opacity(0.55) }
            }
        }
        .buttonStyle(PillButton(on: on, large: true))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
