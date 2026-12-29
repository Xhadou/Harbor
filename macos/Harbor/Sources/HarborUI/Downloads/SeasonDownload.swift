import HarborKit
import SwiftUI

/// The season's packages, best first. Up and Down move, Return saves, Escape leaves.
struct SeasonDownloadView: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var season: SeasonDownload
    @State private var light = ListLight()
    @FocusState private var focused: Bool

    init(model: AppModel, request: SourcesRequest, active: Bool) {
        self.model = model; self.request = request; self.active = active
        _season = State(initialValue: SeasonDownload(app: model, request: request))
    }

    private var name: String { season.number.map { tr("Season {n}", ["n": $0]) } ?? tr("this season") }

    var body: some View {
        ZStack(alignment: .top) {
            RemoteImage(request.title.backdrop, width: 1600, height: 900)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .blur(radius: 60).opacity(0.35).clipped()
            Theme.canvas.opacity(0.72)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("Download")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
                            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
                            Text("\(name) · \(episodeCount(request.season.count))").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                        }
                        .padding(.bottom, 16)
                        content
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, Theme.pageInset).padding(.top, 72).padding(.bottom, 64)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: light.steps) { withAnimation(Motion.quick) { proxy.scrollTo(light.at, anchor: .center) } }
            }
        }
        .background(Theme.canvas)
        .holdsKeys($focused, when: active, model: model)
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { light.step(max(light.at - 1, 0)); return .handled }
        .onKeyPress(.downArrow) { light.step(min(light.at + 1, max((season.packs?.count ?? 0) - 1, 0))); return .handled }
        .onKeyPress(.return) {
            guard let packs = season.packs else { return .handled }
            if packs.indices.contains(light.at) { season.take(packs[light.at].parsed) } else if packs.isEmpty { season.takeEach() }
            return .handled
        }
        .task { await season.load() }
        .onDisappear { season.stop() }
    }

    @ViewBuilder private var content: some View {
        if let packs = season.packs {
            if packs.isEmpty { none.transition(.opacity) } else {
                Text(tr("Choose one season package. Harbor will match and download every available episode from it."))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.bottom, 4)
                if let note = season.note { said(note).padding(.bottom, 4) }
                ForEach(Array(packs.enumerated()), id: \.offset) { i, s in row(s.parsed, i).id(i) }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(tr("Searching sources…")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .padding(.top, 24).transition(.opacity)
        }
    }

    private func said(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).contentTransition(.opacity).transition(.opacity)
    }

    private func row(_ s: ParsedStream, _ i: Int) -> some View {
        let facts = SourceDescription.facts(s), lit = i == light.at && active
        let line = (facts.facts + sourceNotes(s, model.extras.debrids) + [s.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
        let taken = season.taken.contains(s)
        return Button { light.at = i; season.take(s) } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(facts.quality).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if let words = (s.stream.title ?? s.stream.behaviorHints?.filename)?.split(separator: "\n").first {
                        Text(words).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if season.working == s { ProgressView().controlSize(.small).tint(lit ? .black : .white) }
                    else { Label(taken ? tr("Queued") : tr("Download"), systemImage: taken ? "checkmark" : "arrow.down.to.line") }
                }
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                .foregroundStyle(lit ? .black : Theme.ink)
                .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
            .contentShape(Rectangle())
            .compositingGroup()
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .panelMenu { SourceMenuItems(model: model, source: s) }
        .points($light, at: i)
    }

    private var none: some View {
        VStack(spacing: 20) {
            Image(systemName: "shippingbox").font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.inkMuted)
                .frame(width: 56, height: 56).background(Circle().fill(Theme.fillWell))
            VStack(spacing: 8) {
                Text(tr("No season package found")).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                Text(season.others ? tr("Harbor found episode sources for {season}, but none of them is a single downloadable package. It can still fetch the episodes one at a time.", ["season": name])
                        : tr("None of your addons returned a downloadable package for {season}. Harbor can still fetch the episodes one at a time, or you can refresh the sources.", ["season": name]))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 480)
            }
            HStack(spacing: 10) {
                Button { season.takeEach() } label: {
                    HStack(spacing: 8) { if season.each { ProgressView().controlSize(.mini).transition(.opacity) }; Text(tr("Download episode by episode")) }
                }
                .buttonStyle(.settingMain).disabled(season.each)
                Button(tr("Refresh sources")) { Task { await season.load() } }.buttonStyle(.setting).disabled(season.loading)
                Button(tr("Source settings")) { model.openSettings(page: "sources") }.buttonStyle(.setting)
            }
            if let note = season.note { said(note) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
    }
}

extension AppModel {
    /// Saves the season, and new episodes by themselves (series-download-control.tsx).
    func seasonDownloads(_ title: TitleRef, _ episodes: [Video]) -> [MenuButton.MenuItem] {
        let auto = extras.autoDownloads, on = auto[title.id] != nil
        let left = SeasonPack.pending(episodes, title: title.id, in: extras.downloads.items).count
        var out: [MenuButton.MenuItem] = [
            left > 0 ? .init(title: tr("Download this season"), note: episodeCount(left)) { self.downloadSeason(title, episodes) } : .init(title: tr("Season saved offline"), on: true),
            .line,
            .init(title: tr("Auto-download new episodes"), on: on, note: on ? tr("Enabled for newly released episodes") : tr("Grab each new episode as it airs")) { auto.toggle(title) }
        ]
        if on { out.append(.init(title: tr("Schedule & options")) { self.backToPlace(.downloads); self.desk.ask { close in AutoDownloadDialog(model: self, close: close) } }) }
        return out
    }
}
