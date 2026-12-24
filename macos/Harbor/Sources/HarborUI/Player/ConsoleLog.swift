import Foundation
import HarborKit
import HarborPlayer
import Observation

/// What mpv said, and what it was asked. Everything goes through `redacted` before it is kept.
@MainActor
@Observable
final class ConsoleLog {
    struct Line: Identifiable {
        let id: Int
        let time: Date
        let level: String
        let from: String
        let text: String
        /// Written here, not said by mpv.
        var own = false
        var problem: Bool { ["fatal", "error", "warn"].contains(level) }
    }

    private(set) var lines: [Line] = []
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var asked: [String] = []
    @ObservationIgnored private var place = 0

    /// Lines before this were cleared away.
    @ObservationIgnored private var cleared = Date.distantPast

    /// The console opens with all that was said since the film began; until then only the warnings came here.
    func open(with said: [PlayerLog.Said]) {
        let mine = lines.filter(\.own)
        let theirs = said.filter { $0.time > cleared }.map { s -> (Date, String, String, String, Bool) in
            (s.time, s.level, s.from, redacted(s.text.trimmingCharacters(in: .whitespacesAndNewlines)), false)
        }.filter { !$0.3.isEmpty }
        let all = (mine.map { ($0.time, $0.level, $0.from, $0.text, true) } + theirs).sorted { $0.0 < $1.0 }.suffix(500)
        lines = all.map { count += 1; return Line(id: count, time: $0.0, level: $0.1, from: $0.2, text: $0.3, own: $0.4) }
    }

    func add(_ level: String, _ from: String, _ text: String, own: Bool = false) {
        let text = redacted(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { return }
        count += 1
        lines.append(Line(id: count, time: Date(), level: level, from: from, text: text, own: own))
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
    }

    func clear() { lines = []; cleared = Date() }

    func remember(_ line: String) { if asked.last != line { asked.append(line) }; place = asked.count }

    /// The line asked before or after the one shown.
    func step(_ by: Int) -> String? {
        guard !asked.isEmpty else { return nil }
        place = min(max(place + by, 0), asked.count)
        return place < asked.count ? asked[place] : ""
    }

    func run(_ text: String, on player: Player) {
        remember(text)
        add("ask", ">", text, own: true)
        guard let line = ConsoleLine(text) else { add("error", "", tr("Not a command. Type help for examples."), own: true); return }
        Task {
            @MainActor func said(_ name: String) async { add("info", "", "\(name) = \(await player.property(name) ?? "—")", own: true) }
            @MainActor func wrote(_ name: String, _ value: String) async { if let why = await player.write(name, value) { add("error", "", why, own: true) } else { await said(name) } }
            switch line {
            case .clear: clear()
            case .help: ConsoleLine.examples.forEach { add("info", "", $0, own: true) }
            case .get(let name): await said(name)
            case .set(let name, let value): await wrote(name, value)
            case .add(let name, let by):
                let now = Double(await player.property(name) ?? "") ?? 0
                await wrote(name, String(format: "%g", now + by))
            case .cycle(let name): if let why = await player.run(["cycle", name]) { add("error", "", why, own: true) } else { await said(name) }
            case .command(let args): add(await player.run(args).map { _ in "error" } ?? "info", "", await player.property("idle-active") == nil ? "—" : "ok", own: true)
            }
        }
    }
}
