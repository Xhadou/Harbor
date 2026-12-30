import HarborKit
import SwiftUI

/// Over the list: why the source pressed last can't be opened, a service in trouble.
struct SourceNotices: View {
    let finder: SourceFinder
    @Environment(AppModel.self) private var app

    var body: some View {
        if let t = finder.trouble {
            // The Mac's words lead to its own engine, which a phone doesn't have.
            t == "direct-torrent-disabled" ? SourceNote(title: tr("Add a debrid provider in Settings first."), action: app.canOpenSettings ? tr("Set up a debrid") : nil) { app.leaveSources(to: "streaming") }
                : SourceNote(title: tr(PickTrouble.key(t)))
        }
        if let why = finder.refused { SourceNote(title: why) }
        if let fault = app.extras.debrids.troubles.first { SourceNote(title: fault.words, text: tr("Some of your cached sources may be missing from this list. This is a debrid-side issue, not a problem with your subscription.")) }
    }
}

/// Under the list: the addons that didn't answer.
struct SourceFailures: View {
    let finder: SourceFinder

    var body: some View {
        let all = finder.desk.failures
        if finder.desk.done, !all.isEmpty {
            SourceNote(title: all.count == 1 ? tr("A source couldn't be reached") : tr("{n} sources couldn't be reached", ["n": all.count]), text: Self.said(all), action: tr("Try again")) { finder.turn += 1 }
        }
    }

    static func said(_ all: [AddonAnswer]) -> String { all.map { f in "\(f.name.isEmpty ? tr("Addon") : f.name): \(f.failure.map(PickerWords.failure) ?? "")" }.joined(separator: "\n") }
}

private struct SourceNote: View {
    let title: String
    var text: String?
    var action: String?
    var go: () -> Void = {}

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if let text { Text(text).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            if let action { Button(action, action: go).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink) }
        }
        .listRowBackground(Color.white.opacity(0.07))
    }
}

extension AppModel {
    /// From the sheet of sources to a page of Settings, which is a sheet as well: one goes before the other comes.
    func leaveSources(to page: String) {
        back()
        Task { try? await Task.sleep(for: .milliseconds(450)); Way.shared.settings = .init(page: page) }
    }
}

/// Nothing to list, and why.
struct SourcesNone: View {
    let finder: SourceFinder
    @Environment(AppModel.self) private var app

    var body: some View {
        let desk = finder.desk, found = desk.found, off = desk.safety == .off || app.setting("streamFilterLevel")?.string == "off"
        if !finder.state.all.isEmpty {
            // Everything there is was filtered away.
            Nothing(symbol: "line.3.horizontal.decrease", title: tr("No sources found"), action: tr("Clear filters")) {
                finder.state.filters = [:]; finder.state.drawerAddon = nil
                finder.change(app, asked: true)
            }
        } else if desk.failures.count == desk.asked, desk.asked > 0 {
            Nothing(symbol: "wifi.exclamationmark", title: tr("No source returned a stream"), text: SourceFailures.said(desk.failures), action: tr("Try again")) { finder.turn += 1 }
        } else if app.findsNothing, app.canOpenSettings, let why = app.addonsRefused {
            Nothing(symbol: "lock", title: tr("No sources found"), text: why, action: tr("Switch profile")) { app.back(); app.switchProfile() }
        } else if found.raw == 0 {
            Nothing(symbol: "magnifyingglass", title: tr("No sources found"),
                    text: desk.asked == 0 ? nil : desk.asked == 1 ? tr("Harbor queried 1 addon and got nothing back") : tr("Harbor queried {n} addons and got nothing back", ["n": desk.asked]), action: tr("Try again")) { finder.turn += 1 }
        } else if SourcePick.stillInCinemas(daysOut: daysOut, reasons: found.dropped, found: found.raw) {
            Nothing(symbol: "calendar", title: tr("Not out yet"), text: tr("No clean release has surfaced yet. This may be too new. Harbor's filters dropped everything that came back as wrong-movie noise."),
                    action: off ? nil : tr("Show everything anyway")) { finder.loosen(.off, app) }
        } else if found.dropped.isEmpty {
            // Nothing suspicious: torrents, and no service to play them from.
            Nothing(symbol: "key", title: tr("No sources found"),
                    text: tr("No playable streams turned up, and no debrid is configured. Real-Debrid, TorBox, AllDebrid, Premiumize, or Debrid-Link will unlock raw torrent results. Some addons bake debrid in (Sootio, Comet/ElfHosted, MediaFusion/ElfHosted) and play without your own keys."),
                    action: app.canOpenSettings ? tr("Set up a debrid") : nil) { app.leaveSources(to: "streaming") }
        } else {
            Nothing(symbol: "line.3.horizontal.decrease", title: found.raw == 1 ? tr("1 source · 0 made it through") : tr("{n} sources · 0 made it through", ["n": found.raw]),
                    text: tr("Harbor blocks suspicious files and mismatched releases by default. For older shows and unusual titles this is sometimes too tight."), action: off ? nil : tr("Search wider")) {
                finder.loosen(desk.safety == .balanced || app.setting("streamFilterLevel")?.string == "balanced" ? .off : .balanced, app)
            }
        }
    }

