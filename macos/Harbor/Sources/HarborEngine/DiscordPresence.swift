import Foundation

/// What is playing, shown in Discord on this Mac. Off until it is switched on.
public struct DiscordPresence: Sendable {
    let engine: Engine

    /// Pictures and links that are not https are left out.
    public struct Activity: Encodable, Equatable, Sendable {
        public enum Kind: String, Encodable, Sendable { case watching, listening }
        public struct Button: Encodable, Equatable, Sendable {
            public var label: String
            public var url: String
            public init(label: String, url: String) {
                self.label = label
                self.url = url
            }
        }

        public var kind = Kind.watching
        public var details: String?
        public var detailsURL: String?
        public var state: String?
        public var stateURL: String?
        public var posterURL: String?
        public var posterText: String?
        public var posterLink: String?
        public var badgeURL: String?
        public var badgeText: String?
        public var badgeLink: String?
        /// Discord counts between the two; neither is shown while paused.
        public var start: Date?
        public var end: Date?
        public var paused = false
        public var partyID: String?
        public var partySize: Int?
        public var partyLimit: Int?
        /// Two at most.
        public var buttons: [Button] = []

        public init(details: String? = nil, state: String? = nil) {
            self.details = details
            self.state = state
        }

        enum CodingKeys: String, CodingKey {
            case kind = "activityType", details, detailsURL = "detailsUrl", state, stateURL = "stateUrl"
            case posterURL = "posterUrl", posterText = "largeText", posterLink = "largeUrl"
            case badgeURL = "smallImageUrl", badgeText = "smallText", badgeLink = "smallUrl"
            case start = "startTs", end = "endTs", paused, partyID = "partyId", partySize, buttons
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(kind, forKey: .kind)
            try values.encodeIfPresent(details, forKey: .details)
            try values.encodeIfPresent(detailsURL, forKey: .detailsURL)
            try values.encodeIfPresent(state, forKey: .state)
            try values.encodeIfPresent(stateURL, forKey: .stateURL)
            try values.encodeIfPresent(posterURL, forKey: .posterURL)
            try values.encodeIfPresent(posterText, forKey: .posterText)
            try values.encodeIfPresent(posterLink, forKey: .posterLink)
            try values.encodeIfPresent(badgeURL, forKey: .badgeURL)
            try values.encodeIfPresent(badgeText, forKey: .badgeText)
            try values.encodeIfPresent(badgeLink, forKey: .badgeLink)
            try values.encodeIfPresent(start.map(Self.stamp), forKey: .start)
            try values.encodeIfPresent(end.map(Self.stamp), forKey: .end)
            try values.encode(paused, forKey: .paused)
            try values.encodeIfPresent(partyID, forKey: .partyID)
            if let partySize { try values.encode([partySize, partyLimit ?? partySize], forKey: .partySize) }
            try values.encode(buttons, forKey: .buttons)
        }

        private static func stamp(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970) }
    }

    public func setEnabled(_ enabled: Bool) async throws { try await engine.run("discord_set_enabled", ["on": enabled]) }
    public func show(_ activity: Activity) async throws { try await engine.run("discord_set_presence", ["p": activity]) }
    public func clear() async throws { try await engine.run("discord_clear") }
}
