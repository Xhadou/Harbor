import HarborEngine
import HarborKit
import SwiftUI

/// The receiver's own picture, as in the released app.
struct CastPicture: View {
    let device: Casting.Device
    var body: some View {
        let name = CastPictures.name(kind: device.kind.rawValue, device: device.name, model: device.model)
        if let image = Self.image(name) {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: device.audioOnly ? "hifispeaker" : "tv").resizable().aspectRatio(contentMode: .fit).padding(4).foregroundStyle(.white.opacity(0.75))
        }
    }

    @MainActor private static var kept: [String: NSImage] = [:]
    @MainActor private static func image(_ name: String) -> NSImage? {
        if let hit = kept[name] { return hit }
        guard let url = Bundle.main.resourceURL?.appending(path: "CastIcons/\(name).webp"), let image = NSImage(contentsOf: url) else { return nil }
        kept[name] = image
        return image
    }
}

/// Televisions and speakers around (cast-menu.tsx); with the sound on a speaker, what it is doing.
struct CastPanel: View {
    let model: PlayerModel
    private var cast: CastSession { model.cast }

    var body: some View {
        if cast.onSpeaker, let device = cast.device { SpeakerPanel(cast: cast, device: device) } else { menu }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            PanelHeader(title: tr("Cast to TV or speaker")) {
                if cast.scanning { ProgressView().controlSize(.small) } else {
                    IconChip(icon: "arrow.clockwise", label: tr("Rescan")) { cast.look(again: true) }
                }
            }
            if cast.hasSubtitle, !cast.canBurnIn {
                PanelNote(text: tr("Subtitles may not appear on the TV.")).padding(.top, -8)
                PanelLine().padding(.bottom, 6)
            } else if cast.hasSubtitle {
                Toggle(isOn: Binding { cast.burnsIn } set: { cast.burnsIn = $0 }) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Burn in subtitles")).font(.system(size: 13, weight: .medium))
                        Text(cast.burnsIn ? tr("Subtitles are baked into the picture so they always show. Re-encodes the video.") : tr("Subtitles may not appear on the TV."))
                            .font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch).controlSize(.small).tint(.white.opacity(0.55))
                .padding(.horizontal, 16).padding(.bottom, 12)
                .animation(Motion.quick, value: cast.burnsIn)
                PanelLine().padding(.bottom, 6)
            }
            if let devices = cast.devices {
                if devices.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("No Chromecast, DLNA, or Roku devices found. Make sure your TV is on, woken up, and on the same Wi-Fi."))
                            .font(Typeface.small).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                        Chip(title: tr("Scan again")) { cast.look(again: true) }
                    }
                    .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 14)
                    .transition(.opacity)
                } else {
                    PanelList(most: 380) { ForEach(devices) { d in DeviceRow(device: d, chosen: cast.device?.id == d.id) { cast.pick(d) } } }.transition(.opacity)
                }
            } else {
                Text(tr("Scanning your network…")).font(Typeface.small).foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .onAppear { cast.look() }
    }
}

private struct DeviceRow: View {
    let device: Casting.Device
    let chosen: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CastPicture(device: device).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(device.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if device.audioOnly {
                            Text(tr("Audio")).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).frame(height: 16).background(Capsule().fill(.white.opacity(0.15)))
                        }
                    }
                    Text(detail).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if chosen { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
            }
            .padding(.horizontal, 10).frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(over ? 0.13 : chosen ? 0.09 : 0)))
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }

    private var detail: String {
        if device.audioOnly { return tr("video.cast.localPicture") }
        return device.model ?? (device.kind == .dlna ? tr("DLNA TV") : ["chromecast": "Chromecast", "roku": "Roku", "airplay": "AirPlay"][device.kind.rawValue] ?? "")
    }
}

/// The sound is on a speaker and the picture here (SpeakerAudioBar).
private struct SpeakerPanel: View {
    let cast: CastSession
    let device: Casting.Device

    private var state: CastSession.Speaker { if case let .speaker(s) = cast.phase { s } else { .stopping } }
    private var busy: Bool { state == .connecting || state == .stopping }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: tr("video.cast.audioRoute"))
            HStack(spacing: 12) {
                CastPicture(device: device).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(words).font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) } else {
                    IconChip(icon: state == .playing ? "pause.fill" : "play.fill", label: state == .playing ? tr("Pause") : tr("Play")) { state == .playing ? cast.rest() : cast.run() }
                        .disabled(state == .failed).opacity(state == .failed ? 0.4 : 1)
                }
            }
            .padding(.horizontal, 16)
            PanelNote(text: tr("video.cast.speakerHelp"))
            if let trouble = cast.trouble {
                Text(tr(trouble)).font(Typeface.small).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.bottom, 10).transition(.opacity)
            }
            HStack(spacing: 8) {
                Chip(title: tr("video.cast.return"), on: true) { cast.returnSound() }
                Chip(title: tr("video.cast.stop")) { cast.stopSpeaker() }
            }
            .disabled(state == .stopping).opacity(state == .stopping ? 0.5 : 1)
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .animation(Motion.quick, value: cast.phase)
        .animation(Motion.quick, value: cast.trouble)
    }

    private var words: String {
        switch state {
        case .connecting: tr("video.cast.loading")
        case .stopping: tr("video.cast.stopping")
        case .failed: tr("video.cast.retryReturn")
        default: tr("video.cast.localPicture")
        }
    }
}

