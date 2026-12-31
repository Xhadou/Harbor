import Darwin
import Foundation
import Security

/// Turns a downloaded archive into the installed app. Every check comes before the first change to
/// the app, and the change itself is one exchange of two folders.
public struct UpdateInstaller: Sendable {
    /// The app that is running.
    public var app: URL
    public var current: String
    public var bundleId: String

    public init(app: URL, current: String, bundleId: String) { self.app = app; self.current = current; self.bundleId = bundleId }

    /// What the archive is wanted for: the next version, or an earlier one somebody chose.
    public enum Aim: Sendable {
        case update, back

        func takes(_ new: UpdateVersion, over mine: UpdateVersion) -> Bool {
            switch self { case .update: mine < new; case .back: new < mine }
        }
    }

    /// An app checked and ready, on the installed one's own disk.
    public struct Ready: Sendable {
        public let app: URL
        /// Holds it, and after `install` the version before; to be deleted once Loaf has quit.
        public let folder: URL
    }

    /// Whether the app can be replaced where it is, asked before anything is fetched.
    public func checkPlace() throws(UpdateFailure) {
        let path = app.path(percentEncoded: false)
        // macOS runs an app opened from a download or a disk image from a read-only copy.
        if path.contains("/AppTranslocation/") || access(path, W_OK) != 0 || access(app.appending(path: "Contents").path(percentEncoded: false), W_OK) != 0 { throw .place }
    }

    /// Fetches the archive, checks its signature against `key` and prepares it. `checking`: all of it is here.
    public func fetch(_ archive: UpdateRelease.Archive, key: String, version: String, for aim: Aim, to file: URL,
                      tell: @escaping @Sendable (UpdateDownload.Progress) -> Void, checking: @Sendable () async -> Void) async throws -> Ready {
        defer { try? FileManager.default.removeItem(at: file) }
        let shown = Locked(ContinuousClock.now)
        _ = try await UpdateDownload.fetch(archive.url, to: file) { progress in
            // It reports far more often than anything is drawn.
            let due = shown.withLock { last in
                let now = ContinuousClock.now
                guard now - last > .milliseconds(80) || progress.received == progress.total else { return false }
                last = now
                return true
            }
            if due { tell(progress) }
        }
        await checking()
        let genuine = await Task.detached(priority: .userInitiated) { (try? Minisign(publicKey: key).check(file, signature: archive.signature)) != nil }.value
        guard genuine else { throw UpdateFailure.notGenuine }
        return try await prepare(file, version: version, for: aim)
    }

    /// Unpacks `archive`, whose signature is good, and checks that it holds `version` of this app.
    /// The version in the feed is not signed, so an old archive under a new number stops here.
    public func prepare(_ archive: URL, version: String, for aim: Aim = .update) async throws -> Ready {
        try checkPlace()
        let folder: URL
        do { folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) } catch { throw UpdateFailure.place }
        do {
            guard try await Self.run("/usr/bin/tar", ["-xzf", archive.path(percentEncoded: false), "-C", folder.path(percentEncoded: false)]) == 0 else {
                throw UpdateFailure.install("tar")
            }
            let found = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "app" }
            guard found.count == 1, let new = found.first else { throw UpdateFailure.notGenuine }
            try check(new, version: version, aim)
            return Ready(app: new, folder: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func check(_ bundle: URL, version: String, _ aim: Aim) throws {
        let plist = try? Data(contentsOf: bundle.appending(path: "Contents/Info.plist"))
        guard let info = plist.flatMap({ try? PropertyListSerialization.propertyList(from: $0, format: nil) }) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleId, info["HarborEdition"] as? String == "swift",
              let theirs = info["CFBundleShortVersionString"] as? String, theirs == version,
              let new = UpdateVersion(theirs), let mine = UpdateVersion(current), aim.takes(new, over: mine) else { throw UpdateFailure.notGenuine }
        if let needs = info["LSMinimumSystemVersion"] as? String {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            if [v.majorVersion, v.minorVersion, v.patchVersion].lexicographicallyPrecedes(needs.split(separator: ".").compactMap { Int($0) }) {
                throw UpdateFailure.system(needs)
            }
        }
        var code: SecStaticCode?
        let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, strict, nil) == errSecSuccess else { throw UpdateFailure.notGenuine }
    }

    /// Puts the new version in the installed app's own folder. The folder itself stays, because the
    /// Dock knows an app by it: a new one there would leave the pinned icon on the old copy. Done once
    /// more, it puts the version before back.
    public func install(_ ready: Ready) throws(UpdateFailure) {
        let new = ready.app.appending(path: "Contents").path(percentEncoded: false), old = app.appending(path: "Contents").path(percentEncoded: false)
        guard renamex_np(new, old, UInt32(RENAME_SWAP)) == 0 else {
            let why = errno
            throw why == EACCES || why == EPERM || why == EROFS ? .place : .install(String(cString: strerror(why)))
        }
        // LaunchServices reads an app's Info.plist again when its folder has changed.
        utimes(app.path(percentEncoded: false), nil)
    }

    /// What it was called before: Harbor, and at first Harbor Mac, beside the original project's Harbor.
    var newName: URL? {
        ["Harbor.app", "Harbor Mac.app"].contains(app.lastPathComponent) ? app.deletingLastPathComponent().appending(path: "Loaf.app", directoryHint: .notDirectory) : nil
    }

    /// The version before put this one in place under the name it had itself: once the app has quit, it goes by its own.
    public func takeNewName(after pid: Int32 = getpid()) {
        guard let newName, !FileManager.default.fileExists(atPath: newName.path(percentEncoded: false)), (try? checkPlace()) != nil else { return }
        try? reopening(after: pid, clearing: nil, renames: true, environment: [:], with: "/usr/bin/true").run()
    }

    /// Opens the app again once this process has ended, and deletes the version before. `renames`: called
    /// `Harbor.app`, it is `Loaf.app` from then on, unless there is one of that name. `environment`: a test
    /// build's switches, which it would lose otherwise.
    public func relaunch(after pid: Int32 = getpid(), clearing folder: URL?, renames: Bool = false, environment: [String: String] = [:]) throws {
        try reopening(after: pid, clearing: folder, renames: renames, environment: environment).run()
    }

    func reopening(after pid: Int32, clearing folder: URL?, renames: Bool, environment: [String: String], with open: String = "/usr/bin/open") -> Process {
        let helper = Process()
        helper.executableURL = URL(filePath: "/bin/sh")
        helper.arguments = [
            "-c", #"""
            while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done
            [ -n "$3" ] && /bin/rm -rf "$3"
            app="${2%/}"; new="$4"; open="$5"; shift 5
            [ -n "$new" ] && [ ! -e "$new" ] && [ ! -L "$new" ] && /bin/mv "$app" "$new" 2>/dev/null && app="$new"
            exec "$open" "$@" "$app"
            """#, "harbor-relaunch",
            String(pid), app.path(percentEncoded: false), folder?.path(percentEncoded: false) ?? "",
            renames ? newName?.path(percentEncoded: false) ?? "" : "", open,
        ] + environment.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        return helper
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return try await withCheckedThrowingContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { process.terminationHandler = nil; done.resume(throwing: error) }
        }
    }
}
