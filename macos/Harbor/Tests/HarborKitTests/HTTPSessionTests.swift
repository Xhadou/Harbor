import Testing
@testable import HarborKit

struct HTTPSessionTests {
    /// So a connection one client opened serves the next.
    @Test func clientsShareOneSession() {
        #expect(URLSessionHTTP().session === URLSessionHTTP().session)
    }
}
