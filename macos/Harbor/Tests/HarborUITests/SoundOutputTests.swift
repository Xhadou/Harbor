import CoreAudio
@testable import HarborUI
import Testing

struct SoundOutputTests {
    private let mac = SoundOutput(id: "coreaudio/mac", name: "MacBook Pro Speakers", way: .builtIn)
    private let pods = SoundOutput(id: "coreaudio/pods", name: "Ada's AirPods Pro", way: .bluetooth)

    @Test func thePickedOnePlaysWhileItIsThere() {
        #expect(SoundOutputs.playing(pods.id, [mac, pods], system: mac.id) == pods)
        #expect(SoundOutputs.word(pods.id, [mac, pods]) == pods.id)
    }

    @Test func unpluggedItLeavesTheSoundToTheMac() {
        #expect(SoundOutputs.playing(pods.id, [mac], system: mac.id) == mac)
        #expect(SoundOutputs.word(pods.id, [mac]) == "auto")
    }

    @Test func nothingPickedFollowsTheMac() {
        #expect(SoundOutputs.playing("", [mac, pods], system: pods.id) == pods)
        #expect(SoundOutputs.word("", [mac, pods]) == "auto")
    }

    @Test func beforeTheyAreKnownThePickedOneIsPassedOn() {
        #expect(SoundOutputs.word(pods.id, []) == pods.id)
        #expect(SoundOutputs.playing(pods.id, [], system: nil) == nil)
    }

    @Test func eachLooksLikeWhatItIs() {
        #expect(mac.icon == "laptopcomputer")
        #expect(pods.icon == "airpods.pro")
        #expect(SoundOutput(id: "a", name: "LG TV", way: .screen).icon == "tv")
        #expect(SoundOutput(id: "b", name: "WH-1000XM5", way: .bluetooth).icon == "headphones")
        #expect(SoundOutput(id: "c", name: "JBL Speaker", way: .bluetooth).icon == "hifispeaker.fill")
        #expect(AudioOutputs.way(kAudioDeviceTransportTypeHDMI) == .screen)
        #expect(AudioOutputs.way(kAudioDeviceTransportTypeAirPlay) == .airPlay)
    }
}
