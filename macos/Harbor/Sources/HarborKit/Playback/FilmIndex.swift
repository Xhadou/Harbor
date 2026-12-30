import Foundation

/// Parts of a film's file, wherever it lies.
public protocol FilmBytes: Sendable {
    /// These bytes, fewer at the end of the file.
    func read(_ from: Int, _ count: Int) async throws -> [UInt8]
}

/// Where a film's key pictures lie in its file, from the file's own index (Matroska's Cues, MP4's sample
/// tables), and what a decoder has to know. With it a picture is one short read.
public struct FilmIndex: Sendable, Equatable {
    public enum Codec: Sendable, Equatable { case h264, hevc, av1 }
    public enum Failure: Error { case unknown, unsupported(String), damaged }

    public struct Key: Sendable, Equatable {
        public let seconds: Double
        /// Where its data begins, or for Matroska the cluster it is in.
        let at: Int
        /// How long it is, where the index says so.
        let size: Int?
        /// Matroska: how far into the cluster its block lies, and its time there.
        let inside: Int?, ticks: Int
    }

    public internal(set) var codec = Codec.h264
    /// avcC, hvcC or av1C.
    public internal(set) var setup: [UInt8] = []
    public internal(set) var width = 0, height = 0
    /// The shape it is shown in, which only their ratio tells: some files give a size there, others "12 by 5".
    public internal(set) var shownWidth = 0, shownHeight = 0
    /// Code points of ISO 23091-2; 2 where the file says nothing.
    public internal(set) var primaries = 2, transfer = 2, matrix = 2
    public internal(set) var keys: [Key] = []
    /// Matroska: the picture's track, and bytes left out at the start of each of its blocks.
    var track = 0, prefix: [UInt8] = []

    /// The key picture nearest to a time.
    public func nearest(to seconds: Double) -> Int? {
        guard !keys.isEmpty else { return nil }
        var low = 0, high = keys.count
        while low < high { let mid = (low + high) / 2; if keys[mid].seconds < seconds { low = mid + 1 } else { high = mid } }
        if low == 0 { return 0 }
        if low == keys.count { return low - 1 }
        return seconds - keys[low - 1].seconds <= keys[low].seconds - seconds ? low - 1 : low
    }

    static let head = 128 << 10

    public static func read(_ file: some FilmBytes) async throws -> FilmIndex {
        let head = try await file.read(0, head)
        var index = if head.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { try await Matroska.read(file, head) }
            else if head.count > 12, ["ftyp", "moov", "free", "skip", "mdat", "wide"].contains(word(head, 4)) { try await MP4.read(file, head) }
            else { throw Failure.unknown }
        index.keys.sort { $0.seconds < $1.seconds }
        if index.shownWidth <= 0 || index.shownHeight <= 0 || !(0.2...6).contains(Double(index.shownWidth) / Double(index.shownHeight)) { (index.shownWidth, index.shownHeight) = (index.width, index.height) }
        guard !index.keys.isEmpty, !index.setup.isEmpty, (1...1 << 16).contains(index.width), (1...1 << 16).contains(index.height) else { throw Failure.unsupported("no index") }
        return index
    }

    /// One key picture as the decoder wants it. `guess`: how much to read at once where the index doesn't say.
    public func picture(_ i: Int, of file: some FilmBytes, guess: Int) async throws -> [UInt8] {
        let key = keys[i]
        if let size = key.size {
            guard size < Self.largest else { throw Failure.damaged }
            let data = try await file.read(key.at, size)
            guard data.count == size else { throw Failure.damaged }
            return data
        }
        return try await Matroska.picture(key, track: track, prefix: prefix, of: file, guess: guess)
    }

    /// No picture is as long as this.
    static let largest = 48 << 20
    /// Far past any place or time of a film, and far enough from the end of `Int` that a few of them can be added.
    static let most = 1 << 52

    /// What a file says is not to be trusted: a larger number is `most`.
    static func number(_ b: some Collection<UInt8>) -> Int { b.reduce(0) { min(most, $0 << 8 | Int($1)) } }
    static func word(_ b: [UInt8], _ at: Int) -> String { at + 4 <= b.count ? String(decoding: b[at..<at + 4], as: Unicode.ASCII.self) : "" }
}

