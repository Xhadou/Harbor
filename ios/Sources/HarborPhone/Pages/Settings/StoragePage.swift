import HarborKit
import SwiftUI

/// What is kept on this phone, what of it can go, and what goes by itself.
struct StoragePage: View {
    @Environment(AppModel.self) private var app
    /// Never the downloads by itself: those the viewer ticks.
    @State private var ticked: Set<StorageDesk.Part.ID> = Set(StorageDesk.Part.ID.allCases.filter { $0 != .downloads && $0 != .settings })

    private var desk: StorageDesk { app.extras.storage }
    private var downloads: DownloadCenter { app.extras.downloads }

    var body: some View {
        let titles = desk.titles, watched = desk.watchedAmount, moves = Motion.pick(Motion.open, reduce: app.reduceMotion)
        List {
            Section { ring }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listSectionMargins(.top, 0)
            Section { ForEach(shown, id: \.self, content: line) }
            Section { ClearButton(words: desk.parts.isEmpty ? tr("Clear") : tr("Clear {size}", ["size": DownloadWords.size(goes)]), busy: desk.clearing, go: clear).disabled(goes == 0 || desk.clearing) } footer: { Foot(tr("Posters and lists are fetched again as you browse.")).padding(.horizontal, 20) }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            if !titles.isEmpty {
                Section {
                    ForEach(titles.prefix(ArtLine.few)) { SavedRow(title: $0) }
                    if titles.count > ArtLine.few { NavigationLink(value: Stop.savedAll) { Standing(tr("See all"), "\(titles.count)") } }
                    if watched.count > 0 { DeleteRow(title: tr("Delete what I've watched"), amount: watched) { await desk.deleteWatched() }.found("storage", as: "Delete what I've watched") }
                } header: { Text(tr("Downloads, biggest first")) }
            }
            Section {
                Picker(tr("Delete by itself after watching"), selection: Binding { desk.deletesWatched } set: { choose($0) }) {
                    ForEach(DeleteWatched.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
                }
                .beside(tr("Delete by itself after watching"), at: Self.name(desk.deletesWatched)).found("storage", as: "Delete by itself after watching")
            } footer: { Foot(tr("Only downloads this profile saved go by themselves.")) }
            Section {
                Picker(tr("Limit for all downloads"), selection: Binding { desk.downloadsLimit } set: { desk.downloadsLimit = $0 }) {
                    ForEach(Self.limits(with: desk.downloadsLimit), id: \.self) { Text(Self.name(limit: $0)).tag($0) }
                }
                .beside(tr("Limit for all downloads"), at: Self.name(limit: desk.downloadsLimit)).found("storage", as: "Limit for all downloads")
                Toggle(tr("Use mobile data"), isOn: Binding { downloads.usesMobileData } set: { downloads.usesMobileData = $0 }).found("storage", as: "Use mobile data")
                Button { Way.shared.tab = .library; Way.shared.steps[.library] = [Step(what: .place(.downloads))]; Way.shared.settings = nil } label: {
                    HStack { Line(tr("Downloads")); NavigationMark(symbol: "chevron.forward", size: 20).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSubtle).accessibilityHidden(true) }
                }
            }
        }
        .settingsList().findsRows().navigationTitle(tr("Storage"))
        .animation(moves, value: desk.parts).animation(moves, value: titles).animation(moves, value: watched).animation(Motion.quick, value: ticked)
        // What is saved or deleted meanwhile is measured again.
        .task(id: downloads.items.map(\.id)) {
            let known = app.libraryIsOurs
            await desk.measure()
            // Opened right after the start: what was watched is known once the library is read.
            while !app.libraryIsOurs { guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return } }
            if !known { await desk.look() }
        }
    }

    // MARK: Parts

    /// In one order, whatever their sizes: a row must not leave from under the finger. A phone rarely has a stream cache.
    private var shown: [StorageDesk.Part.ID] { StorageDesk.Part.ID.allCases.filter { $0 != .streams || part($0) != nil } }
    private func part(_ id: StorageDesk.Part.ID) -> StorageDesk.Part? { desk.parts.first { $0.id == id } }
    private var goes: Int64 { desk.parts.reduce(0) { $0 + (ticked.contains($1.id) ? $1.goes : 0) } }

    private var ring: some View {
        let known = !desk.parts.isEmpty
        return Ring(parts: StorageDesk.Part.ID.allCases.map { RingPart(colour: Self.colour($0), amount: part($0)?.bytes ?? 0, on: ticked.contains($0)) },
                    total: known ? DownloadWords.size(desk.parts.reduce(0) { $0 + $1.bytes }) : "",
                    under: known ? tr("{size} still free", ["size": DownloadWords.size(desk.free)]) : nil)
            .padding(.bottom, 8)
    }

    @ViewBuilder private func line(_ id: StorageDesk.Part.ID) -> some View {
        let it = RingLine(colour: Self.colour(id), title: Self.name(id), size: desk.parts.isEmpty ? "" : DownloadWords.size(part(id)?.bytes ?? 0))
        if id == .settings { it.padding(.trailing, 40).accessibilityElement(children: .combine) } else {
            Toggle(isOn: Binding { ticked.contains(id) } set: { if $0 { ticked.insert(id) } else { ticked.remove(id) } }) { it }.toggleStyle(TickStyle())
        }
    }

    static func colour(_ id: StorageDesk.Part.ID) -> Color {
        switch id { case .downloads: RingColours.downloads; case .streams: RingColours.films; case .pictures: RingColours.pictures; case .lists: RingColours.lists; case .settings: RingColours.settings }
    }

    static func name(_ id: StorageDesk.Part.ID) -> String {
        switch id { case .downloads: tr("Downloads"); case .streams: tr("Stream cache"); case .pictures: tr("Pictures"); case .lists: tr("Lists and pages"); case .settings: tr("Settings are always kept") }
    }

    static func name(_ rule: DeleteWatched) -> String {
        switch rule { case .never: tr("Never"); case .now: tr("At once"); case .day: tr("After a day"); case .week: tr("After a week") }
    }

    static func name(limit n: Int?) -> String { n.map(DownloadWords.gigabytes) ?? tr("No limit") }

    /// One set elsewhere stays among them.
    static func limits(with now: Int?) -> [Int?] { [nil] + Set([5, 10, 20, 50, 100, 200] + [now].compactMap(\.self)).sorted() }

    // MARK: What a press does

    private func clear() {
        let which = ticked, saved = downloads.items.filter { !desk.plays($0) }
        func go() async {
            let ok = await desk.clear(which)
            ticked.remove(.downloads)
            app.center.say(ok ? tr("Cleared") : tr("Could not clear this cache. Try again."), bad: !ok)
        }
        guard which.contains(.downloads), !saved.isEmpty else { Task { await go() }; return }
        app.ask(toDelete: saved, bytes: part(.downloads)?.goes ?? 0) { await go() }
    }

    private func choose(_ rule: DeleteWatched) {
        let now = desk.goesNow(under: rule)
        guard now.count > 0 else {
            // Something was watched to its end in this very moment.
            if !desk.setDeletesWatched(rule) { choose(rule) }
            return
        }
        app.center.confirm(tr("Delete by itself after watching"), tr("{size} you have already watched goes now.", ["size": DownloadWords.size(now.bytes)]), tr("Delete")) {
            guard !desk.setDeletesWatched(rule, agreedTo: now) else { return }
            // Another amount than was named: asked again once this question is gone.
            try? await Task.sleep(for: .milliseconds(400))
            choose(rule)
        }
    }
}

