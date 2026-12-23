import AppKit
import HarborKit
import SwiftUI

/// Settings › Report a bug (bug-report-panel.tsx): what broke, in the viewer's words, with what the
/// app says of itself; and the two logs, which stay on this Mac until somebody hands them on.
struct BugReportPart: View {
    let model: AppModel
    @State private var report = BugReport()
    @State private var about: BugReport.Diagnostics?
    @State private var sending = false
    @State private var error: String?
    @State private var tracked: String?
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Field: Hashable { case summary, steps, expected, actual, name, github, contact }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let tracked { received(tracked).transition(.opacity) } else { form.transition(.opacity) }
        }
        .task {
            about = await TroubleDesk.inFull(model)
            about?.problems = await TroubleDesk.problems()
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 34) {
            broke
            part(trKey("Player log"), trKey("If a stream or the video player misbehaves, the log usually names the cause.")) { PlayerLogLine(model: model) }
            part(trKey("Request log"), trKey("If titles, artwork or episode images load slowly, this log shows which requests were slow.")) { RequestLogLine(model: model) }
            contact
            sentPart
            helping
            HStack(spacing: 16) {
                Text(status).font(Typeface.body).foregroundStyle(error == nil ? Theme.inkMuted : Theme.danger).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                Spacer(minLength: 0)
                Button(sending ? tr("Sending…") : tr("Submit bug report"), action: send).buttonStyle(.settingMain).disabled(!ready)
            }
            .animation(Motion.quick, value: status)
        }
    }

    private var sentPart: some View {
        part(trKey("What gets sent"), nil) {
            SettingLine(id: "bug.sent", title: tr("What gets sent"), desc: sentInShort, press: about == nil ? nil : { review() }) {
                Button(tr("Review"), action: review).buttonStyle(.setting).disabled(about == nil)
            }
        }
    }

    private var helping: some View {
        part(trKey("Want to fix it yourself?"), nil, said: tr("{app} is open source. Browse existing fixes or contribute a patch for the problem you found.", ["app": "Harbor"])) {
            link("bug.repo", tr("Open repo on {service}", ["service": "GitHub"]), tr("Read the source, file an issue, or fork it and send a patch."), LicencesPart.repo)
            link("bug.pulls", tr("Browse pull requests"), tr("See which fixes are already in review before you start on one."), LicencesPart.repo + "/pulls")
        }
    }

    private var broke: some View {
        part(trKey("What broke?"), trKey("Tell us what you were doing and what happened. Only the summary is required.")) {
            row("bug.summary", "\(tr("Summary")) · \(tr("Required"))", trKey("Describe the problem in one sentence."), trKey("Player freezes after the second episode autoplays"), $report.summary, .summary, 240)
            severity
            row("bug.steps", tr("Steps to reproduce"), trKey("List the steps that lead to the problem, starting from when you open Harbor."), trKey("1. Open Movies\n2. Select a title\n3. Press Play\n4. Describe what happens"), $report.steps, .steps, 4000, tall: true)
            row("bug.expected", tr("What you expected"), trKey("Describe the result you were after."), trKey("Stream should start playing within a few seconds."), $report.expected, .expected, 4000, tall: true)
            row("bug.actual", tr("What actually happened"), trKey("Describe what Harbor did instead, including any message on screen."), trKey("Spinner stays forever and nothing in the player loads."), $report.actual, .actual, 4000, tall: true)
        }
    }

    private var severity: some View {
        SettingLine(id: "bug.severity", title: tr("Severity"), desc: tr("How much does this affect your use of Harbor?") + "\n" + Self.meaning(report.severity), step: { by in
            if let i = Self.severities.firstIndex(where: { $0.0 == report.severity }), Self.severities.indices.contains(i + by) { report.severity = Self.severities[i + by].0 }
        }) {
            Segments(options: Self.severities.map { ($0.0, tr($0.1)) }, picked: report.severity) { report.severity = $0 }
        }
    }

    private var contact: some View {
        part(trKey("Contact & credit"), trKey("Optional. Leave your contact details if we may follow up, and choose whether you want public credit.")) {
            row("bug.name", tr("Display name"), trKey("Appears in the release notes. Use whatever name you want credit under."), trKey("Your name"), $report.name, .name, 120)
            row("bug.github", tr("GitHub username"), trKey("We tag this account on the issue so you see the fix land."), trKey("username"), $report.github, .github, 60)
            row("bug.contact", tr("Contact email or Discord"), trKey("Used only if we need one more detail to reproduce the bug."), trKey("Email address or Discord handle"), $report.contact, .contact, 200)
            SettingLine(id: "bug.credit", title: tr("Credit me in the release notes if this report leads to a fix."),
                        desc: tr("Turn off to keep your name out of the release notes. Contact details can still be used to follow up."), press: { report.credit.toggle() }) {
                WhiteSwitch(on: report.credit) { report.credit.toggle() }
            }
        }
    }

    private var sentInShort: String { about.map { "Harbor \($0.version) · macOS \($0.osVersion) · \($0.window) · \($0.locale)" } ?? tr("Reading your environment details…") }

    private var ready: Bool { report.ready && about != nil && !sending }
    private var status: String {
        if let error { return tr("Could not send: {error}", ["error": error]) }
        return !report.ready ? tr("Summary needs at least 6 characters") : about == nil ? tr("Preparing…") : tr("Ready to send")
    }

    private func send() {
        guard ready, let about else { return }
        (sending, error) = (true, nil)
        Task {
            do {
                let id = try await report.send(about, to: HarborEnvironment.serviceURL(model.environment))
                withAnimation(reduceMotion ? Motion.reduced : Motion.open) { tracked = id }
            } catch { self.error = (error as? BugReport.Refused).map { tr($0.message) } ?? tr("Couldn't reach Harbor. Check your connection and try again.") }
            sending = false
        }
    }

    private func another() {
        let who = report
        report = BugReport()
        (report.name, report.github, report.contact, report.credit) = (who.name, who.github, who.contact, who.credit)
        withAnimation(reduceMotion ? Motion.reduced : Motion.open) { tracked = nil }
    }

    private func review() { if let about { model.center.ask { close in SentDialog(about: about, close: close) } } }

    // MARK: Pieces

    private func received(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.canvas).frame(width: 44, height: 44).background(Theme.ink, in: .circle)
            DialogText(title: tr("Report received"), text: "\(tr("Tracked as")) \(id). \(tr("If you left a {service} username, you'll be tagged in the release notes when this lands.", ["service": "GitHub"]))")
            HStack(spacing: 10) {
                Button(tr("File another"), action: another).buttonStyle(.settingMain)
                Button(tr("Pitch a fix as a PR")) { Self.open(LicencesPart.repo + "/pulls") }.buttonStyle(.setting)
            }
        }
    }

    private func part(_ title: String, _ about: String?, said: String? = nil, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tr(title), subtitle: said ?? about.map { tr($0) })
            SettingLines(content: rows)
        }
    }

    private func row(_ id: String, _ title: String, _ desc: String, _ hint: String, _ text: Binding<String>, _ f: Field, _ most: Int, tall: Bool = false) -> some View {
        SettingLine(id: id, title: title, desc: tr(desc), press: { field = f }) {
            ReportField(hint: tr(hint), text: text, most: most, tall: tall, label: title, field: $field, id: f)
        }
    }

    private func link(_ id: String, _ title: String, _ desc: String, _ to: String) -> some View {
        SettingLine(id: id, title: title, desc: desc, press: { Self.open(to) }) { Image(systemName: "arrow.up.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle) }
    }

    private static func open(_ page: String) { if let u = URL(string: page) { NSWorkspace.shared.open(u) } }

    private static let severities: [(BugReport.Severity, String)] = [(.low, trKey("Low")), (.normal, trKey("Normal")), (.high, trKey("High")), (.critical, trKey("Critical"))]
    private static func meaning(_ s: BugReport.Severity) -> String {
        switch s {
        case .low: tr("Something looks wrong, but the feature still works.")
        case .normal: tr("Something behaves unexpectedly, but you can keep using Harbor.")
        case .high: tr("A feature you need does not work.")
        case .critical: tr("You cannot use Harbor.")
        }
    }
}

/// One line, or a few with Return for the next.
private struct ReportField: View {
    let hint: String
    @Binding var text: String
    let most: Int
    let tall: Bool
    let label: String
    var field: FocusState<BugReportPart.Field?>.Binding
    let id: BugReportPart.Field
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        Group {
            if tall {
                TextEditor(text: $text).scrollContentBackground(.hidden).padding(.horizontal, 7).padding(.vertical, 8).frame(height: 104)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty { Text(hint).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 12).padding(.vertical, 8).allowsHitTesting(false).accessibilityHidden(true) }
                    }
            } else {
                TextField("", text: $text, prompt: Text(hint).foregroundStyle(Theme.inkSubtle)).textFieldStyle(.plain).fieldSide().padding(.horizontal, 12).frame(height: 36)
            }
        }
        .font(.system(size: 14)).foregroundStyle(Theme.ink).tint(Theme.ink)
        .focused(field, equals: id)
        .accessibilityLabel(label)
        .onExitCommand { field.wrappedValue = nil; leave() }
        .onChange(of: text) { _, s in if s.count > most { text = String(s.prefix(most)) } }
        .frame(minWidth: 200, idealWidth: 860, maxWidth: 860)
        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.5))
        .preference(key: FieldInRow.self, value: true)
    }
}

