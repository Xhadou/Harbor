import AppKit
import HarborKit
import HarborPlayer
import UniformTypeIdentifiers

/// What the player asks of a Mac: its display, a picture of the film, and a file from the disk.
extension PlayerModel {
    /// An HDR film goes to the display as HDR where that is asked for and the display can; else it
    /// is mapped down. `again` when mpv was just given the ordinary targets.
    func showColors(again: Bool = false) {
        guard let gamma = state.gamma else { return }
        let screen = player.videoScreen ?? NSScreen.main
        let headroom = screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1
        let wanted: HDRSpace? = state.isHDR && headroom > 1 && extras.showsHDR && !picture.shaders.mapsHDR
            ? (state.primaries == "bt.2020" ? .bt2020 : .displayP3) : nil
        guard wanted != player.hdr || (again && wanted != nil) else { return }
        // macOS shows 100 nits as white. How far past it the display goes right now follows its
        // brightness, and is only known once something bright is on it.
        if wanted != player.hdr { peak = Int(headroom * 100) }
        log.info("\(gamma, privacy: .public) film shown as \(wanted == nil ? "SDR" : "HDR", privacy: .public)")
        player.showHDR(wanted, peak: peak)
        settlePeak()
        if wanted == nil { for (k, v) in extras.toneMapping { player.set(k, v) } }
    }

    /// Brings the film's brightest parts down to what the display reaches at its brightness of now.
    func settlePeak() {
        settling?.cancel()
        guard player.hdr != nil else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled, player.hdr != nil, let screen = player.videoScreen else { return }
            let now = Int((screen.maximumExtendedDynamicRangeColorComponentValue * 10).rounded()) * 10
            guard now != peak, now >= 100 else { return }
            peak = now
            player.set("target-peak", String(now))
            log.info("the display reaches \(now) nits")
        }
    }

    /// The connections of before the Mac slept are gone.
    func woke() { reconnect() }
    var soundAlone: Bool { false }

    func screenshot() {
        let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appending(path: "Harbor", directoryHint: .isDirectory)
        let n = request.numbers
        let name = captureName(title: request.title.name, season: n?.season, episode: n?.episode, at: state.position)
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let refused = await player.run(["screenshot-to-file", folder.appending(path: name).path, "video"])
            tools.tell(refused == nil ? tr("Screenshot saved to {path}", ["path": "Pictures/Harbor"]) : tr("Frame grab failed"), file: refused == nil ? folder.appending(path: name) : nil)
        }
    }

    func chooseSubtitleFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sub"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard let window = Self.window else { return }
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.load(subtitle: url) }
        }
    }
}

extension AppModel {
    /// How films fill the window: the profile's, on every Mac.
    var keptFit: PictureFill { PictureFill(settings: settings) }
    func keepFit(_ id: String) { change("cropMode", .string(id)) }
}
