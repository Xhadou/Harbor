import CoreGraphics
import HarborKit
import UIKit

/// How far up the foot of the controls reaches, its row over the line, and how wide the buttons in that are.
struct BarsFoot: Equatable { var height: CGFloat = 118, row: CGFloat = 68, buttons: CGFloat = 150 }

/// Where everything stands while the controls are up, so that nothing lies on anything: the buttons in the middle
/// halfway between the top row and the foot, and out of the way of the subtitles, two lines of them at least. Where all of it doesn't
/// fit, the buttons go up and get smaller; then Skip Intro and Up Next go down beside the buttons at the foot; last,
/// the words are drawn smaller.
struct BarsRoom: Equatable {
    /// The middle of the three, and how large and how far apart they are. No `skip`: only Play has room.
    private(set) var at = CGPoint.zero, play = Self.most, skip = Self.skips, gap = Self.apart
    /// Skip Intro and Up Next stand in the row of the buttons at the foot, not over it.
    private(set) var inRow = false
    /// How much smaller than the viewer wants them the words are.
    private(set) var shrink = 1.0
    /// The share of the height, from below, that subtitles are kept out of.
    private(set) var cover = 0.0

    static let gap: CGFloat = 8, least: CGFloat = 44
    /// Where the rows at the top and the foot begin and end, and the lower edge of the top one.
    static let side: CGFloat = 60, top: CGFloat = 20, topEnd: CGFloat = 70
    /// What Close, the window and the volume take of the top row.
    static let leading: CGFloat = 162, volume: CGFloat = 194
    private static let most: CGFloat = 84, skips: CGFloat = 62, apart: CGFloat = 54

    /// `pills`: Skip Intro and Up Next as they stand over the foot. `words`: how tall they are; 0 without any. `fixed`: what of that stays when they are drawn smaller. `low`: how far up they stand by themselves.
    init(_ size: CGSize, foot: CGFloat, pills: CGSize = .zero, words: CGFloat = 0, fixed: CGFloat = 0, low: CGFloat = 0, panel: Bool = false, volume: Bool = true) {
        guard size.width > 0, size.height > 0, foot > 0 else { return }
        let h = size.height, end = panel ? size.width - PlayerPanel.width - 82 : size.width - Self.side
        cover = (foot + Self.gap) / h
        // Between the ends of the top row, or under it.
        let up = (Self.side + Self.leading + 12)...max(Self.side + Self.leading + 12, volume && !panel ? size.width - Self.side - Self.volume - 12 : end)
        let roof = up.upperBound - up.lowerBound >= Self.most ? Self.top : Self.topEnd + Self.gap

        func stand(_ pills: CGFloat, _ words: CGFloat) -> (y: CGFloat, size: CGFloat)? {
            // The subtitles are lifted by one percent more than they have to be (SubtitleLook.clearance).
            let lifted = max(foot, pills) + Self.gap + h / 100, end = h - max(lifted, low), begin = end - words, half = Self.most / 2, y = (Self.topEnd + h - foot) / 2
            // Lifted, they don't go up behind the top row. Whoever wants them up there has them there.
            if words > 0, lifted > low, begin < Self.topEnd + 2 { return nil }
            if words == 0 || y + half + Self.gap <= begin || y - half - Self.gap >= end { return (y, Self.most) }
            let over = begin - Self.gap - roof, under = h - foot - Self.gap - end - Self.gap
            if over >= Self.most { return (begin - Self.gap - half, Self.most) }
            if under >= Self.most { return (end + Self.gap + half, Self.most) }
            guard max(over, under) >= Self.least else { return nil }
            return over >= under ? (roof + over / 2, over) : (end + Self.gap + under / 2, under)
        }

        let raised = pills.height > 0 ? foot + Self.gap + pills.height : 0
        var y: CGFloat
        if let s = stand(raised, words) { (y, play) = s } else {
            inRow = pills.height > 0
            if let s = stand(0, words) { (y, play) = s } else {
                let there = h - max(foot + Self.gap + h / 100, low) - Self.gap - Self.least - roof
                shrink = min(1, max(0.2, (there - fixed) / max(1, words - fixed)))
                play = Self.least
                y = roof + play / 2
            }
        }
        skip = max(Self.least, play * Self.skips / Self.most)

        var from = Self.side, to = end
        if y - play / 2 < Self.topEnd + Self.gap { from = up.lowerBound; to = up.upperBound }
        if raised > 0, !inRow, y + play / 2 + Self.gap > h - raised { to = min(to, size.width - Self.side - pills.width - 12) }
        let middle = panel ? (Self.side + end) / 2 : size.width / 2
        // Nearer to each other sooner than out of the middle.
        var room = min(middle - from, to - middle) - play / 2 - skip
        if room < 20 { room = (to - from) / 2 - play / 2 - skip }
        if room < 12 { skip = 0 }
        gap = min(Self.apart, max(0, room))
        let half = play / 2 + (skip > 0 ? gap + skip : 0)
        at = CGPoint(x: max(from + half, min(to - half, middle)), y: y)
    }
}