extension DownloadWords {
    static func gigabytes(_ n: Int) -> String { size(Int64(n) * 1_000_000_000) }

    /// What stands under a name, where there is anything to say.
    static func under(_ parts: [String?]) -> String? {
        let there = parts.filter { $0?.nilIfBlank != nil }
        return there.isEmpty ? nil : joined(there)
    }
}

extension AppModel {
    /// Downloads go for good, so each time it is said which, and how much.
    func ask(toDelete all: [DownloadItem], bytes: Int64, _ go: @escaping () async -> Void) {
        let size = DownloadWords.size(bytes)
        if all.count == 1, let d = all.first {
            let what = d.season == nil ? nil : DownloadWords.name(d, alone: false)
            center.confirm(tr("Delete {name}", ["name": d.name]), DownloadWords.joined([what, size]), tr("Delete"), go)
        } else {
            center.confirm(tr("Delete {n} downloads, {size}?", ["n": all.count, "size": size]), "", tr("Delete"), go)
        }
    }

    func ask(toDelete all: [DownloadItem]) {
        ask(toDelete: all, bytes: all.reduce(0) { $0 + $1.bytes }) { [weak self] in
            guard let self, await !extras.storage.delete(all.map(\.id)) else { return }
            center.say(tr("Something went wrong. Try again."), bad: true)
        }
    }
}

private struct ClearButton: View {
    let words: String
    let busy: Bool
    let go: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(role: .destructive, action: go) {
            ZStack {
                Text(words).monospacedDigit().contentTransition(.opacity).opacity(busy ? 0 : 1)
                if busy { ProgressView().transition(.opacity) }
            }
            .font(.body.weight(.semibold)).foregroundStyle(enabled ? Theme.danger : Theme.inkSubtle).frame(maxWidth: .infinity).frame(minHeight: 34)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large).animation(Motion.quick, value: busy).animation(Motion.quick, value: words)
    }
}