/// In the film's place while a television has it (casting-overlay.tsx).
struct CastCover: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cast = model.cast
        ZStack {
            if let device = cast.device, cast.onScreen || cast.phase == .connecting {
                ZStack {
                    Theme.canvas
                    RemoteImage(model.request.title.poster ?? model.request.title.backdrop, width: 600, height: 900)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .saturation(1.4).blur(radius: 60).opacity(0.25).clipped()
                    VStack(spacing: 34) {
                        CastPicture(device: device)
                            .frame(width: 72, height: 72)
                            .frame(width: 128, height: 128)
                            .background(RoundedRectangle(cornerRadius: 24).fill(Theme.elevated))
                            .shadow(color: .black.opacity(0.6), radius: 36, y: 20)
                            .overlay(alignment: .bottom) { if cast.phase == .connecting { Dots(still: reduceMotion).offset(y: 20).transition(.opacity) } }
                        VStack(spacing: 7) {
                            Text(cast.phase == .connecting ? tr("Connecting to") : cast.playing ? tr("Casting to") : tr("Paused on"))
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted).contentTransition(.opacity)
                            Text(device.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
                            if cast.onScreen, cast.converting {
                                Text(tr("Transcoding")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.top, 2).transition(.opacity)
                            }
                        }
                    }
                    .padding(.horizontal, 40)
                    .offset(y: -20)
                    .animation(Motion.quick, value: cast.phase)
                    .animation(Motion.quick, value: cast.playing)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985)))
            }
        }
    }

    private struct Dots: View {
        let still: Bool
        var body: some View {
            TimelineView(.animation(paused: still)) { t in
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = t.date.timeIntervalSinceReferenceDate * 5 - Double(i) * 0.75
                        Circle().fill(.white).frame(width: 7, height: 7).opacity(still ? 0.7 : 0.3 + 0.7 * max(0, sin(phase)))
                    }
                }
            }
        }
    }
}

/// The receiver's controls, always there while a television plays (CastSessionBar).
struct CastBar: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cast = model.cast
        VStack {
            if cast.onScreen, let device = cast.device {
                HStack(spacing: 10) {
                    Image(systemName: "airplayvideo").font(.system(size: 14, weight: .semibold))
                    Text(device.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(maxWidth: 220)
                        .fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: 6) {
                        IconChip(icon: "gobackward.15", label: tr("−15s")) { model.go(by: -15) }
                        IconChip(icon: cast.playing ? "pause.fill" : "play.fill", label: cast.playing ? tr("Pause") : tr("Play")) { cast.toggle() }
                        IconChip(icon: "goforward.15", label: tr("+15s")) { model.go(by: 15) }
                        Chip(title: tr("Stop"), on: true) { cast.comeBack() }
                    }
                    .padding(.leading, 6)
                }
                .foregroundStyle(.white)
                .padding(.leading, 16).padding(.trailing, 8).frame(height: 46)
                .darkGlass(in: .capsule)
                .contentShape(Capsule()).onTapGesture {}
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            Spacer()
        }
        .padding(.top, 34)
    }
}

/// What to do first, step by step (cast-error-modal.tsx).
struct CastHelpView: View {
    let help: CastSession.Help
    let close: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture(perform: close)
            VStack(alignment: .leading, spacing: 0) {
                Text(help.title).font(.system(size: 22, weight: .bold))
                Text(help.device).font(Typeface.body).foregroundStyle(Theme.inkSubtle).padding(.top, 3)
                Text(help.message).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(Array(help.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 11) {
                            Text("\(i + 1)").font(.system(size: 12, weight: .bold).monospacedDigit()).frame(width: 22, height: 22).background(Circle().fill(Theme.raised))
                            Text(step).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }
                .padding(.top, 18)
                Button(action: close) {
                    Text(tr("Got it")).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 44).foregroundStyle(.black)
                        .background(RoundedRectangle(cornerRadius: 11).fill(Theme.ink)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 24)
            }
            .foregroundStyle(Theme.ink)
            .padding(28).frame(width: 460)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
        }
    }
}