// MARK: Matroska

private enum Matroska {
    /// What an element is and where its content lies in what was read; `size` nil where the file leaves it open.
    struct Element { let id: Int, from: Int, size: Int? }

    static func element(_ b: [UInt8], _ at: Int) -> Element? {
        guard at < b.count, b[at] != 0 else { return nil }
        let l = b[at].leadingZeroBitCount + 1
        guard l <= 4, at + l < b.count, b[at + l] != 0 else { return nil }
        let n = b[at + l].leadingZeroBitCount + 1
        guard at + l + n <= b.count else { return nil }
        let id = FilmIndex.number(b[at..<at + l])
        let raw = b[at + l..<at + l + n].dropFirst().reduce(Int(b[at + l]) & (0xFF >> n)) { $0 << 8 | Int($1) }
        return Element(id: id, from: at + l + n, size: raw == (1 << (7 * n)) - 1 ? nil : raw)
    }

    /// The elements within a stretch that are there as a whole.
    static func each(_ b: [UInt8], _ from: Int, _ to: Int, _ body: (Element, Int) throws -> Void) rethrows {
        var at = from
        while at < to, let e = element(b, at), let size = e.size, size <= to - e.from { try body(e, e.from + size); at = e.from + size }
    }

    static func number(_ b: [UInt8], _ e: Element, _ end: Int) -> Int { FilmIndex.number(b[e.from..<end]) }

    static func read(_ file: some FilmBytes, _ head: [UInt8]) async throws -> FilmIndex {
        guard let ebml = element(head, 0), let size = ebml.size, let segment = element(head, ebml.from + size), segment.id == 0x18538067 else { throw FilmIndex.Failure.damaged }
        let base = segment.from
        var places: [Int: Int] = [:], parts: [Int: [UInt8]] = [:]
        // What lies at the beginning, up to the first pictures.
        var at = base
        while let e = element(head, at), e.id != 0x1F43B675, let size = e.size {
            places[e.id] = places[e.id] ?? at - base
            if e.from + size <= head.count {
                parts[e.id] = parts[e.id] ?? Array(head[e.from..<e.from + size])
                if e.id == 0x114D9B74 { seekHead(head, e.from, e.from + size, &places) }
            }
            at = e.from + size
        }
        func part(_ id: Int) async throws -> [UInt8]? {
            if let p = parts[id] { return p }
            guard let place = places[id] else { return nil }
            var b = try await file.read(base + place, 256 << 10)
            guard let e = element(b, 0), e.id == id, let size = e.size, size < 64 << 20 else { throw FilmIndex.Failure.damaged }
            if e.from + size > b.count { b += try await file.read(base + place + b.count, e.from + size - b.count) }
            guard e.from + size <= b.count else { throw FilmIndex.Failure.damaged }
            parts[id] = Array(b[e.from..<e.from + size])
            return parts[id]
        }
        // A list of places may name another one.
        if places[0x1C53BB6B] == nil, let more = try await part(0x114D9B74) { seekHead(more, 0, more.count, &places) }
        guard let tracks = try await part(0x1654AE6B) else { throw FilmIndex.Failure.damaged }
        var index = FilmIndex()
        try each(tracks, 0, tracks.count) { e, end in if e.id == 0xAE, index.track == 0 { try track(tracks, e.from, end, &index) } }
        guard index.track > 0 else { throw FilmIndex.Failure.unsupported("no picture") }
        var scale = 1_000_000
        if let info = try await part(0x1549A966) { each(info, 0, info.count) { e, end in if e.id == 0x2AD7B1 { scale = max(1, number(info, e, end)) } } }
        guard let cues = try await part(0x1C53BB6B) else { throw FilmIndex.Failure.unsupported("no cues") }
        var seen = Set<Int>()
        each(cues, 0, cues.count) { point, end in
            guard point.id == 0xBB else { return }
            var ticks = 0
            each(cues, point.from, end) { e, end in
                if e.id == 0xB3 { ticks = number(cues, e, end) }
                guard e.id == 0xB7 else { return }
                var track = 0, cluster = -1, inside: Int?
                each(cues, e.from, end) { e, end in
                    switch e.id {
                    case 0xF7: track = number(cues, e, end)
                    case 0xF1: cluster = number(cues, e, end)
                    case 0xF0: inside = number(cues, e, end)
                    default: break
                    }
                }
                guard track == index.track, cluster >= 0, seen.insert(ticks).inserted else { return }
                index.keys.append(.init(seconds: Double(ticks) * Double(scale) / 1e9, at: base + cluster, size: nil, inside: inside, ticks: ticks))
            }
        }
        return index
    }

