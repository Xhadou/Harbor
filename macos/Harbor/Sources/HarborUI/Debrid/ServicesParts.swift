import AppKit
import HarborKit
import SwiftUI

/// The debrid keys, with how long each subscription still runs where an AIOStatus addon knows it (debrid-tab.tsx).
struct DebridKeysPart: View {
    let model: AppModel
    let rows: [KeyRow]
    @State private var health: ServiceHealth?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let health, !health.services.isEmpty {
                let bad = health.troubled, n = bad > 0 ? bad : health.services.count
                let words = bad > 0 ? tr(n == 1 ? "{n} service needs attention" : "{n} services need attention", ["n": n]) : tr(n == 1 ? "Health for {n} service" : "Health for {n} services", ["n": n])
                SettingLine(id: "debrid.health", title: health.addon, desc: words, press: { show(health) }) {
                    Image(systemName: bad > 0 ? "exclamationmark.triangle" : "waveform.path.ecg").font(.system(size: 16)).foregroundStyle(bad > 0 ? .orange : Theme.inkSubtle).frame(width: 24)
                } control: {
                    Button(tr("View all")) { show(health) }.buttonStyle(.setting)
                }
                .padding(.horizontal, -14)
                .transition(.opacity)
            }
            KeysPart(model: model, rows: rows)
        }
        .task(id: model.addons) {
            let found = await ServiceHealth.read(model.addons, http: URLSessionHTTP())
            withAnimation(Motion.quick) { health = found }
        }
    }

    private func show(_ h: ServiceHealth) { model.center.ask { close in HealthDialog(health: h, close: close) } }
}

private struct HealthDialog: View {
    let health: ServiceHealth
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Service status"), text: health.addon)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(health.services) { s in
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                Text(s.line).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            HStack(spacing: 7) {
                                Circle().fill(colour(s)).frame(width: 7, height: 7)
                                Text(([label(s)] + (s.quotaUsedPercent.map { ["\($0)%"] } ?? [])).joined(separator: " · ")).font(.system(size: 13, weight: .semibold)).foregroundStyle(colour(s))
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(Theme.canvas, in: .rect(cornerRadius: 10))
                    }
                }
            }
            .frame(maxHeight: 360).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.settingMain).keyboardShortcut(.cancelAction) }
        }
        .frame(width: 480)
    }

    private func label(_ s: ServiceHealth.Service) -> String {
        if s.status == .expired { return tr("Expired") }
        if let d = s.daysLeft { return tr("{n}d left", ["n": d]) }
        return switch s.status {
        case .active: tr("Active")
        case .expiring: tr("Expiring")
        default: tr("Unknown")
        }
    }

    private func colour(_ s: ServiceHealth.Service) -> Color {
        switch s.status {
        case .expired: Theme.danger
        case .expiring: .orange
        case .active: .green
        case .unknown: Theme.inkSubtle
        }
    }
}

/// Easynews+, set up on its own page, whose address is pasted here.
struct UsenetPart: View {
    let model: AppModel
    @State private var link = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool
    private static let page = URL(string: "https://b89262c192b0-stremio-easynews-addon.baby-beamup.club/configure")!

    private var installed: String? { model.center.shelf?.compactMap(AddonManager.urlOf).first { $0.lowercased().contains("easynews") } }

    var body: some View {
        SettingLines {
            SettingLine(id: "usenet.easynews", title: "Easynews+", desc: tr("Searches and streams directly off Easynews. No debrid needed. Just your Easynews login.")) {
                HStack(spacing: 10) {
                    if installed != nil { Text(tr("Installed")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
                    Button(tr("Configure")) { NSWorkspace.shared.open(Self.page) }.buttonStyle(.setting)
                    if let url = installed { Button(tr("common.remove")) { let model = model; Task { await model.changeAddons { AddonManager.remove($0, url: url) } } }.buttonStyle(.settingDanger) }
                }
            }
            if installed == nil {
                SettingLine(id: "usenet.address", title: tr("Manifest URL"), desc: error ?? tr("Finish the setup on the configure page, then paste the manifest URL it hands back here."), press: { focused = true }) {
                    HStack(spacing: 8) {
                        SettingField(placeholder: tr("Paste the manifest URL the configure page gave you"), text: $link, width: 330, focus: $focused, submit: install)
                        Button(tr("Install"), action: install).buttonStyle(.setting).disabled(busy || link.isEmpty)
                    }
                }
            }
        }
        .animation(Motion.quick, value: installed)
        .task(id: model.active.map(model.holder)) { await model.readShelf() }
    }

    private func install() {
        guard !busy, !link.isEmpty else { return }
        busy = true
        Task {
            error = await model.installAddon(link)
            busy = false
            if error == nil { link = "" }
        }
    }
}

/// The streaming services whose top titles Home and Discover draw on.
struct StreamingCatalogsPart: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                ForEach(StreamingServices.all, id: \.key) { s in tile(s.key, s.name) }
            }
            if model.key("tmdbKey") == nil {
                Text(tr("Save a TMDB key in Library & metadata to turn on streaming catalogs.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    private func tile(_ key: String, _ name: String) -> some View {
        let on = StreamingServices.isOn(key, model.settings)
        return Button { model.change("streaming", StreamingServices.turned(key, model.settings)) } label: {
            VStack(spacing: 10) {
                Group {
                    if let mark = BundledArt.image("services/\(key).svg") ?? BundledArt.image("services/\(key).png") {
                        // Two marks are drawn dark, for a light page.
                        Image(nsImage: mark).renderingMode(["disney", "apple"].contains(key) ? .template : .original).resizable().scaledToFit()
                    } else { Text(name).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6) }
                }
                .frame(width: 88, height: 34)
                HStack(spacing: 6) {
                    Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(on ? 1 : 0)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity).frame(height: 88)
            .opacity(on ? 1 : 0.4)
            .background(Theme.elevated.opacity(on ? 1 : 0.5), in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: on)
        .help(name).accessibilityLabel(name).accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }
}
