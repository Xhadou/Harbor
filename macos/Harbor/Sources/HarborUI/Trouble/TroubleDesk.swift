import AppKit
import CHarborCrash
import HarborKit
import HarborPlayer
import Observation
import OSLog
import SwiftUI

/// What goes wrong: the last run's crash, what a report says about this app, and its logs.
@MainActor
@Observable
public final class TroubleDesk {
    public static let shared = TroubleDesk()

    /// The last run ended in a crash, and its page is up.
    private(set) var crash: CrashReport?
    private(set) var crashTime = Date.now
    private(set) var sending = Sending.no
    /// The last film's log, which may still have lines to write.
    @ObservationIgnored private var log: PlayerLog?

    enum Sending: Equatable { case no, going, sent(String), failed(String) }

    /// Reads what the last run left and watches this one, before anything else is built.
    public static func begin() {
        let file = CrashReport.file(in: AppPaths.support)
        shared.crash = CrashReport.take(from: file)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let head = "version: \(AppModel.version)\nplatform: macOS \(osVersion) \(machine)\nimage: \(Bundle.main.executableURL?.lastPathComponent ?? "Harbor")\n"
        harbor_crash_watch(file.path, head)
        NSSetUncaughtExceptionHandler { e in harbor_crash_note("\(e.name.rawValue): \(e.reason ?? "")") }
    }

    func playerLog() -> PlayerLog {
        let l = PlayerLog(Self.logFile)
        log = l
        return l
    }

    /// What the player that is on has said so far.
    var heard: [PlayerLog.Said] { log?.heard ?? [] }

    /// Everything mpv said during the last film; nil before there was one.
    func playerLogText() async -> String? { await PlayerLog.text(of: Self.logFile, latest: log) }
    private static var logFile: URL { AppPaths.support.appending(path: PlayerLog.name) }

    // MARK: The crash page

    static let crashTitle = trKey("Previous native crash")
    static let crashWords = trKey("Sorry, Harbor crashed the last time it was running. You can review the details and choose whether to send a report.")

    func putAwayCrash(reduce: Bool) { withAnimation(reduce ? Motion.reduced : Motion.quick) { crash = nil } }

    func sendCrash(_ model: AppModel) {
        guard let crash else { return }
        switch sending { case .going, .sent: return; default: break }
        withAnimation(Motion.quick) { sending = .going }
        Task {
            let said = Self.about(model), end: Sending
            do {
                end = .sent(try await BugReport.send(crash, title: Self.crashTitle, message: Self.crashWords, said, to: HarborEnvironment.serviceURL(model.environment)))
            } catch { end = .failed((error as? BugReport.Refused).map { tr($0.message) } ?? tr("Couldn't reach Harbor. Check your connection and try again.")) }
            withAnimation(Motion.quick) { sending = end }
        }
    }

    // MARK: What a report says of this app

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private static var machine: String {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }

    static func about(_ model: AppModel) -> BugReport.Diagnostics {
        let size = NSApp.windows.first { $0.identifier?.rawValue == "main" }?.contentView?.bounds.size ?? .zero
        return .init(version: AppModel.version, osVersion: osVersion, window: "\(Int(size.width))x\(Int(size.height))", locale: Locale.current.identifier(.bcp47).components(separatedBy: "-u-")[0])
    }

    /// The above with which services are set up: how many, never whose.
    static func inFull(_ model: AppModel) async -> BugReport.Diagnostics {
        var d = about(model)
        d.flags.region = model.setting("region")?.string ?? ""
        d.flags.hasTmdb = await model.keyInUse("tmdbKey") != nil
        d.flags.hasRpdb = await model.keyInUse("rpdbKey") != nil
        d.flags.hasStremio = model.activeKey != nil
        d.flags.debridCount = await model.extras.debrids.current().services.count
        d.flags.addonCount = model.addons.count
        if let p = model.active?.syncId {
            d.flags.hasTrakt = await model.trackers.session(p, .trakt) != nil
            d.flags.iptvCount = await model.trackers.playlists(p).count
        }
        d.player = await Task.detached(priority: .utility) { MPVCore.version }.value
        return d
    }

    /// What this run wrote down as gone wrong, the last 20. Reading it takes the system seconds.
    static func problems() async -> [BugReport.Diagnostics.Problem] {
        let own = [AppPaths.bundleId, "Harbor"]
        return await Task.detached(priority: .utility) {
            guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
                  let all = try? store.getEntries(matching: NSPredicate(format: "subsystem IN %@", own)) else { return [] }
            return all.compactMap { $0 as? OSLogEntryLog }.filter { $0.level == .error || $0.level == .fault }.suffix(20)
                .map { .init(at: Int($0.date.timeIntervalSince1970 * 1000), text: $0.composedMessage, from: $0.category) }
        }.value
    }

    // MARK: The request log

    static func requestLog() -> String {
        RequestLog.shared.text(version: AppModel.version, os: "macOS \(osVersion)", memory: memory.map { "harbor \($0 / 1_048_576) MB" } ?? "not available")
    }

    /// What Activity Monitor calls the app's memory.
    private static var memory: UInt64? {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return ok == KERN_SUCCESS ? info.phys_footprint : nil
    }
}
