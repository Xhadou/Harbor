import Foundation

/// How sharp posters are drawn (poster-card-section.tsx).
public enum PosterQuality: String, Sendable {
    case balanced, high, max
    /// Of the size it is shown at.
    public var share: Double { switch self { case .balanced: 0.7; case .high: 1; case .max: 1.6 } }

    /// TMDB keeps each poster in several sizes.
    public func address(_ url: String?) -> String? {
        switch self { case .balanced: tmdbSize(url, "w342"); case .high: url; case .max: tmdbSize(url, "original") }
    }
}

/// A TMDB picture at another of its sizes; any other address as it is.
public func tmdbSize(_ url: String?, _ size: String) -> String? { url?.replacing(/\/t\/p\/[^\/]+\//, with: "/t/p/\(size)/", maxReplacements: 1) }

/// The picture behind a featured title (use-stable-asset.ts).
public func heroArt(_ url: String?, full: Bool) -> String? { tmdbSize(url, full ? "original" : "w1280") }
