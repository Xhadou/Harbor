import Foundation

public struct VoyageBook: Sendable {
    static let shared = "harbor.voyage.v1"
    public static func key(_ profile: String) -> String { "harbor.voyage.v1.\(profile)" }
}
