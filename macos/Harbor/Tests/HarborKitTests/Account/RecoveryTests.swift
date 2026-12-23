import Foundation
import Testing
@testable import HarborKit

struct RecoveryKeyBlocksTests {
    @Test func typingFillsABlockAndGoesOn() {
        var k = RecoveryKeyBlocks()
        k.blocks[0] = "ab-c"
        #expect(k.settle(0) == nil)
        #expect(k.blocks[0] == "ABC")
        k.blocks[0] = "abc12"
        #expect(k.settle(0) == 1)
        k.blocks[3] = "zzzzz"
        #expect(k.settle(3) == nil)
        #expect(!k.isWhole)
        // Blocks that are full already are passed over.
        k.blocks[1] = "fghij"
        #expect(k.settle(1) == 2)
        k.blocks[0] = "xyz12"
        #expect(k.settle(0) == 2)
    }

    @Test func aWholeKeyGoesInFromTheStartWhereverItIsPasted() {
        var k = RecoveryKeyBlocks()
        k.blocks[2] = " abcde-fghij-klmno-pqrst\n"
        #expect(k.settle(2) == 3)
        #expect(k.blocks == ["ABCDE", "FGHIJ", "KLMNO", "PQRST"])
        #expect(k.isWhole)
        #expect(k.text == "ABCDEFGHIJKLMNOPQRST")
    }

    @Test func partOfAKeyRunsOnFromItsBlock() {
        var k = RecoveryKeyBlocks()
        k.blocks[1] = "fghijkl"
        #expect(k.settle(1) == 0)
        #expect(k.blocks == ["", "FGHIJ", "KL", ""])
        #expect(k.paste("abcde fgh") == 1)
        #expect(k.blocks == ["ABCDE", "FGH", "", ""])
    }
}

