import HarborEngine
import HarborKit
import HarborPlayer
import SwiftUI

// What the shared player names and a phone has no use for, or leaves for the second round: casting, watch parties,
// channels, clips, layouts of one's own, shaders. Each stands here with just what the shared files ask of it.

@MainActor final class CastSession {
    let onScreen = false, onSpeaker = false, active = false, playing = false, follows = false, position = 0.0
    init(model: PlayerModel) {}
    func holdsSound(_ what: String) -> Bool { false }
    func anotherFilm() {}
    func tick() {}
    func run() {}
    func rest() {}
    func go(to seconds: Double) {}
    func end() async {}
}

@MainActor final class LiveSeat {
    let covers = false, canStep = false
    init?(_ player: PlayerModel, _ r: PlaybackRequest) { return nil }
    func failed(_ status: Int?) -> Bool { false }
    func ended() -> Bool { false }
    func tick() {}
    func end() {}
    func show() {}
    func step(_ by: Int) {}
}

@MainActor final class CaptureDesk {
    init(model: PlayerModel) {}
    func dropGif() {}
}

@MainActor final class ShaderDesk {
    let busy: Set<String> = []
    func fetchSmart() async -> Bool { false }
}

enum PanelDesk { static let hasKeys = false }

struct SubtitleFonts { func register() {} }

extension AppModel {
    var playerLayout: PlayerLayout { PlayerLayout() }
    func changeLayouts(_ work: (inout LayoutProfiles) throws(LayoutProfiles.Fault) -> Void) -> String? { nil }
    var subtitleFonts: SubtitleFonts { SubtitleFonts() }
    /// A phone is much wider than a film: how it fills the screen is this phone's own, not the profile's on its Macs.
    var keptFit: PictureFill {
        var f = PictureFill()
        if store.string("harbor.phone.fit") == "fill" { f.pick("fill") }
        return f
    }
    func keepFit(_ id: String) { store.set(id, for: "harbor.phone.fit") }
}

extension PlayerModel {
    var party: Party? { nil }
    var inLobby: Bool { false }
    var follows: Bool { false }
    func seatInRoom() {}
    func smoothMotion() {}
    func askToLeave() { close() }
    var soundAlone: Bool { player.soundAlone }
    /// iOS had stopped the app: the film goes on in the file it has. Nobody waited meanwhile, and a connection that
    /// the server dropped is picked up once more, however near the end.
    func woke() { askedAt = Date(); mended = false; cameBack = true }
}

/// "More like this" is a page of its own at the end; no pointer, no keys.
extension EndDesk {
    static var pointerNow: CGPoint { .zero }
    static var cardPixels: Int { ImageCache.bucket(480) }
    var pointerMoved: Bool { true }
}

/// The Mac can ask for the subtitles before the film; a phone starts it, and has them a press away.
enum FirstSubtitle: Hashable { case none, online(OnlineSubtitle) }
extension AppModel {
    func asksSubtitles(_ r: PlaybackRequest) -> Bool { false }
    func chooseSubtitles(for r: PlaybackRequest) { start(r) }
}
