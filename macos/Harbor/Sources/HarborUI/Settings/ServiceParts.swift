import HarborKit
import SwiftUI

// Sources › Services under the keys (debrid-tab.tsx): how the subscriptions stand, Usenet, the streaming
// services whose titles the profile wants to see.

extension SettingsCatalog {
    static let serviceSections: [SettingsSection] = [
        SettingsSection(title: trKey("Service status"), rows: [toggle("services.health", trKey("Service status"))], view: .made { AnyView(HealthPart(model: $0)) },
                        shown: { ServiceHealth.source($0.browse?.descriptors ?? []) != nil }),
        SettingsSection(title: trKey("Usenet"), subtitle: trKey("Faster and quieter than P2P if you already pay for Usenet. Configure on the addon page, paste the manifest URL it returns."),
                        rows: [toggle("services.usenet", trKey("Usenet"))], view: .made { AnyView(UsenetPart(model: $0)) }),
        SettingsSection(title: trKey("Streaming catalogs"), subtitle: trKey("Top titles per service. Toggle off the ones you don't pay for."),
                        rows: [toggle("services.streaming", trKey("Streaming catalogs"))], view: .made { AnyView(StreamingPart(model: $0)) }),
    ]
}

private struct HealthPart: View {
    let model: AppModel
    @State private var report: ServiceHealth.Report?
    @State private var read = false
    @State private var open = false

    var body: some View {
        SettingLines {
            SettingLine(id: "services.health", title: report?.addon ?? tr("Service status"), desc: summary, press: report.map(\.services.isEmpty) == false ? { withAnimation(Motion.open) { open.toggle() } } : nil) {
                if !read { ProgressView().controlSize(.small) } else if report?.services.isEmpty == false {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).rotationEffect(.degrees(open ? 180 : 0))
                }
            }
            if open, let report {
                ForEach(report.services) { s in
                    SettingLine(id: "services.health.\(s.id)", title: s.name, desc: s.line) {
                        HStack(spacing: 10) {
                            if let q = s.quotaUsed { Text("\(q)%").foregroundStyle(Theme.inkSubtle) }
                            Text(Self.word(s)).foregroundStyle(s.status == .expired ? Theme.danger : s.status == .unknown ? Theme.inkSubtle : Theme.ink)
                        }
                        .font(.system(size: 14, weight: .medium)).monospacedDigit()
                    }
                    .transition(.opacity)
                }
            }
        }
        .task {
            report = await ServiceHealth.report(model.browse?.descriptors ?? [], http: model.outside)
            withAnimation(Motion.quick) { read = true }
        }
    }

    private var summary: String? {
        guard let all = report?.services else { return read ? tr("No services reported.") : nil }
        let bad = all.count { $0.status == .expiring || $0.status == .expired }
        if all.isEmpty { return tr("No services reported.") }
        if bad > 0 { return bad == 1 ? tr("{n} service needs attention", ["n": bad]) : tr("{n} services need attention", ["n": bad]) }
        return all.count == 1 ? tr("Health for {n} service", ["n": 1]) : tr("Health for {n} services", ["n": all.count])
    }

    private static func word(_ s: ServiceHealth) -> String {
        switch s.status {
        case .expired: tr("Expired")
        case _ where s.daysLeft != nil: tr("{n}d left", ["n": s.daysLeft!])
        case .active: tr("Active")
        case .expiring: tr("Expiring")
        case .unknown: tr("Unknown")
        }
    }
}

/// Easynews+: set up on its own page, then installed by the address that page gives.
private struct UsenetPart: View {
    let model: AppModel
    @State private var link = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private static let page = URL(string: "https://b89262c192b0-stremio-easynews-addon.baby-beamup.club/configure")!
    private var installed: JSON.Object? { model.browse?.descriptors.first { AddonManager.nameOf($0).localizedCaseInsensitiveContains("easynews") } }

    var body: some View {
        let there = installed
        SettingLines {
            SettingLine(id: "services.usenet", title: "Easynews+", desc: tr("Searches and streams directly off Easynews. No debrid needed. Just your Easynews login."), press: { NSWorkspace.shared.open(Self.page) }) {
                HStack(spacing: 10) {
                    if let there { Button(tr("Remove")) { model.extras.addons.remove(there) }.buttonStyle(.setting) }
                    Button(tr("Configure")) { NSWorkspace.shared.open(Self.page) }.buttonStyle(.setting)
                }
            }
            if there == nil {
                SettingLine(id: "services.usenet.url", title: tr("Manifest URL"), desc: error ?? tr("Finish the setup on the configure page, then paste the manifest URL it hands back here."), danger: error != nil, press: { focused = true }) {
                    HStack(spacing: 10) {
                        SettingField(placeholder: "https://…/manifest.json", text: $link, focus: $focused) { install() }
                        Button(tr("Install")) { install() }.buttonStyle(.setting).disabled(busy || link.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.open, value: there == nil)
    }

    private func install() {
        guard !busy, let url = AddonManager.normalise(link) else { return error = tr("Couldn't install. Double-check the URL and try again.") }
        busy = true; error = nil; focused = false
        Task {
            defer { busy = false }
            if model.center.shelf == nil { await model.readShelf() }
            guard let a = await model.extras.addons.read(url), await model.extras.addons.apply(a, managed: nil) else { return withAnimation(Motion.quick) { error = tr("Couldn't install. Double-check the URL and try again.") } }
            link = ""
        }
    }
}

private struct StreamingPart: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ChoiceGrid(id: "services.streaming", items: StreamingServices.all, minimum: 150, maximum: .infinity, spacing: 10, pick: { flip($0.key) }) { s, lit in
                let on = StreamingServices.on(s.key, model.setting("streaming"))
                HStack(spacing: 10) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).contentTransition(.symbolEffect(.replace))
                    Text(verbatim: s.name).font(.system(size: 14, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(on ? Theme.ink : Theme.inkMuted)
                .padding(.horizontal, 14).frame(height: 44)
                .background(on || lit ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 12))
                .scaleEffect(lit ? 1.03 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            .padding(.horizontal, 14)
            if model.browse?.tmdbKey.map(\.isEmpty) ?? true {
                Text(tr("Save a TMDB key in Library & metadata to turn on streaming catalogs.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 14)
            }
        }
    }

    private func flip(_ key: String) {
        withAnimation(Motion.quick) { model.change("streaming", .object(StreamingServices.flipped(key, model.setting("streaming")))) }
    }
}
