import Foundation
import Testing
@testable import HarborKit

private func episode(_ j: JSON?) -> StreamEpisode? {
    guard let j, j.object != nil else { return nil }
    return StreamEpisode(
        season: j["season"]!.int!, episode: j["episode"]!.int!, imdbId: j["imdbId"]?.string, imdbSeason: j["imdbSeason"]?.int,
        imdbEpisode: j["imdbEpisode"]?.int, kitsuStreamId: j["kitsuStreamId"]?.string, videoId: j["videoId"]?.string)
}

struct StreamIdsGoldenTests {
    @Test func idsAreBuiltAsTheTypeScriptBuiltThem() throws {
        let g = try Golden.load("streams-ids")
        var failures: [String] = []
        for (n, c) in g["cases"]!.array!.enumerated() {
            let got = StreamIds.build(metaId: c[0]!.string!, episode: episode(c[1]), imdbId: c[2]?.string, defaultVideoId: c[3]?.string)
            let want = c[4]!.array!.map { $0.string! }
            if got != want { failures.append("build #\(n) \(c[0]!.string!) \(c[1]!.serialized) imdb=\(c[2]!.serialized): expected \(want) got \(got)") }
        }
        for (n, c) in g["preferred"]!.array!.enumerated() {
            let got = StreamIds.preferredAnimeImdbStreamId(
                metaId: c[0]!.string!, episode: episode(c[1]), imdbId: c[2]?.string, imdbIdVerified: c[3]!.int == 1,
                streamIds: c[4]!.array!.map { $0.string! })
            if got != c[5]!.string { failures.append("preferred #\(n) expected \(String(describing: c[5]!.string)) got \(String(describing: got))") }
        }
        for (n, c) in g["unverified"]!.array!.enumerated() {
            let got = StreamIds.unverifiedAnimeSeasonId(metaId: c[0]!.string!, episode: episode(c[1]))
            if got != c[2]!.string { failures.append("unverified #\(n) expected \(String(describing: c[2]!.string)) got \(String(describing: got))") }
        }
        for (n, c) in g["catalog"]!.array!.enumerated() {
            let got = StreamIds.catalogEpisodeStreamId(metaId: c[0]!.string!, episode: episode(c[1]), streamIds: c[2]!.array!.map { $0.string! })
            if got != c[3]!.string! { failures.append("catalog #\(n) expected \(c[3]!.string!) got \(got)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct EpisodeFileGoldenTests {
    private static let videoName = JSRegex(#"\.(mkv|mp4|avi|mov|m4v|webm|ts)$"#, "i")
    private static func hint(_ j: JSON?) -> EpisodeHint? {
        guard let j, j.object != nil else { return nil }
        return EpisodeHint(season: j["season"]?.int, episode: j["episode"]?.int)
    }

    @Test func spansFilesAndPicksMatch() throws {
        let g = try Golden.load("streams-episodes")
        var failures: [String] = []
        for row in g["spans"]!.array! {
            let name = row[0]!.string!
            let got = EpisodeFile.span(of: name)
            if let want = row[1]!.array {
                if got?.season != want[0].int || got?.episode != want[1].int || got?.episodeEnd != want[2].int || got?.label != want[3].string {
                    failures.append("span(\(name.debugDescription)) expected \(row[1]!.serialized) got \(String(describing: got))")
                }
            } else if got != nil {
                failures.append("span(\(name.debugDescription)) expected none got \(String(describing: got))")
            }
        }
        let texts = g["texts"]!.array!.map { $0.string! }
        for (i, row) in g["textSpans"]!.array!.enumerated() {
            let got = EpisodeSpan.parse(texts[i])
            if let want = row.array {
                if got?.season != want[0].int || got?.episode != want[1].int || got?.episodeEnd != want[2].int { failures.append("parseEpisodeSpan(\(texts[i].debugDescription)) expected \(row.serialized)") }
            } else if got != nil {
                failures.append("parseEpisodeSpan(\(texts[i].debugDescription)) expected none")
            }
        }
        for (n, row) in g["matches"]!.array!.enumerated() {
            let names = row[0]!.array!.map { $0.string! }
            let got = EpisodeFile.matchIndex(names, hint: Self.hint(row[1]))
            if got != row[2]!.int! { failures.append("matchIndex #\(n) expected \(row[2]!.int!) got \(got)") }
        }
        for (n, row) in g["picks"]!.array!.enumerated() {
            let files = row[0]!.array!.map { ($0[0]!.string!, $0[1]!.double!) }
            let fields = EpisodeFileFields<(String, Double)>(name: { $0.0 }, size: { $0.1 }, isVideo: { Self.videoName.test($0) })
            let r = EpisodeFile.pick(files, fileIdx: row[1]?.int, hint: Self.hint(row[2]), fields: fields)
            let got: String
            switch r {
            case .file(let f): got = "\(files.firstIndex(where: { $0.0 == f.0 && $0.1 == f.1 })!)"
            case .failure(let code): got = code.rawValue
            }
            let want = row[3]!.string ?? "\(row[3]!.int!)"
            // Two files of one name and size are told apart by position in the list.
            if got != want, !(row[3]!.int != nil && Int(got) != nil && files[Int(got)!] == files[row[3]!.int!]) {
                failures.append("pick #\(n) expected \(want) got \(got)")
            }
        }
        for (n, row) in g["corrected"]!.array!.enumerated() {
            let got = EpisodeFile.correctedIndex(row[0]!.array!.map { $0.string! }, chosen: row[1]!.int!, hint: Self.hint(row[2]))
            if got != row[3]!.int! { failures.append("corrected #\(n) expected \(row[3]!.int!) got \(got)") }
        }
        for (n, row) in g["variants"]!.array!.enumerated() {
            let got = EpisodeFile.variantMatch(row[0]!.string!, season: row[1]?.int, episode: row[2]!.int!)
            if got != (row[3]!.int == 1) { failures.append("variant #\(n) \(row[0]!.string!.debugDescription) expected \(row[3]!.int == 1)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct AddonRankingGoldenTests {
    private static func descriptor(_ j: JSON) -> AddonDescriptor {
        let m = j["manifest"]!
        let names = m["resources"]!.array!.compactMap { $0.string ?? $0["name"]?.string }
        return AddonDescriptor(manifestId: m["id"]?.string, manifestName: m["name"]?.string, resourceNames: names, transportUrl: j["transportUrl"]!.string!)
    }

    @Test func familiesKeysAndRanksMatch() throws {
        let g = try Golden.load("streams-addons")
        let addons = g["addons"]!.array!.map(Self.descriptor)
        var failures: [String] = []
        for (i, info) in g["info"]!.array!.enumerated() {
            let a = addons[i]
            if AddonRanking.family(a).rawValue != info["fam"]!.string! { failures.append("family #\(i) expected \(info["fam"]!.string!) got \(AddonRanking.family(a))") }
            if AddonRanking.isRanked(a) != info["ranked"]!.bool! { failures.append("ranked #\(i)") }
            if AddonRanking.isStatusOnly(a) != info["status"]!.bool! { failures.append("status #\(i)") }
            if AddonRanking.isStremioLocal(a) != info["local"]!.bool! { failures.append("local #\(i)") }
            if AddonRanking.isRetiredTorbox(a) != info["retired"]!.bool! { failures.append("retired #\(i)") }
            if AddonRanking.key(a) != info["key"]!.string! { failures.append("key #\(i) expected \(info["key"]!.string!.debugDescription) got \(AddonRanking.key(a).debugDescription)") }
            if AddonRanking.declaresStream(a) != info["declares"]!.bool! { failures.append("declares #\(i)") }
        }
        for (n, row) in g["ranks"]!.array!.enumerated() {
            let idx = row[0]!.array!.map { $0.int! }
            let ranker = AddonRanking.resolveRanks(idx.map { addons[$0] }, prefs: row[1]!.array!.map { $0.string! })
            if let want = row[2]!.array {
                let got = idx.enumerated().map { k, ai in ranker?.rank(index: k, addon: addons[ai]) }
                if got != want.map({ $0.int }) { failures.append("ranks #\(n) expected \(row[2]!.serialized) got \(got)") }
            } else if ranker != nil {
                failures.append("ranks #\(n) expected none")
            }
        }
        for row in g["hosts"]!.array! {
            let got = AddonRanking.hostOf(row[0]!.string!)
            if got != row[1]!.string! { failures.append("hostOf(\(row[0]!.string!.debugDescription)) expected \(row[1]!.string!.debugDescription) got \(got.debugDescription)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(14).joined(separator: "\n"))")
    }
}
