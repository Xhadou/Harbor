import Foundation
import HarborEngine

/// Brings a file from its address to its place: the engine on a Mac, the system's own background session on a phone.
@MainActor
protocol FetchesFiles {
    /// From an address, and from where an earlier try stopped if something of it is there.
    func start(_ r: Downloads.Request) -> AsyncThrowingStream<Downloads.Progress, any Error>
    /// One that goes on without being given its address again; nil: it needs one. `wanted` is asked last thing: it may
    /// have been stopped while it was looked for.
    func resume(_ id: String, _ file: URL, if wanted: @escaping @MainActor () -> Bool) async -> AsyncThrowingStream<Downloads.Progress, any Error>?
    /// What is there of it stays.
    func stop(_ id: String)
    func info(_ file: URL) async throws -> Downloads.FileInfo
    func delete(_ file: URL, playing: URL?, inUse: [URL], expected: Downloads.FileInfo?) async throws
    /// The network its last bytes came over; nil: that of this moment.
    func cameOverMobile(_ id: String) -> Bool?
}

extension FetchesFiles {
    func cameOverMobile(_ id: String) -> Bool? { nil }
}

/// The address no longer leads to the file.
struct AddressGone: Error { var status: Int }
