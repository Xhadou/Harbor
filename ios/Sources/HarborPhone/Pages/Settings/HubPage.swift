import HarborKit
import SwiftUI

/// The first page of Settings: who is on, three shortcuts, and the rest as tiles.
struct HubPage: View {
    let update: UpdateNotice?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 390

    private var groups: [SettingsHub.Group] {
        SettingsHub.groups(stremio: app.seesStremio || app.active?.shareWith != nil, usage: app.extras.usage.mayBeSeen)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let p = app.active { header(p) }
                // Side by side their names don't fit at large sizes.
                let shortcuts = SettingsHub.stacks(type) ? AnyLayout(VStackLayout(spacing: Self.between)) : AnyLayout(HStackLayout(spacing: Self.between))
                shortcuts { ForEach(SettingsHub.shortcuts, id: \.self) { shortcut($0) } }
                    .fixedSize(horizontal: false, vertical: true)
                if let v = update?.newer {
                    WebRow(title: tr("update.available"), text: tr("update.harborVersion", ["version": v]), page: UpdateNotice.page(v))
                        .padding(16).background(Theme.surface, in: .rect(cornerRadius: Self.corner)).padding(.top, Self.between)
                }
                ForEach(groups, id: \.title) { group in
                    heading(tr(group.title))
                    VStack(spacing: Self.between) {
                        ForEach(SettingsHub.rows(group.ids, columns: columns), id: \.self) { row in
                            HStack(spacing: Self.between) { ForEach(row, id: \.self) { tile($0) } }.fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                // A tablet has the system's own bar, which this doesn't reach.
                if UIDevice.current.userInterfaceIdiom == .phone {
                    heading(tr("Bottom bar"))
                    BarGlassPicker().padding(12).background(Theme.surface, in: .rect(cornerRadius: Self.corner))
                    Text(tr("Clear shows more of what is behind the bar. Tinted makes it easier to read."))
                        .font(.footnote).foregroundStyle(Theme.inkMuted).padding(.horizontal, 6).padding(.top, 8)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.bottom, 32)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Theme.canvas)
    }

    private var columns: Int { SettingsHub.columns(width: width, bigText: SettingsHub.stacks(type)) }

    private static let between: CGFloat = 10
    private static let corner: CGFloat = 18

    private func header(_ p: Profile) -> some View {
        VStack(spacing: 0) {
            NavigationLink(value: Stop.profile(p.syncId)) {
                VStack(spacing: 2) {
                    Face(profile: p, size: 92).padding(.bottom, 8)
                    Text(p.name).font(.title2.weight(.bold)).foregroundStyle(Theme.ink)
                    if let name = app.username { Text("@" + name.lowercased()).font(.footnote).foregroundStyle(Theme.inkMuted) }
                }
            }
            .buttonStyle(.plain)
            Button { app.switchProfile() } label: {
                HStack(spacing: 8) { NavigationMark("switchProfile", size: 18, fallback: "arrow.left.arrow.right"); Text(tr("Switch profile")) }
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            }
            .buttonStyle(.glass).padding(.top, 12)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 4).padding(.bottom, 20)
        // The profile's colour, from the screen's top edge.
        .background(alignment: .top) {
            RadialGradient(colors: [Color(css: p.color).opacity(0.55), .clear], center: .top, startRadius: 0, endRadius: 330)
                .frame(height: 440).padding(.horizontal, -Theme.inset).offset(y: -130).allowsHitTesting(false)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.title3.weight(.bold)).foregroundStyle(Theme.ink).padding(.top, 24).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func shortcut(_ id: String) -> some View {
        if let p = SettingsCatalog.page(id) {
            NavigationLink(value: Stop.page(id)) {
                VStack(spacing: 8) {
                    p.navigationMark(size: 26)
                    Text(tr(p.label)).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    if id == "trackers", let connected = app.trackersConnected {
                        Text(connected).font(.caption2).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 14).padding(.horizontal, 4)
                .foregroundStyle(Theme.ink).background(Theme.surface, in: .rect(cornerRadius: Self.corner))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func tile(_ id: String) -> some View {
        if let p = SettingsCatalog.page(id) {
            NavigationLink(value: Stop.page(id)) {
                VStack(alignment: .leading, spacing: 3) {
                    p.navigationMark(size: 26).padding(.bottom, 10)
                    Text(tr(p.label)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if let now = SettingsHub.now(id, app) { Text(now).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(columns == 1 ? nil : 2) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(14)
                .foregroundStyle(Theme.ink).background(Theme.surface, in: .rect(cornerRadius: Self.corner))
            }
            .buttonStyle(.plain)
        }
    }
}
