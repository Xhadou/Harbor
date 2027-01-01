import HarborKit
import SwiftUI

struct AboutHarbor: View {
    var body: some View {
        List {
            Section { Standing(tr("Version"), AppModel.version) } footer: { Foot(tr("Loaf's own code is under the MIT License. Its player is made of mpv, FFmpeg and other libraries under the GNU LGPL and other free licences. Loaf uses them unchanged, as the MPVKit project builds them. Their licences and source code are under Acknowledgements.")) }
            Section {
                WebRow(title: tr("Terms of Use"), page: HarborPages.terms)
                WebRow(title: tr("Privacy Policy"), page: HarborPages.privacy)
                WebRow(title: tr("Source code"), page: HarborPages.repo)
                NavigationLink(value: Stop.credits) { Text(tr("Acknowledgements")) }
            }
            Section {} header: { Text(tr("Independence")) } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    Foot(tr("Loaf is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners."))
                    Foot(tr("Loaf hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned."))
                }
            }
        }
        .settingsList().navigationTitle(tr("About"))
    }
}

/// Whose data, services and code Loaf uses on a phone.
struct CreditsPage: View {
    var body: some View {
        List {
            Section {
                NavigationLink(value: Stop.licence(LicencePage.own)) { Line(LicencePage.own, "MIT") }
                NavigationLink(value: Stop.licence(LicencePage.all)) { Line(tr("iPhone app notices"), tr("Every component in this build, with its version, its notices and where to get the source.")) }
            }
            ForEach(Credits.shelves(.phone), id: \.title) { g in
                Section {
                    ForEach(g.all, id: \.name) { c in
                        if c.licence.isEmpty { WebRow(title: c.name, text: Credits.asked[c.name] ?? c.about.map { tr($0) }, page: c.page) } else { NavigationLink(value: Stop.licence(c.name)) { Line(c.name, c.about) } }
                    }
                } header: { Text(tr(g.title)) } footer: { if let a = g.about { Foot(tr(a)) } }
            }
        }
        .settingsList().navigationTitle(tr("Acknowledgements"))
    }
}

/// What the app carries of someone's code: under which licence, its words, and where the source is.
struct LicencePage: View {
    static let own = "Loaf"
    /// All of it in one text, which scripts/third-party.py writes.
    static let all = "Notices"
    let name: String
    @State private var words: [String] = []

    var body: some View {
        let part = Self.part(name)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let u = URL(string: part.page) {
                    Button { System.open(u) } label: { Label { Text(name == Self.all ? tr("Source code for this version") : tr("Source code")) } icon: { NavigationMark("external", size: 21, fallback: "arrow.up.forward") }.font(.body.weight(.medium)).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityAddTraits(.isLink)
                }
                ForEach(Array(words.enumerated()), id: \.offset) { Text(verbatim: $1).font(.footnote).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, alignment: .leading) }
                    .environment(\.layoutDirection, .leftToRight)
            }
            .padding(Theme.inset)
        }
        .navigationTitle(name == Self.all ? tr("iPhone app notices") : name).navigationBarTitleDisplayMode(.inline)
        .task { words = part.texts.flatMap { Self.read($0) } }
    }

    static func part(_ name: String) -> (page: String, texts: [String]) {
        if name == own { return (HarborPages.repo, ["Harbor"]) }
        if name == all { return (UpdateNotice.page(AppModel.version), [all]) }
        let c = Credits.shelves(.phone).flatMap(\.all).first { $0.name == name && !$0.licence.isEmpty }
        return (c?.page ?? "", c?.licence ?? [])
    }

    /// A text the app carries, by its paragraphs. They are written for a page of eighty letters: a line that was only full goes on in the next.
    static func read(_ text: String, in folder: URL? = Bundle.main.resourceURL) -> [String] {
        guard let folder, let all = try? String(contentsOf: folder.appending(path: text + ".txt"), encoding: .utf8) else { return [] }
        return all.components(separatedBy: "\n\n").compactMap { paragraph in
            var out = "", full = false
            for line in paragraph.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
                out += (out.isEmpty ? "" : full ? " " : "\n") + line
                full = line.count > 55
            }
            return out.isEmpty ? nil : out
        }
    }
}

/// Three questions any adult could answer, before adult addons show.
struct AdultPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var questions = Array(AgeQuestion.all.shuffled().prefix(3))
    @State private var picks: [Int?] = [nil, nil, nil]
    @State private var wrong = false

    var body: some View {
        List {
            Section {} footer: { Foot(tr("A quick age check before adult add-ons unlock. Answer three everyday questions any adult would know, and you're in.")) }
            ForEach(Array(questions.enumerated()), id: \.element.words) { i, q in
                Section {
                    ForEach(Array(q.options.enumerated()), id: \.offset) { n, o in
                        Button { picks[i] = n; wrong = false } label: { HStack { Line(tr(o)); NavigationMark(symbol: "checkmark", size: 20).font(.body.weight(.semibold)).opacity(picks[i] == n ? 1 : 0).accessibilityHidden(true) } }.accessibilityAddTraits(picks[i] == n ? .isSelected : [])
                    }
                } header: { Text(tr(q.words)) }
            }
            Section { Button(action: go) { Line(tr("Continue")) }.disabled(picks.contains(nil)) } footer: { if wrong { Text(tr("That's not it. Try a fresh round in a moment.")).foregroundStyle(Theme.danger) } }
        }
        .settingsList().navigationTitle(tr("Quick age check"))
    }

    private func go() {
        if zip(questions, picks).allSatisfy({ $0.right == $1 }) { app.change("showAdultAddons", true); return dismiss() }
        withAnimation(Motion.quick) { questions = Array(AgeQuestion.all.shuffled().prefix(3)); picks = [nil, nil, nil]; wrong = true }
    }
}
