import HarborKit
import SwiftUI

/// What the profile saved: what is on its way on top, what is here below it, films first and then each show.
struct DownloadsPage: View {
    @Environment(AppModel.self) private var app
    @State private var chosen: Set<String> = []
    @State private var editing = false
    @State private var asks = false
    @State private var free: Int64 = .max

    private var center: DownloadCenter { app.extras.downloads }

    var body: some View {
        let list = DownloadsList(center.items), isEmpty = list.isEmpty && center.left.isEmpty
        List {
            if let note = Self.note(waits: center.waits, coming: !list.coming.isEmpty, free: free) { DownloadNote(note: note, center: center) }
            if !list.coming.isEmpty {
                Section { ForEach(list.coming.map { Coming(item: $0, stuck: $0.failed || center.isSilent($0)) }) { c in row(c.item) } } header: { head(tr("Downloading")) }
            }
            if !list.films.isEmpty {
                Section { ForEach(list.films) { d in row(d) } } header: { head(tr("Movies")) }
            }
            ForEach(list.shows) { g in
                Section { ForEach(g.items) { d in row(d) } } header: { head(g.items[0].name) { app.open(TitleRef(g.items[0])) } }
            }
            if !center.left.isEmpty, !editing { Section { ForEach(center.left) { LeftRow(file: $0, center: center) } } header: { head(tr("Other files")) } }
            if !isEmpty { room(center.bytes) }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .overlay {
            if isEmpty {
                Nothing(symbol: "arrow.down.circle", title: tr("No downloads yet"), text: tr("Download a movie or episode and it will appear here with its progress and offline status."), action: tr("nav.discover")) { app.backToPlace(.discover) }
            }
        }
        .navigationTitle(Place.downloads.title).navigationBarTitleDisplayMode(.large)
        .toolbar { tools(list) }
        // Its place is what is done with those picked.
        .preference(key: HidePhoneBar.self, value: editing)
        .toolbarVisibility(editing ? .hidden : .automatic, for: .tabBar)
        .animation(Motion.pick(Motion.quick, reduce: app.reduceMotion), value: center.items.map(\.id))
        .onChange(of: list.isEmpty) { if list.isEmpty { edit(false) } }
        .task(id: center.items.count { $0.status == .done }) { free = DownloadRoom.free() }
    }

    // MARK: Parts

    private func head(_ name: String, open: (() -> Void)? = nil) -> some View {
        Group {
            if let open, !editing {
                Button(action: open) { HStack(spacing: 6) { Text(name); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted) }.frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain)
            } else { Text(name).frame(minHeight: 44) }
        }
        .font(.title3.bold()).foregroundStyle(Theme.ink).textCase(nil).listRowInsets(EdgeInsets(top: 8, leading: Theme.inset, bottom: 0, trailing: Theme.inset))
    }

    private func row(_ d: DownloadItem) -> some View {
        DownloadRow(item: d, center: center, picked: editing ? chosen.contains(d.id) : nil) { if chosen.remove(d.id) == nil { chosen.insert(d.id) } }
            .swipeActions { if !editing { delete(d) } }
    }

    private func delete(_ d: DownloadItem) -> some View {
        Button(tr("Delete"), systemImage: "trash", role: .destructive) { center.run(.delete, on: [d]) }.tint(Theme.danger)
    }

