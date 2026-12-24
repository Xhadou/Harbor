import AppKit
import HarborKit
import Observation
import SwiftUI

/// Search in plain words, asked of the model the profile picked and paid for with its own key.
@MainActor
@Observable
final class AiDesk {
    enum Phase: Equatable { case idle, asking, done([AiPick]), failed(AiFailure) }

    /// The search page asks the model instead of the catalogues.
    var on = false { didSet { if on != oldValue { typed(asked) } } }
    private(set) var phase = Phase.idle
    /// The services there is a key for. The keys themselves are read when one is used.
    private(set) var ready: Set<AiChoice.Service> = []
    private(set) var offered: [AiChoice.Service: Set<String>] = [:]
    /// When each was asked what it offers; asked again after six hours (ai-models.ts).
    @ObservationIgnored private var since: [AiChoice.Service: Date] = [:]
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let search: AiSearch
    @ObservationIgnored private var asked = ""
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel, catalogue: HTTPClient) { self.app = app; search = AiSearch(http: app.outside, catalogue: catalogue) }

    var choice: AiChoice { AiChoice(settings: app?.settings) }
    var hasKey: Bool { ready.contains(choice.service) }

    /// Everything the profile's keys can reach, those with a key only.
    var models: [(service: AiChoice.Service, list: [AiModel])] {
        [AiChoice.Service.groq, .openRouter].filter(ready.contains).map { ($0, AiSearch.kept($0.models, offered[$0])) }
    }

    func load() async {
        guard let app else { return }
        var found = Set<AiChoice.Service>()
        for s in [AiChoice.Service.openRouter, .groq] where await app.sealedKey(s.keyField) != nil { found.insert(s) }
        if found != ready { withAnimation(Motion.quick) { ready = found } }
        for s in found where since[s].map({ Date.now.timeIntervalSince($0) > 6 * 3600 }) ?? true {
            if let list = await search.offered(s, key: s == .groq ? app.sealedKey(s.keyField) : nil) { offered[s] = list; since[s] = .now }
        }
    }

    func pick(_ m: AiModel, at s: AiChoice.Service) {
        app?.change(["aiSearchModel": .string(m.id), "aiSearchProvider": .string(s.rawValue)])
        on = true
        typed(asked)
    }

    /// Another question: what was found goes, and it is asked by itself once the typing rests.
    func typed(_ text: String) {
        asked = text
        work?.cancel(); work = nil
        if phase != .idle { withAnimation(Motion.quick) { phase = .idle } }
        guard on, hasKey, text.trimmingCharacters(in: .whitespaces).count >= 6 else { return }
        work = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(1600))) != nil else { return }
            self?.ask()
        }
    }

    func ask() {
        let q = asked.trimmingCharacters(in: .whitespaces)
        guard on, hasKey, !q.isEmpty, let app else { return }
        work?.cancel()
        withAnimation(Motion.quick) { phase = .asking }
        let choice = choice
        work = Task { [weak self, search] in
            let end: Phase
            do {
                guard let key = await app.sealedKey(choice.service.keyField) else { throw CancellationError() }
                let web = choice.web == nil ? nil : await app.sealedKey(choice.webSource.keyField)
                end = .done(try await search.find(q, choice: choice, key: key, webKey: web))
            } catch let e as AiFailure { end = .failed(e) } catch { return }
            guard !Task.isCancelled, let self else { return }
            withAnimation(Motion.quick) { phase = end }
        }
    }

    // MARK: Elsewhere than on the search page

    /// The episodes of a show the words describe.
    func episodes(_ q: String, of show: String, among all: [Video]) async throws -> [SeasonEpisode] {
        guard let app, case let choice = choice, let key = await app.sealedKey(choice.service.keyField) else { return [] }
        return try await search.episodes(q, of: show, among: all, choice: choice, key: key)
    }

    /// Reads better than the open translator, and is what the profile pays for; nil without a key.
    func translator() async -> ReviewTranslation.Model? {
        guard let app, case let choice = choice, let key = await app.sealedKey(choice.service.keyField) else { return nil }
        return { [search] in await search.rewrite($0, $1, choice: choice, key: key) }
    }
}

