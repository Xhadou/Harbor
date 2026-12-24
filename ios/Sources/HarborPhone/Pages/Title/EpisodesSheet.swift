import HarborKit
import SwiftUI

/// All of a season under each other, and a search through every one.
struct EpisodesSheet: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: TitleSheet?

    private var list: EpisodesModel { desk.episodes }

    var body: some View {
        @Bindable var list = desk.episodes
        let title = desk.title, items = list.finds ? list.found(title) : list.items(title), next = items.first { !title.watched.contains($0.video.key) }?.id
        NavigationStack {
            ScrollViewReader { scroll in
                List(items) { e in
                    Button { dismiss(); desk.press(e.video, app) } label: { EpisodeRow(facts: EpisodeFacts(e, in: title, next: e.id == next, app)) }
                        .contextMenu { EpisodeDeedsMenu(desk: desk, item: e, sheet: $sheet) { dismiss() } }
                        .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 7, leading: Theme.inset, bottom: 7, trailing: Theme.inset))
                        .onAppear { if app.active?.kid != true { list.need(e.video) } }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .onAppear { if let at = title.opening?.episode.id, items.contains(where: { $0.id == at }) { scroll.scrollTo(at, anchor: .center) } }
            }
            .overlay {
                if items.isEmpty {
                    if list.gathering { ProgressView() } else { Nothing(symbol: "magnifyingglass", title: list.finds ? tr("No episodes match \"{q}\"", ["q": list.query]) : tr("No episodes found for this season.")) }
                }
            }
            .searchable(text: $list.query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search episodes")).autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .principal) { SeasonMenu(desk: desk) }
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $sheet) { TitleSheetPage(sheet: $0, desk: desk).environment(app) }
        .onAppear { list.searching = true }
        .onDisappear { list.searching = false }
        .task(id: list.finds) { if list.finds { await list.gather(desk.title) } }
    }
}
