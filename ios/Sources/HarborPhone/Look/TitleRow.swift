import HarborKit
import SwiftUI

/// One line of a list: a standing picture, a name and what is to say of it. With the largest words the picture stands over them.
struct LineLook<Picture: View, Under: View>: View {
    let name: String
    var line = ""
    /// A symbol at its end.
    var trailing: String?
    @ViewBuilder let picture: () -> Picture
    @ViewBuilder let under: () -> Under
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        (size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))) {
            picture()
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(size.isAccessibilitySize ? 4 : 2)
                if !line.isEmpty { Text(verbatim: line).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(size.isAccessibilitySize ? 4 : 2) }
                under()
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            if let trailing { Image(systemName: trailing).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// How wide the pictures of a list's lines are.
enum LineSize { static let picture: CGFloat = 60 }

/// A title in a list. Pressed, its page grows out of the poster; held, it has the menu every card has.
struct TitleRow<More: View>: View {
    let title: TitleRef
    let row: String
    var line: String?
    var number: Int?
    /// A symbol at its end.
    var trailing: String?
    /// How far it was watched.
    var progress: Double?
    /// Before the page is opened.
    var opens: () -> Void = {}
    @ViewBuilder let more: () -> More
    @Environment(\.zoom) private var zoom
    @Environment(\.editMode) private var editing

    var body: some View {
        let from = "\(row)|\(title.id)"
        Button { opens(); Way.shared.open(title, from: from) } label: {
            LineLook(name: number.map { "\($0). \(title.name)" } ?? title.name, line: line ?? LineWords.of(title), trailing: trailing) {
                PosterArt(title: title, side: LineSize.picture * 1.5).frame(width: LineSize.picture, height: LineSize.picture * 1.5)
                    .clipShape(.rect(cornerRadius: 8)).growsPage(from, zoom)
            } under: {
                if let progress, progress > 0, progress < 1 {
                    Capsule().fill(.white.opacity(0.22)).frame(width: 96, height: 4).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(4, 96 * progress)) }.padding(.top, 5).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain).disabled(editing?.wrappedValue.isEditing == true)
        .contextMenu { TitleMenu(title: title); more() }
    }
}

extension TitleRow where More == EmptyView {
    init(title: TitleRef, row: String, line: String? = nil, number: Int? = nil, trailing: String? = nil, progress: Double? = nil, opens: @escaping () -> Void = {}) {
        self.init(title: title, row: row, line: line, number: number, trailing: trailing, progress: progress, opens: opens) { EmptyView() }
    }
}

enum LineWords {
    /// "TV show · 2011": what a title is, in a list of all kinds.
    @MainActor static func of(_ t: TitleRef) -> String { TitleLine.joined([t.isMovie ? tr("Movie") : tr("TV show"), t.releaseInfo.map(years)]) }

    /// "2011-" is a show that goes on; a dash with nothing after it says nothing to anybody.
    static func years(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "-– ")).replacingOccurrences(of: "-", with: "–") }
}

/// A line before it is known.
struct LineWaiting: View {
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 8).fill(Theme.surface).frame(width: LineSize.picture, height: LineSize.picture * 1.5)
            VStack(alignment: .leading, spacing: 9) { ForEach([170.0, 110], id: \.self) { RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: $0, height: 12) } }
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// A list's line on the page's black, from edge to edge of what is on a page.
    func plainLine(_ top: CGFloat = 6, _ bottom: CGFloat = 6) -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: top, leading: Theme.inset, bottom: bottom, trailing: Theme.inset))
    }

    /// A list that is a page of its own.
    func pageList() -> some View { listStyle(.plain).scrollContentBackground(.hidden).background(Theme.canvas).environment(\.defaultMinListRowHeight, 1) }
}

/// The name over part of a list, and what is on its other side.
struct ListHead<Side: View>: View {
    let title: String
    @ViewBuilder let side: () -> Side
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        // At the largest text what stands beside the words goes under them, so no word is broken.
        let line = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        line {
            Text(title).font(.title3.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            side().font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        // The list holds its headers a little further out than its lines.
        .textCase(nil).listRowInsets(EdgeInsets(top: 14, leading: Theme.inset, bottom: 8, trailing: Theme.inset))
    }
}
extension ListHead where Side == EmptyView { init(_ title: String) { self.init(title: title) { EmptyView() } } }

/// One quiet line over what is there: it is what was kept, or not all of it.
struct QuietLine: View {
    let symbol: String
    let words: String
    var body: some View {
        // Not a Label: in a list that keeps a wide column for its symbol.
        HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: symbol).accessibilityHidden(true); Text(words) }
            .font(.footnote).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, alignment: .leading)
    }
}
