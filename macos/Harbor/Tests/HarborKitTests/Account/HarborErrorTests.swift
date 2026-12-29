import Foundation
import Testing
@testable import HarborKit

/// HarborErrorTest.kt, RenewRequestTest.kt and RenewalsTest.kt.
struct HarborErrorTests {
    @Test func rateLimitedReadsAsWords() {
        let e = apiFailure(429, #"{"error":"rate_limited"}"#)
        #expect(e.message == "Too many attempts in a row. Wait a minute, then try again.")
        #expect(e.code == "rate_limited")
    }

    @Test func badCredentialsReadsAsWords() {
        #expect(apiFailure(401, #"{"error":"bad_credentials"}"#).message == "That username and password don't match. Check both and try again.")
    }

    @Test func thePasswordIsSentOnlyToAnAccountThatNeedsItOnce() async throws {
        let sent = Locked<[Bool]>([])
        try await withPasswordUpgrade { p in sent.withLock { $0.append(p) } }
        #expect(sent.withLock { $0 } == [false])
        sent.withLock { $0 = [] }
        try await withPasswordUpgrade { p in
            sent.withLock { $0.append(p) }
            if !p { throw apiFailure(409, #"{"error":"password_upgrade"}"#) }
        }
        #expect(sent.withLock { $0 } == [false, true])
        sent.withLock { $0 = [] }
        do {
            try await withPasswordUpgrade { (p: Bool) -> Void in
                sent.withLock { $0.append(p) }
                throw apiFailure(403, #"{"error":"bad_credentials"}"#)
            }
            Issue.record("refused")
        } catch let e as HarborError {
            #expect(e.code == "bad_credentials")
        }
        #expect(sent.withLock { $0 } == [false])
    }

    @Test func neverShowsTheStatusNumber() {
        for (status, body) in [(429, ""), (500, "oops"), (401, "{}"), (418, #"{"error":"mystery_code"}"#)] {
            let m = apiFailure(status, body).message
            #expect(!m.contains("HTTP"))
            #expect(!m.contains(String(status)))
            #expect(!m.contains("mystery_code"))
        }
    }

    @Test func cloudflareHtmlPageIsNotParsedAsJson() {
        let html = "<!DOCTYPE html><html><head><title>Error 1015</title></head><body>You are being rate limited</body></html>"
        #expect(apiFailure(429, html).message == accountMessage("rate_limited", nil, 429))
        #expect(apiFailure(502, html).message == "Harbor isn't answering right now. Try again in a moment.")
        #expect(apiFailure(522, html).message == "Harbor isn't answering right now. Try again in a moment.")
        #expect(apiFailure(403, html).message == "Something went wrong. Try again.")
    }

    @Test func jsonThatIsNotAnObjectDoesNotCrash() {
        for body in ["[1,2]", "null", ""] { #expect(apiFailure(400, body).message == "Something went wrong. Try again.") }
    }

    @Test func anErrorFieldThatIsNotAStringFallsBackToTheStatus() {
        #expect(apiFailure(429, #"{"error":{"code":1}}"#).message == "Too many attempts in a row. Wait a minute, then try again.")
        #expect(apiFailure(400, #"{"error":[1],"message":{"a":1}}"#).message == "Something went wrong. Try again.")
    }

    @Test func validationUsesItsReason() {
        #expect(apiFailure(422, #"{"error":"validation","message":"password_too_short"}"#).message == "Your password needs to be at least 8 characters.")
        #expect(apiFailure(422, #"{"error":"validation","message":"too-short"}"#).message == "That name is too short. Use at least 3 characters.")
        #expect(apiFailure(422, #"{"error":"validation","message":"???"}"#).message == "Please check the details you entered and try again.")
    }

    @Test func serviceCodesTheMacMapsAreMappedHere() {
        #expect(accountMessage("banned", nil, 403) == "This account has been suspended. Reach out to support if you think that's wrong.")
        #expect(accountMessage("username_taken", nil, 409) == "That username is already taken. Try a different one.")
        #expect(accountMessage("auth_required", nil, 401) == "Please sign in again to continue.")
        #expect(accountMessage("refresh_invalid", nil, 401) == "Your session expired. Sign in again.")
        #expect(accountMessage("recovery_invalid", nil, 401) == "That username and recovery key don't match.")
    }

    @Test func aPageAskingOnlyForThePasswordSpeaksOnlyOfThePassword() {
        #expect(passwordMessage(apiFailure(403, #"{"error":"bad_credentials"}"#)) == "That password isn't right. Try again.")
        #expect(passwordMessage(networkFailure()) == "Couldn't reach Harbor. Check your connection and try again.")
    }

    @Test func anUnknownCodeFallsBackToTheStatus() {
        #expect(apiFailure(401, #"{"error":"unauthorized"}"#).message == "Please sign in again to continue.")
        #expect(apiFailure(413, #"{"error":"Document too large.","key":"x"}"#).message == "That is too much to sync. Older entries were dropped, but it still did not fit.")
        #expect(apiFailure(400, #"{"error":"nope"}"#).message == "Something went wrong. Try again.")
    }

    @Test func onlyPassingTroubleIsWorthTryingAgain() {
        #expect(apiFailure(429, "").retryable)
        #expect(apiFailure(503, "<html/>").retryable)
        #expect(networkFailure().retryable)
        #expect(!apiFailure(413, "").retryable)
        #expect(!apiFailure(422, "").retryable)
        #expect(!apiFailure(401, "").retryable)
        #expect(networkFailure().code == "network")
        #expect(networkFailure().message == "Couldn't reach Harbor. Check your connection and try again.")
        #expect(mayPassLater(networkFailure()))
        #expect(!mayPassLater(tooLarge()))
        #expect(mayPassLater(CancellationError()))
    }
}

/// How Harbor's answer to a token renewal is read, with the HTTP call stood in for (RenewRequestTest.kt).
struct RenewRequestTests {
    private func answer(_ code: Int, _ body: String = "") async throws -> Renewed? {
        try await requestRenewal("r0") { _ in (code, body) }
    }

    private func failure(_ block: () async throws -> Any?) async -> HarborError? {
        do { _ = try await block(); return nil } catch { return error as? HarborError }
    }

    @Test func aNewSecretReplacesTokenAndRefresh() async throws {
        #expect(try await answer(200, #"{"token":"t1","refresh":"r1"}"#) == Renewed(token: "t1", refresh: "r1"))
    }

    @Test func anAnswerWithoutANewSecretKeepsTheOldOne() async throws {
        #expect(try await answer(200, #"{"token":"t1"}"#) == Renewed(token: "t1", refresh: "r0"))
    }

    @Test func anAnswerWithoutATokenIsNotARefusal() async {
        #expect(await failure { try await answer(200, #"{"refresh":"r1"}"#) }?.retryable == true)
        #expect(await failure { try await answer(200, "<html>") }?.retryable == true)
    }

    @Test func aDefinitiveRefusalEndsTheSession() async throws {
        for code in [400, 401, 403] { #expect(try await answer(code, #"{"error":"refresh_invalid"}"#) == nil) }
        #expect(try await answer(401, "<html>denied</html>") == nil)
    }

    @Test func aPassingTroubleIsRetryableNotARefusal() async {
        for code in [408, 409, 429, 500, 502, 503] { #expect(await failure { try await answer(code) }?.retryable == true) }
    }

    @Test func noConnectionIsRetryableNotARefusal() async {
        let e = await failure { try await requestRenewal("r0") { _ in throw Unreachable() } }
        #expect(e?.retryable == true)
        #expect(e?.status == 0)
    }

    @Test func theSecretIsSentInTheBody() async throws {
        let sent = Locked("")
        _ = try await requestRenewal("r0") { body in sent.withLock { $0 = body }; return (200, #"{"token":"t"}"#) }
        #expect(sent.withLock { $0 } == #"{"refresh":"r0"}"#)
    }

    @Test func aRefusalIsRememberedAndATroubleIsNot() async throws {
        let code = Locked(401), calls = Locked(0)
        let renewals = Renewals(now: { 1_000 }) { _ in
            calls.withLock { $0 += 1 }
            let c = code.withLock { $0 }
            return try await requestRenewal("r0") { _ in (c, "") } != nil
        }
        #expect(try await renewals.after401(await renewals.generation) == false)
        #expect(try await renewals.after401(await renewals.generation) == false)
        #expect(calls.withLock { $0 } == 1)
        await renewals.reset()
        code.withLock { $0 = 503 }
        for _ in 0..<2 {
            await #expect(throws: HarborError.self) { try await renewals.after401(await renewals.generation) }
        }
        #expect(calls.withLock { $0 } == 3)
    }
}

struct RenewalsTests {
    @Test func concurrentRefusalsRenewOnce() async throws {
        let calls = Locked(0)
        let renewals = Renewals { _ in
            calls.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(100))
            return true
        }
        let began = await renewals.generation
        let results = try await withThrowingTaskGroup(of: Bool.self) { g in
            for _ in 0..<5 { g.addTask { try await renewals.after401(began) } }
            return try await g.reduce(into: [Bool]()) { $0.append($1) }
        }
        #expect(calls.withLock { $0 } == 1)
        #expect(results.allSatisfy { $0 })
    }

    @Test func aRefusalOfARequestSentBeforeTheLastRenewalReusesIt() async throws {
        let calls = Locked(0)
        let renewals = Renewals { _ in calls.withLock { $0 += 1 }; return true }
        let old = await renewals.generation
        #expect(try await renewals.after401(old))
        #expect(try await renewals.after401(old))
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func aRequestSentAfterARenewalMayRenewAgain() async throws {
        let calls = Locked(0)
        let renewals = Renewals { _ in calls.withLock { $0 += 1 }; return true }
        _ = try await renewals.after401(await renewals.generation)
        _ = try await renewals.after401(await renewals.generation)
        #expect(calls.withLock { $0 } == 2)
    }

    @Test func aDefinitiveFailureIsRememberedForAWhile() async throws {
        let clock = TestClock(1_000), calls = Locked(0)
        let renewals = Renewals(now: clock.read) { _ in calls.withLock { $0 += 1 }; return false }
        #expect(try await !renewals.after401(await renewals.generation))
        clock.advance(5_000)
        #expect(try await !renewals.after401(await renewals.generation))
        #expect(try await !renewals.after401(await renewals.generation))
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func aRememberedFailureIsTriedAgainOnceItHasAged() async throws {
        let clock = TestClock(1_000), ok = Locked(false), calls = Locked(0)
        let renewals = Renewals(now: clock.read) { _ in calls.withLock { $0 += 1 }; return ok.withLock { $0 } }
        #expect(try await !renewals.after401(await renewals.generation))
        clock.advance(Renewals.rememberFailureMs + 1)
        ok.withLock { $0 = true }
        #expect(try await renewals.after401(await renewals.generation))
        #expect(calls.withLock { $0 } == 2)
    }

    @Test func aSignInForgetsAFailedRenewal() async throws {
        let ok = Locked(false), calls = Locked(0)
        let renewals = Renewals(now: { 1_000 }) { _ in calls.withLock { $0 += 1 }; return ok.withLock { $0 } }
        #expect(try await !renewals.after401(await renewals.generation))
        await renewals.reset()
        ok.withLock { $0 = true }
        #expect(try await renewals.after401(await renewals.generation))
        #expect(calls.withLock { $0 } == 2)
    }

    @Test func aNetworkFailureWhileRenewingPassesOnAndIsNotRemembered() async throws {
        let down = Locked(true), calls = Locked(0)
        let renewals = Renewals(now: { 1_000 }) { _ in
            calls.withLock { $0 += 1 }
            if down.withLock({ $0 }) { throw networkFailure() }
            return true
        }
        let began = await renewals.generation
        do {
            _ = try await renewals.after401(began)
            Issue.record("passed on")
        } catch let e as HarborError {
            #expect(e.retryable)
        }
        down.withLock { $0 = false }
        #expect(try await renewals.after401(began))
        #expect(calls.withLock { $0 } == 2)
    }

    // A renewal started before a sign-in or sign-out belongs to a session that is gone.

    @Test func aRenewalFinishingAfterAResetStoresNothing() async throws {
        let stored = Locked("old")
        let renewals = Renewals(now: { 1_000 })
        await renewals.setRenew { [renewals] epoch in
            try await Task.sleep(for: .milliseconds(200))
            return await renewals.commitIf(epoch) { stored.withLock { $0 = "renewed" } }
        }
        let began = await renewals.generation
        let result = Task { try await renewals.after401(began) }
        try await Task.sleep(for: .milliseconds(50))
        await renewals.reset()
        #expect(try await !result.value)
        #expect(stored.withLock { $0 } == "old")
        #expect(await renewals.generation == began)
    }

    @Test func aRefusalFinishingAfterAResetIsNotRemembered() async throws {
        let calls = Locked(0)
        let renewals = Renewals(now: { 1_000 }) { _ in
            calls.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(200))
            return false
        }
        let began = await renewals.generation
        let result = Task { try await renewals.after401(began) }
        try await Task.sleep(for: .milliseconds(50))
        await renewals.reset()
        #expect(try await !result.value)
        // The new session is not held to the old one's refusal: a renewal is tried at once.
        #expect(try await !renewals.after401(await renewals.generation))
        #expect(calls.withLock { $0 } == 2)
    }

    @Test func aRenewalStartedAfterAResetStores() async throws {
        let stored = Locked("old")
        let renewals = Renewals(now: { 1_000 })
        await renewals.setRenew { [renewals] epoch in await renewals.commitIf(epoch) { stored.withLock { $0 = "renewed" } } }
        await renewals.reset()
        #expect(try await renewals.after401(await renewals.generation))
        #expect(stored.withLock { $0 } == "renewed")
        #expect(await renewals.generation == 1)
    }
}

/// StateFetchTest.kt
struct StateFetchTests {
    private func doc(_ key: String) -> JSON { ["key": .string(key), "rev": 1] }
    private func keys(_ a: [JSON]) -> [String] { a.compactMap { $0["key"]?.string }.sorted() }
    private let isOwn: @Sendable (String) -> Bool = { $0.substringAfterLast(":") == "vault" }

    @Test func oneServerIsAskedOnce() async throws {
        let asked = Locked<[String]>([])
        let all = [doc("account:profiles"), doc("p:vault")]
        let docs = try await fetchState(api: "https://h.example", ownSync: "https://h.example/", isOwn: isOwn) { base in
            asked.withLock { $0.append(base) }
            return all
        }
        #expect(asked.withLock { $0 } == ["https://h.example"])
        #expect(keys(docs) == ["account:profiles", "p:vault"])
    }

    @Test func twoServersEachKeepTheirOwnSections() async throws {
        let asked = Locked<[String]>([])
        let all = [doc("account:profiles"), doc("p:vault")]
        let docs = try await fetchState(api: "https://a.example", ownSync: "https://b.example", isOwn: isOwn) { base in
            asked.withLock { $0.append(base) }
            // Each server also holds a stale copy of the other's sections.
            return all
        }
        #expect(asked.withLock { $0 }.sorted() == ["https://a.example", "https://b.example"])
        #expect(keys(docs) == ["account:profiles", "p:vault"])
    }
}

/// HarborSignupTest.kt
struct HarborSignupTests {
    @Test func wrapOpensWithExistingUnwrap() throws {
        let raw = VaultCrypto.newVaultKey()
        let wrapKey = testVaultKey
        let code = VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength)
        let doc = vaultKeysDoc(raw: raw, wrapKey: wrapKey, accountId: "acct-1", recoveryCode: code)
        #expect(doc["kid"]?.string == VaultCrypto.keyId(of: raw))
        let password = try #require(doc["password"]?.object), recovery = try #require(doc["recovery"]?.object)
        func f(_ o: JSON.Object, _ k: String) -> String { o[k]!.text! }
        // vault-crypto.ts isPasswordWrap / isRecoveryWrap: v is the number 1, and the key's id rides along.
        #expect(password["v"] == .number("1"))
        #expect(recovery["v"] == .number("1"))
        #expect(VaultCrypto.unwrapWithPassword(kid: f(password, "kid"), iv: f(password, "iv"), ct: f(password, "ct"), wrapKey: wrapKey, accountId: "acct-1") == raw)
        #expect(VaultCrypto.unwrapWithRecovery(kid: f(recovery, "kid"), salt: f(recovery, "salt"), iv: f(recovery, "iv"), ct: f(recovery, "ct"), code: code, accountId: "acct-1") == raw)
        // Bound to its account and its password.
        #expect(VaultCrypto.unwrapWithPassword(kid: f(password, "kid"), iv: f(password, "iv"), ct: f(password, "ct"), wrapKey: wrapKey, accountId: "acct-2") == nil)
        #expect(VaultCrypto.unwrapWithPassword(kid: f(password, "kid"), iv: f(password, "iv"), ct: f(password, "ct"), wrapKey: Data(count: 32), accountId: "acct-1") == nil)
    }

    @Test func checksWhatTheMacChecks() {
        #expect(signupProblem(username: "sam_1", password: "longenough", again: "longenough") == nil)
        #expect(signupProblem(username: "sa", password: "longenough", again: "longenough") != nil)
        #expect(signupProblem(username: "sam smith", password: "longenough", again: "longenough") != nil)
        #expect(signupProblem(username: "sam", password: "short", again: "short") != nil)
        #expect(signupProblem(username: "sam", password: "longenough", again: "longenougH") != nil)
        #expect(signupProblem(username: "sämi", password: "longenough", again: "longenough") != nil)
    }
}

struct TypedPartTests {
    @Test func aRefusalSaysWhichAnswerItIsAbout() {
        func part(_ code: String, _ reason: String? = nil) -> TypedPart? { typedPart(accountMessage(code, reason, 422)) }
        #expect(part("username_taken") == .name)
        for r in ["too-short", "invalid", "reserved", "taken", "profanity", "max-length"] { #expect(part("validation", r) == .name) }
        #expect(part("validation", "password_too_short") == .password)
        #expect(part("recovery_invalid") == .key)
        for c in ["bad_credentials", "rate_limited", "validation", "nope"] { #expect(part(c) == nil) }
    }

    @Test func soDoesTheRuleForANewAccount() {
        func part(_ name: String, _ password: String, _ again: String) -> TypedPart? { signupProblem(username: name, password: password, again: again).flatMap(typedPart) }
        #expect(part("a b", "long enough", "long enough") == .name)
        #expect(part("sam", "short", "short") == .password)
        #expect(part("sam", "long enough", "long enougj") == .again)
    }
}
