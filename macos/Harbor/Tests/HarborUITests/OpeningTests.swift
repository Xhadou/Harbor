import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// How often the account is asked for while Harbor opens. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(2)))
    struct OpeningTests {
        private let house = Household()
        private var cloud: Locked<Household.Cloud> { house.cloud }

        private func opens(_ web: Loopback) -> AppModel {
            let store = MemoryStore(), secrets = MemoryStore()
            house.signIn(store, secrets)
            return AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en", "HARBOR_DEV_SETTINGS": #"{"homeMode":"classic","heroFeed":"classic"}"#], store: store, secrets: secrets)
        }
        private func stands(_ app: AppModel) async throws { try await house.until { app.phase == .main && app.libraryIsOurs && !app.homeLoading } }

        @Test func whoComesInAtOnceWaitsForTheOneReading() async throws {
            let web = try await house.serve()
            cloud.withLock { $0.states = 0; $0.held = true }
            let app = opens(web)
            app.enter(house.me)
            try await house.until { cloud.withLock { $0.states } == 1 }
            try await Task.sleep(for: .milliseconds(200))
            #expect(cloud.withLock { $0.states } == 1 && app.accountRead == 0 && !app.libraryIsOurs)
            cloud.withLock { $0.held = false }
            try await house.until { app.accountRead > 0 }
            let read = app.accountRead
            try await stands(app)
            #expect(app.accountRead == read && app.profiles.count == house.all.count)
        }

        @Test func onlyTheFirstToComeInAfterItIsNotAskedFor() async throws {
            let web = try await house.serve(), app = opens(web)
            try await house.until { app.accountRead > 0 }
            // What else goes on with the opening is over by then.
            try await Task.sleep(for: .milliseconds(500))
            let read = app.accountRead
            app.enter(house.other)
            try await stands(app)
            #expect(app.accountRead == read)
            // Another device may have changed things by the time of the next.
            app.enter(house.me)
            try await house.until { app.accountRead > read }
            try await stands(app)
        }
    }
}
