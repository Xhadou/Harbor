import Foundation
import Testing
@testable import HarborKit

/// The corpus the goldens refer to by position, read and parsed once.
enum CorpusFixture {
    static let raw: [AddonStream] = {
        let g = try! Golden.load("streams-parse")
        let addons = g["addons"]!.array!
        return g["streams"]!.array!.map { Golden.stream($0, addons: addons) }
    }()

    static let parsed: [ParsedStream] = raw.enumerated().map { i, s in
        var p = StreamParser.parse(s)
        p.ordinal = i
        return p
    }
}

struct StreamTitleGoldenTests {
    @Test func titlesMatchAsTheTypeScriptDecides() throws {
        let g = try Golden.load("streams-titles")
        let e = g["e"]!.array!.map { $0.string! }, p = g["p"]!.array!.map { $0.string! }
        var failures: [String] = []
        for pair in g["pairs"]!.array! {
            let ex = e[pair[0]!.int!], pa = p[pair[1]!.int!]
            let py = pair[2]!.int, ey = pair[3]!.int
            let m = StreamTrust.titleMatches(ex, pa, py, ey, clock: Golden.clock)
            let t = StreamTrust.titleTokensPresent(ex, pa)
            if m != (pair[4]!.int == 1) { failures.append("titleMatches(\(ex.debugDescription), \(pa.debugDescription), \(String(describing: py)), \(String(describing: ey))) expected \(pair[4]!.int == 1)") }
            if t != (pair[5]!.int == 1) { failures.append("titleTokensPresent(\(ex.debugDescription), \(pa.debugDescription)) expected \(pair[5]!.int == 1)") }
        }
        #expect(g["pairs"]!.array!.count > 800)
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct StreamModeGoldenTests {
    @Test func markersTransportAndEvidenceMatch() throws {
        let g = try Golden.load("streams-modes")
        let flags = g["flags"]!.string!.split(separator: ",").map { Int($0)! }
        var failures: [String] = []
        for (i, raw) in CorpusFixture.raw.enumerated() {
            let p = CorpusFixture.parsed[i]
            var got = 0
            if StreamCached.hasUncachedMarker(raw) { got |= 1 }
            if StreamCached.hasCachedMarker(raw) { got |= 2 }
            if StreamCached.hasDebridMarker(raw) { got |= 4 }
            if StreamCached.isP2p(p.stream, cached: p.cached) { got |= 8 }
            if StreamCached.isP2p(raw, cached: nil) { got |= 16 }
            if StreamModes.hasDirectMediaEvidence(p) { got |= 32 }
            if StreamModes.hasDirectMediaEvidence(raw) { got |= 64 }
            if StreamCached.isCached(p, [.rd]) { got |= 128 }
            if StreamCached.isCached(p, [.tb, .rd, .ad]) { got |= 256 }
            if StreamCached.isCached(p, []) { got |= 512 }
            if StreamModes.hasVideoFileExtension(raw.url) { got |= 1024 }
            if got != flags[i] { failures.append("#\(i) expected \(flags[i]) got \(got) (diff bits \(got ^ flags[i])) \(raw.title ?? raw.name ?? "")") }
        }
        #expect(flags.count == CorpusFixture.raw.count)
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }

    @Test func modesKeepWhatTheTypeScriptKept() throws {
        let g = try Golden.load("streams-modes")
        var failures: [String] = []
        for (n, row) in g["subsets"]!.array!.enumerated() {
            let idx = row[0]!.array!.map { $0.int! }
            let mode = row[1]!.string
            let parsed = StreamModes.filter(idx.map { CorpusFixture.parsed[$0] }, mode: mode).map { $0.ordinal }
            let raw = StreamModes.filter(idx.enumerated().map { pos, i -> AddonStream in
                var s = CorpusFixture.raw[i]
                s.availability = Double(i)
                _ = pos
                return s
            }, mode: mode).map { Int($0.availability!) }
            if parsed != row[2]!.array!.map({ $0.int! }) { failures.append("#\(n) parsed, mode \(String(describing: mode)): expected \(row[2]!.serialized) got \(parsed)") }
            if raw != row[3]!.array!.map({ $0.int! }) { failures.append("#\(n) raw, mode \(String(describing: mode)): expected \(row[3]!.serialized) got \(raw)") }
        }
        for row in g["ranges"]!.array! {
            let v = row[0]!.string
            if StreamModes.hasVideoFileExtension(v) != row[1]!.bool! { failures.append("hasVideoFileExtension(\(String(describing: v)))") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct CustomFilterGoldenTests {
    @Test func filtersSummarizeAndMatchAsTheTypeScriptDid() throws {
        let g = try Golden.load("streams-filters")
        var failures: [String] = []
        for (n, row) in g["filters"]!.array!.enumerated() {
            let j = row["f"]!
            var f = CustomStreamFilter(id: j["id"]!.string!, name: j["name"]!.string!)
            f.resolution = j["resolution"]?.array?.compactMap(\.string)
            f.source = j["source"]?.array?.compactMap(\.string)
            f.codec = j["codec"]?.array?.compactMap(\.string)
            f.audio = j["audio"]?.array?.compactMap(\.string)
            f.requireHdr = j["requireHdr"]?.bool
            f.cachedOnly = j["cachedOnly"]?.bool
            f.minSeeders = j["minSeeders"]?.double
            f.maxSizeGb = j["maxSizeGb"]?.double
            if CustomStreamFilters.summary(f) != row["sum"]!.string! { failures.append("#\(n) summary expected \(row["sum"]!.string!) got \(CustomStreamFilters.summary(f))") }
            if CustomStreamFilters.isEmpty(f) != row["empty"]!.bool! { failures.append("#\(n) isEmpty") }
            let idx = row["idx"]!.array!.map { $0.int! }
            let got = idx.filter { CustomStreamFilters.matches(CorpusFixture.parsed[$0], f) }
            let want = row["m"]!.array!.map { $0.int! }
            if got != want { failures.append("#\(n) matches expected \(want) got \(got) for \(j.serialized)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct SourceFactsGoldenTests {
    @Test func factsSizesChannelsAndSortsMatch() throws {
        let g = try Golden.load("streams-facts")
        var failures: [String] = []
        for row in g["facts"]!.array! {
            let i = row[0]!.int!
            let f = SourceDescription.facts(CorpusFixture.parsed[i])
            let want = row[2]!.array!.map { $0.string! }
            if f.quality != row[1]!.string! || f.facts != want { failures.append("#\(i) expected \(row[1]!.string!) \(want) got \(f.quality) \(f.facts)") }
        }
        for row in g["sizes"]!.array! {
            let v = row[0]!.double
            let got = SourceDescription.formatSize(v)
            if got != row[1]!.string { failures.append("formatSize(\(String(describing: v))) expected \(String(describing: row[1]!.string)) got \(String(describing: got))") }
        }
        for row in g["channels"]!.array! {
            let got = TrackLabels.channelLabel(layout: row[0]!.string, count: row[1]!.double)
            if got != row[2]!.string! { failures.append("channelLabel(\(String(describing: row[0]!.string)), \(String(describing: row[1]!.double))) expected \(row[2]!.string!.debugDescription) got \(got.debugDescription)") }
        }
        for (n, row) in g["sorts"]!.array!.enumerated() {
            let idx = row[0]!.array!.map { $0.int! }
            let order = SourceSort(rawValue: row[1]!.string!)!
            let got = SourceDescription.sort(idx.map { CorpusFixture.parsed[$0] }, by: order).map(\.ordinal)
            if got != row[2]!.array!.map({ $0.int! }) { failures.append("sort #\(n) \(order.rawValue)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

struct StreamIdentityGoldenTests {
    private func fnv(_ s: String) -> String {
        var h: UInt32 = 0x811c9dc5
        for b in s.utf8 {
            h ^= UInt32(b)
            h = h &* 0x01000193
        }
        return String(h, radix: 16).leftPad(8)
    }

    @Test func playbackKeysMatch() throws {
        let g = try Golden.load("streams-identity")
        let keys = g["keys"]!.string!.split(separator: ",").map(String.init)
        var failures: [String] = []
        for (i, raw) in CorpusFixture.raw.enumerated() {
            let got: String
            switch StreamIdentity.key(raw) {
            case .key(let k): got = fnv(k)
            case .unique: got = "-"
            }
            if got != keys[i] { failures.append("#\(i) expected \(keys[i]) got \(got)") }
        }
        for row in g["full"]!.array! {
            let i = row[0]!.int!
            let want = row[1]!.string
            var got: String?
            if case .key(let k) = StreamIdentity.key(CorpusFixture.raw[i]) { got = k }
            if got != want { failures.append("#\(i) full key expected \(String(describing: want)) got \(String(describing: got))") }
        }
        #expect(keys.count == CorpusFixture.raw.count)
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}

private extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
