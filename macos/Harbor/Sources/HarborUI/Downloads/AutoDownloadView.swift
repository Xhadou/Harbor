import HarborKit
import SwiftUI

/// On the Downloads page: how many shows save themselves, and the way to them (auto-download-modal.tsx).
struct AutoDownloadButton: View {
    let model: AppModel

    var body: some View {
        if model.canDownload {
            let desk = model.extras.autoDownloads
            Button { model.desk.ask { close in AutoDownloadDialog(model: model, close: close) } } label: {
                HStack(spacing: 7) {
                    if desk.running { ProgressView().controlSize(.mini).transition(.opacity) }
                    else { Image(systemName: "calendar.badge.clock").font(.system(size: 13, weight: .medium)).transition(.opacity) }
                    Text(tr("Auto-download"))
                    if !desk.all.isEmpty { Text("\(desk.all.count)").monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText()) }
                }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 34).contentShape(Capsule())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.ink)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }
}

struct AutoDownloadDialog: View {
    let model: AppModel
    let close: () -> Void
    @State private var words = ""
    @State private var found: [Meta]?
    @State private var lit = 0
    @FocusState private var typing: Bool
    private var desk: AutoDownloadDesk { model.extras.autoDownloads }
    private var asked: String { words.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                DialogText(title: tr("Auto-download"), text: tr("Episodes that air after you add a series grab themselves"))
                if !desk.all.isEmpty {
                    Button(desk.running ? tr("Checking...") : tr("Check now")) { Task { await desk.check() } }.buttonStyle(.setting).disabled(desk.running).transition(.opacity)
                }
            }
            PageSearchField(prompt: tr("Add a series to auto-download"), text: $words, focus: $typing)
            ZStack(alignment: .top) {
                if asked.count >= 2 { results.transition(.opacity) } else { list.transition(.opacity) }
            }
            .frame(height: 380, alignment: .top)
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.settingMain) }
        }
        .frame(width: 600)
        .animation(Motion.quick, value: asked.count >= 2)
        .task { typing = true; try? await Task.sleep(for: .milliseconds(120)); typing = true }
        .task(id: asked) { await search() }
        .onKeyPress(.upArrow) { lit = max(lit - 1, 0); return .handled }
        .onKeyPress(.downArrow) { lit = min(lit + 1, max((found?.count ?? 0) - 1, 0)); return .handled }
        .onKeyPress(.return) { if asked.count >= 2, let m = found.flatMap({ $0.indices.contains(lit) ? $0[lit] : nil }) { add(m) }; return .handled }
        .onKeyPress(.escape) { if words.isEmpty { close() } else { words = "" }; return .handled }
    }

    // MARK: Adding

    @ViewBuilder private var results: some View {
        if let found, !found.isEmpty {
            ScrollView(.vertical) {
                LazyVStack(spacing: 4) { ForEach(Array(found.enumerated()), id: \.element.id) { i, m in result(m, on: i == lit).onHover { if $0 { lit = i } } } }
            }
        } else {
            Text(found == nil ? tr("Searching...") : tr("No series found")).font(Typeface.body).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity).padding(.top, 60)
        }
    }

    private func result(_ m: Meta, on: Bool) -> some View {
        let there = desk[m.id] != nil
        return Button { add(m) } label: {
            HStack(spacing: 14) {
                RemoteImage(m.poster, width: 32, height: 48).frame(width: 32, height: 48).background(Theme.elevated).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    if let y = m.releaseInfo { Text(y).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                }
                Spacer(minLength: 0)
                if there { Text(tr("Added")).font(Typeface.small).foregroundStyle(Theme.inkMuted) } else { Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(on ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(there)
    }

    private func add(_ m: Meta) {
        desk.add(TitleRef(m))
        words = ""
    }

    private func search() async {
        found = nil
        lit = 0
        guard asked.count >= 2, let b = model.browse else { return }
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        let list = await b.browsing.shows(named: asked)
        if !Task.isCancelled { withAnimation(Motion.quick) { found = list } }
    }

    // MARK: The shows

    @ViewBuilder private var list: some View {
        if desk.all.isEmpty {
            Text(tr("Add a series above and Harbor will grab each new episode as it airs, on your terms."))
                .font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3)
                .frame(maxWidth: 380).frame(maxWidth: .infinity).padding(.top, 90)
        } else {
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    // The times count down while this is open.
                    TimelineView(.everyMinute) { _ in
                        VStack(spacing: 8) { ForEach(desk.all) { s in AutoSeriesRow(desk: desk, series: s).transition(.opacity.combined(with: .scale(scale: 0.97))) } }
                    }
                }
            }
        }
    }
}

/// A show, what became of it, and its rules in a sentence whose parts are menus (auto-download-row.tsx).
private struct AutoSeriesRow: View {
    let desk: AutoDownloadDesk
    let series: AutoSeries

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RemoteImage(series.poster, width: 46, height: 69).frame(width: 46, height: 69).background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 8) {
                    Text(series.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { desk.remove(series.id) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                        .buttonStyle(BarButton(size: 26)).foregroundStyle(Theme.inkMuted)
                        .help(tr("Disable automatic downloads")).accessibilityLabel(tr("Disable automatic downloads for {title}", ["title": series.title]))
                }
                Text(status).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                sentence.padding(.top, 3)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.elevated))
    }

    private var status: String {
        var parts = AutoText.line(series, checksAt: desk.checksAt, now: nowMs())
        if desk.checking == series.id { parts[parts.count - 1] = tr("checking now") }
        return parts.joined(separator: " · ")
    }

    private var sentence: some View {
        FlowLine(spacing: 5) {
            say(tr("Grab"))
            choice(AutoText.quality(series.maxHeight), AutoText.qualities.map { q in (tr(q.name), q.height == series.maxHeight, { $0.maxHeight = q.height }) })
            say(tr("episodes"))
            choice(AutoText.peers(series.allowP2p), [false, true].map { on in (AutoText.peers(on), on == series.allowP2p, { $0.allowP2p = on }) })
            choice(AutoText.stop(series.stop), AutoText.stops.map { s in (AutoText.stop(s), s.same(as: series.stop), { $0.stop = s }) })
        }
    }

    private func say(_ s: String) -> some View { Text(s).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).frame(height: 24) }

    private func choice(_ now: String, _ all: [(name: String, on: Bool, pick: (inout AutoSeries) -> Void)]) -> some View {
        Menu {
            ForEach(Array(all.enumerated()), id: \.offset) { _, c in Toggle(c.name, isOn: Binding(get: { c.on }, set: { _ in desk.change(series.id, c.pick) })) }
        } label: {
            HStack(spacing: 4) { Text(now); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.inkMuted) }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).padding(.horizontal, 8).frame(height: 24)
                .background(Theme.raised, in: .capsule).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}
