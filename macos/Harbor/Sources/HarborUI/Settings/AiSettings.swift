import HarborKit

extension SettingsCatalog {
    private static func service(_ m: AppModel) -> AiChoice.Service { AiChoice(settings: m.settings).service }
    private static func web(_ m: AppModel) -> AiChoice.Web { AiChoice(settings: m.settings).webSource }

    /// AI search: whose models, the key, which one, and whether the web is read first (ai-search-section.tsx).
    static let aiSearch: [SettingsSection] = [
        SettingsSection(title: trKey("AI search"), subtitle: trKey("Type what you want in plain language and let a model find it. Bring your own API key from either service."), rows: [
            SettingsRow(id: "aiSearch.when", label: trKey("When it runs"), desc: trKey("Nothing is asked until you turn AI search on, so it never costs anything by itself."), control: .value(trKey("Only when you ask"))),
            SettingsRow(id: "aiSearchProvider", label: trKey("Provider"),
                        control: .segments([SettingsOption(value: "openrouter", label: "OpenRouter", plain: true), SettingsOption(value: "groq", label: "Groq", plain: true)]),
                        get: { .string(service($0).rawValue) },
                        set: { m, v in
                            guard let s = v.text.flatMap(AiChoice.Service.init) else { return }
                            m.change(["aiSearchProvider": v, "aiSearchModel": .string(AiChoice(settings: m.settings).model(at: s))])
                        }),
        ]),
        aiKey(KeyRow(field: "aiSearchKey", label: trKey("OpenRouter API key"), desc: trKey("Pays for the models listed below. Several are free."), placeholder: trKey("OpenRouter API key (sk-or-...)"))) { service($0) == .openRouter },
        aiKey(KeyRow(field: "aiGroqKey", label: trKey("Groq API key"), desc: trKey("Groq runs open-source models on its LPU hardware with a generous free tier; every model listed below runs on the free tier."), placeholder: trKey("Groq API key (gsk-...)"))) { service($0) == .groq },
        SettingsSection(rows: [
            SettingsRow(id: "aiSearchModel", label: trKey("AI model"), control: .menu { m in
                let c = AiChoice(settings: m.settings), list = AiSearch.kept(c.service.models, m.browse?.ai.offered[c.service])
                // One typed by hand is among them too, or the menu would stand at nothing.
                let all = list.contains { $0.id == c.model } ? list : [AiModel.of(c.model)] + list
                return all.map { m in
                    let tag = [m.recommended ? tr("Recommended") : nil, m.free ? (c.service == .groq ? tr("Free tier") : tr("Free")) : nil].compactMap { $0 }.joined(separator: " · ")
                    return SettingsOption(value: .string(m.id), label: "\(m.label) · \(m.maker.name)", plain: true, tag: tag.isEmpty ? nil : tag)
                }
            }, get: { .string(AiChoice(settings: $0.settings).model) }, set: { $0.change(["aiSearchModel": $1, "aiSearchProvider": .string(service($0).rawValue)]) }),
            SettingsRow(id: "aiSearchModel.own", label: trKey("Custom model id"), desc: trKey("Any model id from openrouter.ai/models works here, including :free variants."), control: .text("vendor/model-name:free"),
                        shown: { service($0) == .openRouter }, get: ownModel, set: setOwnModel),
            SettingsRow(id: "aiSearchModel.own", label: trKey("Custom model id"), desc: trKey("Any model id from console.groq.com/docs/models works here."), control: .text("llama-3.3-70b-versatile"),
                        shown: { service($0) == .groq }, get: ownModel, set: setOwnModel),
        ]),
        SettingsSection(title: trKey("Live web"), subtitle: trKey("Augments AI picks with current web results before asking the model. Works without a key at low volume; add a key for higher quotas."), rows: [
            SettingsRow(id: "aiWebSearch", label: trKey("Use live web context"), says: {
                web($0) == .keenable ? tr("Searches the web with Keenable and feeds top results into the model prompt.") : tr("Fetches DuckDuckGo results and feeds top hits into the model prompt.")
            }),
            SettingsRow(id: "aiWebSource", label: trKey("Search source"),
                        control: .segments([SettingsOption(value: "jina", label: "Jina Reader", plain: true), SettingsOption(value: "keenable", label: "Keenable", plain: true)]), get: { .string(web($0).rawValue) }),
        ]),
        aiKey(KeyRow(field: "jinaKey", label: trKey("Jina API key (optional)"), desc: "jina.ai/reader", placeholder: trKey("API key"))) { web($0) == .jina },
        aiKey(KeyRow(field: "keenableKey", label: trKey("Keenable API key (optional)"), desc: "keenable.ai/console", placeholder: trKey("API key"))) { web($0) == .keenable },
    ]

    private static func aiKey(_ k: KeyRow, shown: @escaping @MainActor (AppModel) -> Bool) -> SettingsSection {
        var s = keySection(nil, [k])
        s.shown = shown
        return s
    }

    private static let ownModel: @MainActor (AppModel) -> JSON? = { m in
        let c = AiChoice(settings: m.settings)
        return .string(c.service.models.contains { $0.id == c.model } ? "" : c.model)
    }
    private static let setOwnModel: @MainActor (AppModel, JSON) -> Void = { m, v in
        let id = v.text?.trimmingCharacters(in: .whitespaces) ?? "", s = service(m)
        m.change(["aiSearchModel": .string(id.isEmpty ? s.usual : id), "aiSearchProvider": .string(s.rawValue)])
    }
}
