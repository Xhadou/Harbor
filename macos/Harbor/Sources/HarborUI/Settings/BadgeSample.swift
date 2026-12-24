import HarborKit
import SwiftUI

/// Any release's name, and the badges it would get (preview.tsx `StreamRowPreview`).
struct BadgeSample: View {
    let desk: StreamBadgeDesk
    @State private var name = "Movie.Name.2024.2160p.UHD.BluRay.REMUX.HDR.DV.TrueHD.Atmos.7.1.x265-GROUP"
    @FocusState private var typing: Bool

    var body: some View {
        let kinds = StreamBadges.kinds(ofName: name).filter { !desk.badges.hides($0) }, rules = desk.rules(for: name)
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: tr("Test a stream title"))
            Text(tr("Type any release name here to see what Harbor would badge it with.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            SettingField(placeholder: tr("Sample title"), text: $name, width: 620, focus: $typing, submit: { typing = false })
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: name.isEmpty ? "–" : name).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(2).environment(\.layoutDirection, .leftToRight)
                if kinds.isEmpty, rules.isEmpty { Text(tr("Nothing in this title to badge.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle) } else {
                    Flow(spacing: 8) {
                        ForEach(kinds, id: \.self) { BadgeFace(desk: desk, kind: $0, height: 18) }
                        ForEach(rules) { RuleChip(pictures: desk.pictures, rule: $0) }
                    }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.elevated, in: .rect(cornerRadius: 12))
            .animation(Motion.quick, value: kinds).animation(Motion.quick, value: rules.map(\.id))
            Text(tr("Built-in format chips first, then any of your rules that match.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }
}
