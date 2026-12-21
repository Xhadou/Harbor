import Foundation

// Which sources come first and which are left out, on this device. The Mac has no such setting
// (its own are sorting by size or seeders and filters of its own making), and what a device can
// play is the device's, so both are kept here, for every profile alike.
//
// What a device can decode (`canPlay`) and the ranking that weighs it are the platform's: they
// are handed in.

/// The quality put first; Best keeps the device's own ranking, which already weighs what suits it.
public enum PreferredQuality: String, CaseIterable, Sendable {
    case best = "Best"
    case uhd = "Uhd"
    case fhd = "Fhd"
    case hd = "Hd"

    public var label: String {
        switch self {
        case .best: "Best"
        case .uhd: "4K"
        case .fhd: "1080p"
        case .hd: "720p"
        }
    }

    public var resolution: String? {
        switch self {
        case .best: nil
        case .uhd: "4K"
        case .fhd: "1080p"
        case .hd: "720p"
        }
    }
}

public struct SourceChoice: Hashable, Sendable {
    public var quality: PreferredQuality
    public var hideUnplayable: Bool

    public init(quality: PreferredQuality = .best, hideUnplayable: Bool = false) {
        self.quality = quality; self.hideUnplayable = hideUnplayable
    }
}

/// The ranked list with the choice applied: the preferred quality first, each part in its ranked order.
public func applyChoice(_ rankedStreams: [Stream], _ choice: SourceChoice, canPlay: (Stream) -> Bool) -> [Stream] {
    let kept = choice.hideUnplayable ? rankedStreams.filter(canPlay) : rankedStreams
    guard let want = choice.quality.resolution else { return kept }
    // Stable: playable ahead as before, then the wanted quality, then the order ranking gave.
    let keyed = kept.enumerated().map { i, s in (s.playable, streamTags(name: s.name, detail: s.detail).resolution == want, i) }
    return keyed.indices.sorted { a, b in
        let (x, y) = (keyed[a], keyed[b])
        if x.0 != y.0 { return x.0 }
        if x.1 != y.1 { return x.1 }
        return x.2 < y.2
    }.map { kept[$0] }
}

/// The choice, kept on this device.
public struct SourcePrefs: Sendable {
    private let store: any Store
    public private(set) var quality: PreferredQuality
    public private(set) var hideUnplayable: Bool

    private static let qualityKey = "sources.quality"
    private static let hideKey = "sources.hideUnplayable"

    public init(_ store: any Store) {
        self.store = store
        quality = store.string(Self.qualityKey).flatMap(PreferredQuality.init(rawValue:)) ?? .best
        hideUnplayable = store.string(Self.hideKey) == "true"
    }

    public func choice() -> SourceChoice { SourceChoice(quality: quality, hideUnplayable: hideUnplayable) }

    public mutating func chooseQuality(_ q: PreferredQuality) {
        quality = q
        store.set(q.rawValue, for: Self.qualityKey)
    }

    public mutating func chooseHideUnplayable(_ on: Bool) {
        hideUnplayable = on
        store.set(on ? "true" : "false", for: Self.hideKey)
    }
}
