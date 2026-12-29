import HarborKit
import SwiftUI

/// Under a long season in the grid: where one is in it, the other pages, and a field for an episode's number (episode-pager.tsx).
struct EpisodePager: View {
    let page: Int
    let total: Int
    let last: Int
    let nav: CardNav
    let turn: (Int) -> Void
    let find: (Int) -> Void
    let writing: (Bool) -> Void
    @State private var number = ""
    @FocusState private var on: Bool

    static let row = "episodePages"
    /// What the keys stop at.
    static func items(_ page: Int, _ total: Int) -> [String] { EpisodePages.window(page, EpisodePages.count(total)).compactMap { $0.map(String.init) } }

    var body: some View {
        let count = EpisodePages.count(total), at = EpisodePages.range(page, of: total)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { words(at); Spacer(minLength: 16); pages(count); Spacer(minLength: 16); field }
            VStack(alignment: .leading, spacing: 14) { HStack { words(at); Spacer(minLength: 16); field }; pages(count) }
        }
    }

    private func words(_ at: Range<Int>) -> some View {
        Text(tr("{start}-{end} of {total}", ["start": at.lowerBound + 1, "end": at.upperBound, "total": total])).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle).fixedSize()
    }

    private func pages(_ count: Int) -> some View {
        HStack(spacing: 4) {
            step("chevron.backward.2", tr("First page"), page == 0) { turn(0) }
            step("chevron.backward", tr("Previous"), page == 0) { turn(page - 1) }
            ForEach(Array(EpisodePages.window(page, count).enumerated()), id: \.offset) { _, p in
                if let p { PageNumber(number: p, on: p == page, nav: nav) { turn(p) } } else { Text(verbatim: "…").font(Typeface.body).foregroundStyle(Theme.inkSubtle).frame(width: 20) }
            }
            step("chevron.forward", tr("Next"), page == count - 1) { turn(page + 1) }
            step("chevron.forward.2", tr("Last page"), page == count - 1) { turn(count - 1) }
        }
        .fixedSize()
    }

    private func step(_ symbol: String, _ label: String, _ off: Bool, _ press: @escaping () -> Void) -> some View {
        EpisodeAside(symbol: symbol, label: label, size: 34, press: press).disabled(off).opacity(off ? 0.3 : 1)
    }

    private var field: some View {
        TextField("", text: $number, prompt: Text(tr("Go to ep")).foregroundStyle(Theme.inkSubtle))
            .textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(Typeface.body).monospacedDigit().focused($on)
            .padding(.horizontal, 12).frame(width: 116, height: 34).background(Theme.fillWell, in: .rect(cornerRadius: 10))
            .accessibilityLabel(tr("Go to episode"))
            .onChange(of: number) { _, s in let kept = s.filter(\.isNumber); if kept != s { number = kept } }
            .onSubmit { if let n = Int(number), (1...max(last, 1)).contains(n) { on = false; number = ""; find(n) } }
            .onKeyPress(.escape) { on = false; return .handled }
            .onChange(of: on) { _, now in writing(now) }
    }
}

private struct PageNumber: View {
    let number: Int
    let on: Bool
    let nav: CardNav
    let press: () -> Void

    var body: some View {
        let id = CardID(row: EpisodePager.row, item: String(number)), lit = nav.lit(id).on
        let _ = nav.pressing(id, press)
        Button(action: press) {
            Text(verbatim: "\(number + 1)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(on ? Theme.canvas : lit ? Theme.ink : Theme.inkMuted)
                .padding(.horizontal, 8).frame(minWidth: 34, minHeight: 34)
                .background(on ? Theme.ink.opacity(lit ? 1 : 0.92) : lit ? Theme.fill : .clear, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { nav.hover(id, $0) }.animation(Motion.quick, value: lit)
        .accessibilityAddTraits(on ? .isSelected : [])
        .id(id.key)
    }
}
