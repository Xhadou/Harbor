import HarborKit

/// The pictures the profile's people have on the trackers, asked for once.
@MainActor
enum TrackerFaces {
    private static var known: [String: String] = [:]

    static func key(_ model: AppModel, _ t: Tracker) -> String? {
        guard let p = model.active, let c = model.center.connections[t], c.connected else { return nil }
        return "\(p.syncId).\(c.own).\(t.name).\(c.name ?? "")"
    }

    static func had(_ key: String) -> String? { known[key] }

    static func find(_ model: AppModel, _ t: Tracker) async -> String? {
        guard let key = key(model, t), let p = model.active else { return nil }
        if let k = known[key] { return k }
        let found = await model.trackers.face(p.syncId, t)
        if let found { known[key] = found }
        return found
    }
}
