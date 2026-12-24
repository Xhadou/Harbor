import HarborKit
import HarborPlayer
import SwiftUI
import UIKit

/// Holds the film that runs. Its page comes and goes, turning the phone does that too, and a film in the small
/// window has none at all: only closing it ends it.
@MainActor
@Observable
public final class FilmKeeper {
    public static let shared = FilmKeeper()
    private(set) var model: PlayerModel?
    @ObservationIgnored private var asked: UUID?

    /// The film for `r`, begun where it isn't running yet.
    func film(_ r: PlaybackRequest, _ app: AppModel) -> PlayerModel {
        if let model, asked == r.id, !model.closed { return model }
        let m = PlayerModel(request: r, app: app)
        model = m; asked = r.id
        m.start()
        return m
    }

    func ended(_ m: PlayerModel) { if model === m { model = nil; asked = nil } }

    // MARK: Its page

    /// The page is on screen, from its first black to its last: nothing else can be presented before it is gone.
    var pageUp = false
    /// The film itself can be seen on it.
    var filmSeen = false

    // MARK: The way up

    /// A film lies down, either way round; the rest of the app stands.
    public private(set) var ways = UIInterfaceOrientationMask.portrait

    func turn(sideways: Bool) {
        let to: UIInterfaceOrientationMask = sideways ? .landscape : .portrait
        guard to != ways else { return }
        ways = to
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.session.role == .windowApplication }) else { return }
        var top = scene.keyWindow?.rootViewController
        while let c = top { c.setNeedsUpdateOfSupportedInterfaceOrientations(); top = c.presentedViewController }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: to))
    }
}