/// Everything beside the viewer's own words, as it goes over (bug-report/diagnostics-card.tsx).
private struct SentDialog: View {
    let about: BugReport.Diagnostics
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("What gets sent"), text: tr("Included with your report: app and device details, enabled-service counts, the player check, and recent error messages."))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 8) {
                        ForEach(pairs, id: \.0) { k, v in
                            GridRow {
                                Text(k).foregroundStyle(Theme.inkMuted)
                                Text(v.isEmpty ? tr("n/a") : v).foregroundStyle(Theme.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .font(.system(size: 14))
                    if !about.problems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("Review error messages")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                            ForEach(Array(about.problems.enumerated()), id: \.offset) { _, p in
                                Text([p.from, p.text].compactMap(\.self).joined(separator: "\n")).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                                    .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.canvas, in: .rect(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 340)
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.setting).keyboardShortcut(.defaultAction) }
        }
        .frame(width: 440)
    }

    private var pairs: [(String, String)] {
        let f = about.flags, yes = { (on: Bool) in on ? tr("yes") : tr("no") }
        return [
            (tr("App"), about.version), (tr("OS"), "macOS \(about.osVersion)"), (tr("Viewport"), about.window), (tr("Locale"), about.locale), (tr("Player"), "mpv"), ("libmpv", about.player ?? tr("not probed")),
            (tr("Region"), f.region), (tr("TMDB key"), yes(f.hasTmdb)), (tr("RPDB key"), yes(f.hasRpdb)), ("Trakt", yes(f.hasTrakt)), ("Stremio", f.hasStremio ? tr("signed in") : tr("guest")),
            (tr("Debrid keys"), "\(f.debridCount)"), (tr("Addons"), f.addonCount.map(String.init) ?? tr("Unavailable")), (tr("IPTV lists"), "\(f.iptvCount)"), (tr("Recent errors"), "\(about.problems.count)"),
            ("User-Agent", about.agent),
        ]
    }
}

