import Foundation

/// Why the engine refused or failed. The message is written for a person and holds no address,
/// token or path; `code` is set where the app does something about it.
public struct EngineError: Error, Equatable, Sendable {
    /// Such as `ROKU_MEDIA_ASSISTANT_MISSING`.
    public let code: String?
    public let message: String

    public init(_ message: String, code: String? = nil) {
        self.message = message
        self.code = code
    }

    public static let notBuilt = EngineError("The engine library is not part of this build: run macos/scripts/build-engine.sh.")
    public static let notRunning = EngineError("The engine is not running.")
    public static let stopped = EngineError("The engine was stopped.")

    /// Some of the engine's errors open with a code: "ROKU_ECP_BLOCKED: this Roku …".
    init(answer: String) {
        if answer == "engine stopped" {
            self = .stopped
            return
        }
        guard let colon = answer.range(of: ": "),
              answer[..<colon.lowerBound].wholeMatch(of: /[A-Z][A-Z_]+/) != nil
        else {
            self.init(answer)
            return
        }
        self.init(String(answer[colon.upperBound...]), code: String(answer[..<colon.lowerBound]))
    }
}

extension EngineError: LocalizedError {
    public var errorDescription: String? { message }
}
