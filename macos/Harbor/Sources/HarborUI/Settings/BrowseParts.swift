import HarborKit
import SwiftUI

/// The languages Home is kept to (home-language-picker.tsx), each written in itself.
struct HomeLanguagesPart: View {
    let model: AppModel

    static let all = [("en", "English"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"), ("it", "Italiano"), ("sv", "Svenska"), ("pt", "Português"), ("ru", "Русский"),
                      ("tr", "Türkçe"), ("ar", "العربية"), ("hi", "हिन्दी"), ("ta", "தமிழ்"), ("zh", "中文"), ("ja", "日本語"), ("ko", "한국어")]

    var body: some View {
        let picked = (model.setting("homeLanguages")?.array ?? []).compactMap(\.text)
        VStack(alignment: .leading, spacing: 14) {
            FlowLine(spacing: 8) {
                ForEach(Self.all, id: \.0) { code, name in
                    let on = picked.contains(code)
                    Button(name) { put(on ? picked.filter { $0 != code } : picked + [code]) }
                        .buttonStyle(PillButton(on: on))
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                Text(picked.isEmpty ? tr("No filter. Home shows every language.") : "\(picked.count) " + (picked.count == 1 ? tr("language. Home filters to it.") : tr("languages. Home filters to these."))).contentTransition(.opacity)
                if !picked.isEmpty { Button(tr("Clear")) { put([]) }.buttonStyle(.plain).foregroundStyle(Theme.ink).transition(.opacity) }
            }
            .font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            .frame(height: 20)
        }
        .padding(.top, 8)
        .animation(Motion.quick, value: picked)
    }

    private func put(_ list: [String]) { model.change("homeLanguages", .array(list.map(JSON.string))) }
}

/// Which source is asked first for each part of a title's page (metadata-source-config.tsx).
struct MetaSourcesPart: View {
    let model: AppModel
    @State private var section = MetaSources.Section.title
    @State private var held: CarriedLine?

    var body: some View {
        let sources = MetaSources(model.settings, addons: model.addons, tmdb: model.browse?.hasKey == true, fanart: model.browse?.fanart != nil)
        let list = sources.chain(section)
        VStack(alignment: .leading, spacing: 16) {
            FlowLine(spacing: 8) {
                ForEach(MetaSources.Section.allCases, id: \.self) { s in
                    Button(name(s)) { withAnimation(Motion.quick) { section = s } }
                        .buttonStyle(PillButton(on: s == section))
                        .accessibilityAddTraits(s == section ? .isSelected : [])
                }
            }
            if list.isEmpty {
                Text(tr("No sources are available for this section.")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).padding(.vertical, 6)
            } else {
                SettingLines {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                        SettingLine(id: "source.\(s.id)", title: s.name, step: { move(list, i, $0) }) {
                            DragGrip(id: s.id, order: list.map(\.id), held: $held, reduce: model.reduceMotion) { move(list, $0, $1 - $0) }
                        } control: {
                            HStack(spacing: 2) {
                                SettingIcon(symbol: "chevron.up", label: tr("Move up")) { move(list, i, -1) }.disabled(i == 0)
                                SettingIcon(symbol: "chevron.down", label: tr("Move down")) { move(list, i, 1) }.disabled(i == list.count - 1)
                            }
                        }
                        .carried(s.id, held)
                    }
                }
                .id(section)
                .transition(.opacity)
            }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(tr("Only configured providers appear here. Episode and season numbering is kept from one source at a time."))
                    .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if sources.isPlaced(section) {
                    Button(tr("Reset section")) { model.change("metadataSources", MetaSources.placing(model.settings, section, nil)) }.buttonStyle(.setting).fixedSize().transition(.opacity)
                }
            }
        }
        .padding(.top, 8)
        .animation(Motion.quick, value: list)
    }

    private func name(_ s: MetaSources.Section) -> String {
        switch s {
        case .title: tr("Titles")
        case .description: tr("Descriptions")
        case .backdrop: tr("Backdrop")
        case .logo: tr("Logos")
        case .episodes: tr("Episode and Seasons")
        case .cast: tr("Cast")
        case .trailers: tr("Trailers")
        }
    }

    private func move(_ list: [MetaSources.Source], _ i: Int, _ by: Int) {
        guard by != 0, list.indices.contains(i + by) else { return }
        model.change("metadataSources", MetaSources.placing(model.settings, section, list.map(\.id).moving(i, to: i + by)))
    }
}
