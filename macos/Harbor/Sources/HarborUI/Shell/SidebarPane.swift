import HarborKit
import SwiftUI

/// The floating glass sidebar: the window's buttons and the toggle, search, the places (or Settings'
/// pages while it is open), and the profile at its foot.
struct SidebarPane: View {
    let model: AppModel
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let c = Chrome.shared, away = (1 - c.slide) * (c.width + Chrome.margin * 2)
        // Never quite taken down while it is away: the list keeps its place, and coming back costs nothing.
        SidebarBody(model: model)
            .frame(width: c.width)
            // Over the glass, not as its tint: that is dropped while another app is in front.
            .background(Theme.canvas.opacity(0.42), in: .rect(cornerRadius: 18))
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { Chrome.shared.pane = $0 }
            .padding(.top, Chrome.margin + c.bar).padding(.bottom, Chrome.margin).padding(.leading, Chrome.margin)
            .offset(x: direction == .rightToLeft ? away : -away)
            .opacity(c.slide > 0 ? 1 : 0)
            .allowsHitTesting(c.isShown)
            .disabled(!c.isShown || model.center.dialog != nil || model.desk.dialog != nil)
            .accessibilityHidden(!c.isShown || model.covered || model.desk.dialog != nil)
    }
}

private struct SidebarBody: View {
    let model: AppModel

    var body: some View {
        let open = model.center.isOpen
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                // Settings has its pages here, and keeps it.
                Button { Chrome.shared.toggle() } label: {
                    NavigationMark("sidebar", size: 19, fallback: "sidebar.leading").flipsForRightToLeftLayoutDirection(true).foregroundStyle(Theme.inkMuted)
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("Toggle sidebar")).accessibilityLabel(tr("Toggle sidebar"))
                .opacity(open ? 0 : 1).disabled(open)
            }
            .padding(.trailing, 9)
            .frame(height: Chrome.header)
            .background(WindowDrag())
            ZStack {
                if open { SettingsSidebar(model: model).transition(.opacity) } else { Sidebar(model: model).transition(.opacity) }
            }
            // Rows scrolling out above the foot fade instead of being cut.
            .mask {
                VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18) }
            }
            // Stays while Settings is open, as Settings shrinks back into its button.
            SidebarFoot(model: model)
        }
        .id(model.language)
    }
}

/// The look of either search field on the pane's glass.
extension View {
    func sidebarWell() -> some View {
        frame(height: 32).background(Theme.fillWell, in: .capsule).padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 6)
    }
}

struct Sidebar: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.active?.kid == false, let search = model.browse?.search { GlobalSearch(model: model, search: search).sidebarWell() }
            list
        }
    }

    private var list: some View {
        List(selection: Binding<Place?>(
            get: { model.place },
            set: { if let p = $0 { model.backToPlace(p) } })
        ) {
            ForEach(model.sidebar.groups, id: \.group) { group in
                Section {
                    ForEach(group.entries) { e in
                        Label {
                            // Said here: left to the list, a place once chosen stays bold.
                            Text(e.title).fontWeight(model.place == e.place ? .semibold : .regular)
                        } icon: {
                            PlaceIcon(place: e.place).foregroundStyle(model.place == e.place ? Theme.ink : Theme.inkMuted)
                        }
                        .badge(e.place == .downloads ? model.extras.downloads.activeCount : e.place == .calendar ? model.extras.reminders.unseen.count : 0)
                        .quietSelection()
                        // The list says nothing of a press on the row it already has.
                        .simultaneousGesture(TapGesture().onEnded { if e.place == model.place { model.again(e.place) } })
                        .tag(e.place)
                    }
                } header: { if let t = group.group.title { Text(t) } }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }
}

private struct SidebarFoot: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            if let p = model.active {
                FootProfile(model: model, profile: p)
            }
            Spacer(minLength: 0)
            if model.active?.kid != true {
                NoticeBell(desk: model.extras.notices)
                Button(action: model.toggleSettings) {
                    NavigationMark(model.settingsSign == "gearshape" ? "general" : "lock", size: 18, fallback: model.settingsSign).font(.system(size: 15)).foregroundStyle(Theme.inkMuted)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("Settings"))
                .accessibilityLabel(tr("Settings"))
                .background { WindowFrame { model.center.button = $0 } }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
