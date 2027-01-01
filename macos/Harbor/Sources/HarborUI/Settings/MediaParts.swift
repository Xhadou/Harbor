import AppKit
import HarborEngine
import HarborKit
import SwiftUI

// The Settings parts of playback that aren't plain rows.

/// One of a few, each a line with what it means; the picked one's ring is filled.
struct ChoicesPart: View {
    let model: AppModel
    let field: String
    let list: [SettingsChoice]

    var body: some View {
        let now = model.setting(field)?.text
        SettingLines {
            ForEach(list, id: \.value) { c in
                SettingLine(id: "\(field).\(c.value)", title: tr(c.label), desc: c.desc.map { tr($0) }, press: { model.change(field, .string(c.value)) }) {
                    Dot(on: now == c.value)
                } control: {
                    if let w = c.tag.map({ tr($0) }) ?? (c.recommended ? tr("Recommended") : nil) { Text(w).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle) }
                }
            }
        }
    }
}

struct NotePart: View {
    let text: String
    var body: some View {
        Label { Text(tr(text)) } icon: { NavigationMark("about", size: 16, fallback: "info.circle") }
            .font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
            .padding(.horizontal, 16).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.elevated, in: .rect(cornerRadius: 12))
    }
}

// MARK: Shaders

/// What the catalogue says of each pack (shader-catalog.ts, shaders-panel/stages.ts).
@MainActor
enum ShaderText {
    static let stages: [(label: String, packs: [String])] = [
        (trKey("Upscaling"), ["fsr", "nis", "sgsr"]),
        (trKey("Detail recovery"), ["ssimsuperres"]),
        (trKey("Color"), ["krig"]),
        (trKey("Sharpening"), ["adaptive-sharpen", "cas"]),
        (trKey("HDR tone-mapping"), ["hdr-toys"]),
    ]

    static func load(_ pack: String) -> String {
        switch pack {
        case "nnedi3": tr("Heavy on the graphics card.")
        case "fsrcnnx", "ssimsuperres", "krig", "hdr-toys": tr("Moderate load on the graphics card.")
        default: tr("Light on the graphics card.")
        }
    }

    static func applies(_ pack: String) -> String {
        switch pack {
        case "ravu": tr("Applies to anime when you play it.")
        case "hdr-toys": tr("Applies only to HDR sources when you play them.")
        default: tr("Applies when you play something. Only visibly changes the picture when the video is being scaled.")
        }
    }

    static let variants: [String: [(id: String, label: String, sub: String)]] = [
        "fsrcnnx": [("hq", trKey("High quality"), trKey("16-0-4-1. The reference variant, heaviest on the GPU.")), ("light", trKey("Light"), trKey("8-0-4-1. Half the passes, kinder to weaker cards."))],
        "ravu": [("r3", trKey("Radius 3"), trKey("The balanced default.")), ("r4", trKey("Radius 4"), trKey("Sharpest, heaviest.")), ("r2", trKey("Radius 2"), trKey("Lightest, for weaker cards."))],
        "nnedi3": [("nns32", trKey("32 neurons"), trKey("The practical default.")), ("nns64", trKey("64 neurons"), trKey("Sharper, heavier.")),
                   ("nns128", trKey("128 neurons"), trKey("Reference quality, very heavy."))],
    ]
}

struct ShaderPacksPart: View {
    let model: AppModel
    let ids: [String]

    var body: some View {
        let desk = model.extras.shaders
        SettingLines {
            ForEach(ShaderPack.all.filter { ids.contains($0.id) }) { pack in
                let state = model.setting("playerShaders")?[pack.id]
                let on = state?["enabled"]?.looseBool ?? false, busy = desk.busy.contains(pack.id)
                let rests = pack.id == "hdr-toys" && model.flag("playerHdrToSdr")
                SettingLine(id: "shader.\(pack.id)", title: tr(pack.name), desc: words(pack.id, desk, rests: rests), press: { turn(pack.id, !on) }, step: { turn(pack.id, $0 > 0) }) {
                    HStack(spacing: 12) {
                        if busy { ProgressView().controlSize(.small).tint(Theme.ink) }
                        WhiteSwitch(on: on) { turn(pack.id, !on) }
                    }
                }
                .disabled(busy)
                if DemoPictures.has(pack.id) { BeforeAfter(pack: pack.id) }
                if on, let variants = ShaderText.variants[pack.id] {
                    let now = variants.first { $0.id == state?["variant"]?.string } ?? variants[0]
                    SettingLine(id: "shader.\(pack.id).variant", title: tr("Variant"), desc: tr(now.sub)) {
                        Segments(options: variants.map { ($0.id, tr($0.label)) }, picked: now.id) { put(pack.id, ["variant": .string($0)]) }
                    }
                }
            }
        }
        .animation(Motion.quick, value: ids.map { model.setting("playerShaders")?[$0]?["enabled"] == true })
        .animation(Motion.quick, value: desk.busy)
    }

