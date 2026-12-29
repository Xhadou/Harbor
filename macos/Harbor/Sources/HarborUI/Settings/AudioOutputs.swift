import CoreAudio
import Foundation
import HarborKit
import HarborPlayer
import Observation

/// One of the Mac's sound outputs, by mpv's name for it.
struct SoundOutput: Identifiable, Equatable, Sendable {
    enum Way: Sendable { case builtIn, bluetooth, screen, airPlay, wired, other }

    let id: String
    let name: String
    var way = Way.other

    /// What it looks like, as far as its name and the way it is connected say.
    var icon: String {
        let n = name.lowercased()
        func says(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if says("airpods max") { return "airpods.max" }
        if says("airpods pro") { return "airpods.pro" }
        if says("airpods") { return "airpods" }
        if says("homepod") { return "homepod.fill" }
        if says("beats") { return "beats.headphones" }
        if says("headphone", "headset", "earphone", "earbud", "buds") { return "headphones" }
        if says("soundbar", "speaker"), way != .builtIn { return "hifispeaker.fill" }
        return switch way {
        case .builtIn: "laptopcomputer"
        case .bluetooth: "headphones"
        case .screen: "tv"
        case .airPlay: "airplayaudio"
        case .wired: "hifispeaker.fill"
        case .other: "speaker.wave.2.fill"
        }
    }
}

/// The outputs there are now, and the one Harbor's sound goes to. Only Harbor's: the Mac's own choice stays as it is.
@MainActor @Observable
final class SoundOutputs {
    static let shared = SoundOutputs()

    private(set) var list: [SoundOutput] = []
    /// The one the Mac plays through by itself.
    private(set) var system: String?
    /// What was picked, or "" for whatever the Mac plays through.
    private(set) var chosen = ""

    @ObservationIgnored private var players: [Held] = []
    @ObservationIgnored private var listening = false
    @ObservationIgnored private var again: Task<Void, Never>?
    private struct Held { weak var player: Player? }

    /// Where the sound comes out: a picked one that is unplugged leaves it to the Mac's until it is back.
    var playing: SoundOutput? { Self.playing(chosen, list, system: system) }
    /// Picked, and not there.
    var missing: Bool { !chosen.isEmpty && !list.isEmpty && !list.contains { $0.id == chosen } }

    nonisolated static func playing(_ chosen: String, _ list: [SoundOutput], system: String?) -> SoundOutput? {
        list.first { $0.id == chosen } ?? list.first { $0.id == system }
    }

    /// mpv's word for it. Before the outputs are known the picked one is passed on, and mpv looks for itself.
    nonisolated static func word(_ chosen: String, _ list: [SoundOutput]) -> String {
        chosen.isEmpty || (!list.isEmpty && !list.contains { $0.id == chosen }) ? "auto" : chosen
    }

    /// This player's sound goes where Harbor's goes, from now until it is gone.
    func lead(_ player: Player) {
        listen()
        players.removeAll { $0.player == nil }
        if !players.contains(where: { $0.player === player }) { players.append(Held(player: player)) }
        player.setAudioDevice(Self.word(chosen, list))
    }

    /// Whoever is watching, and whatever they pick, on the settings page or over the film.
    func follow(_ settings: JSON.Object?) {
        let id = settings?["audioDevice"]?.string ?? ""
        guard id != chosen else { return }
        chosen = id
        apply()
    }

    private func apply() {
        let word = Self.word(chosen, list)
        for held in players { held.player?.setAudioDevice(word) }
    }

    /// Hears of outputs that come and go for as long as the app runs.
    func listen() {
        guard !listening else { return }
        listening = true
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioOutputs.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in
                MainActor.assumeIsolated { SoundOutputs.shared.changed() }
            }
        }
        read()
    }

    private func changed() {
        read()
        // mpv keeps a list of its own, which may learn of a new output a moment later than this.
        again?.cancel()
        again = Task { try? await Task.sleep(for: .milliseconds(800)); if !Task.isCancelled { read() } }
    }

    private func read() {
        Task {
            let (all, now) = await Task.detached(priority: .userInitiated) { (AudioOutputs.all(), AudioOutputs.system()) }.value
            if list != all { list = all }
            if system != now { system = now }
            if !chosen.isEmpty { apply() }
        }
    }
}

/// Core Audio's side of it.
enum AudioOutputs {
    private static let picked = "audioDeviceName"
    /// Said again when it is unplugged, as the system no longer knows it then.
    static func remember(_ id: String, in list: [SoundOutput]) {
        // Picked again while it is away, it keeps the name it had.
        guard let name = (list.isEmpty ? all() : list).first(where: { $0.id == id })?.name else { return }
        UserDefaults.standard.set(name, forKey: picked)
    }
    static func name(of id: String) -> String {
        UserDefaults.standard.string(forKey: picked) ?? (id.hasPrefix("coreaudio/") ? String(id.dropFirst(10)) : id)
    }

    static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func all() -> [SoundOutput] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard plays(id), number(id, kAudioDevicePropertyIsHidden) != 1, let uid = text(id, kAudioDevicePropertyDeviceUID),
                  let name = text(id, kAudioObjectPropertyName) else { return nil }
            return SoundOutput(id: "coreaudio/\(uid)", name: name, way: way(number(id, kAudioDevicePropertyTransportType) ?? 0))
        }
    }

    /// The one the Mac plays through.
    static func system() -> String? {
        guard let id = number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice), id != kAudioObjectUnknown else { return nil }
        return text(id, kAudioDevicePropertyDeviceUID).map { "coreaudio/\($0)" }
    }

    static func way(_ transport: UInt32) -> SoundOutput.Way {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .screen
        case kAudioDeviceTransportTypeAirPlay: .airPlay
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypePCI: .wired
        default: .other
        }
    }

    private static func plays(_ id: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func text(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
