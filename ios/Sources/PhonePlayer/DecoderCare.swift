/// Which of the phone's decoders mpv is asked for. iOS takes them from an app that is away; mpv makes a new one when
/// it is asked for the same under its other name.
struct DecoderCare: Equatable {
    static let usual = "videotoolbox", again = "videotoolbox,videotoolbox-copy"
    /// The profile wants mpv's own, on the processor.
    var off = false
    private var other = false, tries = 0

    mutating func another() -> String? {
        guard !off else { return nil }
        other.toggle()
        return other ? Self.again : Self.usual
    }

    /// For drawing with the processor, and back with the GPU.
    mutating func drawing(software: Bool) -> String? {
        other = false
        return off ? nil : software ? "videotoolbox-copy" : Self.usual
    }

    mutating func away() { tries = 0 }
    /// Seen again, and still on the processor (`hwdec-current`): asked once more, twice at most.
    mutating func isLost(_ current: String?) -> Bool {
        guard !off, current == "no", tries < 2 else { return false }
        tries += 1
        return true
    }
}
