import HarborPlayer

/// Where the film is and what moves it. On a television the receiver has it, and everything the
/// viewer does goes there; else mpv does.
extension PlayerModel {
    /// Seconds into the film.
    var at: Double { cast.onScreen ? cast.position : state.position }
    var atMs: Int { Int(at * 1000) }
    var resting: Bool { cast.onScreen ? !cast.playing : state.paused }

    func run() { cast.onScreen || cast.onSpeaker ? cast.run() : player.play() }
    func rest() { cast.onScreen || cast.onSpeaker ? cast.rest() : player.pause() }

    func go(to seconds: Double) {
        if cast.onScreen || cast.onSpeaker { cast.go(to: min(max(seconds, 0), state.duration ?? .infinity)) } else { player.seek(to: seconds) }
    }

    func go(by seconds: Double) {
        if cast.onScreen || cast.onSpeaker { go(to: at + seconds) } else { player.seek(by: seconds) }
    }
}
