import Foundation

/// A picture of the film, or that there is none to be had at that place.
public struct FilmPicture: Sendable {
    public let seconds: Double
    public let jpeg: Data?
    public init(_ seconds: Double, _ jpeg: Data?) { self.seconds = seconds; self.jpeg = jpeg }
}

/// Takes the seek bar's pictures of one film beside the player: the Mac's by the engine, the phone's by an mpv
/// of its own. One every two seconds of the film at most.
public protocol FilmCamera: AnyObject, Sendable {
    /// Every picture as it is done.
    var taken: AsyncStream<FilmPicture> { get }
    /// Opens the film; false where it can't.
    func open() async -> Bool
    /// Gets ready before anything is wanted.
    func prepare() async
    /// The picture where it is there at once; else it follows in `taken`.
    func picture(at seconds: Double) async -> Data?
    /// Pictures for when nothing else is wanted: these places first, then along the whole film when its length is
    /// given. None stops that. `pointed`: somebody looks along the bar right now.
    func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async
    /// Places there is a picture of already, from an earlier time: every two seconds one.
    func know(_ places: Set<Int>)
    /// Which place's picture stands for this one: several lie nearest to the same key picture.
    func place(for seconds: Double) -> Double
    func stop()
}

extension FilmCamera {
    public func know(_ places: Set<Int>) {}
    public func place(for seconds: Double) -> Double { seconds }
}

extension PicturePlaces {
    /// Places over the whole film, each round filling in between those of the round before, so that however few
    /// there are they lie evenly.
    public static func spread(over duration: Double, most: Int, apart: Double) -> [Double] {
        guard duration > 0, most > 0 else { return [] }
        var parts = 1, out: [Double] = []
        while out.count < most, duration / Double(parts * 2) >= apart {
            for i in stride(from: 1, to: parts * 2, by: 2) where out.count < most { out.append(duration * Double(i) / Double(parts * 2)) }
            parts *= 2
        }
        return out
    }
}
