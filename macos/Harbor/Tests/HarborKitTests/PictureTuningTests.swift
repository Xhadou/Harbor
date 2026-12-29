import Foundation
import Testing
@testable import HarborKit

/// What Settings › Video tuning says, held against the released app's own answers (native-picture-goldens.mjs).
@Suite struct PictureTuningTests {
    private let golden = try! JSON(parsing: Data(contentsOf: Bundle.module.url(forResource: "picture", withExtension: "json", subdirectory: "Fixtures")!))

    @Test func eachBufferSizeSaysWhatItHolds() {
        for g in golden["buffers"]?.array ?? [] {
            let p = BufferProfile(settings: ["mpvBufferSize": g["id"] ?? .null], memory: UInt64(g["memory"]?.double ?? 0))
            #expect(p == BufferProfile(ahead: g["ahead"]!.int!, wait: g["wait"]!.int!, bytes: Int(g["bytes"]!.double!), capped: g["capped"]!.bool!), "\(g)")
            #expect(p.size == g["size"]?.string)
        }
        #expect(BufferProfile(settings: ["mpvBufferBoost": true], memory: 64 << 30) == BufferProfile(settings: ["mpvBufferSize": "large"], memory: 64 << 30))
    }

    @Test func theCurvesAreTheOnesDrawn() {
        for (kind, points) in golden["curves"]?.object ?? JSON.Object() {
            let mine = ToneCurve.points(kind)
            for (a, b) in zip(mine, points.array ?? []) { #expect(abs(a - b.double!) < 1e-9, "\(kind)") }
            #expect(mine.count == 33)
        }
    }

    /// The same lines, but for mpv's own default and how a round number of megabytes is written.
    @Test func theOptionsAreTheOnesSet() {
        let plain = { (l: String) in l.replacingOccurrences(of: "1GiB", with: "1024MiB") }
        for g in golden["options"]?.array ?? [] {
            let mine = MpvTuning.generated(g["settings"]?.object, memory: 16 << 30).split(separator: "\n").map(String.init)
            #expect(Set(mine.map(plain)) == Set((g["lines"]?.array ?? []).compactMap(\.string).map(plain).filter { $0 != "cache=yes" }))
        }
        #expect(!MpvTuning.generated(["mpvExtraOptions": "brightness=5"]).contains("brightness"))
    }

    @Test func linesThatLoadScriptsAreNamed() {
        #expect(MpvTuning.risky("brightness=5\n--Script=/a.lua\nscripts=/b.lua\n# script=x\nload-script=/c") == ["Script", "scripts", "load-script"])
        // Never handed to mpv, so there is nothing to warn of.
        #expect(MpvTuning.risky("input-ipc-server=/tmp/x\ninput-conf=/a").isEmpty)
    }
}