/// Deletes some downloads after asking, and says how much that is.
private struct DeleteRow: View {
    let title: String
    let amount: StorageDesk.Amount
    let go: () async -> Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let size = DownloadWords.size(amount.bytes), large = type.isAccessibilitySize
        Button {
            app.center.confirm(amount.count == 1 ? title : tr("Delete {n} downloads, {size}?", ["n": amount.count, "size": size]), amount.count == 1 ? size : "", tr("Delete")) {
                if await !go() { app.center.say(tr("Something went wrong. Try again."), bad: true) }
            }
        } label: { HStack { Line(title, large ? size : nil, danger: true); if !large { Amount(size) } } }
    }
}

// MARK: The downloads

/// A title's downloads: one alone plays or goes from its menu, several open a page.
private struct SavedRow: View {
    let title: SavedTitle
    @Environment(AppModel.self) private var app

    var body: some View {
        let all = title.items.compactMap { app.extras.downloads[$0] }
        if all.count == 1 { OneSaved(item: all[0], alone: true) } else if let d = all.first {
            NavigationLink(value: Stop.saved(title.id)) { ArtLine(poster: d.poster, title: title.name, under: Self.under(title, show: d.season != nil), size: DownloadWords.size(title.bytes)) }
                .swipeActions { Button(tr("Delete"), systemImage: "trash") { app.ask(toDelete: all) }.tint(Theme.danger) }
        }
    }

    static func under(_ t: SavedTitle, show: Bool) -> String? {
        DownloadWords.under([show ? tr("{n} episodes", ["n": t.count]) : nil, t.watched == t.count ? tr("Watched") : t.watched > 0 ? tr("{n} watched", ["n": t.watched]) : nil])
    }
}

private struct OneSaved: View {
    let item: DownloadItem
    /// Its show isn't said over it.
    let alone: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let desk = app.extras.storage, can = app.extras.downloads.can(item)
        let what = alone ? DownloadWords.episode(item) : item.label?.components(separatedBy: " · ").first
        Menu {
            if can.play { Button(tr("Play"), systemImage: "play") { app.closeSettings(); app.extras.downloads.play(item) } }
            Button(tr("Delete"), systemImage: "trash", role: .destructive) { app.ask(toDelete: [item]) }.disabled(desk.plays(item))
        } label: {
            ArtLine(poster: item.poster, title: DownloadWords.name(item, alone: alone), under: DownloadWords.under([what, desk.isWatched(item) ? tr("Watched") : nil]), size: DownloadWords.size(item.bytes))
        }
        .menuStyle(.button).buttonStyle(.plain)
        .swipeActions { if !desk.plays(item) { Button(tr("Delete"), systemImage: "trash") { app.ask(toDelete: [item]) }.tint(Theme.danger) } }
    }
}

/// Every title with something saved.
struct SavedPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let titles = app.extras.storage.titles
        List { ForEach(titles) { SavedRow(title: $0) } }
            .settingsList().navigationTitle(tr("Downloads, biggest first")).animation(Motion.pick(Motion.open, reduce: app.reduceMotion), value: titles)
            .modifier(LeavesEmpty(empty: titles.isEmpty))
    }
}

/// The episodes of a show, or a film saved more than once.
struct SavedTitlePage: View {
    let id: String
    @Environment(AppModel.self) private var app
    /// Kept for the way back, when the last of them is gone.
    @State private var name = ""

    var body: some View {
        let desk = app.extras.storage
        let all = (desk.titles.first { $0.id == id }?.items ?? []).compactMap { app.extras.downloads[$0] }.sorted { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) }
        let watched = all.filter(desk.isWatched)
        List {
            Section { ForEach(all) { OneSaved(item: $0, alone: false) } }
            if !all.isEmpty {
                Section {
                    if !watched.isEmpty, watched.count < all.count { row(tr("Delete what I've watched"), watched) }
                    row(tr("Delete"), all)
                }
            }
        }
        .settingsList().navigationTitle(all.first?.name ?? name).animation(Motion.pick(Motion.open, reduce: app.reduceMotion), value: all.map(\.id)).animation(Motion.quick, value: watched.count)
        .modifier(LeavesEmpty(empty: all.isEmpty))
        .onAppear { name = all.first?.name ?? name }
    }

    private func row(_ title: String, _ all: [DownloadItem]) -> some View {
        DeleteRow(title: title, amount: StorageDesk.Amount(count: all.count, bytes: all.reduce(0) { $0 + $1.bytes })) { await app.extras.storage.delete(all.map(\.id)) }
    }
}

/// With its last download the page has nothing to say, and goes back.
private struct LeavesEmpty: ViewModifier {
    let empty: Bool
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View { content.onChange(of: empty) { if empty { dismiss() } } }
}
