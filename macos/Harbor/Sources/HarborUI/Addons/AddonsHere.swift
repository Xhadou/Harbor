import HarborKit
import SwiftUI

/// Addons on this Mac alone: a new one stays here when the account couldn't be written, Stremio's or Harbor's.
extension AppModel {
    /// The active profile's. Those the account holds by now are its own again and aren't kept twice.
    func addonsHere(besides account: [JSON.Object]?) -> [JSON.Object] {
        guard let p = active else { return [] }
        let kept = DeviceAddons.list(secrets, p.syncId)
        guard !kept.isEmpty, let account else { return kept }
        let left = DeviceAddons.outside(account, kept)
        if left.count != kept.count { DeviceAddons.set(left, secrets, p.syncId) }
        return left
    }

    /// What `p`'s shelf holds, then those on this Mac alone; a shelf that can't be read leaves those.
    func withThoseHere(_ shelf: AddonShelf, _ p: Profile) async -> [JSON.Object] {
        if vaultStatus == .ready { await DeviceAddons.handOver(to: shelf, secrets, p.syncId) }
        let list = try? await shelf.read()
        // Another profile's own would be held against this one's account, and dropped where it has them.
        guard active?.syncId == p.syncId else { return list ?? [] }
        return (list ?? []) + addonsHere(besides: list)
    }

    func keepHere(_ a: JSON.Object, managed: String? = nil) { writeHere { DeviceAddons.put(a, managed: managed, in: $0) } }

    func dropHere(_ a: JSON.Object, managed: String? = nil) {
        guard let p = active else { return }
        let url = AddonManager.urlOf(a), kept = DeviceAddons.list(secrets, p.syncId)
        guard kept.contains(where: { AddonManager.urlOf($0) == url || (managed != nil && AddonManager.urlOf($0) == managed) }) else { return }
        writeHere { $0.filter { AddonManager.urlOf($0) != url && (managed == nil || AddonManager.urlOf($0) != managed) } }
    }

    func writeHere(_ change: ([JSON.Object]) -> [JSON.Object]) {
        guard let p = active else { return }
        let next = change(DeviceAddons.list(secrets, p.syncId))
        DeviceAddons.set(next, secrets, p.syncId)
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.here = next }
        refreshHome()
    }
}
