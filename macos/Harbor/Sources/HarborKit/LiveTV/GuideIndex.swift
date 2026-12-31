import Foundation

public struct Programme: Sendable, Hashable, Identifiable {
    public var title: String
    public var description: String?
    public var category: String?
    public var icon: String?
    public var startMs: Int
    public var endMs: Int
    public var id: Int { startMs }

    public init(title: String, description: String? = nil, category: String? = nil, icon: String? = nil, startMs: Int, endMs: Int) {
        self.title = title; self.description = description; self.category = category; self.icon = icon; self.startMs = startMs; self.endMs = endMs
    }

    public func progress(_ now: Int) -> Double { min(1, max(0, Double(now - startMs) / Double(max(1, endMs - startMs)))) }
}

/// What a guide says about a channel of its own.
public struct GuideChannel: Sendable, Hashable {
    public var name: String?
    public var icon: String?
}

/// A programme's place in the guide, with its times as this channel shows them.
public struct GuideSlot: Sendable, Hashable, Identifiable {
    var record: UInt32
    public var startMs: Int
    public var endMs: Int
    public var id: UInt32 { record }
}

/// A whole guide. Guides run to millions of programmes, so they stay as packed records over one run of
/// text and only become `Programme`s when shown; one read from disk is mapped, not loaded.
public final class GuideIndex: Sendable {
    /// Times in seconds; the title, description, category and icon follow each other from `text`.
    struct Record {
        var start: UInt32
        var end: UInt32
        var text: UInt32
        var title: UInt16
        var description: UInt16
        var category: UInt16
        var icon: UInt16
    }

    /// Which download this was, where the server names its copies. The address only as a hash:
    /// these files are not sealed, and an address can hold a sign-in.
    struct Source: Sendable, Hashable {
        var url: String
        var etag: String?
        var modified: String?
        /// When the programmes were read, which `fetchedAt` leaves behind each time the server says nothing changed.
        var readAt: Int
    }

    let records: Data
    let text: Data
    let source: Source?
    let spans: [String: Range<UInt32>]
    public let channels: [String: GuideChannel]
    /// Their ids in the guide's order.
    private let order: [String]
    public let fetchedAt: Int
    /// The guide's channels by their bare names, for playlists whose ids don't match.
    private let byName: [String: String]

    init(records: Data, text: Data, spans: [String: Range<UInt32>], channels: [(String, GuideChannel)], fetchedAt: Int, source: Source? = nil) {
        self.records = records; self.text = text; self.spans = spans; self.fetchedAt = fetchedAt; self.source = source
        self.channels = Dictionary(channels) { $1 }
        order = channels.map(\.0)
        var names: [String: String] = [:]
        for (id, c) in channels {
            guard let n = c.name.map(GuideMatch.nameKey), !n.isEmpty else { continue }
            // One that has programmes wins over one that hasn't.
            if let had = names[n], spans[had] != nil || spans[id] == nil { continue }
            names[n] = id
        }
        for (id, _) in spans.sorted(by: { $0.value.lowerBound < $1.value.lowerBound }) {
            let n = GuideMatch.nameKey(id)
            if !n.isEmpty, names[n] == nil { names[n] = id }
        }
        byName = names
    }

    public var isEmpty: Bool { spans.isEmpty }
    var readAt: Int { source?.readAt ?? fetchedAt }

    /// The same programmes, confirmed by the server at `time`.
    func confirmed(at time: Int) -> GuideIndex {
        GuideIndex(records: records, text: text, spans: spans, channels: order.map { ($0, channels[$0]!) }, fetchedAt: time, source: source)
    }
    public var programmeCount: Int { records.count / MemoryLayout<Record>.stride }
    public func has(_ id: String) -> Bool { spans[id] != nil }
    func id(named key: String) -> String? { byName[key] }

