import Foundation

/// A refusal or failure from Harbor's servers, with `message` already fit to show (HarborError.kt).
/// `status` is 0 when the servers were not reached at all.
public struct HarborError: Error, Sendable, Equatable, CustomStringConvertible {
    public let status: Int
    public let code: String?
    public let message: String

    public init(status: Int, code: String?, message: String) {
        self.status = status; self.code = code; self.message = message
    }

    /// Passing trouble (no connection, a busy or restarting server); the same request may get through later.
    public var retryable: Bool { status == 0 || status == 408 || status == 409 || status == 429 || status >= 500 }

    public var description: String { message }
}

private let tooLargeText = trKey("That is too much to sync. Older entries were dropped, but it still did not fit.")
private let validationText = trKey("Please check the details you entered and try again.")
private let networkText = trKey("Couldn't reach Harbor. Check your connection and try again.")
private let unavailableText = trKey("Harbor isn't answering right now. Try again in a moment.")
private let genericText = trKey("Something went wrong. Try again.")

// The wording of src/lib/account/error-messages.ts, for the codes the service sends.
private let byCode: [String: String] = [
    "username_taken": trKey("That username is already taken. Try a different one."),
    "bad_credentials": trKey("That username and password don't match. Check both and try again."),
    "banned": trKey("This account has been suspended. Reach out to support if you think that's wrong."),
    "rate_limited": trKey("Too many attempts in a row. Wait a minute, then try again."),
    "auth_required": trKey("Please sign in again to continue."),
    "recovery_invalid": trKey("That username and recovery key don't match."),
    "refresh_invalid": trKey("Your session expired. Sign in again."),
    "slow_down": trKey("You're doing that too fast. Wait a moment and try again."),
    "blocked_text": trKey("That text isn't allowed. Try different wording."),
    "password_too_short": trKey("Your password needs to be at least 8 characters."),
    "challenge_invalid": trKey("That verification attempt expired. Start it again."),
    "too_large": tooLargeText,
    "too_many_writes": trKey("That is too much to sync at once. Try again in a moment."),
]

private let byReason: [String: String] = [
    "password_too_short": trKey("Your password needs to be at least 8 characters."),
    "too-short": trKey("That name is too short. Use at least 3 characters."),
    "invalid": trKey("That name has characters that aren't allowed. Stick to letters, numbers, and underscores."),
    "reserved": trKey("That name is reserved. Pick a different one."),
    "taken": trKey("That name is already taken. Try another."),
    "profanity": trKey("Please choose a different name."),
    "max-length": trKey("That name is too long."),
]

/// For a page that asks only for the password of the account already signed in.
public func passwordMessage(_ e: HarborError) -> String {
    e.code == "bad_credentials" ? trKey("That password isn't right. Try again.") : e.message
}

/// What to tell the user for a service `{error}` code (and `message` reason), else for the HTTP status alone.
public func accountMessage(_ code: String?, _ reason: String?, _ status: Int) -> String {
    if code == "validation" { return reason.flatMap { byReason[$0] } ?? validationText }
    if let r = reason.flatMap({ byReason[$0] }) { return r }
    if let c = code.flatMap({ byCode[$0] }) { return c }
    if status == 429 { return byCode["rate_limited"]! }
    if status == 401 { return byCode["auth_required"]! }
    if status == 413 { return tooLargeText }
    if status == 408 || status >= 500 { return unavailableText }
    return genericText
}

/// Which of the things somebody typed.
public enum TypedPart: Sendable { case name, password, again, key }

/// What a refusal is about, for a page that asks for one thing at a time; nil when it is none of them alone.
/// `message` as it comes from the service or from `signupProblem`, before it is translated.
public func typedPart(_ message: String) -> TypedPart? {
    let names = ["too-short", "invalid", "reserved", "taken", "profanity", "max-length"].map { byReason[$0] } + [byCode["username_taken"], byCode["blocked_text"], nameProblem]
    if names.contains(message) { return .name }
    if message == byCode["password_too_short"] { return .password }
    if message == againProblem { return .again }
    return message == byCode["recovery_invalid"] ? .key : nil
}

/// The failure behind a non-success answer. `body` is JSON `{error, message?}` from the service,
/// but may be anything: Cloudflare answers with an HTML page when it refuses or the service is down.
public func apiFailure(_ status: Int, _ body: String) -> HarborError {
    let o = (try? JSON(parsing: body))?.object
    // contentOrNull of a JsonPrimitive: a string, number or boolean; an object or array is no code.
    let code = o?["error"].flatMap(primitiveText)
    let reason = o?["message"].flatMap(primitiveText)
    return HarborError(status: status, code: code, message: accountMessage(code, reason, status))
}

