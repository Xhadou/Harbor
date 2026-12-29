import Foundation
import HarborKit

/// A language in the words of the app's own language.
func spokenLanguage(_ code: String?) -> String {
    let key = langKey(code)
    return key == "und" ? tr("Unknown") : langName(key, in: Locale(identifier: Words.current.language))
}
