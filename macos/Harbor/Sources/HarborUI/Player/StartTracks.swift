import HarborKit
import HarborPlayer

/// Which of a file's tracks the profile's languages pick: the sound first, then subtitles unless they start off.
struct TrackChoice: Equatable {
    var audio: Track?
    var text: Track?
    /// The sound is in a language subtitles are wanted in: only a forced track will do.
    var native = false

    init(_ tracks: [Track], plan: TrackPlan, rules: TrackRules) {
        func first(_ langs: [String], in tracks: [Track]) -> Track? { langs.lazy.compactMap { lang in tracks.first { langKey($0.lang) == lang } }.first }
        let sound = tracks.filter { $0.kind == .audio }, subs = tracks.filter { $0.kind == .sub }
        if sound.count > 1 { audio = first(plan.audio, in: rules.allowed(sound, name: \.title)) }
        let heard = audio ?? sound.first(where: \.selected) ?? sound.first(where: \.isDefault) ?? sound.first
        native = rules.forcedWithNativeAudio && heard.map { plan.text.contains(langKey($0.lang)) } ?? false
        if !plan.textOff { text = first(plan.text, in: native ? subs.filter(\.forced) : rules.allowed(subs.filter { !$0.forced }, name: \.title)) }
    }
}
