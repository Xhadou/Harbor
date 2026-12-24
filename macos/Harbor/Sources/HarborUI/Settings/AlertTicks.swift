import HarborKit
import SwiftUI

/// Which genres, services, countries or people a rule is about (rule-builder.tsx `ChipPicker`).
struct AlertTicks: View {
    @Binding var rule: AlertRule
    let event: AlertRule.Event
    let people: [CalendarChoices.Named]

    private struct Choice: Identifiable { let id: String; let name: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if event == .fromGenre {
                HStack {
                    Text(tr("Media type")).font(.system(size: 14)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 16)
                    PillPicker([(false, tr("Movies")), (true, tr("Series"))], value: $rule.ofShows)
                }
                .padding(.bottom, 10)
            }
            if event == .fromTrackedPerson, people.isEmpty {
                Text(tr("Add people in the Custom calendar manager first, then come back to this rule.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                Text(hint).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                FlowLine(spacing: 8) {
                    ForEach(choices) { c in
                        let on = rule.ticked.contains(c.id)
                        Button(c.name) { rule.tick(c.id) }.buttonStyle(PillButton(on: on)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .transition(.opacity)
        .id(event)
    }

    private var title: String {
        switch event {
        case .fromProvider: tr("Streamers")
        case .fromCountry: tr("Countries")
        case .fromTrackedPerson: tr("People")
        default: tr("Genres")
        }
    }

    private var hint: String {
        switch event {
        case .fromProvider: tr("Pick the services you care about. With none picked, every service counts.")
        case .fromCountry: tr("Pick the countries of origin you follow. With none picked, every country counts.")
        case .fromTrackedPerson: tr("Pick who this rule watches. With nobody picked, everyone you track counts.")
        default: tr("Pick as many as you like. With none picked, every genre counts.")
        }
    }

    private var choices: [Choice] { Self.choices(event, people) }

    private static func choices(_ event: AlertRule.Event, _ people: [CalendarChoices.Named]) -> [Choice] {
        switch event {
        case .fromProvider: AlertRule.services.map { .init(id: $0.id, name: $0.name) }
        case .fromCountry: AlertRule.countries.map { .init(id: $0.id, name: Words.current.text($0.name)) }
        case .fromTrackedPerson: people.map { .init(id: $0.id, name: $0.name) }
        case .fromGenre: Genres.movie.map { .init(id: String($0.id), name: GenreNames.shown($0.name)) }
        default: []
        }
    }

    /// "Series: Drama, Crime" for the list of rules; nil where nothing is ticked.
    static func said(_ rule: AlertRule, people: [CalendarChoices.Named]) -> String? {
        guard let event = rule.event else { return nil }
        let all = choices(event, people), names = rule.ticked.compactMap { id in all.first { $0.id == id }?.name ?? (event == .fromCountry ? id : nil) }.joined(separator: ", ")
        if names.isEmpty { return nil }
        return event == .fromGenre ? tr("{mediaType}: {names}", ["mediaType": rule.ofShows ? tr("Series") : tr("Movies"), "names": names]) : names
    }

    static func lead(_ minutes: Int) -> String {
        minutes < 60 ? tr("{n} minutes before", ["n": minutes]) : minutes == 60 ? tr("1 hour before") : tr("{n} hours before", ["n": minutes / 60])
    }
}
