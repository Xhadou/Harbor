import Testing
@testable import HarborUI

/// A test process has no application until something asks for one, and which test does that first
/// depends on the order they run in. An exit test starts a process where nothing has.
struct SystemTests {
    @Test func answersBeforeThereIsAnApplication() async {
        await #expect(processExitsWith: .success) {
            await MainActor.run {
                System.keepOnTop(false)
                _ = System.isActive
                _ = System.inView
                _ = System.signInWindow
                System.endTyping()
                System.announce("")
            }
        }
    }
}
