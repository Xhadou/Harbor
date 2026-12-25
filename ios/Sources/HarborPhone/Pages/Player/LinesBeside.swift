import CoreText
import HarborKit
import HarborPlayer
import SwiftUI
import UIKit

/// The subtitles while a panel is open: in the middle of what it leaves free, and broken to that width. mpv only knows
/// the middle of the picture, so its own are put out and drawn here meanwhile; those that bring a layout of their own
/// stay mpv's and are given margins.
struct LinesBeside: View {
    let model: PlayerModel
    let room: CGSize
    /// How much smaller than the viewer wants them the words are.
    let shrink: Double
    /// Drawn here, and moved over.
    @State private var drawn = false
    @State private var over = false
    /// How tall the main line stands, for the other language over it.
    @State private var tall: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the words are. Margins are in the units of one track's script: another track is another thing to do.
    enum Kind: Hashable {
        case none, plain, styled(Int?)

        /// Pictures of words have their place in the film and can't be moved.
        init(_ tracks: [Track], styled: Bool) {
            let on = tracks.filter { $0.selected || $0.second }
            self = on.isEmpty || on.contains { LinesBeside.isPicture($0.codec) } ? .none : styled ? .styled(on.first(where: \.selected)?.number) : .plain
        }
        var isStyled: Bool { if case .styled = self { true } else { false } }
    }
    private var kind: Kind { model.panel == nil || model.pip.on ? .none : Kind(model.state.subtitleTracks, styled: model.styledSubtitle) }
    /// Until it is so, or for that long at most. False only where the task was cancelled.
    static func wait(for most: Duration = .seconds(3), _ isSo: () async -> Bool) async -> Bool {
        let end = ContinuousClock.now + most
        while !Task.isCancelled, !(await isSo()), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(120)) }
        return !Task.isCancelled
    }

    static func isPicture(_ codec: String?) -> Bool { ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub", "pgssub", "dvdsub", "dvbsub"].contains(codec ?? "") }

    var body: some View {
        ZStack { if drawn { lines } }
            .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false).accessibilityHidden(true)
            .task(id: kind) { await follow(kind) }
            .onDisappear { if drawn { model.showLines(true) } }
    }

    private var lines: some View {
        let state = model.state, look = model.subtitleLook, one = room.height / 720, foot = model.mainLineFoot * room.height
        // mpv gives only the main one the viewer's size.
        var second = look
        second.size = BarsRoom.secondSize
        return ZStack(alignment: .bottom) {
            words(state.subtitleText, look, one, shrink).onGeometryChange(for: CGFloat.self, of: \.size.height) { tall = $0 }.padding(.bottom, foot)
            // As far over it as mpv has it, until that has broken into more lines.
            if !model.secondOnTop { words(state.secondText, second, one, 1).padding(.bottom, foot + max(room.height * 0.08, over ? tall : 0)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .top) { if model.secondOnTop { words(state.secondText, second, one, 1) } }
    }

    /// At their old place or their new one. Where they have to break anew, the one fades into the other on the way.
    @ViewBuilder private func words(_ text: String, _ look: SubtitleLook, _ one: CGFloat, _ shrink: Double) -> some View {
        if !text.isEmpty {
            let free = BarsRoom.beside(room), whole = Self.whole(model, room), at = over ? free : whole
            let widths = WordWidths(text, look, room.height, shrink: shrink), there = free.upperBound - free.lowerBound, breaks = widths.lines(in: there) > widths.own
            let place = Alignment(horizontal: look.alignX == "left" ? .leading : look.alignX == "right" ? .trailing : .center, vertical: .bottom)
            let face = SubtitleFace(look), letters = BarsRoom.line(look.size, room.height) * shrink / face.line
            let one = SubtitleWords(text: text, look: look, one: one, scale: shrink * face.share, asDrawn: true)
                .lineSpacing(max(0, face.between * letters)).padding(.top, face.over * letters).padding(.bottom, face.under * letters)
                .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: place) {
                one.frame(width: widths.even(in: whole.upperBound - whole.lowerBound), alignment: place).opacity(breaks && over ? 0 : 1)
                if breaks { one.frame(width: widths.even(in: there), alignment: place).opacity(over ? 1 : 0) }
            }
            .frame(width: at.upperBound - at.lowerBound, alignment: place)
            .padding(.leading, at.lowerBound).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Where mpv has them: inside the picture, and 25 of its 720 lines from each side.
    static func whole(_ model: PlayerModel, _ room: CGSize) -> ClosedRange<CGFloat> {
        let s = model.state, shape = s.videoWidth.flatMap { w in s.videoHeight.map { CGFloat(w) / CGFloat(max($0, 1)) } } ?? 0, edge = 25 / 720 * room.height
        let picture = shape > 0 && !model.fills ? min(room.width, room.height * shape) : room.width, from = (room.width - picture) / 2 + edge
        return from...max(from, room.width - from)
    }

    private func follow(_ kind: Kind) async {
        switch kind {
        case .plain:
            await model.keepStyled(within: nil, room)
            if !drawn {
                // First here and then away there, which mpv is a few frames late with; its place is on the way down by then.
                drawn = true
                guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
            }
            model.showLines(false)
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { over = true }
        case .styled, .none:
            if drawn {
                let away = model.pip.on
                await withCheckedContinuation { done in
                    withAnimation(away ? nil : Motion.pick(Motion.quick, reduce: reduceMotion), completionCriteria: .logicallyComplete) { over = false } completion: { done.resume() }
                }
                guard !Task.isCancelled else { return }
                model.showLines(true)
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                drawn = false
            }
            await model.keepStyled(within: kind.isStyled ? BarsRoom.beside(room) : nil, room)
        }
    }
}

extension PlayerModel {
    /// mpv's own lines, both of them; what is said goes on being told either way.
    func showLines(_ on: Bool) {
        let on = on && !(pip.on && appModel?.settings?["subShowInPip"]?.bool == false)
        player.set("sub-visibility", on ? "yes" : "no")
        if on { showSecondByPlayer() } else { player.set("secondary-sub-visibility", "no") }
    }

    /// Lines with a layout of their own are broken and centred inside `free`; a sign with a place in the picture stays there.
    func keepStyled(within free: ClosedRange<CGFloat>?, _ room: CGSize) async {
        let look = subtitleLook, name = "sub-ass-style-overrides", usual = Dictionary(look.properties) { $1 }[name] ?? ""
        guard free != nil || input.styledAside, !ownOptions.contains(name), !ownOptions.contains("sub-ass-override") else { return }
        var all = usual.isEmpty ? [] : [usual]
        if let free {
            let head = await player.property("sub-ass-extradata") ?? "", s = state
            guard !Task.isCancelled else { return }
            let shape = s.videoWidth.flatMap { w in s.videoHeight.map { CGFloat(w) / CGFloat(max($0, 1)) } } ?? 16 / 9
            let wide = fills ? max(room.width, room.height * shape) : min(room.width, room.height * shape)
            let m = StyledMargins(free, picture: wide, room: room.width, script: StyledMargins.width(head))
            all += ["MarginL=\(m.left)", "MarginR=\(m.right)"]
        }
        // For this mpv reads the track anew and has only the last line at hand: of two at once, a sign and what is said, one would be
        // gone. Then it waits, and meanwhile they stand where they stood; but a sign can stay for a whole scene.
        guard await LinesBeside.wait({ (await self.player.property("sub-text/ass-full") ?? "").components(separatedBy: "Dialogue:").count <= 2 }) else { return }
        input.styledAside = free != nil
        // "no" would leave out these as well.
        if look.own == "no" { player.set("sub-ass-override", free == nil ? "no" : "yes") }
        player.set(name, all.joined(separator: ","))
    }
}

/// The letters as libass measures them: by what the font tells Windows, which is more than it tells everyone else.
struct SubtitleFace {
    let font: CTFont
    /// A line of it, for letters of size 1; what that is above, below and between lines more than SwiftUI's; and how
    /// large the letters are against those of `SubtitleWords`.
    let line: CGFloat, over: CGFloat, under: CGFloat, between: CGFloat, share: Double

    init(_ look: SubtitleLook) {
        let plain = CTFontCreateWithName(look.family as CFString, 100, nil)
        font = look.bold ? CTFontCreateCopyWithSymbolicTraits(plain, 100, nil, .traitBold, .traitBold) ?? plain : plain
        let up = CTFontGetAscent(font) / 100, down = CTFontGetDescent(font) / 100, usual = max(0.01, (CTFontGetAscent(plain) + CTFontGetDescent(plain)) / 100)
        let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []).map { [UInt8]($0 as Data) } ?? [], em = CGFloat(max(1, CTFontGetUnitsPerEm(font)))
        func value(_ at: Int) -> CGFloat { table.count > at + 1 ? CGFloat(Int(table[at]) << 8 | Int(table[at + 1])) / em : 0 }
        let high = value(74), low = value(76), told = high + low > 0
        line = told ? high + low : max(0.01, up + down)
        // iOS gives some of the old typefaces more than they ask for.
        let set = [NSAttributedString.Key.font: font], usually = (("A\nA" as NSString).size(withAttributes: set).height - ("A" as NSString).size(withAttributes: set).height) / 100
        between = line - usually; under = told ? low - down : 0; over = between - under
        share = usual / line
    }
}

/// Margins in the units of a subtitle's own script, which is as wide as the picture.
struct StyledMargins: Equatable {
    let left: Int, right: Int

    init(_ free: ClosedRange<CGFloat>, picture: CGFloat, room: CGFloat, script: CGFloat) {
        let from = (room - picture) / 2, one = picture > 0 ? script / picture : 0
        left = Int(max(0, (free.lowerBound - from) * one).rounded()); right = Int(max(0, (from + picture - free.upperBound) * one).rounded())
    }

    /// libass's own where it says none.
    static func width(_ head: String) -> CGFloat { head.firstMatch(of: /(?i)PlayResX:\s*(\d+)/).flatMap { Double($0.1) }.flatMap { $0 > 0 ? CGFloat($0) : nil } ?? 384 }
}