    /// The channels the guide has programmes for, by name, to choose from by hand.
    public var listed: [(id: String, name: String)] {
        spans.keys.map { ($0, channels[$0]?.name ?? $0) }.sorted { $0.1 != $1.1 ? JS.localeBefore($0.1, $1.1) : $0.0 < $1.0 }
    }

    private func record(_ i: UInt32) -> Record {
        records.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: Int(i) * MemoryLayout<Record>.stride, as: Record.self) }
    }

    func slots(_ id: String) -> [GuideSlot] {
        (spans[id] ?? 0..<0).map { i in
            let r = record(i)
            return GuideSlot(record: i, startMs: Int(r.start) * 1000, endMs: Int(r.end) * 1000)
        }
    }

    public func programme(_ s: GuideSlot) -> Programme {
        let r = record(s.record)
        var at = Int(r.text)
        func next(_ n: UInt16) -> String? {
            defer { at += Int(n) }
            return n == 0 ? nil : text.withUnsafeBytes { String(decoding: $0[at..<(at + Int(n))], as: UTF8.self) }
        }
        let title = next(r.title) ?? "", description = next(r.description), category = next(r.category), icon = next(r.icon)
        return Programme(title: title, description: description, category: category, icon: icon, startMs: s.startMs, endMs: s.endMs)
    }

    public func title(_ s: GuideSlot) -> String {
        let r = record(s.record)
        return text.withUnsafeBytes { String(decoding: $0[Int(r.text)..<(Int(r.text) + Int(r.title))], as: UTF8.self) }
    }

    // MARK: On disk

    private static let magic = Array("HRBGUIDE1".utf8)

    /// Header, then the records and the text as they are in memory.
    func write(to url: URL, signature: String) throws {
        var head = JSON.Object()
        head["signature"] = .string(signature)
        head["fetchedAt"] = JSON(fetchedAt)
        head["records"] = JSON(records.count)
        if let source {
            head["from"] = .string(source.url)
            head["etag"] = JSON(source.etag)
            head["modified"] = JSON(source.modified)
            head["readAt"] = JSON(source.readAt)
        }
        head["spans"] = .object(JSON.Object(spans.sorted { $0.value.lowerBound < $1.value.lowerBound }.map { ($0.key, [JSON(Int($0.value.lowerBound)), JSON(Int($0.value.upperBound))]) }))
        head["channels"] = .object(JSON.Object(order.map { ($0, [JSON(channels[$0]?.name), JSON(channels[$0]?.icon)]) }))
        let h = JSON.object(head).data
        var length = UInt64(h.count).littleEndian
        let temporary = url.appendingPathExtension("new")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let f = try FileHandle(forWritingTo: temporary)
        for part in [Data(Self.magic), Data(bytes: &length, count: 8), h, records, text] { try f.write(contentsOf: part) }
        try f.close()
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    }

    static func read(_ url: URL, signature: String) -> GuideIndex? {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > magic.count + 8, d.prefix(magic.count).elementsEqual(magic) else { return nil }
        let length = Int(clamping: d.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: magic.count, as: UInt64.self)) })
        let start = magic.count + 8
        guard length <= d.count - start, let head = (try? JSON(parsing: d.subdata(in: start..<(start + length))))?.object, head["signature"]?.string == signature,
              let fetchedAt = head["fetchedAt"]?.int, let size = head["records"]?.int, size >= 0, size <= d.count - start - length, size % MemoryLayout<Record>.stride == 0 else { return nil }
        let count = UInt32(size / MemoryLayout<Record>.stride)
        var spans: [String: Range<UInt32>] = [:]
        for (k, v) in head["spans"]?.object ?? JSON.Object() {
            guard let a = v[0]?.int, let b = v[1]?.int, a >= 0, a <= b, b <= Int(count) else { return nil }
            spans[k] = UInt32(a)..<UInt32(b)
        }
        let channels = (head["channels"]?.object ?? JSON.Object()).map { ($0.key, GuideChannel(name: $0.value[0]?.string, icon: $0.value[1]?.string)) }
        let records = d[(start + length)..<(start + length + size)], text = d[(start + length + size)...]
        let source = head["from"]?.string.flatMap { from in
            head["readAt"]?.int.map { Source(url: from, etag: head["etag"]?.string, modified: head["modified"]?.string, readAt: $0) }
        }
        let index = GuideIndex(records: records, text: text, spans: spans, channels: channels, fetchedAt: fetchedAt, source: source)
        // A file cut short must not send a reader past its end.
        for i in 0..<count {
            let r = index.record(i)
            if Int(r.text) + Int(r.title) + Int(r.description) + Int(r.category) + Int(r.icon) > text.count { return nil }
        }
        return index
    }
}

