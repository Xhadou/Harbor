import HarborKit
import SwiftUI

/// A rating service's mark; with a score it shows what the score is worth (icons/, rt-badge.tsx).
struct ScoreMark: View {
    let source: TitleScore.Source
    var score: TitleScore?
    var height: CGFloat = 15

    var body: some View {
        switch source {
        case .imdb:
            Text(verbatim: "IMDb").font(.custom("Helvetica Neue", size: height * 0.56).weight(.black)).tracking(-0.3).foregroundStyle(.black)
                .frame(width: height * 2, height: height).background(Color(hex: 0xF5C518), in: .rect(cornerRadius: height * 0.2))
        case .rt: picture(score?.isFresh == false ? "rt-rotten.svg" : "rt-fresh.svg", height * 1.07)
        case .mal:
            if let i = BundledArt.image("scores/mal.svg") {
                Image(nsImage: i).resizable().renderingMode(.template).aspectRatio(contentMode: .fit).frame(width: height * 2.4, height: height * 0.86).foregroundStyle(Theme.inkMuted)
            }
        case .tmdb: Text(verbatim: "TMDB").font(.system(size: height * 0.68, weight: .bold)).foregroundStyle(Theme.inkMuted)
        case .audience: Image(systemName: "popcorn.fill").font(.system(size: height * 0.84)).foregroundStyle(score?.isFresh == false ? Theme.inkSubtle : Color(hex: 0xF0B429))
        case .metacritic:
            if let score {
                Text(verbatim: score.text).font(.system(size: height * 0.74, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas)
                    .padding(.horizontal, 4).frame(minWidth: height * 1.46).frame(height: height * 1.2)
                    .background(score.band == .good ? Color(hex: 0x10B981) : score.band == .fair ? Color(hex: 0xF59E0B) : Color(hex: 0xEF4444), in: .rect(cornerRadius: 3))
            } else { picture("metacritic.png", height) }
        case .letterboxd: picture("letterboxd.png", height * 0.94)
        case .trakt: picture("trakt.svg", height * 0.94)
        case .simkl: picture("simkl.png", height * 0.94)
        case .mdblist: picture("mdblist.png", height * 0.94)
        }
    }

    @ViewBuilder private func picture(_ file: String, _ side: CGFloat) -> some View {
        if let i = BundledArt.image("scores/\(file)") { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(width: side, height: side).clipShape(.rect(cornerRadius: 3)) }
    }
}

extension TitleScore.Source {
    /// Whose it is, and what the number is out of.
    var said: (name: String, of: String?) {
        switch self {
        case .mal: (tr("MyAnimeList"), tr("Score /10"))
        case .imdb: ("IMDb", tr("Rating /10"))
        case .tmdb: ("TMDB", tr("Rating /10"))
        case .rt: (tr("Rotten Tomatoes Critics"), tr("Tomatometer"))
        case .audience: (tr("Rotten Tomatoes Audience"), tr("Popcornmeter"))
        case .letterboxd: ("Letterboxd", tr("Average /5"))
        case .metacritic: ("Metacritic", tr("Metascore"))
        case .trakt: ("Trakt", nil)
        case .simkl: ("SIMKL", tr("Average /10"))
        case .mdblist: ("MDBList", nil)
        }
    }
}

/// A word of the line that leads somewhere: a quiet pill comes under it when it is pointed at.
struct LineLink<Label: View>: View {
    let id: CardID
    let nav: CardNav
    var help: String?
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        let lit = nav.lit(id).on
        let _ = nav.pressing(id, action)
        Button(action: action) {
            label.foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
                .padding(.vertical, 3).padding(.horizontal, 7)
                .background(Theme.ink.opacity(lit ? 0.14 : 0), in: .capsule)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -3).padding(.horizontal, -7)
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: lit)
        .help(help ?? "")
        .id(id.key)
    }
}

/// A title's first line: its year, genres and running time, each of which opens the titles like it
/// (detail.tsx openFilter), what it was scored, and the lists it is on.
struct TitleLine: View {
    let model: AppModel
    let title: TitleModel
    let nav: CardNav
    let scores: [TitleScore]
    /// A show's running time leads to its episodes.
    let episodes: () -> Void

    static let row = "accolades"
    private static let shownGenres = 3

    /// What the keys stop at.
    static func items(_ t: TitleModel, _ scores: [TitleScore], _ model: AppModel) -> [String] {
        let v = Facts(t, model)
        var out: [String] = []
        if v.yearNumber != nil { out.append("year") }
        out += v.genres.filter { $0.id != nil }.map { "g\($0.name)" }
        if v.runtime != nil, v.minutes != nil || v.toEpisodes { out.append("runtime") }
        return out + scores.filter { $0.opens != nil }.map { "s\($0.id)" } + t.accolades.map(\.id)
    }