    private static func seekHead(_ b: [UInt8], _ from: Int, _ to: Int, _ places: inout [Int: Int]) {
        each(b, from, to) { seek, end in
            guard seek.id == 0x4DBB else { return }
            var id = 0, place = -1
            each(b, seek.from, end) { e, end in
                if e.id == 0x53AB { id = number(b, e, end) }
                if e.id == 0x53AC { place = number(b, e, end) }
            }
            // The list itself is named only where there is a second one.
            if place >= 0, places[id] == nil { places[id] = place }
        }
    }

    private static func track(_ b: [UInt8], _ from: Int, _ to: Int, _ index: inout FilmIndex) throws {
        var found = FilmIndex(), kind = 0, name = "", trouble: String?
        each(b, from, to) { e, end in
            switch e.id {
            case 0xD7: found.track = number(b, e, end)
            case 0x83: kind = number(b, e, end)
            case 0x86: name = String(decoding: b[e.from..<end].prefix { $0 != 0 }, as: UTF8.self)
            case 0x63A2: found.setup = Array(b[e.from..<end])
            case 0xE0:
                each(b, e.from, end) { e, end in
                    switch e.id {
                    case 0xB0: found.width = number(b, e, end)
                    case 0xBA: found.height = number(b, e, end)
                    case 0x54B0: found.shownWidth = number(b, e, end)
                    case 0x54BA: found.shownHeight = number(b, e, end)
                    case 0x55B0:
                        each(b, e.from, end) { e, end in
                            switch e.id {
                            case 0x55B1: found.matrix = number(b, e, end)
                            case 0x55BA: found.transfer = number(b, e, end)
                            case 0x55BB: found.primaries = number(b, e, end)
                            default: break
                            }
                        }
                    default: break
                    }
                }
            case 0x6D80:
                each(b, e.from, end) { e, end in
                    guard e.id == 0x6240 else { return }
                    each(b, e.from, end) { e, end in
                        if e.id == 0x5035 { trouble = "locked" }
                        guard e.id == 0x5034 else { return }
                        var way = 0, settings: [UInt8] = []
                        each(b, e.from, end) { e, end in
                            if e.id == 0x4254 { way = number(b, e, end) }
                            if e.id == 0x4255 { settings = Array(b[e.from..<end]) }
                        }
                        if way == 3 { found.prefix = settings } else { trouble = "packed" }
                    }
                }
            default: break
            }
        }
        guard kind == 1 else { return }
        if let trouble { throw FilmIndex.Failure.unsupported(trouble) }
        switch name {
        case "V_MPEG4/ISO/AVC": found.codec = .h264
        case "V_MPEGH/ISO/HEVC": found.codec = .hevc
        case "V_AV1": found.codec = .av1
        default: throw FilmIndex.Failure.unsupported(name)
        }
        index = found
    }

    /// A block of the track: where its data lies in what was read, and where it ends.
    private static func block(_ b: [UInt8], _ e: Element, _ end: Int, track: Int) -> (Range<Int>, time: Int, key: Bool)? {
        guard e.from < b.count, b[e.from] != 0 else { return nil }
        let n = b[e.from].leadingZeroBitCount + 1
        guard e.from + n + 3 <= min(end, b.count) else { return nil }
        let number = b[e.from + 1..<e.from + n].reduce(Int(b[e.from]) & (0xFF >> n)) { $0 << 8 | Int($1) }
        let flags = b[e.from + n + 2]
        guard number == track, flags & 0x06 == 0 else { return nil }
        return (e.from + n + 3..<end, Int(Int16(bitPattern: UInt16(b[e.from + n]) << 8 | UInt16(b[e.from + n + 1]))), flags & 0x80 != 0)
    }

