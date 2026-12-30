import Foundation
@testable import HarborKit
import Testing
@testable import HarborPhone

/// The order a TV's code goes in: who is in, who isn't, and what becomes of it meanwhile. The TV is the one of
/// service/test/tv-setup-vector.json.
extension Households {
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct TvSetupTests {
        private struct Service {
            var gone = false, old = false, down = false, made = 0, ended = 0, answers = 0
            var asks = "setup"
        }

        @MainActor private final class Tv {
            let vector: JSON
            let service = Locked(Service())
            private(set) var opened: [URL] = []
            private(set) var desk: TvDesk!

            init(life: Duration = .seconds(600)) throws {
                let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../service/test/tv-setup-vector.json")
                vector = try JSON(parsing: Data(contentsOf: file))
                desk = TvDesk(life: life, rest: .milliseconds(30), opens: { [weak self] in self?.opened.append($0) })
            }

            var link: URL { URL(string: vector["link"]!.text!)! }
            func address(_ web: Loopback) -> String { "\(web.origin)/tv#ABCDEFGH23.K7QX4MD2" }

            func answers(_ house: Household) {
                let service = service, v = vector
                house.cloud.withLock {
                    $0.also = { r in
                        if r.path.hasPrefix("/tv/handover/") {
                            if service.withLock({ $0.gone }) { return .text("{}", status: 404) }
                            if service.withLock({ $0.down }) { return .text("{}", status: 503) }
                            if r.method == "POST" { service.withLock { $0.answers += 1 }; return .text(#"{"ok":true}"#) }
                            let kind = service.withLock { $0.asks }
                            let ask = kind == "setup" ? v["ask"]!.text! : #"{"kind":"\#(kind)","title":"","hint":"","service":"mal"}"#
                            return .text(JSON.object(["pub": v["tvPub"]!, "ask": .string(ask), "mac": kind == "setup" ? v["mac"]! : .string(Self.mac(ask, v)), "expires": JSON(nowMs() + 60_000), "answer": .null]).serialized)
                        }
                        if r.path == "/identity/api/session" {
                            if service.withLock({ $0.old }) { return .text("{}", status: 404) }
                            service.withLock { $0.made += 1 }
                            return .text(#"{"token":"tv","refresh":"tv.s","user":{"id":"acct-1","username":"sam"}}"#, status: 201)
                        }
                        if r.path == "/auth/logout" { service.withLock { $0.ended += 1 }; return .text("{}") }
                        if r.path == "/identity/api/login" { return .text(#"{"token":"t2","refresh":"s2.r","user":{"id":"acct-1","username":"sam"}}"#) }
                        return nil
                    }
                }
            }

            nonisolated private static func mac(_ ask: String, _ v: JSON) -> String {
                let pub = v["tvPub"]!.text!, salt = Data(pub.utf8), key = VaultCrypto.hkdf(VaultCrypto.pbkdf2(Array(v["code"]!.text!.utf8), salt: Array(salt), rounds: 100_000), salt: salt, info: "harbor-handover-mac")
                return VaultCrypto.hmac(key, Data("ask|\(pub)|\(ask)".utf8)).base64EncodedString()
            }

            var asked: Bool { if case .asks = desk.step { true } else { false } }
            var failure: TvSetup.Failure? { if case .failed(let why) = desk.step { why } else { nil } }
            func count(_ k: KeyPath<Service, Int>) -> Int { service.withLock { $0[keyPath: k] } }
        }

        private let house = Household()

        /// What the view does: goes on whenever who is in or what waits has changed.
        private func follow(_ tv: Tv, _ app: AppModel) -> Task<Void, Never> {
            Task {
                var last: (UUID?, TvDesk.Stand)?, turn: Task<Void, Never>?
                while !Task.isCancelled {
                    let now = (tv.desk.held?.id, tv.desk.stand(app))
                    if last == nil || last! != now { last = now; turn?.cancel(); turn = Task { await tv.desk.settle(app) } }
                    try? await Task.sleep(for: .milliseconds(5))
                }
                turn?.cancel()
            }
        }

        private func model(_ web: Loopback, signedIn: Bool) -> AppModel {
            let store = MemoryStore(), secrets = MemoryStore()
            if signedIn { house.signIn(store, secrets) }
            return AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en"], store: store, secrets: secrets)
        }

        private func app(_ web: Loopback, signedIn: Bool) async throws -> AppModel {
            let app = model(web, signedIn: signedIn)
            if signedIn { try await house.until { app.accountRead > 0 } }
            return app
        }

        // MARK: Signed in

        @Test func aLinkWaitsForAProfileAndNothingGoesOutWithoutAYes() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            let goes = follow(tv, app)
            defer { goes.cancel() }
            tv.desk.open(tv.link)
            try await Task.sleep(for: .milliseconds(200))
            #expect(app.phase == .who && tv.desk.step == nil && tv.desk.held != nil)
            app.enter(house.me)
            try await house.until { tv.asked }
            guard case .asks(let ask, let name, let brings) = tv.desk.step else { return }
            #expect(ask.device == "Living room TV" && name == "sam" && brings)
            try await Task.sleep(for: .milliseconds(100))
            #expect(tv.count(\.made) == 0 && tv.count(\.answers) == 0)
            tv.desk.agree()
            try await house.until { tv.desk.step == .done }
            #expect(tv.count(\.made) == 1 && tv.count(\.answers) == 1)
            tv.desk.close()
            try await Task.sleep(for: .milliseconds(100))
            #expect(tv.count(\.ended) == 0 && tv.desk.step == nil && tv.desk.finished == 1)
        }

        @Test func aChildCantSetUpATv() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            app.enter(house.child)
            let goes = follow(tv, app)
            defer { goes.cancel() }
            tv.desk.open(tv.link)
            try await house.until { app.saying?.text == tr("A child's profile can't set up a TV.") }
            #expect(tv.desk.held == nil && tv.desk.step == nil)
            // It is gone for whoever comes next, too.
            app.leaveProfile(for: nil)
            app.enter(house.me)
            try await house.until { app.phase == .main && app.active?.syncId == house.me.syncId }
            try await Task.sleep(for: .milliseconds(150))
            #expect(tv.desk.step == nil)
        }

        /// The Harbor account is the primary's to manage, unless it lets the others.
        @Test func anotherProfileCantWhereItMayntManageTheAccount() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            app.enter(house.other)
            let goes = follow(tv, app)
            defer { goes.cancel() }
            tv.desk.open(tv.link)
            try await house.until { app.saying != nil }
            #expect(tv.desk.held == nil && tv.desk.step == nil)
        }

        // MARK: Signed out

        @Test func signedOutTheCodeComesFirstAndTheQuestionRightAfterTheSignIn() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: false)
            tv.answers(house)
            let goes = follow(tv, app)
            defer { goes.cancel() }
            tv.desk.scan()
            tv.desk.saw(tv.address(web), app)
            try await house.until { tv.desk.held?.known == true }
            #expect(!tv.desk.scans && tv.desk.step == nil && app.phase == .signIn)
            guard case .signedIn = await app.signIn(username: "sam", password: "password") else { Issue.record("not signed in"); return }
            // The recovery key, or this phone's own key, may still be on the page.
            try await Task.sleep(for: .milliseconds(150))
            #expect(tv.desk.step == nil)
            app.arrive()
            try await house.until { tv.asked }
            #expect(app.phase == .who, "before anybody picked a profile")
        }

        /// An account that wasn't here before gets a new model, which begins on the sign-in page with its session.
        @Test func theCodeOutlivesAChangeOfAccounts() async throws {
            let web = try await house.serve(), tv = try Tv(), first = try await app(web, signedIn: false)
            tv.answers(house)
            var goes = follow(tv, first)
            tv.desk.open(tv.link)
            try await house.until { tv.desk.held?.known == true && tv.desk.held?.before != nil }
            goes.cancel()
            // Its account isn't read yet: it goes in by itself once it is, which waits here until the page was seen.
            house.cloud.withLock { $0.held = true }
            let second = model(web, signedIn: true)
            second.go(.signIn)
            try await house.until { second.phase == .signIn }
            #expect(tv.desk.stand(second) == .signedOut && tv.desk.step == nil && tv.desk.held != nil)
            house.cloud.withLock { $0.held = false }
            goes = follow(tv, second)
            defer { goes.cancel() }
            try await house.until { tv.asked }
            if case .asks(_, let name, _) = tv.desk.step { #expect(name == second.username) }
        }

        @Test func aCodeIsForgottenAfterAWhile() async throws {
            let web = try await house.serve(), tv = try Tv(life: .milliseconds(300)), app = try await app(web, signedIn: false)
            tv.answers(house)
            let goes = follow(tv, app)
            defer { goes.cancel() }
            tv.desk.open(tv.link)
            try await house.until { tv.desk.held?.known == true }
            try await house.until { tv.desk.held == nil }
            #expect(tv.desk.step == nil)
        }

        // MARK: What the camera reads

        @Test func otherCodesAreSaidToBeOthersAndLookingGoesOn() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            app.enter(house.me)
            tv.desk.scan()
            tv.desk.saw("https://example.com/tv#ABCDEFGH23.K7QX4MD2", app)
            #expect(tv.desk.note == tr("This code isn't from a Harbor TV.") && tv.desk.scans && tv.desk.taken == nil)
            // One with another TV's code on it is no better, and isn't asked about each time it is seen.
            tv.desk.saw("\(web.origin)/tv#ABCDEFGH23.K7QX4MD3", app)
            #expect(tv.desk.taken != nil && tv.desk.note == nil)
            try await house.until { tv.desk.taken == nil }
            #expect(tv.desk.note == tr("This code isn't from a Harbor TV.") && tv.desk.scans && tv.desk.step == nil)
            let asked = web.requests.count { $0.path.hasPrefix("/tv/handover/") }
            tv.desk.saw("\(web.origin)/tv#ABCDEFGH23.K7QX4MD3", app)
            #expect(tv.desk.taken == nil)
            // The right one, seen many times, is taken once.
            for _ in 0..<5 { tv.desk.saw(tv.address(web), app) }
            try await house.until { tv.asked }
            tv.desk.saw(tv.address(web), app)
            #expect(web.requests.count { $0.path.hasPrefix("/tv/handover/") } == asked + 1)
            tv.desk.close()
            #expect(!tv.desk.scans && tv.desk.step == nil)
            tv.desk.saw(tv.address(web), app)
            #expect(tv.desk.taken == nil, "nothing is read once the page is closed")
        }

        @Test func aTvThatAsksForSomethingElseIsSentToItsPage() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: false)
            tv.answers(house)
            tv.service.withLock { $0.asks = "signin" }
            tv.desk.scan()
            tv.desk.saw(tv.address(web), app)
            try await house.until { !tv.opened.isEmpty }
            #expect(tv.opened.map(\.absoluteString) == [tv.address(web)] && !tv.desk.scans && tv.desk.held == nil)
        }

        @Test func aCodeThatHasEndedMakesRoomForTheNext() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            app.enter(house.me)
            tv.desk.scan()
            tv.desk.saw(tv.address(web), app)
            try await house.until { tv.asked }
            tv.service.withLock { $0.gone = true }
            tv.desk.agree()
            try await house.until { tv.failure == .ended }
            try await house.until { tv.count(\.ended) == 1 }
            tv.desk.scanAnother()
            #expect(tv.desk.scans && tv.desk.step == nil)
            // The TV still shows the old one: it isn't asked about again.
            tv.desk.saw(tv.address(web), app)
            #expect(tv.desk.taken == nil && tv.desk.note == tr("This code has ended. Scan the one your TV shows now."))
        }

        @Test func whatFailedIsTriedAgainOrLetBe() async throws {
            let web = try await house.serve(), tv = try Tv(), app = try await app(web, signedIn: true)
            tv.answers(house)
            app.enter(house.me)
            tv.desk.scan()
            tv.desk.saw(tv.address(web), app)
            try await house.until { tv.asked }
            tv.service.withLock { $0.down = true }
            tv.desk.agree()
            try await house.until { tv.failure == .unavailable }
            #expect(tv.count(\.made) == 1 && tv.count(\.ended) == 0)
            tv.service.withLock { $0.down = false }
            tv.desk.again(app)
            try await house.until { tv.desk.step == .done }
            #expect(tv.count(\.made) == 1)
            // Let be instead, the TV's session goes.
            tv.desk.close(); tv.desk.scan()
            tv.desk.saw(tv.address(web), app)
            try await house.until { tv.asked }
            tv.service.withLock { $0.down = true }
            tv.desk.agree()
            try await house.until { tv.failure == .unavailable }
            tv.desk.close()
            try await house.until { tv.count(\.ended) == 1 }
        }
    }
}