// MARK: The two logs

private struct PlayerLogLine: View {
    let model: AppModel
    @State private var said: String?
    @State private var failed = false
    @State private var busy = false

    var body: some View {
        SettingLine(id: "bug.playerLog", title: tr("Export player log"), desc: said, danger: false, press: go) {
            Button(busy ? tr("Exporting…") : said != nil && !failed ? tr("Export again") : tr("Export log"), action: go).buttonStyle(.setting).disabled(busy)
        }
        .animation(Motion.quick, value: said)
    }

    private func go() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            guard let text = await TroubleDesk.shared.playerLogText() else {
                (failed, said) = (true, tr("Export failed: {error}", ["error": tr("No player log yet. Play something first, then export.")]))
                return
            }
            let to = model.environment["HARBOR_DEV_BACKUP"].map { URL(filePath: $0) } ?? URL.downloadsDirectory.appending(path: PlayerLog.exported)
            do {
                try Data(text.utf8).write(to: to, options: .atomic)
                (failed, said) = (false, tr("Saved to Downloads as harbor-mpv-log.txt"))
            } catch { (failed, said) = (true, tr("Export failed: {error}", ["error": error.localizedDescription])) }
        }
    }
}

private struct RequestLogLine: View {
    let model: AppModel
    @State private var said: String?

    var body: some View {
        SettingLine(id: "bug.requestLog", title: tr("Request timing log"),
                    desc: said ?? tr("How long recent requests took, slowest first. It stays on this device until you send it to someone, and addresses are shortened so keys and account details are left out."), press: copy) {
            Button(tr("Copy request log"), action: copy).buttonStyle(.setting)
            Button(tr("Save request log…"), action: save).buttonStyle(.setting)
        }
        .animation(Motion.quick, value: said)
    }

    private func copy() { Clipboard.copy(TroubleDesk.requestLog()); said = tr("Request log copied.") }

    private func save() {
        let text = TroubleDesk.requestLog(), stamp = isoOf(nowMs()).prefix(19).replacing(/[:T]/, with: "-"), dev = model.environment["HARBOR_DEV_BACKUP"].map { URL(filePath: $0) }
        Task {
            var to = dev
            if to == nil {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "harbor-request-log-\(stamp).txt"
                panel.allowedContentTypes = [.plainText]
                to = await panel.begin() == .OK ? panel.url : nil
            }
            guard let to else { return }
            do { try Data(text.utf8).write(to: to, options: .atomic); said = tr("Request log saved.") } catch { said = tr("Export failed: {error}", ["error": error.localizedDescription]) }
        }
    }
}
