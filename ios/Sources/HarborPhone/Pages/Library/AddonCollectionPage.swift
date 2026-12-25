import HarborKit
import SwiftUI

/// One of an addon's own collections: the titles in it. Where its addon knows of none, it is an ordinary title after all.
struct AddonCollectionPage: View {
    let title: TitleRef
    @State private var members: [TitleRef]?
    @State private var art: String?
    @State private var story: String?
    @State private var failed = false
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width

    private var tall: CGFloat { min(440, width * 0.95) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Banner(url: art ?? title.background, or: title.poster, height: tall) {
                    VStack(spacing: 10) {
                        Text(verbatim: title.name).font(.largeTitle.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                        Text(members.map { titleCount($0.count) } ?? " ").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).contentTransition(.opacity)
                    }
                    .padding(.horizontal, Theme.inset)
                }
                if let words = (story ?? title.description)?.nilIfBlank { StoryPart(words: words).transition(.opacity) }
                if failed { Failed(why: .unreachable) { Task { await load() } }.frame(maxWidth: .infinity) }
                else if members?.isEmpty == true { Nothing(symbol: "rectangle.stack", title: tr("No titles found in this collection.")).frame(maxWidth: .infinity) }
                else { TitleWall(id: "members", items: members ?? [], going: members == nil) }
            }
            .padding(.bottom, 40)
        }
        .artPage(title.name, until: tall - 160)
        .task { await load() }
    }

    private func load() async {
        guard members == nil, let b = app.browse else { return }
        withAnimation(Motion.quick) { failed = false }
        if let known = title.members, !known.isEmpty { return withAnimation(Motion.quick) { members = known } }
        guard title.origin != nil, let base = app.addons.first(where: { $0.origin == title.origin })?.base else { return plain() }
        do {
            let c = try await b.browsing.collection(at: base, type: title.type, id: title.id)
            if c.members.isEmpty { return plain() }
            withAnimation(Motion.quick) { art = c.background; story = c.story; members = c.members.map(TitleRef.init) }
        } catch is CancellationError {} catch { withAnimation(Motion.quick) { failed = true } }
    }

    private func plain() {
        var t = title
        t.members = nil
        if !Way.shared.turn(.addonCollection(title), into: .title(t)) { withAnimation(Motion.quick) { members = [] } }
    }
}
