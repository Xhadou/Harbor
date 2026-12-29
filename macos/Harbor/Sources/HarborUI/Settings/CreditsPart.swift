import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Licenses & attribution (licenses-panel.tsx): what this app is distributed under, the
/// texts themselves, and whose services and work it stands on.
struct LicencesPart: View {
    let model: AppModel

    struct LicenceText: Identifiable, Hashable {
        let file: String, title: String
        var about: String?
        var id: String { file }
        var url: URL? { Bundle.main.url(forResource: file, withExtension: "txt", subdirectory: "licenses") }
    }

    static let texts: [LicenceText] = [
        .init(file: "GPL-3.0-or-later", title: "GNU General Public License v3.0", about: trKey("The terms the Mac app is distributed under, as it includes mpv, FFmpeg and other GPL software.")),
        .init(file: "THIRD-PARTY-NOTICES", title: trKey("Mac app notices"), about: trKey("Every component in this build, with its version, its notices and where to get the source.")),
        .init(file: "Harbor", title: "Harbor, MIT License", about: trKey("The licence Harbor itself is released under.")),
        .init(file: "MIT", title: "MIT License", about: trKey("Used by several components of this app.")),
        .init(file: "Apache-2.0", title: "Apache License 2.0", about: trKey("Used by librqbit and other components of this app.")),
        .init(file: "GPL-2.0-or-later", title: "GNU General Public License v2.0", about: trKey("Applies to mpv and FFmpeg as they are built here.")),
        .init(file: "LGPL-2.1-or-later", title: "GNU Lesser General Public License v2.1", about: trKey("Applies to parts of FFmpeg and mpv.")),
        .init(file: "BSD-3-Clause", title: "BSD 3-Clause License", about: trKey("Used by several components of this app.")),
        .init(file: "BSD-2-Clause", title: "BSD 2-Clause License", about: trKey("Used by several components of this app.")),
        .init(file: "ISC", title: "ISC License", about: trKey("Used by several components of this app.")),
        .init(file: "settings-artwork", title: trKey("Preview artwork"), about: trKey("Where the film stills and posters in Settings come from.")),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: "Harbor \(AppModel.version)",
                               subtitle: tr("This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License."))
                SettingLines {
                    WebLine(id: "source", title: tr("Source code for this version"), page: "\(HarborPages.repo)/releases/tag/v\(AppModel.version)") {}
                    WebLine(id: "terms", title: tr("Terms of Use"), page: HarborPages.terms) {}
                    WebLine(id: "privacy", title: tr("Privacy Policy"), page: HarborPages.privacy) {}
                }
            }
            let there = Self.texts.filter { $0.url != nil }
            if !there.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(title: tr("Licence texts"), subtitle: tr("The full text of every licence covering software distributed with Harbor. Select any entry to save a copy."))
                    SettingLines {
                        ForEach(there) { t in
                            SettingLine(id: "licence.\(t.file)", title: tr(t.title), desc: t.about.map { tr($0) }, press: { save(t) }) {
                                Button(tr("Save")) { save(t) }.buttonStyle(.setting)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: tr("Independence"))
                ForEach([
                    trKey("Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners."),
                    trKey("Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned."),
                ], id: \.self) {
                    Text(tr($0)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(3).frame(maxWidth: 640, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func place(_ name: String) async -> URL? {
        if let dev = model.environment["HARBOR_DEV_BACKUP"] { return URL(filePath: dev) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.plainText]
        return await panel.begin() == .OK ? panel.url : nil
    }

    private func save(_ t: LicenceText) {
        guard let from = t.url else { return }
        let model = model
        Task {
            guard let to = await place("\(t.file).txt") else { return }
            do {
                try Data(contentsOf: from).write(to: to, options: .atomic)
                model.center.say(tr("Saved"))
            } catch { model.center.say(tr("Could not save the file."), bad: true) }
        }
    }
}

/// Whose data, services and code Harbor uses.
struct CreditsPart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ForEach(Credits.groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(title: tr(g.title), subtitle: g.about.map { tr($0) })
                    SettingLines {
                        ForEach(g.all, id: \.name) { c in
                            WebLine(id: c.name, title: c.name, desc: Credits.asked[c.name] ?? c.about.map { tr($0) }, page: c.page) { mark(c) }
                        }
                    }
                }
            }
        }
    }

    /// Its logo, or its first letter where it has none, so the names stand in one line.
    private func mark(_ c: Credits.Credit) -> some View {
        Group {
            if let l = c.logo, let i = BundledArt.image("credits/\(l)") {
                Image(nsImage: i).renderingMode(Credits.plain.contains(l) ? .template : .original).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 5)).padding(4)
            } else {
                Text(verbatim: String(c.name.prefix(1))).font(.system(size: 14, weight: .semibold))
            }
        }
        .foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.fill, in: .rect(cornerRadius: 9)).accessibilityHidden(true)
    }
}

/// A line that opens a page in the browser.
private struct WebLine<Lead: View>: View {
    let id: String
    let title: String
    var desc: String?
    let page: String
    @ViewBuilder var lead: Lead

    var body: some View {
        SettingLine(id: "web.\(id)", title: title, desc: desc, press: { if let url = URL(string: page) { NSWorkspace.shared.open(url) } }) { lead } control: {
            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle).flipsForRightToLeftLayoutDirection(true)
        }
    }
}
