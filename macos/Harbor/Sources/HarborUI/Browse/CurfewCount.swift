import HarborKit
import SwiftUI

/// The count of a child's daily limit (curfew-guard.tsx): the player's open time is counted on this device, until
/// it is used up, a grown-up says otherwise or the next day comes.
@MainActor
@Observable
final class CurfewCount {
    private(set) var record = CurfewRecord(day: "", seconds: 0, unlocked: false)
    @ObservationIgnored private let model: AppModel

    init(_ model: AppModel) { self.model = model }

    var kid: Profile? { model.phase == .main ? model.active.flatMap { $0.kid && ($0.curfewMinutes ?? 0) > 0 ? $0 : nil } : nil }
    var over: Bool { kid.map { !isPast(record.day) && curfewReached($0.curfewMinutes, record) } ?? false }

    func run(_ kid: Profile) async {
        begin(kid)
        while (try? await Task.sleep(for: .seconds(1))) != nil { tick(kid) }
    }

    func begin(_ kid: Profile) { record = read(kid) }

    /// One second has gone.
    func tick(_ kid: Profile) {
        if model.playback != nil, !curfewReached(kid.curfewMinutes, record) { keep(kid) { $0.seconds += 1 } } else if isPast(record.day) { begin(kid) }
    }

    func unlock(_ kid: Profile) { keep(kid) { $0.unlocked = true } }

    private func keep(_ kid: Profile, _ change: (inout CurfewRecord) -> Void) {
        var next = read(kid)
        change(&next)
        model.store.set(next.write(), for: "curfew.\(kid.syncId)")
        record = next
    }

    /// A clock set back brings no new day: the latest one counted here goes on.
    private func read(_ kid: Profile) -> CurfewRecord {
        let kept = model.store.string("curfew.\(kid.syncId)"), day = kept.map { String($0.prefix { $0 != "|" }) } ?? ""
        return .read(kept, today: isPast(day) ? Self.today() : day)
    }

    private func isPast(_ day: String) -> Bool { day.split(separator: "-").compactMap { Int($0) }.lexicographicallyPrecedes(Self.today().split(separator: "-").compactMap { Int($0) }) }

    static func today(_ date: Date = Date()) -> String {
        let d = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
    }
}
