import HarborEngine
import HarborKit
import SwiftUI

/// The trailer on a television nearby (trailer-overlay.tsx CastButton). Looked for once, when the
/// trailer opens; there is no button while nothing answers.
@MainActor
@Observable
final class TrailerCast {
    private(set) var devices: [Casting.Device] = []
    private(set) var device: Casting.Device?
    private(set) var playing = false
    private(set) var joining = false
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var turn = 0
    private var casting: Casting? { app.extras.engine()?.casting }

    init(app: AppModel) { self.app = app }

    /// A test run never looks around the network: it is given its devices.
    func look() async {
        let found: [Casting.Device]
        if app.environment["HARBOR_DEV_ISOLATED"] != nil {
            found = app.environment["HARBOR_DEV_CAST"].flatMap { try? JSONDecoder().decode([Casting.Device].self, from: Data($0.utf8)) } ?? []
        } else { found = (try? await casting?.discover()) ?? [] }
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick) { devices = found.filter { !$0.audioOnly } }
    }

    /// The saved file goes over as a stream, which every receiver takes. False where it didn't.
    func start(_ file: String, title: String, poster: String?, at: Double, on d: Casting.Device) async -> Bool {
        guard let casting else { return false }
        turn += 1
        let mine = turn
        withAnimation(Motion.quick) { device = d; joining = true }
        var media = Casting.Media(file, title: title)
        media.poster = poster
        media.start = at
        media.transcode = true
        media.contentType = "application/x-mpegURL"
        media.profile = TranscodeProfile()
        do {
            try await casting.load(media, on: d)
            guard mine == turn else {
                // Stopped while the television was still being reached: it may have begun after that.
                if device == nil { try? await casting.stop() }
                return true
            }
            withAnimation(Motion.quick) { joining = false; playing = true }
            return true
        } catch {
            guard mine == turn else { return true }
            withAnimation(Motion.quick) { device = nil; joining = false }
            app.say(tr("Could not cast to {deviceName}.", ["deviceName": d.name]), "tv.slash")
            return false
        }
    }

    func toggle() {
        guard device != nil, !joining else { return }
        playing.toggle()
        Task { [playing] in if playing { try? await casting?.play() } else { try? await casting?.pause() } }
    }

    /// Where it was on the television, for it to go on here.
    func stop() async -> Double? {
        guard device != nil else { return nil }
        turn += 1
        let at = try? await casting?.status()?.position
        try? await casting?.stop()
        withAnimation(Motion.quick) { device = nil; playing = false; joining = false }
        return at
    }
}

/// The button over the trailer, with the televisions under it.
struct TrailerCastButton: View {
    let cast: TrailerCast
    let pick: (Casting.Device) -> Void
    let stop: () -> Void

    var body: some View {
        PanelMenu(title: tr("Cast to a device")) {
            ForEach(cast.devices) { d in PanelChoice(d.name, on: cast.device?.id == d.id) { if cast.device?.id != d.id { pick(d) } } }
            if cast.device != nil {
                PanelRule()
                Button(tr("Stop casting"), systemImage: "xmark") { stop() }
            }
        } label: {
            Image(systemName: cast.device == nil ? "tv.badge.wifi" : "tv.badge.wifi.fill").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink).glassEffect(.regular.interactive(), in: .circle)
        .help(tr("Cast to a device")).accessibilityLabel(tr("Cast to a device"))
    }
}
