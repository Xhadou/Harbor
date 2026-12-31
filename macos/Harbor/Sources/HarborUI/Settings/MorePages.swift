import HarborKit
import SwiftUI

extension SettingsCatalog {
    /// The way to the pages few people need: all of them at a glance, so the sidebar stays as short as it is.
    static let more = SettingsPage(id: "more", label: trKey("More settings"), symbol: "ellipsis.circle", tabs: [
        SettingsTab(id: "all", label: trKey("More settings"), sections: [SettingsSection(view: .made { AnyView(MorePages(model: $0)) })]),
    ])
}

extension SettingsCenter {
    /// One step out: of a page inside a tab, or from one of the "More settings" to all of them. False where only closing is left.
    func back() -> Bool {
        if !inner.isEmpty { pop(); return true }
        guard SettingsCatalog.page(page)?.under != nil else { return false }
        show(page: SettingsCatalog.more.id)
        return true
    }
}

/// The pages behind "More settings", by what they are about, each with what it is for.
private struct MorePages: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(SettingsGroup.allCases, id: \.self) { group in
                let pages = SettingsCatalog.pages.filter { $0.under == group }
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(group: tr(group.label))
                    VStack(spacing: 8) {
                        ForEach(Array(stride(from: 0, to: pages.count, by: 2)), id: \.self) { i in
                            HStack(spacing: 8) {
                                PageTile(page: pages[i]) { open(pages[i]) }
                                if i + 1 < pages.count { PageTile(page: pages[i + 1]) { open(pages[i + 1]) } } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func open(_ page: SettingsPage) { model.center.show(page: page.id) }
}

private struct PageTile: View {
    let page: SettingsPage
    let press: () -> Void
    @Environment(\.settingsKeys) private var keys
    @Environment(\.layoutDirection) private var direction
    @State private var hovered = false

    private var id: String { "more." + page.id }

    var body: some View {
        let lit = keys?.lit == id
        Button(action: press) {
            HStack(spacing: 14) {
                Image(systemName: page.symbol).font(.system(size: 18)).foregroundStyle(lit || hovered ? Theme.ink : Theme.inkMuted).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr(page.label)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    if let about = page.about {
                        Text(tr(about)).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineSpacing(1)
                    }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
            .background(Theme.elevated.opacity(lit || hovered ? 1 : 0.45), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .sounds(.open)
        .onHover { hovered = $0; if $0 { SoundDesk.shared.play(.hover) } }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .animation(.easeOut(duration: 0.15), value: lit)
        .id(id)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings")) } action: { frame in
            keys?.place(id, .init(frame: frame, press: press, step: { keys?.aside($0, leftToRight: direction == .leftToRight) }))
        }
        .onDisappear { keys?.drop(id) }
    }
}