struct RecoverTests {
    private func account(_ store: MemoryStore, _ sent: Locked<[JSON.Object]>, upgrade: Bool = false) -> HarborAccount {
        HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { r in
            let body = try JSON(parsing: r.body!).object!
            sent.withLock { $0.append(body) }
            guard r.url.hasSuffix("/identity/api/recover") else { return HTTPResponse(404, "") }
            if body["recoveryCode"]?.string != "ABCDEFGHIJKLMNOPQRST" { return HTTPResponse(401, #"{"error":"recovery_invalid"}"#) }
            if upgrade, body["password"] == nil { return HTTPResponse(409, #"{"error":"password_upgrade"}"#) }
            return HTTPResponse(200, #"{"token":"t","refresh":"r","user":{"id":"acct-1","username":"Sam"},"recoveryCode":"NEW"}"#)
        }, api: "https://harbor.test")
    }

    @Test func aNewPasswordSignsInAndGivesANewKeyWithoutBeingSent() async throws {
        let store = MemoryStore(), sent = Locked<[JSON.Object]>([])
        let harbor = account(store, sent)
        let made = try await harbor.recover(username: "sam", recoveryKey: "ABCDEFGHIJKLMNOPQRST", password: "brand new pw")
        #expect(made.recoveryCode == "NEW")
        #expect(made.wrapKey == PasswordKeys(username: "sam", password: "brand new pw").wrapKey)
        #expect(harbor.signedIn && harbor.username == "Sam")
        let body = sent.withLock { $0[0] }
        #expect(body["password"] == nil)
        #expect(body["authKey"]?.string == PasswordKeys(username: "sam", password: "brand new pw").authKey)
    }

    @Test func aWrongKeyLeavesNobodySignedIn() async throws {
        let harbor = account(MemoryStore(), Locked([]))
        do {
            _ = try await harbor.recover(username: "sam", recoveryKey: "WRONG", password: "brand new pw")
            Issue.record("a wrong key was taken")
        } catch let e as HarborError {
            #expect(e.message == "That username and recovery key don't match.")
        }
        #expect(!harbor.signedIn)
    }

    @Test func thePasswordIsSentOnlyWhereTheServerAsksForIt() async throws {
        let sent = Locked<[JSON.Object]>([])
        _ = try await account(MemoryStore(), sent, upgrade: true).recover(username: "sam", recoveryKey: "ABCDEFGHIJKLMNOPQRST", password: "brand new pw")
        #expect(sent.withLock { $0.map { $0["password"]?.string } } == [nil, "brand new pw"])
    }
}

/// What the sign-in page goes by: whether this Mac had an account, and whose sign-in was ended.
struct SignInPageFactsTests {
    @Test func anEndedSignInIsRememberedUntilSomebodySignsInOrOut() async throws {
        let harbor = FakeHarbor(), store = MemoryStore()
        let account = harbor.account(store: store)
        #expect(account.known == nil)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        #expect(account.known == true && account.endedUsername == nil)
        await account.signOut(asked: false)
        #expect(!account.signedIn)
        #expect(account.endedUsername == "Sam")
        _ = try await account.signIn(username: "sam", password: "correct horse")
        #expect(account.endedUsername == nil)
        await account.signOut()
        #expect(account.endedUsername == nil && account.known == true)
    }

    @Test func aDeletedAccountLeavesTheMacAsNew() async throws {
        let account = FakeHarbor().account()
        _ = try await account.signIn(username: "sam", password: "correct horse")
        await account.signOut(asked: false, deleted: true)
        #expect(account.known == false)
        #expect(account.endedUsername == nil)
    }
}

struct SettlePasswordTests {
    private func vault(_ service: FakeService, key: Data?) async -> Vault {
        let store = MemoryStore(["harborUserId": "acct"]), secrets = MemoryStore()
        if let key { secrets.set(key.base64EncodedString(), for: "vaultKey.acct") }
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        return Vault(store: store, secrets: secrets, harbor: harbor, sync: service)
    }

    /// The Mac that still holds the key locks it with the new password, and another opens it with that.
    @Test func aResetPasswordOpensTheKeyAgain() async throws {
        let raw = VaultCrypto.newVaultKey(), old = Data(repeating: 1, count: 32), new = Data(repeating: 2, count: 32)
        let service = FakeService()
        service.put("account:vaultkeys", rev: 4, .object(vaultKeysDoc(raw: raw, wrapKey: old, accountId: "acct", recoveryCode: VaultCrypto.randomCode(24))))

        let stranger = await vault(service, key: nil)
        await stranger.rememberPasswordKey(new)
        await stranger.ingest(try await service.state())
        try await stranger.settlePassword(try await service.state())
        #expect(await stranger.status() == .locked)
        #expect(service.writes.isEmpty)

        let holder = await vault(service, key: raw)
        await holder.rememberPasswordKey(new)
        let state = try await service.state()
        await holder.ingest(state)
        try await holder.settlePassword(state)
        #expect(service.writes == ["account:vaultkeys"])
        #expect(service.value("account:vaultkeys")?["recovery"] == state[0]["value"]?["recovery"])

        await stranger.ingest(try await service.state())
        #expect(await stranger.status() == .ready)
        // Once it is locked with this password there is nothing more to write.
        try await holder.settlePassword(try await service.state())
        #expect(service.writes.count == 1)
    }
}

struct StremioReturnTests {
    @Test func theKeyIsReadHoweverItIsNamed() {
        #expect(StremioReturn.read("GET /cb?key=abc%2F1%3D HTTP/1.1\r\nHost: 127.0.0.1:1\r\n\r\n") == .key("abc/1="))
        #expect(StremioReturn.read("GET /cb?x=1&authKey=k+1 HTTP/1.1\r\n\r\n") == .key("k+1"))
        #expect(StremioReturn.read("GET /cb?key= HTTP/1.1\r\n\r\n") == .empty)
        #expect(StremioReturn.read("GET /favicon.ico HTTP/1.1\r\n\r\n") == .other)
        #expect(StremioReturn.read("POST /cb?key=a HTTP/1.1\r\n\r\n") == .other)
        #expect(StremioReturn.read("") == .other)
    }

    @Test func stremioIsToldWhereToComeBackTo() {
        let c = URLComponents(url: StremioReturn.page(port: 4321), resolvingAgainstBaseURL: false)!
        #expect(c.host == "www.stremio.com" && c.path == "/login")
        #expect(c.queryItems?.first { $0.name == "appCallback" }?.value == "http://127.0.0.1:4321/cb")
        #expect(!StremioReturn.answer(.key("secret")).contains("secret"))
    }
}

struct SessionRowTests {
    private func row(_ os: String, name: String = "x", seen: Int = 0) -> SessionInfo {
        SessionInfo(id: "a", name: name, app: "Harbor", os: os, lastSeen: seen, current: false, endable: true)
    }

    @Test func eachKindOfDeviceHasItsPicture() {
        #expect(row("Android 9", name: "Android TV").symbol == "tv")
        #expect(row("Android 15", name: "Pixel").symbol == "smartphone")
        #expect(row("macOS 27.2").symbol == "laptopcomputer")
        #expect(row("Windows 11").symbol == "desktopcomputer")
    }

    @Test func lastUseGetsCoarserWithAge() {
        let utc = TimeZone(identifier: "UTC")!, now = Date(timeIntervalSince1970: 1_798_113_600) // Thu 24 Dec 2026, 12:00
        func seen(_ hours: Double) -> String { row("macOS", seen: Int((now.timeIntervalSince1970 - hours * 3600) * 1000)).seen(now: now, language: "en-GB", zone: utc) }
        #expect(seen(2) == "10:00")
        #expect(seen(48) == "Tue")
        #expect(seen(24 * 10) == "14/12/26")
    }
}