    @MainActor private struct Facts {
        var year: String?, yearNumber: Int?
        var genres: [(name: String, id: Int?)]
        var runtime: String?, minutes: Int?, toEpisodes = false
        var addon: JSON.Object?

        init(_ t: TitleModel, _ model: AppModel) {
            let m = t.meta, links = model.browse?.hasKey == true && model.active?.kid != true
            year = (m?.releaseInfo ?? t.ref.releaseInfo)?.nilIfBlank
            yearNumber = links ? year.flatMap { Int($0.prefix(4)) } : nil
            addon = model.active?.kid == true ? nil : t.ref.origin.flatMap { o in
                model.browse?.descriptors.first { Stremio.addonOf($0)?.origin == o }
            }
            genres = addon != nil ? [] : (m?.genres ?? t.ref.genres).prefix(TitleLine.shownGenres).map { g in
                (g, links ? (t.ref.isMovie ? Genres.movieId(g) : Genres.tvId(g)) : nil)
            }
            runtime = m?.runtime?.nilIfBlank
            toEpisodes = !t.ref.isMovie && !t.seasons.isEmpty
            minutes = links && t.ref.isMovie ? runtime.flatMap(Self.minutes) : nil
        }

        private static func minutes(_ said: String) -> Int? { Int(said.prefix { $0.isNumber }) }
    }

    var body: some View {
        let v = Facts(title, model), kind = title.ref.isMovie ? "movie" : "tv"
        FlowLine(spacing: 12) {
            if let r = title.extras?.rating {
                Text(r).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).frame(height: 19).background(Theme.fill, in: .rect(cornerRadius: 5)).transition(.opacity)
            }
            if let y = v.year { link("year", y, v.yearNumber.map { n in { open(.year(n), kind) } }) }
            if let r = v.runtime {
                link("runtime", r, v.toEpisodes ? episodes : v.minutes.map { n in { open(.runtime(n), kind) } }, help: v.toEpisodes ? tr("Average time") : nil)
            }
            ForEach(v.genres, id: \.name) { g in link("g\(g.name)", GenreNames.shown(g.name), g.id.map { n in { open(.genre(id: n, name: g.name), kind) } }) }
            if let a = v.addon {
                HStack(spacing: 7) {
                    AddonMark(addon: a, size: 19)
                    Text(verbatim: a["manifest"]?["name"]?.text ?? "")
                }
                .transition(.opacity)
            }
            if !scores.isEmpty { ScoreRow(model: model, scores: scores, nav: nav).transition(.opacity) }
            ForEach(title.accolades) { a in AccoladePill(accolade: a, nav: nav) { model.open(.curated(a.list), from: nil) }.transition(.opacity) }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Theme.inkMuted)
        .lineLimit(1)
        .animation(Motion.quick, value: scores)
        .id(Self.row)
    }

    private func open(_ f: TitleFilter, _ kind: String) { model.open(.list(.filter(f, kind: kind)), from: nil) }

    @ViewBuilder private func link(_ item: String, _ words: String, _ action: (() -> Void)?, help: String? = nil) -> some View {
        if let action { LineLink(id: CardID(row: Self.row, item: item), nav: nav, help: help, action: action) { Text(words) } } else { Text(words) }
    }
}

/// The scores, with a hairline between them; they stay together on one line.
private struct ScoreRow: View {
    let model: AppModel
    let scores: [TitleScore]
    let nav: CardNav

    var body: some View {
        HStack(spacing: 12) {
            ForEach(scores) { s in
                let said = s.source.said, help = [said.name, said.of].compactMap { $0 }.joined(separator: "\n")
                HStack(spacing: 12) {
                    if s.id != scores.first?.id { Theme.ink.opacity(0.16).frame(width: 1, height: 13) }
                    if let url = s.opens.flatMap(URL.init(string:)) {
                        LineLink(id: CardID(row: TitleLine.row, item: "s\(s.id)"), nav: nav, help: help, action: { NSWorkspace.shared.open(url) }) { words(s) }.linkMenu(model, url)
                    } else { words(s).help(help) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(said.name) \(s.text)")
            }
        }
    }

    private func words(_ s: TitleScore) -> some View {
        HStack(spacing: 6) {
            ScoreMark(source: s.source, score: s)
            if s.source != .metacritic { Text(verbatim: s.text).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.9)) }
        }
        .frame(height: 19).fixedSize()
    }
}