/// `(this as? JsonPrimitive)?.contentOrNull`: JSON null is no text.
private func primitiveText(_ v: JSON) -> String? { v.text }

public func networkFailure() -> HarborError { HarborError(status: 0, code: "network", message: networkText) }

/// The phone is locked, and a renewed session couldn't be kept: nothing was asked for, and the same request gets
/// through once it is open. To whoever asked it is as if there were no connection.
public func phoneLocked() -> HarborError { HarborError(status: 0, code: "locked", message: networkText) }
public func isPhoneLocked(_ e: Error) -> Bool { (e as? HarborError)?.code == "locked" }

public func unexpectedAnswer() -> HarborError { HarborError(status: 0, code: "unexpected", message: genericText) }

/// Every attempt met a newer revision of the document: others keep writing it.
public func keptRefusing() -> HarborError {
    HarborError(status: 409, code: "conflict", message: trKey("Harbor kept refusing the change. Try again in a moment."))
}

/// Nothing left to give up and the document still doesn't fit.
public func tooLarge() -> HarborError { HarborError(status: 413, code: "too_large", message: tooLargeText) }

/// A failure the same request may get past later (no connection, a busy server); Harbor refusing
/// for good (too large, bad request) would only fail again (`mayPassLater`).
public func mayPassLater(_ e: Error) -> Bool { (e as? HarborError)?.retryable ?? true }

/// One renewal at a time. Several requests refused together must not each renew: every renewal
/// issues a fresh secret, and a stale reply stored last ends the session at its next renewal. A
/// request refused after another one has already renewed simply uses the new token.
///
/// A renewal the server refused for good is remembered for `rememberFailureMs`, so a run of saves
/// against a dead session does not ask again each time; a signing in forgets it. A renewal that
/// could not reach the server, or wasn't asked for as the phone is locked, throws instead and is
/// not remembered: the session is still good.
///
/// A `reset` (signing in or out) ends the session a renewal was started for: that renewal's
/// result, whichever way it went, is discarded. `renew` is given the epoch it runs in and stores
/// what it got through `commitIf`, which refuses once the epoch has passed.
public actor Renewals {
    public static let rememberFailureMs = 30_000

    public private(set) var generation = 0
    public private(set) var epoch = 0
    private var failedAt: Int?
    private var running: Task<Bool, Error>?
    private let now: @Sendable () -> Int
    private var renew: (@Sendable (Int) async throws -> Bool)?

    public init(now: @escaping @Sendable () -> Int = nowMs) {
        self.now = now
    }

    public init(now: @escaping @Sendable () -> Int = nowMs, renew: @escaping @Sendable (Int) async throws -> Bool) {
        self.now = now
        self.renew = renew
    }

    /// For an owner that is made after its renewals, as the account is.
    public func setRenew(_ renew: @escaping @Sendable (Int) async throws -> Bool) { self.renew = renew }

    /// True when the token is fresh to try again: renewed now, or already renewed since `began`
    /// (the generation the request was sent under).
    public func after401(_ began: Int) async throws -> Bool {
        // The Kotlin holds a lock across the renewal; here a request that comes during one waits
        // for it, and the renewal settles what it changed before anyone waiting looks.
        while let r = running { _ = try? await r.value }
        if generation != began { return true }
        if let f = failedAt, now() - f < Self.rememberFailureMs { return false }
        guard let renew else { return false }
        let started = epoch
        let task = Task { () throws -> Bool in
            defer { running = nil }
            let renewed = try await renew(started)
            if epoch != started { return false }
            if renewed {
                failedAt = nil
                generation += 1
                return true
            }
            failedAt = now()
            return false
        }
        running = task
        return try await task.value
    }

    /// Runs `store` unless a `reset` has come since `started`; false when it was refused.
    public func commitIf(_ started: Int, _ store: @Sendable () -> Void) -> Bool {
        guard epoch == started else { return false }
        store()
        return true
    }

    /// A sign-in or sign-out: the session behind an earlier failure, or a renewal still on its way, is gone.
    public func reset() {
        epoch += 1
        failedAt = nil
    }
}

/// Milliseconds since 1970, the TV's `System.currentTimeMillis()`.
public func nowMs() -> Int { Int((Date().timeIntervalSince1970 * 1000).rounded(.down)) }
