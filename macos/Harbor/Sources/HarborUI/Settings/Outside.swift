import AppKit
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

    private func write(_ profile: String) async {
        guard let trackers else { return }
        let mine = await trackers.entries(profile), choices = await trackers.choicesOf(profile)
        do { _ = try await vault.writeSignins(profile, mine: mine, choices: choices) } catch { log.warning("sign-ins not sent") }
    }
}

/// How a profile stands with one tracker.
struct Connection: Equatable {
    /// It uses its own, rather than the primary profile's.
    var own: Bool
    var connected: Bool
    var name: String?
}

/// MyAnimeList and AniList are signed in to on their own pages.
@MainActor
enum BrowserSignIn {
    /// This build's MyAnimeList app; without one MyAnimeList can't be connected here.
    nonisolated static var malClientId: String { Bundle.main.object(forInfoDictionaryKey: "HarborMalClientId") as? String ?? "" }
    static let aniListPage = URL(string: "https://anilist.co/api/v2/oauth/authorize?client_id=59748&response_type=token")!

    /// MyAnimeList's answer (its tokens), or nil when the sheet was closed.
    static func mal(_ http: HTTPClient) async throws -> [String: String]? {
        let bytes = SymmetricKey(size: .init(bitCount: 384)).withUnsafeBytes { Data($0) }
        let verifier = bytes.map { String(format: "%02x", $0) }.joined()
        let state = UUID().uuidString
        var page = URLComponents(string: "https://myanimelist.net/v1/oauth2/authorize")!
        page.queryItems = [
            .init(name: "response_type", value: "code"), .init(name: "client_id", value: malClientId),
            .init(name: "code_challenge", value: verifier), .init(name: "code_challenge_method", value: "plain"),
            .init(name: "state", value: state), .init(name: "redirect_uri", value: "harbor-mac://mal"),
        ]
        guard let back = try await sheet(page.url!, scheme: "harbor-mac") else { return nil }
        let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state, let code = items.first(where: { $0.name == "code" })?.value else { return [:] }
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
        try await withCheckedThrowingContinuation { done in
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
            anchor.session = session
            session.start()
        }
    }

    @MainActor private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        var session: ASWebAuthenticationSession?
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            NSApp.windows.first { $0.identifier?.rawValue == "main" } ?? ASPresentationAnchor()
        }
    }
}