    private func room(_ bytes: Int64) -> some View {
        Text(tr("{used} used, {free} free", ["used": DownloadWords.size(bytes), "free": DownloadWords.size(free)]))
            .font(.footnote).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity).padding(.vertical, 12)
            .listRowBackground(Color.clear).listRowSeparator(.hidden).opacity(free == .max ? 0 : 1)
    }

    @ToolbarContentBuilder private func tools(_ list: DownloadsList) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if editing { Button(tr("Done")) { edit(false) }.fontWeight(.semibold) } else {
                Menu(tr("More"), systemImage: "ellipsis") {
                    if !list.isEmpty { Button(tr("Select"), systemImage: "checkmark.circle") { edit(true) } }
                    Toggle(isOn: Binding { center.usesMobileData } set: { center.usesMobileData = $0 }) { Label(tr("Use mobile data"), systemImage: "antenna.radiowaves.left.and.right") }
                }
            }
        }
        if editing {
            ToolbarItem(placement: .bottomBar) {
                let all = list.ids
                Button(chosen.count == all.count ? tr("Clear") : tr("Select all")) { chosen = chosen.count == all.count ? [] : all }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button(tr("Delete"), systemImage: "trash", role: .destructive) { asks = true }.disabled(chosen.isEmpty)
                .confirmationDialog(tr("Delete {count} downloads", ["count": chosen.count]), isPresented: $asks, titleVisibility: .hidden) {
                    Button(chosen.count == 1 ? tr("Delete") : tr("Delete {count} downloads", ["count": chosen.count]), role: .destructive) {
                        center.run(.delete, on: center.items.filter { chosen.contains($0.id) })
                        edit(false)
                    }
                }
            }
        }
    }

    private func edit(_ on: Bool) { withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { editing = on; chosen = [] } }

    // MARK: What is said on top

    enum Note: Equatable { case offline, wifi, full }

    /// The one thing worth saying now.
    nonisolated static func note(waits: DownloadNet.Wait?, coming: Bool, free: Int64) -> Note? {
        if waits == .offline { return .offline }
        if waits == .wifi, coming { return .wifi }
        return free < DownloadRoom.reserve ? .full : nil
    }
}

/// The page's order of things.
struct DownloadsList {
    /// On their way, or stopped short of it.
    let coming: [DownloadItem]
    let films: [DownloadItem]
    let shows: [DownloadGroup]

    init(_ all: [DownloadItem]) {
        let here = DownloadGroup.of(all.filter { $0.status == .done })
        coming = all.filter { $0.status != .done && $0.status != .canceled }.sorted { ($0.startedAt, $0.season ?? 0, $0.episode ?? 0) < ($1.startedAt, $1.season ?? 0, $1.episode ?? 0) }
        films = here.filter { !$0.show }.flatMap(\.items)
        shows = here.filter(\.show)
    }

    var isEmpty: Bool { coming.isEmpty && films.isEmpty && shows.isEmpty }
    private var here: [DownloadItem] { films + shows.flatMap(\.items) }
    var ids: Set<String> { Set((coming + here).map(\.id)) }
    /// What lies on the phone, whole or in part.
    var bytes: Int64 { here.reduce(0) { $0 + $1.bytes } + coming.reduce(0) { $0 + $1.received } }
}

/// All that is known of it is its name.
private struct LeftRow: View {
    let file: LeftFile
    let center: DownloadCenter

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "doc").font(.title3).foregroundStyle(Theme.inkMuted).frame(width: 104, height: 58).background(Theme.surface, in: .rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: file.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).truncationMode(.middle)
                Text(DownloadWords.size(file.bytes)).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect).accessibilityElement(children: .combine)
        .swipeActions { delete.tint(Theme.danger) }.contextMenu { delete }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 8, leading: Theme.inset, bottom: 8, trailing: Theme.inset)).listRowSeparator(.hidden)
    }

    private var delete: some View { Button(tr("Delete"), systemImage: "trash", role: .destructive) { center.delete(file) } }
}

/// One that is stuck says more, and the list measures a row again only when it is another.
private struct Coming: Identifiable {
    let item: DownloadItem, stuck: Bool
    var id: String { stuck ? item.id + "!" : item.id }
}

private struct DownloadNote: View {
    let note: DownloadsPage.Note
    let center: DownloadCenter

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(words)
                if note == .wifi { Button(tr("Use mobile data")) { center.usesMobileData = true }.fontWeight(.semibold).foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(.rect) }
            }
        }
        .font(.subheadline).foregroundStyle(Theme.inkMuted).buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 6, leading: Theme.inset, bottom: 0, trailing: Theme.inset)).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private var symbol: String { switch note { case .offline: "wifi.slash"; case .wifi: "wifi"; case .full: "internaldrive" } }
    private var words: String {
        switch note {
        case .offline: tr("You're offline. Your downloads still play.")
        case .wifi: tr("Waiting for Wi-Fi")
        case .full: tr("This device is almost full. Delete something to make room.")
        }
    }
}