/// Collects a guide while it is read.
struct GuideBuilder {
    struct Limits: Sendable {
        var programmes = 3_000_000
        /// Past this only titles are kept.
        var text = 160 << 20
        /// Only programmes touching this time (ms) are kept.
        var window: ClosedRange<Int>?
    }

    private var records: [GuideIndex.Record] = []
    private var owner: [UInt32] = []
    private var text: [UInt8] = []
    private var ids: [String: UInt32] = [:]
    private var places: [String: Int] = [:]
    private(set) var channels: [(String, GuideChannel)] = []
    let limits: Limits

    init(limits: Limits = Limits()) { self.limits = limits }

    var count: Int { records.count }
    var isFull: Bool { records.count >= limits.programmes }

    mutating func channel(_ id: String, name: String?, icon: String?) {
        let c = GuideChannel(name: name, icon: icon)
        if let i = places[id] {
            if name != nil || icon != nil { channels[i].1 = c }
        } else if channels.count < 200_000 {
            places[id] = channels.count
            channels.append((id, c))
        }
    }

    func wants(startMs: Int, endMs: Int) -> Bool {
        guard endMs > startMs, startMs >= 0, endMs / 1000 <= Int(UInt32.max), !isFull else { return false }
        return limits.window.map { endMs > $0.lowerBound && startMs < $0.upperBound } ?? true
    }

    mutating func add(_ channel: String, _ p: Programme) {
        guard wants(startMs: p.startMs, endMs: p.endMs) else { return }
        let full = text.count >= limits.text
        let at = UInt32(text.count)
        let title = put(p.title), description = full ? 0 : put(p.description), category = full ? 0 : put(p.category), icon = full ? 0 : put(p.icon)
        records.append(.init(start: UInt32(p.startMs / 1000), end: UInt32(p.endMs / 1000), text: at, title: title, description: description, category: category, icon: icon))
        let id = ids[channel] ?? UInt32(ids.count)
        ids[channel] = id
        owner.append(id)
    }

    /// At most 4,000 bytes, cut between characters.
    private mutating func put(_ s: String?) -> UInt16 {
        guard var s else { return 0 }
        return s.withUTF8 { b in
            var n = min(b.count, 4000)
            while n < b.count, n > 0, b[n] & 0xC0 == 0x80 { n -= 1 }
            text.append(contentsOf: b[0..<n])
            return UInt16(n)
        }
    }

    func index(now: Int, source: GuideIndex.Source? = nil) -> GuideIndex {
        var order = Array(UInt32(0)..<UInt32(records.count))
        order.sort { a, b in
            let i = Int(a), j = Int(b)
            if owner[i] != owner[j] { return owner[i] < owner[j] }
            return records[i].start != records[j].start ? records[i].start < records[j].start : a < b
        }
        let sorted = order.map { records[Int($0)] }
        var bounds = [UInt32](repeating: 0, count: ids.count + 1)
        for o in owner { bounds[Int(o) + 1] += 1 }
        for i in bounds.indices.dropFirst() { bounds[i] += bounds[i - 1] }
        return GuideIndex(records: sorted.withUnsafeBytes { Data($0) }, text: Data(text), spans: ids.mapValues { bounds[Int($0)]..<bounds[Int($0) + 1] }, channels: channels, fetchedAt: now, source: source)
    }
}
