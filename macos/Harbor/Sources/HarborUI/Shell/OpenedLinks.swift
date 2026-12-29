import Foundation
import HarborKit

private extension OpenedLink {
    /// Sports' playlists, the addons and one's own page come with it.
    var needsTheAccount: Bool { switch self { case .match, .addon, .ownProfile: true; default: false } }
}

/// Links and files opened from outside. Until someone is in, the last one waits for whoever goes in.
extension AppModel {
    /// `profile`: whose it is, where it is one's alone. Whoever else is in, or comes in next, finds only Harbor open.
    public func open(link: URL, of profile: String? = nil) {
        guard let l = OpenedLink(link) else { return }
        linked = l
        linkedFor = profile
        showWindow()
        openLinked()
    }

    func openLinked() {
        guard let l = linked, phase == .main, !settingUp, let browse else { return }
        let own = linkedFor != nil
        if own, linkedFor != active?.syncId { return linked = nil }
        // An addon is asked about when the film is over.
        if case .addon = l, covered { return }
        // Known by the addons alone, a title waits for them too.
        if browse.early, l.needsTheAccount || flag("addonOnlyMetadata") { return }
        linked = nil
        switch l {
        case .party(let link):
            if extras.party.join(link), !playerCovers { extras.party.panelOpen = true }
        // A link may be to any title: a child's profile opens none from outside. What it was itself reminded of goes the way of its presses (`fits`).
        case _ where browse.isKid && !own: return
        case .title(let t, let video):
            page { self.asked = video.map { (t.id, $0) }; self.open(TitleRef(id: t.id, type: t.type, name: "")) }
        case .match(let id):
            page {
                self.backToPlace(.sports)
                self.extras.sports.model?.open(reminder: id)
            }
        case .person(let number): page { self.open(Page.person(PersonRef(number: number, name: "", photo: nil))) }
        case .addon(let address): install(address)
        case .video(let file): play(file)
        case .ownProfile: if extras.social.hasPage, extras.social.handle != nil { page { self.open(Page.editProfile) } }
        }
    }

    /// A film that is playing is left alone.
    private func page(_ show: @escaping () -> Void) {
        guard !covered else { return }
        if center.isOpen { closeSettings() }
        nextFrame(show)
    }

    /// The Addons page, with the question whether to install it.
    private func install(_ address: String) {
        guard flag("stremioDeeplinkInstall") else { return handOver(address) }
        page {
            self.backToPlace(.addons)
            if self.seesStremio { self.extras.addons.sheet = .install(address) }
        }
    }

    /// Switched off here, such a link belongs to the Stremio app, if there is one.
    private func handOver(_ address: String) {
        guard let url = URL(string: address) else { return }
        System.handOver(url)
    }

    /// A video opened in Finder plays at once, in the place of what is playing.
    private func play(_ file: URL) {
        guard FileManager.default.isReadableFile(atPath: file.path(percentEncoded: false)) else { return say(tr("Could not read that file."), "exclamationmark.triangle") }
        if center.isOpen { closeSettings() }
        let request = PlaybackRequest(opened: file, startMs: cloudPlace(PlaybackRequest.id(of: file)))
        nextFrame { self.start(request) }
    }
}

extension PlaybackRequest {
    static func id(of file: URL) -> String { "local:" + file.path(percentEncoded: false) }

    /// A file on this Mac that no list knows.
    init(opened file: URL, startMs: Int?) {
        title = TitleRef(id: Self.id(of: file), type: "movie", name: file.deletingPathExtension().lastPathComponent)
        videoId = title.id
        url = file.path(percentEncoded: false)
        self.startMs = startMs
    }
}
