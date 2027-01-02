import AppKit
import HarborKit
import SwiftUI

/// Settings › Trackers › Letterboxd: an address from stremboxd.com, installed as the addon it is.
struct LetterboxdPart: View {
    let model: AppModel
    @State private var address = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    private var desk: SiteDesk { model.extras.sites }

    var body: some View {
        let addon = desk.stremboxd
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: "Letterboxd", subtitle: desk.setUpAgain ? tr("Letterboxd has to be set up again, with an address from stremboxd.com.") : tr("Letterboxd comes through Stremboxd. Get an address at stremboxd.com and paste it here."))
                if let addon { connected(addon).transition(.opacity) } else if !model.seesStremio {
                    Restricted(model: model, text: tr("Addons and their install links are restricted to the primary profile."))
                } else if model.center.shelf == nil { ProgressView().controlSize(.small).padding(.vertical, 14) } else { paste.transition(.opacity) }
            }
            if addon != nil {
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(group: tr("On screen"))
                    SettingLines {
                        CatalogRow(model: model, row: SettingsRow(id: "blurComments", label: trKey("Blur comments and reviews by default"),
                                                                  desc: trKey("Comments and reviews on detail pages stay blurred until you reveal them, even when they are not tagged as spoilers. This one switch covers Trakt and Letterboxd.")))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: addon)
        .animation(Motion.quick, value: problem)
        .task(id: model.active?.syncId) { await model.readShelf() }
    }

    private var site: some View { Button(tr("Open stremboxd.com"), action: open).buttonStyle(.setting) }

    private var paste: some View {
        SettingLines {
            SettingLine(id: "letterboxd.site", title: tr("Get an address"), desc: tr("Choose there what it shows, then copy the address it gives you."), press: open) { site }
            SettingLine(id: "letterboxd.address", title: tr("Your stremboxd.com address"), desc: problem, danger: problem != nil, press: { typing = true }) {
                HStack(spacing: 8) {
                    SettingField(placeholder: "https://…/manifest.json", text: $address, focus: $typing, submit: install)
                    Button(busy ? tr("Reading") : tr("Install"), action: install).buttonStyle(.setting).disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onChange(of: address) { problem = nil }
    }

    private func connected(_ a: JSON.Object) -> some View {
        let busy = model.extras.addons.busy.contains(AddonManager.urlOf(a) ?? "")
        return SettingLines {
            SettingLine(id: "letterboxd.site", title: tr("Connected"), desc: tr("What it shows is chosen at stremboxd.com."), press: open) { site }
            if model.seesStremio {
                SettingLine(id: "letterboxd.remove", title: tr("Remove {name}", ["name": AddonManager.nameOf(a)]), press: { remove(a) }) {
                    Button(busy ? tr("Removing") : tr("Remove")) { remove(a) }.buttonStyle(.setting).disabled(busy)
                }
            }
        }
    }

    private func open() { NSWorkspace.shared.open(SiteDesk.site) }

    private func install() {
        guard !busy, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        typing = false
        leave()
        busy = true
        Task {
            problem = await desk.install(address)
            if problem == nil { address = "" }
            busy = false
        }
    }

    private func remove(_ a: JSON.Object) {
        let model = model
        model.center.confirm(tr("Remove {name}", ["name": AddonManager.nameOf(a)]), "", tr("Remove")) { model.extras.addons.remove(a) }
    }
}