    private static func whole(_ range: Range<Int>, _ b: [UInt8], from: Int, prefix: [UInt8], _ file: some FilmBytes) async throws -> [UInt8] {
        guard range.count < FilmIndex.largest else { throw FilmIndex.Failure.damaged }
        var data = prefix + b[min(range.lowerBound, b.count)..<min(range.upperBound, b.count)]
        if range.upperBound > b.count { data += try await file.read(from + b.count, range.upperBound - b.count) }
        guard data.count == prefix.count + range.count else { throw FilmIndex.Failure.damaged }
        return data
    }

    /// The block's content: a simple one, or the one in a group.
    private static func inner(_ b: [UInt8], _ e: Element) -> (Element, Int)? {
        guard let size = e.size else { return nil }
        if e.id == 0xA3 { return (e, e.from + size) }
        guard e.id == 0xA0 else { return nil }
        var at = e.from
        while at < e.from + size, let part = element(b, at), let n = part.size { if part.id == 0xA1 { return (part, part.from + n) }; at = part.from + n }
        return nil
    }

    static func picture(_ key: FilmIndex.Key, track: Int, prefix: [UInt8], of file: some FilmBytes, guess: Int) async throws -> [UInt8] {
        if let inside = key.inside {
            // It counts from behind the cluster's own head, which is 5 to 12 bytes long.
            let from = key.at + inside, b = try await file.read(from, guess)
            for at in 5...12 {
                guard let e = element(b, at), let (part, end) = inner(b, e), let (range, _, simple) = block(b, part, end, track: track), e.id == 0xA0 || simple else { continue }
                return try await whole(range, b, from: from, prefix: prefix, file)
            }
        }
        // Else through the cluster, up to the track's first block of that time.
        var b = try await file.read(key.at, guess), reach = guess
        while true {
            guard let cluster = element(b, 0), cluster.id == 0x1F43B675 else { throw FilmIndex.Failure.damaged }
            var at = cluster.from, time = 0
            while let e = element(b, at), let size = e.size {
                if e.id == 0xE7, e.from + size <= b.count { time = number(b, e, e.from + size) }
                if let (part, end) = inner(b, e), let (range, offset, _) = block(b, part, end, track: track), abs(time + offset - key.ticks) <= 1 {
                    return try await whole(range, b, from: key.at, prefix: prefix, file)
                }
                at = e.from + size
            }
            guard b.count == reach, reach < 16 << 20 else { throw FilmIndex.Failure.damaged }
            b += try await file.read(key.at + reach, reach)
            reach *= 2
        }
    }
}

// MARK: MP4

private enum MP4 {
    struct Box { let name: String, from: Int, to: Int }

    static func box(_ b: [UInt8], _ at: Int, end: Int) -> Box? {
        guard at + 8 <= b.count else { return nil }
        var size = FilmIndex.number(b[at..<at + 4]), from = at + 8
        if size == 1 { guard at + 16 <= b.count, b[at + 8] < 0x40 else { return nil }; size = FilmIndex.number(b[at + 8..<at + 16]); from = at + 16 }
        if size == 0 { size = end - at }
        return size >= from - at ? Box(name: FilmIndex.word(b, at + 4), from: from, to: at + size) : nil
    }

    static func boxes(_ b: [UInt8], _ from: Int, _ to: Int) -> [Box] {
        var at = from, out: [Box] = []
        while at < to, let x = box(b, at, end: to), x.to <= to { out.append(x); at = x.to }
        return out
    }

    static func read(_ file: some FilmBytes, _ head: [UInt8]) async throws -> FilmIndex {
        var at = 0, b = head, base = 0
        for _ in 0..<64 {
            if at - base + 16 > b.count { b = try await file.read(at, 64 << 10); base = at }
            guard let x = box(b, at - base, end: Int.max / 2) else { throw FilmIndex.Failure.damaged }
            if x.name == "moov" {
                let size = x.to - x.from, start = x.from
                guard size < 64 << 20 else { throw FilmIndex.Failure.damaged }
                var moov = Array(b[start..<min(b.count, x.to)])
                if moov.count < size { moov += try await file.read(base + b.count, size - moov.count) }
                guard moov.count == size else { throw FilmIndex.Failure.damaged }
                return try parse(moov)
            }
            at = base + x.to
        }
        throw FilmIndex.Failure.damaged
    }