    private var daysOut: Double? {
        guard finder.request.title.isMovie, let day = finder.meta?.released.map({ isoMs("\($0.prefix(10))T00:00:00.000Z") }), day > 0 else { return nil }
        return Double(nowMs() - day) / 86_400_000
    }
}

/// The first Play with nowhere to look: it asks for an addon and then carries on.
struct AddSource: View {
    let finder: SourceFinder
    @Environment(AppModel.self) private var app
    @State private var link = ""
    @State private var busy = false
    @State private var note: String?
    @State private var setup: AddonDesk.Sheet?

    var body: some View {
        let desk = app.extras.addons, offers = desk.offers
        Form {
            Section {
                ForEach(offers) { a in SourceOffer(addon: a) { setup = .setup(a, managed: nil) } }
                if desk.asksForOffers { ProgressView().frame(maxWidth: .infinity) }
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Add a streaming source")).font(.title3.bold()).foregroundStyle(Theme.ink)
                    Text("\(tr("Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.")) \(tr("You need one to play {title}.", ["title": finder.request.title.name]))")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                .textCase(nil).padding(.bottom, 10)
            }
            Section {
                TextField(tr("Addon link"), text: $link, prompt: Text(verbatim: "https://…/manifest.json")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(add)
                Button(action: add) { HStack { Text(busy ? tr("Adding…") : tr("Add")); if busy { Spacer(); ProgressView() } } }
                    .disabled(busy || link.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { if !offers.isEmpty { Text(tr("Or paste an addon's link")).textCase(nil) } } footer: { if let note { Text(note).foregroundStyle(Theme.danger) } else { Foot(tr("Paste the link from an addon's page; a stremio:// link works too.")) } }
            Section { Button(tr("Browse addons")) { app.leaveSources(to: "addons") } }
        }
        .scrollContentBackground(.hidden).foregroundStyle(Theme.ink)
        .animation(Motion.quick, value: offers.map(\.id)).animation(Motion.quick, value: desk.asksForOffers)
        .task { await desk.offerSources() }
        .sheet(item: $setup) { if case .setup(let a, let managed) = $0 { SetupSheet(addon: a, managed: managed).environment(app).says(app) } }
    }

    private func add() {
        guard !busy, !link.isEmpty else { return }
        busy = true; note = nil
        Task {
            defer { busy = false }
            let (added, words) = await app.addSource(link)
            if added { link = "" }
            withAnimation(Motion.quick) { note = words }
        }
    }
}

/// One of the directory's best sources: "Set up" opens its options, one without any is added at once.
private struct SourceOffer: View {
    let addon: DirectoryAddon
    let setUp: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let desk = app.extras.addons, options = AddonManager.configurable(addon.descriptor), busy = desk.busy.contains(addon.id)
        Button { if options { setUp() } else { desk.installAsIs(addon) } } label: {
            HStack(spacing: 14) {
                AddonMark(addon: addon.descriptor)
                Text(addon.name).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if busy { ProgressView() } else { Text(options ? tr("Set up") : tr("Add")).foregroundStyle(Theme.inkMuted) }
            }
            .contentShape(.rect)
        }
        .disabled(busy)
    }
}
