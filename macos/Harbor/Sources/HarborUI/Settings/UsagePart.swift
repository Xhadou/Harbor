import HarborKit
import SwiftUI

/// Settings › Data usage: what Harbor fetched and sent, by kind and by title (usage-panel.tsx).
struct UsagePart: View {
    let model: AppModel
    @State private var period = UsageBook.Period.month
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var desk: UsageDesk { model.extras.usage }
    private var motion: Animation { Motion.pick(Motion.open, reduce: reduceMotion) }

    var body: some View {
        // A child's profile has no Settings; should it ever get here, there is nothing to see.
        if desk.mayBeSeen {
            let sum = desk.sum(period), titles = Array(desk.titles(period).prefix(20))
            VStack(alignment: .leading, spacing: 34) {
                VStack(spacing: 26) {
                    PeriodRow(period: $period)
                    RingLayout {
                        UsageRing(name: tr("Data usage"), parts: UsageBook.Kind.allCases.map { RingPart(id: $0.rawValue, name: $0.name, bytes: sum.kinds[$0] ?? 0, shade: $0.shade) },
                                  total: sum.total, under: sum.total == 0 ? tr("Nothing counted yet") : nil)
                        kinds(sum)
                    }
                }
                if !titles.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingHeading(title: tr("What used the most"))
                        SettingLines { ForEach(titles) { title($0).geometryGroup().transition(.unroll(reduce: reduceMotion)) } }
                    }
                    .id("usage.titles")
                    .transition(.opacity)
                }
                foot
            }
            .animation(motion, value: sum)
            .animation(motion, value: titles)
            .task { await desk.follow() }
        }
    }

    private func kinds(_ sum: UsageBook.Sum) -> some View {
        SettingLines {
            ForEach(UsageBook.Kind.allCases, id: \.self) { k in
                SettingLine(id: "usage.\(k)", title: k.name, words: 100, lead: { ShadeDot(shade: k.shade) }, control: { SizeText(sum.kinds[k] ?? 0) }).geometryGroup()
            }
            if sum.sent > 0 {
                SettingLine(id: "usage.sent", title: tr("{size} sent to other peers", ["size": sizeWords(sum.sent)]), quiet: true, lead: { Color.clear.frame(width: 11, height: 11) }, control: { EmptyView() })
                    .transition(.unroll(reduce: reduceMotion))
            }
        }
    }

    private func title(_ t: UsageBook.TitleUse) -> some View {
        SettingLine(id: "used.\(t.id)", title: t.name, desc: facts([t.quality, t.perHour.map { tr("{size} an hour", ["size": sizeWords($0)]) }]), words: 150, lead: { SmallPoster(url: t.poster) }, control: { SizeText(t.total) })
    }

    private var foot: some View {
        let empty = desk.book.lines.isEmpty
        let reset = { model.center.confirm(tr("Reset data usage?"), tr("All numbers start again from zero."), tr("Reset")) { await desk.reset() } }
        let since = desk.since.map { $0.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: model.language))) } ?? ""
        return SettingLine(id: "usage.reset", title: tr("Counting since {date}", ["date": since]),
                           desc: tr("Your home network and this device don't count.") + "\n" + tr("Web pages shown in Harbor and films sent to another screen are missing here."), press: empty ? nil : reset, lead: { EmptyView() }) {
            Button(tr("Reset"), action: reset).buttonStyle(.setting).disabled(empty)
        }
        .padding(.horizontal, -14)
    }
}

/// Today, this month, or all of it. The arrow keys reach it as they do a row.
private struct PeriodRow: View {
    @Binding var period: UsageBook.Period
    @Environment(\.settingsKeys) private var keys
    @State private var frame = CGRect.zero
    private static let id = "usage.period"

    var body: some View {
        let _ = keys?.refresh(Self.id, press: nil, step: step)
        Segments(options: UsageBook.Period.allCases.map { ($0, $0.name) }, picked: period) { period = $0 }
            .padding(6)
            .background(Theme.elevated.opacity(keys?.lit == Self.id ? 1 : 0), in: .rect(cornerRadius: 16))
            .animation(.easeOut(duration: 0.15), value: keys?.lit)
            .frame(maxWidth: .infinity)
            .id(Self.id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings")) } action: { frame = $0; tell() }
            .onAppear { tell() }
            .onDisappear { keys?.drop(Self.id) }
    }

    private func tell() { keys?.place(Self.id, .init(frame: frame, press: nil, step: step)) }

    private func step(_ by: Int) {
        let all = UsageBook.Period.allCases
        guard let i = all.firstIndex(of: period), all.indices.contains(i + by) else { return }
        period = all[i + by]
    }
}

extension UsageBook.Period {
    @MainActor var name: String {
        switch self {
        case .today: tr("Today")
        case .month: tr("This month")
        case .all: tr("All time")
        }
    }
}

extension UsageBook.Kind {
    @MainActor var name: String {
        switch self {
        case .film: tr("Films and episodes")
        case .download: tr("Downloads")
        case .trailer: tr("Trailers")
        case .live: tr("Live TV")
        case .other: tr("Pictures and lists")
        }
    }

    var shade: Color {
        switch self {
        case .film: UsageShade.films
        case .download: UsageShade.downloads
        case .trailer: UsageShade.trailers
        case .live: UsageShade.live
        case .other: UsageShade.pictures
        }
    }
}
