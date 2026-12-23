import Foundation

/// When the old app's things are taken over: at the first start, and at the next ones while its
/// storage could not be read. After that it is never looked at again.
public enum FirstRun {
    static let key = "carriedOver"
    static let tries = 3

    /// The old app's id, when this build is the one that takes its place. A copy that runs beside
    /// the old app takes nothing: the two would share one session, and each would sign the other
    /// out by renewing it. `HARBOR_CARRY_FROM` names an app for tests.
    public static func source(bundleId: String, environment: [String: String]) -> String? {
        if let named = environment["HARBOR_CARRY_FROM"], named.hasPrefix("app.harbor.") { return named }
        return bundleId == "app.harbor.mac" ? bundleId : nil
    }

    /// What was taken, by kind; nil when there was nothing to do.
    @discardableResult
    public static func carry(store: any Store, secrets: any Store, downloads: URL?, library: URL? = nil, now: Int = nowMs(), read: () throws -> OldApp) -> [String: Int]? {
        let before = store.string(key).flatMap { try? JSON(parsing: $0) }?.object
        guard before?["done"]?.bool != true else { return nil }
        let turn = (before?.int("tries") ?? 0) + 1
        func note(_ done: Bool, _ why: String) {
            store.set(JSON.object(["done": JSON(done), "tries": JSON(turn), "at": JSON(now), "result": .string(why)]).serialized, for: key)
        }
        do {
            var work = CarryOver(try read(), store: store, secrets: secrets, downloads: downloads, library: library, now: now)
            let outcome = work.run()
            note(true, outcome == .done ? "taken" : "another account")
            for (kind, count) in work.taken.sorted(by: { $0.key < $1.key }) { Log.carry.notice("carried over: \(kind, privacy: .public) \(count)") }
            return work.taken
        } catch OldApp.Failure.nothing {
            note(true, "nothing here")
        } catch {
            note(turn >= tries, "unreadable")
            Log.carry.error("the old app's data could not be read (try \(turn))")
        }
        return nil
    }
}