extension AppModel {
    /// A key as the profile has it: its own, or the primary profile's where it uses that.
    func sealedKey(_ field: String) async -> String? {
        guard let p = active else { return nil }
        let own = await trackers.source(p.syncId, field) == "own" ? p.syncId : profiles.first(where: \.isPrimary)?.syncId ?? p.syncId
        return await vault.sealedSetting(own, field).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }
}

/// A model's maker, by its own mark.
struct MakerMark: View {
    let maker: AiModel.Maker
    var size: CGFloat = 20

    static func file(_ m: AiModel.Maker) -> String { switch m { case .moonshot: "moonshot.ico"; case .nvidia: "openrouter.png"; default: m.rawValue + ".png" } }

    var body: some View {
        if let i = BundledArt.image("ai/" + Self.file(maker)) {
            Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size).background(.white).clipShape(.circle).accessibilityHidden(true)
        }
    }
}

/// Turns it on; a click with the other button, or the menu beside it, changes the model.
struct AiButton: View {
    let ai: AiDesk

    var body: some View {
        if !ai.ready.isEmpty {
            let now = AiModel.of(ai.choice.model)
            HStack(spacing: 6) {
                Button { withAnimation(Motion.quick) { ai.on.toggle() } } label: { HStack(spacing: 7) { MakerMark(maker: now.maker, size: 18); Text(tr("AI search")) } }
                    .buttonStyle(PillButton(on: ai.on, large: true))
                    .panelMenu { models(now) }
                    .accessibilityAddTraits(ai.on ? .isSelected : [])
                if ai.on {
                    PanelMenu { models(now) } label: { MenuPill(text: now.label) }
                        .buttonStyle(.plain).fixedSize().accessibilityLabel(tr("AI model"))
                        .transition(.opacity)
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private func models(_ now: AiModel) -> some View {
        ForEach(ai.models, id: \.service) { s in
            Section(s.service.name) {
                ForEach(s.list) { m in
                    let words = [m.label, m.recommended ? tr("Recommended") : nil, m.free ? (s.service == .groq ? tr("Free tier") : tr("Free")) : nil].compactMap { $0 }.joined(separator: " · ")
                    PanelChoice(words, on: m.id == now.id) { ai.pick(m, at: s.service) }
                }
            }
        }
    }
}

/// What the page shows while the model is asked instead of the catalogues.
struct AiResults: View {
    let model: AppModel
    let session: BrowseSession
    let search: SearchModel
    let nav: CardNav
    static let row = "ai"

    private var ai: AiDesk { session.ai }
    @MainActor static func line(_ ai: AiDesk) -> CardNav.Line { .init(row: row, items: { if case .done(let l) = ai.phase { l.map(\.id) } else { [] } }(), columns: 1) }

    var body: some View {
        let now = AiModel.of(ai.choice.model)
        Group {
            if !ai.hasKey {
                PageNote(symbol: "sparkles", title: tr("AI search"),
                         text: ai.choice.service == .groq ? tr("Add your Groq API key in Settings, AI search to use this model.") : tr("Add your OpenRouter API key in Settings, AI search to use this model."),
                         action: (tr("Open Settings"), { model.openSettings(page: "advanced", tab: "ai") }))
            } else {
                switch ai.phase {
                case .idle: PageNote(symbol: "sparkles", title: tr("Searches when you stop typing"), text: tr("Press Return to search now."))
                case .asking: thinking(now)
                case .failed(let f):
                    PageNote(symbol: "exclamationmark.triangle", title: tr("AI search failed."), text: [Self.words(f.why), f.detail].compactMap { $0 }.joined(separator: "\n"), action: (tr("Try again"), ai.ask))
                case .done(let picks):
                    if picks.isEmpty { PageNote(symbol: "sparkles", title: tr("AI didn't find anything for that. Try rephrasing."), text: "") } else { list(picks, now) }
                }
            }
        }
        .transition(.opacity)
    }

    private func thinking(_ now: AiModel) -> some View {
        let q = search.text.trimmingCharacters(in: .whitespaces), short = q.count > 26 ? q.prefix(25) + "…" : q
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                MakerMark(maker: now.maker, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Turning(words: [tr("Reading your search"), tr("Looking for \"{q}\"", ["q": String(short)]), tr("Scanning the catalog"), tr("Cross-referencing titles and episodes"), tr("Checking plots, cast, and scenes"),
                                    tr("Matching the details"), tr("Ranking the best matches"), tr("Pulling posters and ratings"), tr("Almost there")], every: 1.4)
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: 16) {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.surface).frame(width: 64, height: 96)
                        VStack(alignment: .leading, spacing: 10) { Bar(width: 220, height: 14); Bar(width: 320, height: 12) }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func list(_ picks: [AiPick], _ now: AiModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                MakerMark(maker: now.maker, size: 20)
                Text(tr("AI picks")).font(Typeface.heading).foregroundStyle(Theme.ink)
                Text(verbatim: "\(now.label) · \(now.maker.name)").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            VStack(spacing: 2) { ForEach(picks) { p in card(p) } }.padding(.horizontal, -12)
        }
        .frame(maxWidth: 860, alignment: .leading)
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
    }

    private func card(_ p: AiPick) -> some View {
        let t = TitleRef(p.meta)
        return CardButton(id: CardID(row: Self.row, item: p.id), nav: nav, press: { rect in
            search.remember()
            if let e = p.episode { model.asked = (t.id, "\(t.id):\(e.season):\(e.episode)") }
            model.open(t, from: rect.map { PageOrigin(rect: CGRect(x: Words.current.language == "ar" ? $0.maxX - 76 : $0.minX + 12, y: $0.minY + 10, width: 64, height: 96), art: t.poster) })
        }) { lit in
            HStack(spacing: 16) {
                PosterPicture(title: t, width: 64, height: 96).frame(width: 64, height: 96).background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.episode == nil ? p.meta.name : p.episodeTitle ?? p.meta.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(facts(p)).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if p.episode == nil, let d = p.meta.description { Text(d).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(2).lineSpacing(1) }
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(lit ? Theme.fill : .clear, in: .rect(cornerRadius: 14))
            .animation(Motion.quick, value: lit)
        }
        .panelMenu { TitleMenu(model: model, session: session, title: t) }
    }

    private func facts(_ p: AiPick) -> String {
        [p.episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) }, p.episode == nil ? nil : p.meta.name, p.meta.releaseInfo, p.meta.imdbRating.map { "★ " + $0 }].compactMap { $0 }.joined(separator: " · ")
    }

    static func words(_ w: AiFailure.Why) -> String? {
        switch w {
        case .rejected: tr("Your API key was rejected. Check it in Settings, AI search.")
        case .noCredit: tr("Your account is out of credits for this model. Pick a free model or top up.")
        case .noModel: tr("This model no longer exists at the provider. Pick another model.")
        case .tooBig: tr("That request was too big for this model. Pick a model with a larger context.")
        case .busy: tr("The model is rate-limited right now. Try again in a moment or switch models.")
        case .unusable: tr("The model replied with nothing usable. Try another model or rephrase.")
        case .status(let n): tr("AI search failed ({status}).", ["status": n])
        case .unreachable: tr("Check your connection and try again.")
        }
    }
}

/// Lines that take turns.
struct Turning: View {
    let words: [String]
    let every: Double
    var from = 0
    @State private var i = 0

    var body: some View {
        let n = max(words.count, 1)
        Text(words.isEmpty ? "" : words[(from + i) % n]).id(i).transition(.opacity)
            .task { while (try? await Task.sleep(for: .seconds(every))) != nil { withAnimation(Motion.quick) { i += 1 } } }
    }
}

/// Things that can be asked, for a page with nothing typed yet.
struct AiExamples: View {
    @State private var from = Int.random(in: 0..<8)

    var body: some View {
        Turning(words: [tr("the movie where a hitman spares a kid"), tr("a show like Severance but funnier"), tr("the south park episode with kanye west"), tr("underrated 90s sci-fi thrillers"),
                        tr("feel-good anime for a rainy day"), tr("movies with a twist you never see coming"), tr("the one where they rob a casino"), tr("slow-burn mysteries set in small towns")], every: 6, from: from)
            .font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.inkMuted)
            .padding(.horizontal, Theme.pageInset)
    }
}
