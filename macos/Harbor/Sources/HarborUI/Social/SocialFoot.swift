import HarborKit
import SwiftUI

/// The profile at the sidebar's foot: its menu, and how it can be reached.
struct FootProfile: View {
    let model: AppModel
    let profile: Profile

    var body: some View {
        let desk = model.extras.social, page = desk.hasPage
        Menu {
            if page {
                Button(tr("View my profile"), systemImage: "person.crop.circle") { if let h = desk.handle { model.openFromSidebar(.profile(h)) } }
                Picker(selection: Binding(get: { desk.presence }, set: { desk.pick($0) })) {
                    ForEach(Presence.allCases, id: \.self) { p in Text(tr(p.label)).tag(p) }
                } label: { Label(tr("Status"), systemImage: "circle.fill") }
                    .pickerStyle(.menu)
                Divider()
            }
            Button(tr("Switch profile"), systemImage: "person.2", action: model.switchProfile)
            if !profile.kid {
                Divider()
                Button(tr("Sign out"), systemImage: "rectangle.portrait.and.arrow.right") { Task { await model.signOut() } }
            }
        } label: {
            HStack(spacing: 8) {
                Avatar(profile: profile, size: 26).presenceDot(page ? desk.presence : nil, size: 26)
                Text(profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(Motion.quick, value: desk.presence)
        .accessibilityLabel(page ? "\(profile.name), \(tr(desk.presence.label))" : profile.name)
    }
}
