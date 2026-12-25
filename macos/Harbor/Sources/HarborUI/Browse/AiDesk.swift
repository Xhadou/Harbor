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
