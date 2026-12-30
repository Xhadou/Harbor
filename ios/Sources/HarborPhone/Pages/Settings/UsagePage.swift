import HarborKit
import SwiftUI

/// What Harbor fetched on this phone: over which network, what for, and for which of the profile's own titles.
struct UsagePage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scene
    @State private var period = UsageBook.Period.month

    private var desk: UsageDesk { app.extras.usage }

    var body: some View {
        let sum = desk.sum(period), titles = desk.titles(period), none = sum.total == 0, still = app.reduceMotion
        let kinds = Self.kinds.filter { (sum.kinds[$0] ?? 0) > 0 }, limit = desk.limit
        List {
            Section {
                Picker(tr("Data usage"), selection: $period.animation(Motion.pick(Motion.open, reduce: still))) { ForEach(UsageBook.Period.allCases, id: \.self) { Text(Self.name($0)).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
                Ring(parts: Self.kinds.map { RingPart(colour: Self.colour($0), amount: sum.kinds[$0] ?? 0) }, total: DownloadWords.size(sum.total), under: none ? tr("Nothing counted yet") : nil).padding(.top, 20)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listSectionMargins(.top, 0)
            if !none {
                Section { ForEach(kinds, id: \.self) { RingLine(colour: Self.colour($0), title: Self.name($0), size: DownloadWords.size(sum.kinds[$0] ?? 0)).accessibilityElement(children: .combine) } }
                Section {
                    NetworkLine(title: tr("Wi-Fi"), size: DownloadWords.size(sum.wifi)).found("usage", as: "Wi-Fi")
                    NetworkLine(title: tr("Mobile data"), size: DownloadWords.size(sum.mobile)).found("usage", as: "Mobile data")
                }
            }
            if !titles.isEmpty {
                Section {
                    ForEach(titles.prefix(ArtLine.few)) { UseLine(use: $0) }
                    if titles.count > ArtLine.few { NavigationLink(value: Stop.usedMost(period)) { Standing(tr("See all"), "\(titles.count)") } }
                } header: { Text(tr("What used the most")) }
            }
            Section {
                Picker(tr("Mobile data limit"), selection: Binding { limit.gigabytes } set: { desk.limit.gigabytes = $0 }) {
                    ForEach(Self.limits(with: limit.gigabytes), id: \.self) { Text(Self.name(limit: $0)).tag($0) }
                }
                .beside(tr("Mobile data limit"), at: Self.name(limit: limit.gigabytes)).found("usage", as: "Mobile data limit")
                if limit.gigabytes != nil {
                    Picker(tr("At the limit"), selection: Binding { limit.then } set: { desk.limit.then = $0 }) {
                        ForEach([MobileLimit.Then.ask, .smaller], id: \.self) { Text(Self.name($0)).tag($0) }
                    }
                    .beside(tr("At the limit"), at: Self.name(limit.then))
                }
            } footer: { if limit.gigabytes != nil { Foot(MobileNews.used(desk)).contentTransition(.opacity) } }
            Section {
                Button { app.center.confirm(tr("Reset data usage?"), tr("All numbers start again from zero."), tr("Reset")) { await desk.reset() } } label: { Line(tr("Reset"), danger: true) }
                    .disabled(desk.book.lines.isEmpty)
            } footer: { Foot([since, tr("Your home network and this device don't count.")].compactMap(\.self).joined(separator: "\n")) }
        }
        .settingsList().findsRows().navigationTitle(tr("Data usage"))
        .animation(Motion.pick(Motion.open, reduce: still), value: kinds).animation(Motion.pick(Motion.open, reduce: still), value: titles.map(\.id)).animation(Motion.pick(Motion.open, reduce: still), value: limit)
        // What comes while the page is looked at is seen to come.
        .task(id: scene == .active) { if scene == .active { await desk.follow() } }
    }

    private var since: String? {
        desk.since.map { tr("Counting since {date}", ["date": $0.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: Words.current.language)))]) }
    }

    /// In one order; those with nothing in them aren't listed.
    static let kinds: [UsageBook.Kind] = [.film, .download, .trailer, .live, .other]

    static func colour(_ k: UsageBook.Kind) -> Color {
        switch k { case .film: RingColours.films; case .download: RingColours.downloads; case .trailer: RingColours.trailers; case .live: RingColours.live; case .other: RingColours.pictures }
    }

    static func name(_ k: UsageBook.Kind) -> String {
        switch k { case .film: tr("Films and episodes"); case .download: tr("Downloads"); case .trailer: tr("Trailers"); case .live: tr("Live TV"); case .other: tr("Pictures and lists") }
    }

    static func name(_ p: UsageBook.Period) -> String { switch p { case .today: tr("Today"); case .month: tr("This month"); case .all: tr("All time") } }

    static func name(_ then: MobileLimit.Then) -> String { switch then { case .ask: tr("Ask before playing"); case .smaller: tr("Pick smaller sources") } }
    static func name(limit n: Int?) -> String { n.map { tr("{size} a month", ["size": DownloadWords.gigabytes($0)]) } ?? tr("No limit") }

    /// One set elsewhere stays among them.
    static func limits(with now: Int?) -> [Int?] { [nil] + Set([1, 2, 5, 10, 20, 50, 100] + [now].compactMap(\.self)).sorted() }
}

private struct NetworkLine: View {
    let title: String
    let size: String
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(spacing: 12) { Line(title, type.isAccessibilitySize ? size : nil); if !type.isAccessibilitySize { Amount(size) } }.accessibilityElement(children: .combine)
    }
}

/// What one title cost, in which quality, and how much an hour of it is.
private struct UseLine: View {
    let use: UsageBook.TitleUse
    var body: some View {
        // "SD" is also what a source is taken for that names no resolution.
        ArtLine(poster: use.poster, title: use.name, under: DownloadWords.under([use.quality == Resolution.sd.rawValue ? nil : use.quality, use.perHour.map { tr("{size} an hour", ["size": DownloadWords.size(Int64($0))]) }]), size: DownloadWords.size(use.total))
    }
}

/// Every title of the open profile that cost anything.
struct UsedMostPage: View {
    let period: UsageBook.Period
    @Environment(AppModel.self) private var app
    var body: some View {
        let titles = app.extras.usage.titles(period)
        List { ForEach(titles) { UseLine(use: $0) } }
            .settingsList().navigationTitle(tr("What used the most")).animation(Motion.pick(Motion.open, reduce: app.reduceMotion), value: titles.map(\.id))
    }
}
