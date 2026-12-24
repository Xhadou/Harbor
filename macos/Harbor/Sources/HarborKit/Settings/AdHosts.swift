import Foundation

/// The hosts whose requests a web page inside the app doesn't get to make (privacy/blocklist.ts).
public enum AdHosts {
    static let hosts = [
        "ad-maven.com", "adcash.com", "adnxs.com", "adsafeprotected.com", "adservice.google.com", "adskeeper.com", "adsrvr.org", "adsterra.com",
        "adsystem.google.com", "amplitude.com", "analytics.google.com", "analytics.tiktok.com", "analytics.twitter.com", "app.link", "bat.bing.com",
        "branch.io", "casalemedia.com", "cdn.mxpnl.com", "clarity.ms", "clickadu.com", "connect.facebook.net", "criteo.com", "criteo.net",
        "doubleclick.net", "exoclick.com", "exosrv.com", "fullstory.com", "google-analytics.com", "googlesyndication.com", "googletagmanager.com",
        "googletagservices.com", "graph.facebook.com", "hilltopads.net", "histats.com", "hotjar.com", "juicyads.com",
        "kettledroopingcontinuation.com", "matomo.org", "mc.yandex.com", "mgid.com", "mixpanel.com", "moatads.com", "onclickads.net", "onclkds.com",
        "outbrain.com", "pixel.facebook.com", "pixel.wp.com", "popads.net", "popcash.net", "propellerads.com", "pubmatic.com", "quantserve.com",
        "revcontent.com", "rubiconproject.com", "scorecardresearch.com", "segment.com", "segment.io", "serving-sys.com", "static.ads-twitter.com",
        "stats.wp.com", "taboola.com", "trafficjunky.com", "trafficjunky.net", "vidoomy.com", "yandex.ru",
    ]

    /// As WebKit takes its rules: each host with everything under it, on any page but its own.
    public static let rules: String = {
        let all = hosts.map { h -> JSON in
            [ "trigger": ["url-filter": .string("^[a-z]+://([^/]*\\.)?\(h.replacingOccurrences(of: ".", with: "\\."))[:/]"), "load-type": ["third-party"]], "action": ["type": "block"] ]
        }
        return JSON.array(all).serialized
    }()
}
