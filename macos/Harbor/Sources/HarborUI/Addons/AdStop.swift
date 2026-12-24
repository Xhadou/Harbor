import HarborKit
import WebKit

extension WKUserContentController {
    /// Keeps the page from asking the hosts of ads and trackers for anything.
    func stopAds() async {
        guard let store = WKContentRuleListStore.default() else { return }
        do { if let rules = try await store.compileContentRuleList(forIdentifier: "ads", encodedContentRuleList: AdHosts.rules) { add(rules) } }
        catch { log.warning("ad rules refused: \(error.localizedDescription, privacy: .public)") }
    }
}
