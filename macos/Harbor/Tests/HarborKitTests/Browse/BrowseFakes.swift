import Foundation
@testable import HarborKit

/// An address taken apart, so a canned answer can look at what was asked.
struct WebAsk: Sendable {
    let host: String
    let path: String
    let query: [String: String]

    init(_ url: String) {
        let c = URLComponents(string: url)!
        host = c.host ?? ""
        path = c.path.hasPrefix("/3/") ? String(c.path.dropFirst(3)) : c.path
        query = Dictionary((c.queryItems ?? []).map { ($0.name, ($0.value ?? "").replacingOccurrences(of: "+", with: " ")) }) { $1 }
    }

    var page: Int { query["page"].flatMap(Int.init) ?? 1 }
}

/// TMDB and the others from a closure; nil is a 404.
func web(_ answer: @escaping @Sendable (WebAsk) -> JSON?) -> StubHTTP {
    StubHTTP { r in answer(WebAsk(r.url)).map { HTTPResponse(200, $0.serialized) } ?? HTTPResponse(404, "{}") }
}

func film(_ id: Int, _ name: String? = nil, _ more: JSON.Object = [:]) -> JSON {
    .object(([
        "id": JSON(id), "title": .string(name ?? "Film \(id)"), "poster_path": .string("/p\(id).jpg"), "backdrop_path": .string("/b\(id).jpg"),
        "release_date": "2020-05-01", "vote_average": 7.5, "original_language": "en",
    ] as JSON.Object).merging(more))
}

func show(_ id: Int, _ name: String? = nil, _ more: JSON.Object = [:]) -> JSON {
    .object(([
        "id": JSON(id), "name": .string(name ?? "Show \(id)"), "poster_path": .string("/p\(id).jpg"), "backdrop_path": .string("/b\(id).jpg"),
        "first_air_date": "2020-05-01", "vote_average": 7.5, "original_language": "en",
    ] as JSON.Object).merging(more))
}

func results(_ list: [JSON], _ more: JSON.Object = [:]) -> JSON { .object((["results": .array(list)] as JSON.Object).merging(more)) }

let noWait: @Sendable (Int) async throws -> Void = { _ in }

/// 22 December 2026, 12:00 in UTC.
let testNoon = ISODate.instantMs("2026-12-22T12:00:00Z")!

func clock(_ iso: String = "2026-12-22T12:00:00Z", zone: String = "UTC") -> BrowseClock {
    let ms = ISODate.instantMs(iso)!
    return BrowseClock(now: { ms }, zone: TimeZone(identifier: zone)!)
}

let grownUp = Profile(syncId: "p1", name: "Ann", color: "#fff", isPrimary: true)
func child(_ age: Int?) -> Profile { Profile(syncId: "k1", name: "Kit", color: "#fff", isPrimary: false, kid: true, age: age) }

func browsing(_ http: HTTPClient, profile: Profile? = grownUp, settings: JSON.Object? = nil, key: String? = "k", clock c: BrowseClock = clock()) -> Browsing {
    Browsing(profile: profile, settings: settings, tmdbKey: key, http: http, clock: c, sleep: noWait)
}

func meta(_ id: String, _ name: String = "", type: String = "movie", year: String? = nil, genres: [String] = []) -> Meta {
    Meta(id: id, type: type, name: name.isEmpty ? id : name, poster: "p", releaseInfo: year, genres: genres)
}

/// One of the vault's packed sections, sealed as another device seals it.
func sealedElsewhere(_ payload: JSON.Object, _ profile: String, _ section: String) -> JSON {
    let packed = JSON.object(["z": .string(VaultCrypto.gzip(JSON.object(payload).serialized).base64EncodedString())]).serialized
    return VaultCrypto.sealVault(testVaultKey, context: "acct|\(profile)|\(section)", plain: packed)
}

/// The same opened as another device opens it.
func openedHere(_ service: FakeService, _ profile: String, _ section: String) throws -> JSON.Object {
    let s = service.value("\(profile):\(section)")!
    let text = VaultCrypto.openVault(testVaultKey, context: "acct|\(profile)|\(section)", kid: s["kid"]!.text!, iv: s["iv"]!.text!, ct: s["ct"]!.text!)!
    return try JSON(parsing: VaultCrypto.gunzip(Data(base64Encoded: try JSON(parsing: text)["z"]!.text!)!)!).object!
}
