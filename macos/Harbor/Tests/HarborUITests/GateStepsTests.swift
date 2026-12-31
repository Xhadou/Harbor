import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// The sign-in page's questions one after another: which follows, where back leads, and where a refusal is said.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(2)))
    struct GateStepsTests {
        /// The page doesn't hold on to its app, nor the app to the service it asks.
        private static var kept: [(AppModel, Loopback)] = []
        private let house = Household()

        /// A Mac nobody is signed in on, and a service that refuses with `code`.
        private func gate(_ stored: [String: String] = ["harborKnown": "true"], refuses code: String? = nil, status: Int = 409) async throws -> GateDesk {
            let web = try await Loopback { r in
                guard r.path.hasPrefix("/identity/api/") else { return .text("{}", status: 404) }
                if let code { return .text(#"{"error":"\#(code)"}"#, status: status) }
                return .text(#"{"token":"t","refresh":"r","user":{"id":"u1","username":"sam"},"recoveryCode":"AAAAA-BBBBB-CCCCC-DDDDD"}"#)
            }
            Household.ownFolder()
            let app = AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(stored), secrets: MemoryStore())
            Self.kept.append((app, web))
            return try #require(app.gate)
        }

        private func fill(_ d: GateDesk, name: String = "sam", password: String = "long enough") {
            d.username = name
            d.password = password
            d.again = password
            _ = d.key.paste("AAAAA-BBBBB-CCCCC-DDDDD")
        }

        private func sent(_ d: GateDesk) async throws { try await house.until { !d.busy } }

        /// SwiftUI may draw a page the moment it hears of a change, before the new value is in place.
        @MainActor
        private final class HastyPage {
            var drawn: [AppModel.Phase] = []
            func draw(_ app: AppModel) {
                withObservationTracking { drawn.append(app.phase) } onChange: { MainActor.assumeIsolated { self.draw(app) } }
            }
        }

        @Test func aPageDrawnTooEarlyStillHearsOfTheNextScreen() async throws {
            let d = try await gate(), app = try #require(Self.kept.last?.0), page = HastyPage()
            page.draw(app)
            #expect(page.drawn == [.signIn])
            app.go(.who)
            try await house.until { app.phase == .who }
            #expect(page.drawn.last == .who, "the page stayed on the password")
            _ = d
        }

        @Test func aFormIsAskedOneThingAtATime() async throws {
            let d = try await gate()
            #expect(d.place == .init(form: .signIn, ask: .name) && !d.canGoBack)
            d.next()
            #expect(d.ask == .name, "nothing was typed")
            d.username = " sam "
            d.next()
            #expect(d.ask == .password && d.trail.map(\.ask) == [.name] && d.canGoBack)

            d.rename()
            d.turn(to: .create)
            fill(d)
            var seen = [d.ask]
            for _ in 0..<3 { d.next(); seen.append(d.ask) }
            #expect(seen == [.name, .password, .again, .agree] && !d.busy, "the last one is sent by its own press")
        }

        @Test func aWrongAnswerIsSaidWhereItIsAndGoesAsItIsTyped() async throws {
            let d = try await gate(["harborKnown": "false"])
            #expect(d.form == .create)
            d.username = "a b"
            d.next()
            #expect(d.ask == .name && d.trouble == "3 to 24 letters, numbers, or underscores.")
            d.username = "sam"
            d.touched()
            #expect(d.trouble == nil)
            d.next()
            d.password = "short"
            d.next()
            #expect(d.ask == .password && d.trouble == "At least 8 characters")
            d.password = "long enough"
            d.next()
            d.again = "long enougj"
            d.next()
            #expect(d.ask == .again && d.trouble == "Passwords don't match.")
            d.back()
            #expect(d.ask == .password && d.trouble == nil && d.password == "long enough")
        }

        @Test func backLeadsTheWayOneCame() async throws {
            let d = try await gate()
            d.username = "sam"
            d.next()
            d.password = "guess"
            d.turn(to: .reset)
            // The name is known already.
            #expect(d.place == .init(form: .reset, ask: .key) && d.password.isEmpty)
            d.back()
            #expect(d.place == .init(form: .reset, ask: .name))
            d.back()
            #expect(d.place == .init(form: .signIn, ask: .password))
            d.back()
            #expect(d.place == .init(form: .signIn, ask: .name) && !d.canGoBack)
            d.back()
            #expect(d.ask == .name)

            // From one form to the other and back again is not a longer and longer way.
            for _ in 0..<3 { d.turn(to: .create); d.turn(to: .signIn) }
            #expect(d.trail.isEmpty)
        }

        @Test func aResetWithoutANameAsksForItFirst() async throws {
            let d = try await gate()
            d.turn(to: .reset)
            #expect(d.ask == .name)
            fill(d)
            var seen = [d.ask]
            for _ in 0..<3 { d.next(); seen.append(d.ask) }
            #expect(seen == [.name, .key, .password, .again])
        }

        @Test func aTakenNameLeadsBackToItAndTheRestStands() async throws {
            let d = try await gate(["harborKnown": "false"], refuses: "username_taken")
            fill(d)
            for _ in 0..<4 { d.next() }
            #expect(d.busy)
            d.back()
            #expect(d.ask == .agree, "not while it is asked")
            try await sent(d)
            #expect(d.ask == .name && d.trouble == "That username is already taken. Try a different one." && d.trail.isEmpty)
            d.username = "sam2"
            d.touched()
            d.next()
            #expect(d.ask == .agree && d.trail.map(\.ask) == [.name, .password, .again] && d.password == "long enough")

            // Back by hand, everything is asked again.
            d.rename()
            d.next()
            #expect(d.ask == .password)
        }

        @Test func aWrongRecoveryKeyLeadsBackToItAndIsSentAgainFromThere() async throws {
            let d = try await gate(refuses: "recovery_invalid", status: 401)
            d.turn(to: .reset)
            fill(d)
            for _ in 0..<4 { d.next() }
            try await sent(d)
            #expect(d.ask == .key && d.trouble == "That username and recovery key don't match.")
            _ = d.key.paste("AAAAA-BBBBB-CCCCC-EEEEE")
            d.next()
            #expect(d.busy && d.ask == .key)
            try await sent(d)
            #expect(d.ask == .key && d.trouble != nil)
        }

        @Test func aRefusalAboutNoOneAnswerIsSaidWhereItWasSent() async throws {
            let d = try await gate(refuses: "bad_credentials", status: 401)
            fill(d)
            d.next()
            d.next()
            try await sent(d)
            #expect(d.ask == .password && d.trouble == "That username and password don't match. Check both and try again.")

            let made = try await gate(["harborKnown": "false"], refuses: "rate_limited", status: 429)
            fill(made)
            for _ in 0..<4 { made.next() }
            try await sent(made)
            #expect(made.ask == .agree && made.trouble == "Too many attempts in a row. Wait a minute, then try again.")
        }

        @Test func anEndedSignInAsksOnlyForThePassword() async throws {
            let d = try await gate(["harborKnown": "true", "harborEndedUser": "sam"])
            #expect(d.ended && d.place == d.start && d.place == .init(form: .signIn, ask: .password) && d.name == "sam")
            d.back()
            #expect(d.ask == .name)
        }

        @Test func aMacFromBeforeAccountsIsToldSoWhereItStarts() async throws {
            let used = try await gate([Tips.key: #"{"onboarded":true}"#])
            #expect(used.fromBefore && used.place == used.start && used.place == .init(form: .create, ask: .name))
            let new = try await gate([:])
            #expect(!new.fromBefore && new.form == .create)
        }

        @Test func aNewAccountShowsItsKeyAndForgetsWhatWasTyped() async throws {
            let d = try await gate(["harborKnown": "false"])
            fill(d)
            for _ in 0..<4 { d.next() }
            try await sent(d)
            #expect(d.step == .code("AAAAA-BBBBB-CCCCC-DDDDD") && !d.canGoBack && d.password.isEmpty && d.again.isEmpty)
        }

        @Test func theDotsCountTheKeyAtTheEndAndEachStepIsFurtherIn() async throws {
            let d = try await gate(["harborKnown": "false"]), keys = KeyDesk()
            fill(d)
            var seen = [d.dots.at], deep = [d.depth(d.page(keys))]
            #expect(d.dots.count == 5)
            for _ in 0..<3 { d.next(); seen.append(d.dots.at); deep.append(d.depth(d.page(keys))) }
            d.next()
            try await sent(d)
            #expect(seen + [d.dots.at] == [0, 1, 2, 3, 4])
            deep.append(d.depth(d.page(keys)))
            #expect(deep == deep.sorted() && Set(deep).count == 5)
            #expect(try await gate().dots.count == 2, "signing in has no key to show")
        }

        @Test func aRecoveryKeyIsPutIntoItsBlocksWhileItGrows() {
            #expect(RecoveryKeyBlocks.tidy("AAAAA", "AAAAAb") == "AAAAA-B")
            #expect(RecoveryKeyBlocks.tidy("", "aaaaa bbbbb ccccc ddddd") == "AAAAA-BBBBB-CCCCC-DDDDD")
            #expect(RecoveryKeyBlocks.tidy("AAAAA-B", "AAAAA-") == "AAAAA-", "taking a letter off leaves the rest alone")
            #expect(RecoveryKeyBlocks.tidy("AAAAA-BB", "AAAA-BB") == "AAAA-BB")
        }
    }
}
