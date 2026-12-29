import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The last half minute as a film of its own, and a GIF of what plays from now on (use-clip-recorder.ts,
/// use-gif-recorder.ts). Both land in Pictures/Harbor.
@MainActor
@Observable
final class CaptureDesk {
    enum Gif: Equatable { case off, recording(Int), saving }

    @ObservationIgnored private unowned let model: PlayerModel
    private(set) var savingClip = false
    private(set) var gif = Gif.off
    @ObservationIgnored private var shooting: Task<Void, Never>?
    @ObservationIgnored private var maker: GifMaker?

    static let clipSeconds = 30.0, gifSeconds = 30

    init(model: PlayerModel) { self.model = model }

    private func file(_ ending: String) -> URL {
        let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appending(path: "Harbor", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let n = model.request.numbers
        return folder.appending(path: captureName(title: model.request.title.name, season: n?.season, episode: n?.episode) + "." + ending)
    }

    private func animate(_ change: () -> Void) { withAnimation(Motion.pick(Motion.quick, reduce: model.app?.reduceMotion ?? false), change) }

    // MARK: Clip

    func choose() {
        guard !savingClip, model.opened != nil else { return }
        model.tools.set { model.tools.clip.toggle() }
    }

    func saveClip(subtitles: Bool) {
        model.tools.set { model.tools.clip = false }
        guard !savingClip, let source = model.opened else { return }
        let end = model.state.position, start = max(end - Self.clipSeconds, 0)
        guard end - start >= 0.5 else { return model.tools.tell(tr("Not enough playback to clip yet")) }
        animate { savingClip = true }
        let player = model.player, out = file("mp4"), app = model.app
        Task { [weak self] in
            var order = ClipOrder(url: source.url, start: start, length: end - start, output: out,
                                  options: StreamSetup.options(source.opening).filter { ["user-agent", "http-header-fields", "stream-lavf-o"].contains($0.0) })
            func take(_ names: [String]) async { for n in names { if let v = await player.property(n), !v.isEmpty { order.options.append((n, v)) } } }
            await take(["aid", "audio-delay"])
            if subtitles, let sid = await player.property("sid"), Int(sid) != nil {
                // As they are on screen: where they stand in time, and how they look.
                await take(["sub-delay", "sub-speed", "sub-fps", "sub-filter-sdh", "sub-fonts-dir", "sub-font", "sub-font-size", "sub-bold", "sub-spacing", "sub-color", "sub-border-style",
                            "sub-outline-size", "sub-outline-color", "sub-back-color", "sub-shadow-offset", "sub-align-x", "sub-margin-y", "sub-ass-override"])
                order.subtitle = await player.property("current-tracks/sub/external-filename").flatMap { $0.isEmpty ? nil : $0 }
                if order.subtitle == nil { order.options.append(("sid", sid)) }
            } else { order.options.append(("sid", "no")) }
            let ok = await ClipMaker.save(order)
            let words = ok ? tr("Clip saved to {path}", ["path": "Pictures/Harbor"]) : tr("Clip save failed")
            // It goes on after the film was left, and says so where the viewer is then.
            guard let self, !model.closed else { app?.say(words, ok ? "scissors" : "exclamationmark.triangle"); return }
            animate { savingClip = false }
            model.tools.tell(words, file: ok ? out : nil)
        }
    }

    // MARK: GIF

    func toggleGif() {
        switch gif {
        case .off: startGif()
        case .recording: stopGif()
        case .saving: break
        }
    }

    private func startGif() {
        guard model.opened != nil, model.state.started else { return }
        let maker = GifMaker(), player = model.player
        self.maker = maker
        animate { gif = .recording(0) }
        shooting = Task { [weak self] in
            // Off the picture as it was decoded: asking the screen's renderer would hold up the film.
            _ = await player.write("screenshot-sw", "yes")
            let since = ContinuousClock.now
            while !Task.isCancelled {
                let at = since.duration(to: .now)
                if at >= .seconds(Self.gifSeconds) { break }
                if await player.run(["screenshot-to-file", maker.next().path(percentEncoded: false), "video"]) == nil { await maker.take(at: at / .seconds(1)) }
                let s = Int(since.duration(to: .now) / .seconds(1))
                if let self, case .recording(let n) = gif, n != s, s <= Self.gifSeconds { gif = .recording(s) }
                try? await Task.sleep(for: GifMaker.every)
            }
            _ = await player.write("screenshot-sw", "no")
            if !Task.isCancelled { self?.stopGif() }
        }
    }

    func stopGif() {
        guard case .recording = gif, let maker else { return }
        let work = shooting, out = file("gif")
        work?.cancel()
        animate { gif = .saving }
        Task { [weak self] in
            await work?.value
            let ok = await maker.write(to: out)
            guard let self else { return }
            self.maker = nil
            animate { gif = .off }
            model.tools.tell(ok ? tr("GIF saved to {path}", ["path": "Pictures/Harbor"]) : tr("GIF export failed"), file: ok ? out : nil)
        }
    }

    func dropGif() {
        shooting?.cancel()
        guard case .recording = gif else { return }
        maker = nil
        animate { gif = .off }
    }
}

/// The question before a clip is saved, and that it is being saved.
struct ClipChooser: View {
    let model: PlayerModel

    var body: some View {
        if model.capture.savingClip {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("Saving clip…")) }
                .font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 18).frame(height: 44)
                .darkGlass(in: .capsule)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
        } else if model.tools.clip {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 9) {
                    Image(systemName: "scissors")
                    Text(tr("Save the last 30 seconds"))
                    Spacer(minLength: 20)
                    Button { model.capture.choose() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 26, height: 26).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel(tr("Cancel"))
                }
                .font(.system(size: 15, weight: .semibold))
                HStack(spacing: 10) {
                    choice(tr("With subtitles"), "captions.bubble.fill", main: true).keyboardShortcut(.defaultAction)
                    choice(tr("Without subtitles"), "captions.bubble", main: false)
                }
            }
            .foregroundStyle(.white)
            .padding(20).fixedSize()
            .darkGlass(in: RoundedRectangle(cornerRadius: 22))
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        }
    }

    private func choice(_ title: String, _ icon: String, main: Bool) -> some View {
        Button { model.capture.saveClip(subtitles: main) } label: {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20).frame(height: 44)
                .foregroundStyle(main ? .black : .white).background(Capsule().fill(main ? .white : .white.opacity(0.16))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// While a GIF is recorded: how long, and how to end it.
struct GifPill: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = true

    var body: some View {
        if model.capture.gif != .off {
            HStack(spacing: 11) {
                if case .recording(let s) = model.capture.gif {
                    Circle().fill(Theme.danger).frame(width: 10, height: 10).opacity(bright ? 1 : 0.35)
                        .task {
                            guard !reduceMotion else { return }
                            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { bright = false }
                        }
                    Text(tr("REC") + "  " + clockText(Double(s))).monospacedDigit().contentTransition(.numericText())
                    Button { model.capture.stopGif() } label: {
                        Label(tr("Stop"), systemImage: "stop.fill").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 13).frame(height: 30)
                            .background(Capsule().fill(.white.opacity(0.18))).contentShape(Capsule())
                    }
                    Button { model.capture.dropGif() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 28, height: 30).contentShape(Rectangle()) }
                        .accessibilityLabel(tr("Discard recording"))
                } else {
                    ProgressView().controlSize(.small)
                    Text(tr("Saving GIF…")).padding(.trailing, 8)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
            .lineLimit(1).fixedSize()
            .padding(.leading, 16).padding(.trailing, 8).frame(height: 44)
            .darkGlass(in: .capsule)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -10)))
        }
    }
}
