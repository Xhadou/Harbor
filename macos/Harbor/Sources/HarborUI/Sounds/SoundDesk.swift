import AVFAudio
import HarborKit
import SwiftUI

/// Plays the interface's sounds, which a profile switches on in Settings › Appearance (sfx.ts). A
/// sound is asked for and forgotten: everything about it happens on a queue of its own, so no press
/// waits for the speakers. It is mixed with whatever plays, as any app's sound is.
@MainActor
final class SoundDesk {
    static let shared = SoundDesk()

    private(set) var style: SoundStyle?
    private var volume = 0.5
    private let speaker = Speaker()
    private var escape: Any?
    var inPlayer: () -> Bool = { false }
    private var last = (at: 0.0, keyed: -1.0)

    func follow(_ settings: JSON.Object?) {
        style = settings?["soundTheme"]?.string.flatMap(SoundStyle.init(rawValue:))
        volume = min(max((settings?["sfxVolume"]?.looseDouble ?? 50) / 100, 0), 1)
        if style == nil {
            speaker.rest()
            if let escape { NSEvent.removeMonitor(escape) }
            escape = nil
        } else if escape == nil {
            // Escape goes back from wherever it is pressed; in the player it is one of its own keys.
            escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                if e.keyCode == 53, !e.isARepeat { MainActor.assumeIsolated { if !SoundDesk.shared.inPlayer() { SoundDesk.shared.play(.close) } } }
                return e
            }
        }
    }

    /// The volume of the film, by a key or the wheel. A setting of its own; off unless asked for.
    func volume(up: Bool, _ settings: JSON.Object?) {
        if settings?["playerVolumeSfx"]?.bool == true { play(.volume(up: up)) }
    }

    func play(_ sound: InterfaceSound) {
        guard let style else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A row that is pressed presses its button: one press, one sound. The first one knows best what it is.
        guard now - last.at > 0.02 else { return }
        // Cards that slide under a resting pointer weren't pointed at.
        if sound == .hover, now - last.keyed < 0.8 || Date().timeIntervalSince(CardNav.lastMove) < 0.15 { return }
        last.at = now
        switch sound { case .step, .card: last.keyed = now; default: break }
        #if HARBOR_DRIVE
        log.notice("sound: \(style.rawValue, privacy: .public) \(String(describing: sound), privacy: .public)")
        #endif
        speaker.play(sound, style, volume)
    }
}

/// The engine behind it: made for the first sound, stopped when none has come for a while.
private final class Speaker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "harbor.sounds", qos: .userInitiated)
    // On the queue only.
    private var engine: AVAudioEngine?
    private var voices: [AVAudioPlayerNode] = []
    private var next = 0
    private var made: [String: AVAudioPCMBuffer] = [:]
    private var turn = 0
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    /// How many can sound at once; one more takes the oldest one's place.
    private static let most = 6

    func play(_ sound: InterfaceSound, _ style: SoundStyle, _ volume: Double) {
        queue.async { [self] in
            guard let buffer = buffer(sound, style), let engine = ready() else { return }
            engine.mainMixerNode.outputVolume = Float(volume)
            let voice = voices[next]
            next = (next + 1) % voices.count
            voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
            voice.play()
            turn += 1
            let mine = turn
            queue.asyncAfter(deadline: .now() + 20) { [self] in if turn == mine { stop() } }
        }
    }

    func rest() { queue.async { [self] in stop() } }

    private func stop() {
        voices.forEach { $0.stop() }
        engine?.stop()
        engine = nil
        voices = []
    }

    /// Other speakers stop the engine; it is made anew for them.
    private func ready() -> AVAudioEngine? {
        if let engine, engine.isRunning { return engine }
        stop()
        let engine = AVAudioEngine()
        for _ in 0..<Self.most {
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            engine.connect(voice, to: engine.mainMixerNode, format: Self.format)
            voices.append(voice)
        }
        do { try engine.start() } catch {
            log.notice("no interface sound: \(error.localizedDescription, privacy: .public)")
            voices = []
            return nil
        }
        self.engine = engine
        next = 0
        return engine
    }

    private func buffer(_ sound: InterfaceSound, _ style: SoundStyle) -> AVAudioPCMBuffer? {
        let key = "\(style).\(sound)"
        if let have = made[key] { return have }
        let samples = SoundMaker.samples(sound, style, rate: Self.format.sampleRate)
        guard let b = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(samples.count)), let to = b.floatChannelData?[0] else { return nil }
        for (i, s) in samples.enumerated() { to[i] = s }
        b.frameLength = b.frameCapacity
        made[key] = b
        return b
    }
}

extension EnvironmentValues {
    /// What pressing a button inside sounds like: a card, a menu or a page of Settings opens, a way back closes.
    @Entry var pressSound = InterfaceSound.click
}

extension View {
    func sounds(_ press: InterfaceSound) -> some View { environment(\.pressSound, press) }
}

/// SwiftUI's button, heard when it is pointed at and pressed, however it is pressed. It stands in for
/// `Button` throughout this module, as in the released app every button is heard without asking for it.
/// With sounds off it does what SwiftUI's does and nothing else.
struct Button<Label: View>: View {
    private let role: ButtonRole?
    private let action: () -> Void
    private let label: Label
    @Environment(\.pressSound) private var sound
    @Environment(\.isEnabled) private var enabled

    @MainActor init(role: ButtonRole? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.role = role
        self.action = action
        self.label = label()
    }

    var body: some View {
        SwiftUI.Button(role: role) { SoundDesk.shared.play(sound); action() } label: { label }
            .onHover { if $0, enabled { SoundDesk.shared.play(.hover) } }
    }
}
