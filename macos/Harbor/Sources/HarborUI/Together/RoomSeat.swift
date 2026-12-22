import HarborKit
import HarborPlayer

/// The player as a watch party moves it. These go past `Playhead`, whose moves are the viewer's own.
extension PlayerModel: RoomPlayer {
    var party: Party? { kid ? nil : app?.extras.party }

    var roomFilm: RoomFilm { Party.film(request) }
    var roomOpen: Bool { current && state.started && failure == nil }
    var roomAt: Double { current ? at : 0 }
    var roomLength: Double { current ? state.duration ?? 0 : 0 }
    var roomPaused: Bool { resting }
    var roomLoading: Bool { !cast.onScreen && (state.buffering || state.seeking) }
    var roomAhead: Double { state.bufferedAhead }
    var roomSpeed: Double { speed }
    var roomCasting: Bool { cast.onScreen }

    var roomSource: RoomSource? {
        guard roomLength > 0 else { return nil }
        return RoomSource(request.source, name: request.sourceLabel, duration: roomLength)
    }

    func roomRun() { setRunning(true) }
    func roomRest() { setRunning(false) }
    func roomGo(to seconds: Double) { move(to: seconds) }
    func roomSpeed(_ speed: Double) { self.speed = speed; applySpeed() }
    func roomNudge(_ factor: Double) { nudge = factor; applySpeed() }

    /// Everyone gets ready first: the lobby stands where the controls do.
    var inLobby: Bool { room.map { $0.inRoom && $0.inLobby } ?? false }

    /// Someone else leads the room.
    var follows: Bool { room?.follows ?? false }

    /// The party this film belongs to, as people come to be in one and go.
    func seatInRoom() {
        guard let party else { return }
        if roomClient !== party.client {
            room?.end()
            roomClient = party.client
            room = party.client.map { RoomPlayback(client: $0, player: self) { [weak party] in party?.settings ?? RoomSettings(settings: nil) } }
        }
        if party.joined { party.opens(request) }
    }
}