    /// A table of numbers after its version and flags: how many rows there are is checked against what is there.
    private static func rows(_ b: [UInt8], _ x: Box, skip: Int = 0, width: Int) -> (Int, Int) {
        let head = x.from + 4 + skip
        guard head + 4 <= x.to else { return (0, 0) }
        return (min(FilmIndex.number(b[head..<head + 4]), (x.to - head - 4) / width), head + 4)
    }

    private static func n32(_ b: [UInt8], _ at: Int) -> Int { Int(b[at]) << 24 | Int(b[at + 1]) << 16 | Int(b[at + 2]) << 8 | Int(b[at + 3]) }

    static func parse(_ b: [UInt8]) throws -> FilmIndex {
        for trak in boxes(b, 0, b.count) where trak.name == "trak" {
            let own = boxes(b, trak.from, trak.to)
            guard let mdia = own.first(where: { $0.name == "mdia" }) else { continue }
            let media = boxes(b, mdia.from, mdia.to)
            guard let hdlr = media.first(where: { $0.name == "hdlr" }), FilmIndex.word(b, hdlr.from + 8) == "vide",
                  let mdhd = media.first(where: { $0.name == "mdhd" }), let minf = media.first(where: { $0.name == "minf" }),
                  let stbl = boxes(b, minf.from, minf.to).first(where: { $0.name == "stbl" }), mdhd.from + 24 <= mdhd.to else { continue }
            let tables = Dictionary(boxes(b, stbl.from, stbl.to).map { ($0.name, $0) }) { a, _ in a }
            guard let stsd = tables["stsd"], let entry = box(b, stsd.from + 8, end: stsd.to), entry.to <= stsd.to, entry.from + 78 <= entry.to else { continue }
            var index = FilmIndex()
            let within = boxes(b, entry.from + 78, entry.to)
            // A cover picture is a track as well.
            guard let (codec, name) = ["avc1": (FilmIndex.Codec.h264, "avcC"), "avc3": (.h264, "avcC"), "hvc1": (.hevc, "hvcC"), "hev1": (.hevc, "hvcC"), "dvh1": (.hevc, "hvcC"),
                                       "dvhe": (.hevc, "hvcC"), "av01": (.av1, "av1C")][entry.name] else { continue }
            guard let setup = within.first(where: { $0.name == name }) else { throw FilmIndex.Failure.unsupported(entry.name) }
            index.codec = codec
            index.setup = Array(b[setup.from..<setup.to])
            index.width = FilmIndex.number(b[entry.from + 24..<entry.from + 26])
            index.height = FilmIndex.number(b[entry.from + 26..<entry.from + 28])
            if let p = within.first(where: { $0.name == "pasp" }), p.from + 8 <= p.to {
                let h = n32(b, p.from), v = n32(b, p.from + 4)
                if h > 0, v > 0, h != v, h < 1 << 20, v < 1 << 20 { (index.shownWidth, index.shownHeight) = (index.width * h / v, index.height) }
            }
            if let c = within.first(where: { $0.name == "colr" }), c.from + 10 <= c.to, ["nclx", "nclc"].contains(FilmIndex.word(b, c.from)) {
                index.primaries = FilmIndex.number(b[c.from + 4..<c.from + 6])
                index.transfer = FilmIndex.number(b[c.from + 6..<c.from + 8])
                index.matrix = FilmIndex.number(b[c.from + 8..<c.from + 10])
            }
            let scale = Double(max(1, n32(b, mdhd.from + (b[mdhd.from] == 1 ? 20 : 12))))
            index.keys = try keys(b, tables, scale: scale, late: late(b, own))
            return index
        }
        throw FilmIndex.Failure.unsupported("no picture")
    }

    /// How far into its track the film begins.
    private static func late(_ b: [UInt8], _ trak: [Box]) -> Int {
        guard let edts = trak.first(where: { $0.name == "edts" }), let elst = boxes(b, edts.from, edts.to).first(where: { $0.name == "elst" }), elst.from < elst.to else { return 0 }
        let wide = b[elst.from] == 1, (count, at) = rows(b, elst, width: wide ? 20 : 12)
        for i in 0..<count {
            let from = wide ? FilmIndex.number(b[at + i * 20 + 8..<at + i * 20 + 16].drop { $0 == 0xFF }) : n32(b, at + i * 12 + 4)
            // All ones: nothing is shown for a while.
            if wide ? b[at + i * 20 + 8] == 0xFF : from == 0xFFFF_FFFF { continue }
            return from
        }
        return 0
    }