    private func words(_ id: String, _ desk: ShaderDesk, rests: Bool) -> String {
        if desk.busy.contains(id) { return tr("Downloading…") }
        if desk.failed.contains(id) { return tr("Download failed. Check your connection and try again.") }
        if rests { return tr("Loaf's built-in HDR to SDR conversion is on. Turn it off in Video tuning to use this instead. Running both double-processes the picture.") }
        let words = ShaderText.load(id) + " " + ShaderText.applies(id)
        return id == "hdr-toys" ? words + "\n" + tr("Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.") : words
    }

    private func turn(_ id: String, _ on: Bool) {
        let have = model.setting("playerShaders")?[id]?["dir"]?.string ?? ""
        if !on || !have.isEmpty { return put(id, ["enabled": .bool(on)]) }
        Task { if let folder = await model.extras.shaders.fetch(id) { put(id, ["enabled": true, "dir": .string(folder)]) } }
    }

    private func put(_ id: String, _ values: [String: JSON]) {
        var all = model.setting("playerShaders")?.object ?? JSON.Object(), one = all[id]?.object ?? JSON.Object([("enabled", false)])
        for (k, v) in values { one[k] = v }
        all[id] = .object(one)
        model.change("playerShaders", .object(all))
    }
}

/// Anime4K's presets once its files are here, and what fetches them before.
struct Anime4KPart: View {
    let model: AppModel

    var body: some View {
        let desk = model.extras.shaders, busy = desk.busy.contains("anime4k"), here = model.setting("playerAnime4kFolder")?.string?.isEmpty == false
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("GPU shaders that sharpen lines and clean up gradients on anime as it plays. Pick a mode, Loaf handles the shaders."))
                .font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
            BeforeAfter(pack: "anime4k").padding(.horizontal, -14)
            if desk.failed.contains("anime4k") {
                Text(tr("Download failed. Check your connection and try again.")).font(.system(size: 13.5)).foregroundStyle(Theme.danger)
            }
            if here {
                Segments(options: [("hq", tr("Quality")), ("fast", tr("Performance"))], picked: model.setting("playerAnime4kTier")?.string) { model.change("playerAnime4kTier", .string($0)) }
                ChoicesPart(model: model, field: "playerAnime4kMode", list: Self.modes)
                Button(busy ? tr("Updating…") : tr("Re-download")) { model.fetchAnime4K(again: true) }.buttonStyle(.setting).disabled(busy)
            } else {
                HStack(spacing: 12) {
                    Button(busy ? tr("Downloading shaders…") : tr("Set up Anime4K")) { model.fetchAnime4K() }.buttonStyle(.settingMain).disabled(busy)
                    if busy { ProgressView().controlSize(.small).tint(Theme.ink) }
                }
                Text(tr("One-time setup downloads the shader pack (about 1 MB) into Loaf. No files to hunt down.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
        }
        .animation(Motion.quick, value: here)
        .animation(Motion.quick, value: busy)
    }

    private static let modes = [
        SettingsChoice(value: "A", label: trKey("Mode A"), desc: trKey("Restore + upscale. The best all-rounder for most anime.")),
        SettingsChoice(value: "B", label: trKey("Mode B"), desc: trKey("Softer restore. Kinder to compressed or noisy sources.")),
        SettingsChoice(value: "C", label: trKey("Mode C"), desc: trKey("Denoise + upscale. Lightest, cleanest on already-sharp video.")),
        SettingsChoice(value: "AA", label: trKey("Mode A+A"), desc: trKey("Double restore. Sharpest detail, for high-quality sources.")),
        SettingsChoice(value: "BB", label: trKey("Mode B+B"), desc: trKey("Double soft restore. For heavy compression artifacts.")),
        SettingsChoice(value: "CA", label: trKey("Mode C+A"), desc: trKey("Denoise then restore. Balanced cleanup and detail.")),
    ]
}

// MARK: P2P

/// How the torrent engine stands, and what mends it (local-engine-section.tsx).
struct TorrentEnginePart: View {
    let model: AppModel
    @State private var status: TorrentEngine.Status?
    @State private var busy: String?

