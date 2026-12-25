import HarborKit
import SwiftUI

/// The count of a child's daily limit (curfew-guard.tsx): the player's open time is counted on this device, until
/// it is used up, a grown-up says otherwise or the next day comes.
@MainActor
@Observable
final class CurfewCount {
    private(set) var record = CurfewRecord(day: "", seconds: 0, unlocked: false)
    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private let today: () -> String

    init(_ model: AppModel, today: @escaping () -> String = { CurfewCount.today() }) { self.model = model; self.today = today }

    var kid: Profile? { model.phase == .main ? model.active.flatMap { $0.kid && ($0.curfewMinutes ?? 0) > 0 ? $0 : nil } : nil }
    var over: Bool { kid.map { !CurfewRecord.isBefore(record.day, today()) && curfewReached($0.curfewMinutes, record) } ?? false }

    /// `over` as kept, for one who doesn't count along. It only reads: it is asked while a page is drawn.
    var isUp: Bool { kid.map { curfewReached($0.curfewMinutes, CurfewRecord.read(model.store.string(Self.key($0.syncId)), today: today())) } ?? false }

    /// Where a profile's count is kept.
    static func key(_ id: String) -> String { "curfew.\(id)" }

    func run(_ kid: Profile) async {
        begin(kid)
        while (try? await Task.sleep(for: .seconds(1))) != nil { tick(kid) }
    }

    /// Kept too: what later days had, with the clock set back, is taken along once.
    func begin(_ kid: Profile) { keep(kid) { _ in } }

    /// One second has gone.
    func tick(_ kid: Profile) {
        if record.day != today() { begin(kid) }
        if model.playback != nil, !curfewReached(kid.curfewMinutes, record) { keep(kid) { $0.seconds += 1 } }
    }

    func unlock(_ kid: Profile) { keep(kid) { $0.unlocked = true } }

    private func keep(_ kid: Profile, _ change: (inout CurfewRecord) -> Void) {
        let key = Self.key(kid.syncId), kept = model.store.string(key)
        var next = CurfewRecord.read(kept, today: today())
        change(&next)
        let text = next.write(over: kept)
        if text != kept ?? "" { model.store.set(text, for: key) }
        record = next
    }

    static func today(_ date: Date = Date(), in zone: TimeZone = .current) -> String {
        let d = Calendar(identifier: .gregorian).dateComponents(in: zone, from: date)
        return "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
    }
}
