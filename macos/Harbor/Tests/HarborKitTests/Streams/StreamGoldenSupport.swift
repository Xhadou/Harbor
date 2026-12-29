import Foundation
import Testing
@testable import HarborKit

/// Files written by scripts/native-stream-goldens.mjs from what the TypeScript produced.
enum Golden {
    static func load(_ name: String) throws -> JSON {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try JSON(parsing: Data(contentsOf: url))
    }

    /// The stream a golden entry describes: its addon is given by position in the file's table.
    static func stream(_ j: JSON, addons: [JSON]) -> AddonStream {
        var o = j.object!
        if let a = o["a"]?.int {
            o["a"] = nil
            o["addonId"] = addons[a][0]!
            o["addonName"] = addons[a][1]!
        }
        return AddonStream(json: .object(o))
    }

    /// The fixed moment the goldens were made at, and the zone: UTC.
    static let now = Date(timeIntervalSince1970: 1_797_940_800)
    static let clock = StreamClock(now: now, year: 2026, timeZone: TimeZone(identifier: "UTC")!)
}

/// The first difference between two JSON values, or nil. Numbers are compared as numbers.
func jsonDifference(_ expected: JSON, _ actual: JSON, _ path: String = "") -> String? {
    switch (expected, actual) {
    case (.number(let a), .number(let b)):
        return Double(a) == Double(b) ? nil : "\(path): expected \(a), got \(b)"
    case (.object(let a), .object(let b)):
        for k in Set(a.keys).union(b.keys).sorted() {
            switch (a[k], b[k]) {
            case (nil, nil): continue
            case (let x?, nil): return "\(path).\(k): expected \(x.serialized), missing"
            case (nil, let y?): return "\(path).\(k): unexpected \(y.serialized)"
            case (let x?, let y?): if let d = jsonDifference(x, y, path + "." + k) { return d }
            }
        }
        return nil
    case (.array(let a), .array(let b)):
        if a.count != b.count { return "\(path): expected \(a.count) items \(JSON.array(a).serialized), got \(b.count) \(JSON.array(b).serialized)" }
        for i in a.indices {
            if let d = jsonDifference(a[i], b[i], "\(path)[\(i)]") { return d }
        }
        return nil
    default:
        return expected == actual ? nil : "\(path): expected \(expected.serialized), got \(actual.serialized)"
    }
}

/// What the script writes for a parsed stream: only fields that differ from their default.
func goldenFields(_ p: ParsedStream) -> JSON {
    var o = JSON.Object()
    func set(_ k: String, _ v: JSON?) { if let v { o[k] = v } }
    func num(_ d: Double?) -> JSON? { d.map { JSON($0) } }
    o["parsedTitle"] = JSON(p.parsedTitle)
    set("episodeTitle", p.episodeTitle.map { JSON($0) })
    o["resolution"] = JSON(p.resolution.rawValue)
    set("hdrFormat", p.hdrFormat.map { JSON($0.rawValue) })
    o["codec"] = JSON(p.codec.rawValue)
    o["source"] = JSON(p.source.rawValue)
    var audio = JSON.Object()
    audio["codec"] = JSON(p.audio.codec.rawValue)
    audio["channels"] = JSON(p.audio.channels)
    if let b = p.audio.bitDepth { audio["bitDepth"] = JSON(b) }
    o["audio"] = .object(audio)
    if !p.audioLanguages.isEmpty { o["audioLanguages"] = .array(p.audioLanguages.map { JSON($0) }) }
    set("size", num(p.size))
    set("seeders", num(p.seeders))
    func flags(_ d: [DebridSlug: Bool]) -> JSON? {
        if d.isEmpty { return nil }
        var f = JSON.Object()
        for (k, v) in d.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { f[k.rawValue] = JSON(v) }
        return .object(f)
    }
    set("cached", flags(p.cached))
    set("cacheVerified", flags(p.cacheVerified))
    set("inLibrary", flags(p.inLibrary))
    set("container", p.container.map { JSON($0.rawValue) })
    set("releaseGroup", p.releaseGroup.map { JSON($0) })
    set("releaseGroupNormalized", p.releaseGroupNormalized.map { JSON($0) })
    if p.remux { o["remux"] = true }
    set("edition", p.edition.map { JSON($0) })
    set("year", p.year.map { JSON($0) })
    set("yearRange", p.yearRange.map { .array($0.map { JSON($0) }) })
    set("season", p.season.map { JSON($0) })
    set("episode", p.episode.map { JSON($0) })
    set("episodeEnd", p.episodeEnd.map { JSON($0) })
    if p.seasonPack { o["seasonPack"] = true }
    set("discIndex", num(p.discIndex))
    if p.repackIteration != 0 { o["repackIteration"] = JSON(p.repackIteration) }
    if p.proper { o["proper"] = true }
    if p.hardcoded { o["hardcoded"] = true }
    set("animeHash", p.animeHash.map { JSON($0) })
    if p.scamScore != 0 { o["scamScore"] = JSON(p.scamScore) }
    return .object(o)
}
