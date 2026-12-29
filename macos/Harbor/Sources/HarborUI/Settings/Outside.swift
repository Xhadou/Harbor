import AuthenticationServices
import CryptoKit
import HarborKit
import Synchronization

/// Requests to Stremio and the trackers. `HARBOR_DEV_OUTSIDE` sends them to a stand-in instead
/// (`https://host/path` becomes `<stand-in>/host/path`), so a test never reaches a real account.
struct OutsideHTTP: HTTPClient {
    private let standIn: String?
    private let real: HTTPClient

    init(_ environment: [String: String], over real: HTTPClient = URLSessionHTTP()) {
        standIn = environment["HARBOR_DEV_OUTSIDE"].flatMap { $0.isEmpty ? nil : $0 }
        self.real = real
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let standIn else { return try await real.send(request) }
        var r = request
        r.url = standIn + "/" + request.url.replacing("https://", with: "")
        return try await real.send(r)
    }
}

/// Carries tracker sign-ins and each profile's choices between this Mac and the profiles' vaults.
final class SigninSync: Sendable {
    private let vault: Vault
    private let held = Mutex<Trackers?>(nil)
    /// Profiles whose sign-ins found the phone locked on their way.
    private let unsent = Mutex<Set<String>>([])

    init(vault: Vault) { self.vault = vault }

    var trackers: Trackers? {
        get { held.withLock { $0 } }
        set { held.withLock { $0 = newValue } }
    }

    func send(_ profile: String) { Task { await write(profile) } }

    func merge(_ profiles: [Profile]) async {
        guard let trackers else { return }
        for p in profiles {
            let newer = await trackers.merge(p.syncId, incoming: vault.signins(p.syncId), incomingChoices: vault.sources(p.syncId))
            if newer { await write(p.syncId) }
        }
    }

    /// Sends what found the phone locked. True when nothing of it is left.
    func sendWaiting() async -> Bool {
        for p in unsent.withLock({ all in defer { all = [] }; return all }) { await write(p, again: true) }
        return unsent.withLock(\.isEmpty)
    }

    private func write(_ profile: String, again: Bool = false) async {
        guard let trackers else { return }
        let mine = await trackers.entries(profile), choices = await trackers.choicesOf(profile)
        do { _ = try await vault.writeSignins(profile, mine: mine, choices: choices) } catch {
            log.warning("sign-ins not sent")
            if isPhoneLocked(error) || again && mayPassLater(error) { unsent.withLock { _ = $0.insert(profile) } }
        }
    }
}

/// How a profile stands with one tracker.
struct Connection: Equatable {
    /// It uses its own, rather than the primary profile's.
    var own: Bool
    var connected: Bool
    var name: String?
    /// When it was signed in to, in ms.
    var since: Int?
    /// Out only because its token was refused: what is watched waits for the next one.
    var lost = false
    var listens: Bool { connected || lost }
}

/// MyAnimeList and AniList are signed in to on their own pages.
@MainActor
enum BrowserSignIn {
    /// This build's MyAnimeList app; without one MyAnimeList can't be connected here.
    nonisolated static var malClientId: String { Bundle.main.object(forInfoDictionaryKey: "HarborMalClientId") as? String ?? "" }
    static let aniListPage = URL(string: "https://anilist.co/api/v2/oauth/authorize?client_id=59748&response_type=token")!

    /// A stand-in takes the calls: its test must not open anybody's real page.
    static func open(_ page: URL) { if !standsIn { System.open(page) } }
    private static var standsIn: Bool { HarborEnvironment.current["HARBOR_DEV_OUTSIDE"]?.isEmpty == false }

    /// One try at MyAnimeList: its page, and what turns the code it gives into tokens.
    struct Mal {
        private let verifier = SymmetricKey(size: .init(bitCount: 384)).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        private let state = UUID().uuidString

        private var page: URL {
            var page = URLComponents(string: "https://myanimelist.net/v1/oauth2/authorize")!
            page.queryItems = [
                .init(name: "response_type", value: "code"), .init(name: "client_id", value: malClientId),
                .init(name: "code_challenge", value: verifier), .init(name: "code_challenge_method", value: "plain"),
                .init(name: "state", value: state), .init(name: "redirect_uri", value: "harbor-mac://mal"),
            ]
            return page.url!
        }

        /// The code the page handed back by itself; nil when it was closed, or never came back.
        @MainActor func ask() async -> String? {
            guard !standsIn, let back = try? await sheet(page, scheme: "harbor-mac") else { return nil }
            let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard items.first(where: { $0.name == "state" })?.value == state else { return nil }
            return items.first { $0.name == "code" }?.value
        }

        /// MyAnimeList's answer (its tokens); empty when it said no.
        func tokens(_ code: String, _ http: HTTPClient) async throws -> [String: String] {
            var form = URLComponents()
            form.queryItems = [
                .init(name: "client_id", value: malClientId), .init(name: "grant_type", value: "authorization_code"), .init(name: "code", value: code),
                .init(name: "code_verifier", value: verifier), .init(name: "redirect_uri", value: "harbor-mac://mal"),
            ]
            let answer = try await http.send(HTTPRequest(
                "POST", "https://myanimelist.net/v1/oauth2/token", headers: ["Content-Type": "application/x-www-form-urlencoded"],
                body: Data((form.percentEncodedQuery ?? "").utf8)))
            guard answer.ok, let o = answer.json?.object else { return [:] }
            var out: [String: String] = [:]
            for key in ["access_token", "refresh_token"] { out[key] = o[key]?.text }
            out["expires_at"] = o["expires_in"]?.looseInt.map { String(nowMs() / 1000 + $0) }
            return out
        }
    }

    /// The page isn't needed any more: the code was pasted, or the question closed.
    static func putAway() { anchor.session?.cancel(); anchor.session = nil }

    /// AniList gives its token in a page's address, which the viewer copies: the address, or the token alone.
    nonisolated static func aniListToken(_ pasted: String) -> [String: String] {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hash = text.firstIndex(of: "#") else { return ["access_token": text.replacing("access_token=", with: "")] }
        var parts = URLComponents()
        parts.percentEncodedQuery = String(text[text.index(after: hash)...])
        var out: [String: String] = [:]
        for item in parts.queryItems ?? [] { out[item.name] = item.value }
        if let seconds = out["expires_in"].flatMap({ Int($0) }) { out["expires_at"] = String(nowMs() / 1000 + seconds) }
        return out
    }

    private static let anchor = Anchor()

    private static func sheet(_ url: URL, scheme: String) async throws -> URL? {
        #if targetEnvironment(simulator)
        return nil // SafariViewService crashes there (the phone's `SafariOnly`).
        #else
        return try await withCheckedThrowingContinuation { done in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { back, error in
                if let back {
                    done.resume(returning: back)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    done.resume(returning: nil)
                } else {
                    done.resume(throwing: error ?? CancellationError())
                }
            }
            session.presentationContextProvider = anchor
            session.prefersEphemeralWebBrowserSession = System.signsInAnew
            anchor.session = session
            session.start()
        }
        #endif
    }

    @MainActor private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        var session: ASWebAuthenticationSession?
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            System.signInWindow
        }
    }
}