extension BarsRoom {
    /// As it is on this film now.
    @MainActor init(_ model: PlayerModel, _ size: CGSize, lines: Int, foot: CGFloat, pills: CGSize, volume: Bool) {
        let tracks = model.state.subtitleTracks, line = Self.line(model.subtitleLook.size, size.height)
        let words = tracks.contains(where: \.selected) ? line * CGFloat(lines) : 0
        // Another language stands over the first line, by eight percent (TrackRules), and mpv draws both alike.
        let second = words > 0 && !model.secondOnTop && tracks.contains(where: \.second) ? size.height * 0.08 : 0
        self.init(size, foot: foot, pills: pills, words: words + second, fixed: second, low: model.lineFootAtRest * size.height, panel: model.panel != nil, volume: volume)
    }

    /// One line of subtitles: mpv reckons with 720 lines to the screen.
    static func line(_ size: Double, _ height: CGFloat) -> CGFloat { min(128, max(12.8, size)) / 720 * height }

    /// What is said now, and what its lines depend on.
    struct Cue: Equatable {
        let text: String, look: SubtitleLook, wide: CGFloat, height: CGFloat

        @MainActor init(_ model: PlayerModel, _ size: CGSize) {
            let s = model.state, shape = s.videoWidth.flatMap { w in s.videoHeight.map { CGFloat(w) / CGFloat(max($0, 1)) } } ?? 0
            // One with places of its own stays in them, and can say much more than stands at the foot.
            text = model.styledSubtitle ? "" : s.subtitleText
            look = model.subtitleLook; height = size.height
            // Words stay inside the picture.
            wide = shape > 0 && !model.fills ? min(size.width, size.height * shape) : size.width
        }

        /// As large as the viewer wants it.
        var said: Said { Said(lines: lines(text, look, CGSize(width: wide, height: height)), wide: wide, line: line(look.size, height)) }
    }

    /// How many lines it takes, where a line is so wide and so tall.
    struct Said: Equatable {
        var lines: Int, wide: CGFloat, line: CGFloat

        /// The lines room is made for, two at least. Never fewer than `old` had while the controls are up, they would go up and
        /// down with what is said; but before the phone was turned the same words took many more.
        func kept(_ before: Int, since old: Said?) -> Int { max(old?.wide == wide && old?.line == line ? before : 2, lines) }
    }

    /// Broken where they are too long for the picture, which keeps mpv's 25 of its 720 lines free at each side.
    static func lines(_ text: String, _ look: SubtitleLook, _ size: CGSize) -> Int {
        guard !text.isEmpty, size.width > 0, size.height > 0 else { return 0 }
        let plain = UIFont(name: look.family, size: 100) ?? UIFont(name: "Helvetica Neue", size: 100) ?? .systemFont(ofSize: 100)
        let face = look.bold ? plain.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: 100) } ?? plain : plain
        // A line's height is what the size says, from the top of the letters to their foot.
        let font = face.withSize(line(look.size, size.height) / (face.ascender - face.descender) * 100), room = size.width - 50 / 720 * size.height
        return text.split(separator: "\n").reduce(0) { sum, part in
            var here = 1, taken: CGFloat = 0
            for word in part.split(separator: " ") {
                let w = (String(word) as NSString).size(withAttributes: [.font: font]).width, gap = (" " as NSString).size(withAttributes: [.font: font]).width
                if taken > 0, taken + gap + w > room { here += 1; taken = w } else { taken += (taken > 0 ? gap : 0) + w }
                // Letters without spaces between words break anywhere.
                if taken > room { here += Int(taken / room); taken = taken.truncatingRemainder(dividingBy: room) }
            }
            return sum + here
        }
    }
}