    var body: some View {
        let bad = status?.lastError != nil, up = status?.ready == true
        SettingLines {
            SettingLine(id: "p2p.status", title: tr("Engine status"), desc: words) {
                HStack(spacing: 7) {
                    Circle().fill(bad ? Theme.danger : up ? Theme.success : Theme.inkSubtle).frame(width: 7, height: 7)
                    Text(bad ? tr("Error") : up ? tr("Running") : tr("Stopped")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                }
            }
            if bad {
                NotePart(text: trKey("If streams stop loading, hit Clear & restart below to wipe the engine and start it fresh on a new port.")).transition(.opacity)
            }
            if Engine.shared.isRunning, !model.flag("torrentsDisabled") {
                SettingLine(id: "p2p.restart", title: tr("Restart engine"), desc: tr("Stops and starts the engine. Cached stream files are kept.")) {
                    Button(busy == "restart" ? tr("Restarting") : tr("Restart engine")) { go("restart") { try await $0.restart() } }.buttonStyle(.setting).disabled(busy != nil)
                }
                SettingLine(id: "p2p.clear", title: tr("Clear & restart"), desc: tr("Wipes engine data and starts fresh on a new port.")) {
                    Button(busy == "clear" ? tr("Clearing") : tr("Clear & restart")) {
                        model.center.confirm(tr("Clear & restart"), tr("Cached stream files and the DHT cache are deleted. The next stream starts from scratch."), tr("Clear & restart")) {
                            go("clear") { try await $0.reset() }
                        }
                    }
                    .buttonStyle(.settingDanger).disabled(busy != nil)
                }
            }
            EngineTestLines(model: model, busy: $busy)
        }
        .animation(Motion.quick, value: up)
        .animation(Motion.quick, value: bad)
        .task {
            while !Task.isCancelled {
                // Asked only while it is up: looking at Settings starts nothing.
                let now = Engine.shared.isRunning && !model.flag("torrentsDisabled") ? try? await Engine.shared.torrents.status() : nil
                if now != status { status = now }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var words: String {
        guard let s = status, s.ready else { return s(status) }
        return ["\(tr("Port")) \(s.port.map(String.init) ?? tr("n/a"))", "\(tr("Active transfers")) \(s.activeTorrents)", "\(tr("DHT")) \(s.dhtNodes) \(tr("nodes"))"].joined(separator: " · ")
    }

    private func s(_ s: TorrentEngine.Status?) -> String { s?.lastError ?? tr("Live state of Loaf's own P2P engine on this machine.") }

    private func go(_ what: String, _ run: @escaping (TorrentEngine) async throws -> TorrentEngine.Status) {
        busy = what
        Task {
            if let now = try? await run(Engine.shared.torrents) { status = now }
            busy = nil
        }
    }
}

// MARK: Relay

/// Which relay Watch Together goes through (relay-panel.tsx). Setting one up on Cloudflare stays in
/// the released app.
struct RelayPart: View {
    let model: AppModel
    @State private var testing = false
    @State private var works: Bool?

    var body: some View {
        let relay = model.extras.party.relay
        SettingLines {
            if relay.isEmpty {
                SettingLine(id: "relay.public", title: tr("Loaf's public relay"), desc: tr("A relay we run. Nothing to set up, and it stays current on its own.")) {
                    Button(tr("Use Loaf's public relay")) { put(RoomSettings.publicRelay) }.buttonStyle(.settingMain)
                }
                SettingLine(id: "relay.own", title: tr("Use an existing relay"), desc: tr("Paste a wss:// URL that a friend or your community shared with you.")) {
                    Button(tr("Enter URL")) { type("") }.buttonStyle(.setting)
                }
            } else {
                SettingLine(id: "relay.now", title: relay == RoomSettings.publicRelay ? tr("Loaf's public relay") : tr("Connected to relay"), desc: URLComponents(string: relay)?.host ?? relay) {
                    HStack(spacing: 8) {
                        Button(tr("Change")) { type(relay) }.buttonStyle(.setting)
                        Button(tr("Forget")) { put("") }.buttonStyle(.settingDanger)
                    }
                }
                SettingLine(id: "relay.test", title: tr("Test connection"), desc: result ?? tr("Pings your Worker at /health to confirm it's reachable from this device.")) {
                    Button(testing ? tr("Testing…") : tr("Run test")) { test(relay) }.buttonStyle(.setting).disabled(testing)
                }
            }
        }
        .animation(Motion.quick, value: relay)
        .onChange(of: relay) { works = nil }
    }

    private var result: String? { works.map { $0 ? tr("Relay verified end-to-end") : tr("Relay test failed") } }

    private func put(_ url: String) { model.change("togetherRelayUrl", .string(url)) }

    private func type(_ now: String) {
        model.center.ask { close in
            NameDialog(title: tr("Enter an existing relay URL:"), placeholder: "wss://your-relay.workers.dev", text: now, action: tr("common.save"), go: { typed in
                let url = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                guard ["ws", "wss"].contains(URLComponents(string: url)?.scheme ?? "") else { model.center.say(tr("Relay test failed"), bad: true); return }
                put(url)
            }, close: close)
        }
    }

    private func test(_ relay: String) {
        testing = true
        Task {
            works = await RoomFailure.healthy(relay)
            testing = false
        }
    }
}
