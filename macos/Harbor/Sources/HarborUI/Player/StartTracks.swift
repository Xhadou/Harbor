import HarborKit
import HarborPlayer

/// Which of a file's tracks a film begins with.
struct FirstTracks {
    var audio: Track?
    var text: Track?
    /// The sound is in a language subtitles are wanted in: only a forced track will do.
    var native = false
}

extension PlayerModel {
    /// The very sound this file was heard in before, else the best in the languages wanted; then subtitles, unless they start off
    /// or were settled before the film.
    func firstTracks(_ all: [Track]) -> FirstTracks {
        let sound = all.filter { $0.kind == .audio }, subs = all.filter { $0.kind == .sub }, plan = trackPlan
        func track(_ f: TrackFacts?, in all: [Track]) -> Track? { f.flatMap { f in all.first { $0.number == f.number } } }
        var out = FirstTracks()
        if !tracks.audioByHand { out.audio = tracks.sound(in: sound) ?? track(TrackChoice.audio(rules.allowed(sound, name: \.title).map(\.facts), langs: plan.audio), in: sound) }
        let heard = out.audio ?? sound.first(where: \.selected) ?? sound.first(where: \.isDefault) ?? sound.first
        out.native = rules.forcedWithNativeAudio && heard.map { SubLang.score(TrackChoice.lang($0.facts), plan.text) >= 0 } ?? false
        if !plan.textOff, request.firstSubtitle == nil {
            out.text = track(out.native ? TrackChoice.forced(subs.map(\.facts), langs: plan.text) : TrackChoice.subtitle(rules.allowed(subs, name: \.title).map(\.facts), langs: plan.text), in: subs)
        }
        return out
    }
}