    private static func keys(_ b: [UInt8], _ tables: [String: Box], scale: Double, late: Int) throws -> [FilmIndex.Key] {
        guard let stsz = tables["stsz"], let stsc = tables["stsc"], let stts = tables["stts"], let chunks = tables["stco"] ?? tables["co64"], stsz.from + 12 <= stsz.to else {
            throw FilmIndex.Failure.unsupported("no tables")
        }
        let same = n32(b, stsz.from + 4)
        guard same < FilmIndex.largest else { throw FilmIndex.Failure.damaged }
        let (listed, sizes) = same == 0 ? rows(b, stsz, skip: 4, width: 4) : (n32(b, stsz.from + 8), 0)
        // In pieces: this holds nothing of it.
        guard listed > 0 else { throw FilmIndex.Failure.unsupported("in pieces") }
        func size(_ s: Int) -> Int { same > 0 ? same : n32(b, sizes + s * 4) }
        var wanted: [Int]
        if let stss = tables["stss"] {
            let (n, at) = rows(b, stss, width: 4)
            wanted = (0..<n).map { n32(b, at + $0 * 4) - 1 }.filter { $0 >= 0 && $0 < listed }
        } else { wanted = Array(stride(from: 0, to: listed, by: max(1, listed / 2000))) }
        wanted.sort()

        // Time, from runs of samples as long as each other; then how much later each is shown.
        var times: [Int] = []; times.reserveCapacity(wanted.count)
        do {
            let (n, at) = rows(b, stts, width: 8)
            var first = 0, time = 0, w = 0
            for i in 0..<n {
                let count = n32(b, at + i * 8), each = n32(b, at + i * 8 + 4)
                let (span, over) = count.multipliedReportingOverflow(by: each)
                guard !over, span <= FilmIndex.most - time else { throw FilmIndex.Failure.damaged }
                while w < wanted.count, wanted[w] < first + count { times.append(time + (wanted[w] - first) * each); w += 1 }
                first += count; time += span
            }
        }
        guard times.count == wanted.count else { throw FilmIndex.Failure.damaged }
        if let ctts = tables["ctts"] {
            let (n, at) = rows(b, ctts, width: 8)
            var first = 0, w = 0
            for i in 0..<n {
                let count = n32(b, at + i * 8), more = Int(Int32(truncatingIfNeeded: n32(b, at + i * 8 + 4)))
                while w < wanted.count, wanted[w] < first + count { times[w] += more; w += 1 }
                first += count
            }
        }

        // Place: the chunk a sample is in, and what lies before it there.
        let (runs, runAt) = rows(b, stsc, width: 12), long = chunks.name == "co64", (chunkCount, chunkAt) = rows(b, chunks, width: long ? 8 : 4)
        var out: [FilmIndex.Key] = [], w = 0, sample = 0
        for r in 0..<runs {
            let first = n32(b, runAt + r * 12) - 1, per = n32(b, runAt + r * 12 + 4)
            let last = r + 1 < runs ? min(n32(b, runAt + (r + 1) * 12) - 1, chunkCount) : chunkCount
            guard first >= 0, per > 0, first <= last else { throw FilmIndex.Failure.damaged }
            for c in first..<last {
                var place = long ? FilmIndex.number(b[chunkAt + c * 8..<chunkAt + c * 8 + 8]) : n32(b, chunkAt + c * 4), before = sample
                while w < wanted.count, wanted[w] < sample + per {
                    if same > 0 { place += (wanted[w] - before) * same } else { for s in before..<wanted[w] { place += size(s) } }
                    before = wanted[w]
                    out.append(.init(seconds: max(0, Double(times[w] - late) / scale), at: place, size: size(wanted[w]), inside: nil, ticks: 0))
                    w += 1
                }
                sample += per
                if w == wanted.count { return out }
            }
        }
        return out
    }
}
