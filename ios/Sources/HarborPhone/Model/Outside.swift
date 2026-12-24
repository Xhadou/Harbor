import Foundation
import HarborKit

/// Requests to Stremio. `HARBOR_DEV_OUTSIDE` sends them to a stand-in, as on the Mac, so a test
/// never reaches a real account.
struct OutsideHTTP: HTTPClient {
    private let standIn: String?
    private let real: HTTPClient = URLSessionHTTP()

    init(_ environment: [String: String]) { standIn = environment["HARBOR_DEV_OUTSIDE"].flatMap { $0.isEmpty ? nil : $0 } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let standIn else { return try await real.send(request) }
        var r = request
        r.url = standIn + "/" + request.url.replacing("https://", with: "")
        return try await real.send(r)
    }
}

/// Test runs only (a released build has none of these switches, see HarborEnvironment): signs in by
/// itself, makes the account where it is new, picks a profile and gives it addons.
extension PhoneModel {
    func devSignIn() async {
        guard let name = environment["HARBOR_DEV_USER"], let word = environment["HARBOR_DEV_PASSWORD"], environment[HarborEnvironment.serviceVariable] != nil else { return }
        if phase == .signIn, await signIn(name, word) != nil {
            let settings = VaultProfileSettings(vault: vault, local: store)
            let made = await AccountEdits(harbor: harbor, vault: vault, settings: settings, store: store).createAccount(username: name, password: word, again: word)
            log.notice("test account: \(String(describing: made).prefix(20), privacy: .public)")
            _ = await signIn(name, word)
        }
        await refreshAccount()
        guard environment["HARBOR_DEV_WHO"] != nil, let p = profiles.first(where: { $0.name == environment["HARBOR_DEV_WHO"] }) ?? profiles.first else { return }
        enter(p)
    }

    func devAddons(_ shelf: AddonShelf) async {
        guard !shelf.stremio, let list = environment["HARBOR_DEV_ADDONS"], let had = try? await shelf.read(), had.isEmpty else { return }
        var next: [JSON.Object] = []
        for url in list.split(separator: ",").map(String.init) {
            guard let r = try? await URLSessionHTTP().send(HTTPRequest("GET", url)), let manifest = r.json else { continue }
            next.append(["transportUrl": .string(url), "manifest": manifest])
        }
        try? await shelf.write(before: had, next: next)
    }
}
