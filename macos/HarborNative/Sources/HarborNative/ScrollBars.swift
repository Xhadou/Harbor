import Foundation

private let scrollBarsKey = "AppleShowScrollBars"

/// What Harbor asks for in place of the Mac's "Show scroll bars" setting, or nil to leave it.
///
/// Left on "Automatic", macOS keeps the bars on screen whenever a mouse is plugged in, and a
/// kept bar takes a strip off the side of every page. "Always" is someone's own choice.
func scrollBarsOverride(userSetting: String?) -> String? {
    userSetting == "Always" ? nil : "WhenScrolling"
}

/// Must run before the web view exists. Lasts for this run only; nothing is written to disk.
@_cdecl("harbor_native_prefer_overlay_scrollers")
public func harborNativePreferOverlayScrollers() {
    let defaults = UserDefaults.standard
    guard let value = scrollBarsOverride(userSetting: defaults.string(forKey: scrollBarsKey))
    else { return }
    var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    arguments[scrollBarsKey] = value
    defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
}
