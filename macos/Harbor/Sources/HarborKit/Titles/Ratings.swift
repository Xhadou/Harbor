import Foundation

/// The title page's other ratings (the Mac's hero-ratings.tsx). Each is nil when unknown.
public struct TitleRatings: Hashable, Sendable {
    public var rtCritics: Int?
    public var rtAudience: Int?
    public var letterboxd: Double?
    public var metacritic: Int?
    public var trakt: Int?
    /// Simkl's out of ten, and MDBList's own out of a hundred.
    public var simkl: Double?
    public var mdblist: Double?
    /// IMDb's score as OMDb has it: the one shown, when there is a key.
    public var imdb: String?

    public init(rtCritics: Int? = nil, rtAudience: Int? = nil, letterboxd: Double? = nil, metacritic: Int? = nil, trakt: Int? = nil, simkl: Double? = nil, mdblist: Double? = nil, imdb: String? = nil) {
        self.rtCritics = rtCritics; self.rtAudience = rtAudience; self.letterboxd = letterboxd
        self.metacritic = metacritic; self.trakt = trakt; self.simkl = simkl; self.mdblist = mdblist; self.imdb = imdb
    }

    public var isEmpty: Bool { rtCritics == nil && rtAudience == nil && letterboxd == nil && metacritic == nil && trakt == nil && simkl == nil && mdblist == nil && imdb == nil }
}

/// An anime's own two numbers: MyAnimeList's score, and IMDb's (OMDb's, else the backup's).
public struct AnimeScores: Hashable, Sendable {
    public var mal: String?
    public var imdb: String?

    public init(mal: String?, imdb: String?) { self.mal = mal; self.imdb = imdb }
}

/// The scores on a title's first line, in the Mac's order.
public struct HeadScores: Hashable, Sendable {
    public var mal: String?
    public var imdb: String?
    public var rt: Int?

    public init(mal: String?, imdb: String?, rt: Int?) { self.mal = mal; self.imdb = imdb; self.rt = rt }
}

/// OMDb's IMDb score comes first. Without one, `listed`, the number the page's catalog gave,
/// stands where it is IMDb's (Cinemeta's); the anime catalog's (a `kitsu:` page) is not, so
/// that page takes the backup's instead.
public func headScores(id: String, listed: String?, anime: AnimeScores?, omdbImdb: String?, rt: Int?) -> HeadScores {
    let other = id.startsWith("kitsu:") ? anime?.imdb : listed?.nilIfBlank
    return HeadScores(mal: anime?.mal, imdb: omdbImdb ?? other, rt: rt)
}

/// OMDb and MDBList: Rotten Tomatoes' critics come from OMDb; its audience score, Letterboxd and
/// Trakt from MDBList; Metacritic from MDBList, else OMDb, as on the Mac. Fetching them is the
/// caller's; this is what is made of the answers.
public enum Ratings {
    /// The ratings in an OMDb and an MDBList answer, either of which may be missing.
    public static func parse(omdb: JSON.Object?, mdb: JSON.Object?) -> TitleRatings {
        // The first of `sources` MDBList has a positive value for, in that order (mdblist.ts val()).
        func mdbScore(_ sources: String...) -> Double? {
            for src in sources {
                for e in mdb?["ratings"]?.array ?? [] {
                    guard let o = e.object, o["source"]?.text == src, let v = o["value"]?.looseDouble, v > 0 else { continue }
                    return v
                }
            }
            return nil
        }
        var rt: Int?
        for e in omdb?["Ratings"]?.array ?? [] {
            guard let o = e.object, o["Source"]?.text == "Rotten Tomatoes",
                  let v = o["Value"]?.text?.removeSuffix("%").toInt else { continue }
            rt = v
            break
        }
        let metascore = omdb?["Metascore"]?.text?.toInt
        return TitleRatings(
            rtCritics: rt,
            rtAudience: mdbScore("tomatoesaudience", "audience", "popcorn").map(Num.javaRound),
            letterboxd: mdbScore("letterboxd"),
            metacritic: mdbScore("metacritic").map(Num.javaRound) ?? metascore,
            trakt: mdbScore("trakt").map(Num.javaRound),
            simkl: mdbScore("simkl").map { $0 > 10 ? $0 / 10 : $0 },
            mdblist: ["score_average", "scoreaverage", "score"].lazy.compactMap { mdb?[$0]?.double.flatMap { $0 > 0 ? $0 : nil } }.first,
            imdb: omdb?["imdbRating"]?.text.flatMap { Num.double($0) != nil ? $0 : nil }
        )
    }

    /// The backup's answer for IMDb's score, for an anime page OMDb gave none for.
    public static func backupImdb(_ answer: JSON.Object) -> String? {
        guard let got = answer["rating"]?.looseDouble, got > 0 else { return nil }
        return Num.oneDecimal(got)
    }
}
