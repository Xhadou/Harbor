import AppKit
import HarborKit
import Network
import SwiftUI

/// Waits on this Mac for the browser to come back from Stremio's sign-in page with the account's key.
/// It listens to this Mac alone, and only while the page is open.
enum StremioBrowser {
    enum Failed: Error { case couldNotListen, tookTooLong }

    static func key(limit: Duration = .seconds(300), open: @MainActor (URL) -> Void) async throws -> String {
        let how = NWParameters.tcp
        how.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: how), queue = DispatchQueue(label: "harbor.stremio-return")
        let (keys, found) = AsyncStream<String>.makeStream(), (ports, ready) = AsyncStream<UInt16>.makeStream()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: if let p = listener.port?.rawValue { ready.yield(p) }
            case .failed, .cancelled: ready.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { c in
            c.start(queue: queue)
            c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let asked = StremioReturn.read(data.map { String(decoding: $0, as: UTF8.self) } ?? "")
                c.send(content: Data(StremioReturn.answer(asked).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    c.cancel()
                    if case .key(let k) = asked { found.yield(k) }
                })
            }
        }
        listener.start(queue: queue)
        defer { listener.cancel() }
        var port: UInt16?
        for await p in ports { port = p; break }
        guard let port else { throw Failed.couldNotListen }
        await open(StremioReturn.page(port: port))
        return try await withThrowingTaskGroup(of: String?.self) { g in
            g.addTask { for await k in keys { return k }; return nil }
            g.addTask { try await Task.sleep(for: limit); return nil }
            defer { g.cancelAll() }
            guard let k = try await g.next() ?? nil else { throw Task.isCancelled ? CancellationError() : Failed.tookTooLong }
            return k
        }
    }
}

/// Signing a profile in to Stremio: in the browser, which also takes Facebook and Apple accounts, or
/// with an address and a password here (auth-modal.tsx).
struct StremioSignIn: View {
    let model: AppModel
    let profile: Profile
    var done: () -> Void = {}
    @State private var email = ""
    @State private var password = ""
    @State private var browsing: Task<Void, Never>?
    @State private var busy = false
    @State private var error: String?
    @FocusState private var onEmail: Bool
    @FocusState private var onPassword: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Button(action: browse) {
                        HStack(spacing: 8) {
                            if browsing != nil { ProgressView().controlSize(.mini).environment(\.colorScheme, .light) }
                            Text(browsing == nil ? tr("Sign in with Stremio") : tr("Continue in your browser..."))
                            if browsing == nil { LineIcon.outside.image.resizable().frame(width: 13, height: 13) }
                        }
                    }
                    .buttonStyle(.settingMain).disabled(busy).allowsHitTesting(browsing == nil)
                    if browsing != nil { Button(tr("common.cancel")) { stop() }.buttonStyle(.setting).transition(.opacity) }
                }
                Text(tr("Opens Stremio in your browser. Works with email, Facebook, and Apple accounts.")).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GateLabel(text: tr("or use email")).padding(.top, 4)
            // Side by side, or one under another where the window is narrow.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { fields(210, 170); send }
                VStack(alignment: .leading, spacing: 10) { fields(260, 260); send }
            }
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            Button { NSWorkspace.shared.open(StremioReturn.register) } label: {
                HStack(spacing: 5) {
                    Text(tr("Don't have an account?"))
                    Text(tr("Create one")).foregroundStyle(Theme.inkMuted)
                    LineIcon.outside.image.resizable().frame(width: 11, height: 11)
                }
            }
            .buttonStyle(GateLinkStyle()).padding(.leading, -4)
        }
        .animation(Motion.quick, value: error)
        .animation(Motion.quick, value: browsing != nil)
        .onDisappear { browsing?.cancel() }
    }

    @ViewBuilder private func fields(_ first: CGFloat, _ second: CGFloat) -> some View {
        SettingField(placeholder: tr("Email"), text: $email, width: first, focus: $onEmail, submit: { onPassword = true }).textContentType(.username).accessibilityLabel(tr("Email"))
        SettingField(placeholder: tr("Password"), text: $password, secure: true, width: second, focus: $onPassword, submit: signIn).accessibilityLabel(tr("Password"))
    }

    private var send: some View {
        Button(busy ? tr("Checking…") : tr("Sign in"), action: signIn).buttonStyle(.setting).disabled(busy || browsing != nil || email.isEmpty || password.isEmpty)
    }

    private func signIn() {
        guard !busy, browsing == nil, !email.isEmpty, !password.isEmpty else { return }
        busy = true
        error = nil
        Task {
            error = await model.signInStremio(profile, email: email, password: password)
            busy = false
            if error == nil { password = ""; email = ""; leave(); done() }
        }
    }

    /// On its own: the form goes away as soon as the account is there, with the rest still being read.
    private func finish(_ key: String) {
        busy = true
        Task {
            error = await model.signInStremio(profile, key: key)
            busy = false
            #if !HARBOR_DRIVE
            NSApp.activate()
            #endif
            if error == nil { leave(); done() }
        }
    }

    private static func show(_ page: URL) {
        #if HARBOR_DRIVE
        // A driven test copy never opens Stremio's site.
        print("stremio page: \(page)"); fflush(stdout)
        #else
        NSWorkspace.shared.open(page)
        #endif
    }

    private func stop() { browsing?.cancel(); browsing = nil }

    private func browse() {
        error = nil
        browsing = Task {
            do {
                let key = try await StremioBrowser.key { Self.show($0) }
                finish(key)
            } catch is CancellationError {
                return
            } catch StremioBrowser.Failed.tookTooLong {
                error = tr("Timed out waiting for the browser. Try again.")
            } catch {
                self.error = tr("Something went wrong. Try again.")
            }
            browsing = nil
        }
    }
}

/// The same, over the page, for a profile that is signed in already.
struct StremioSignInDialog: View {
    let model: AppModel
    let profile: Profile
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Sign in to Stremio"), text: tr("Brings in your library, watchlist, and installed addons."))
            StremioSignIn(model: model, profile: profile, done: close)
            HStack { Spacer(); Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction) }
        }
        .frame(width: 540)
    }
}
