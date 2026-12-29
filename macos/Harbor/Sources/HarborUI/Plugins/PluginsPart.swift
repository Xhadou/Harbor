import HarborKit
import SwiftUI

/// Settings › Plugins › Installed (installed-tab.tsx, plugin-row.tsx).
struct InstalledPluginsPart: View {
    let model: AppModel
    private let desk = PluginDesk.shared
    @State private var open: String?
    @State private var reading: String?
    @State private var busy: Set<String> = []
    @State private var checks: [String: PluginDesk.Check] = [:]
    @State private var errors: [String: String] = [:]

    private struct Group: Identifiable { let id: String, name: String, plugins: [InstalledPlugin] }

    private var groups: [Group] {
        var order: [String] = []
        for p in desk.plugins where !order.contains(p.repoUrl) { order.append(p.repoUrl) }
        return order.map { url in
            let list = desk.plugins.filter { $0.repoUrl == url }
            return Group(id: url, name: list[0].repoName, plugins: list)
        }
    }

    var body: some View {
        let on = model.flag("pluginsEnabled"), down = desk.plugins.filter { $0.enabled && $0.paused }
        VStack(alignment: .leading, spacing: 26) {
            if !on { Text(tr("Plugins are paused. Turn on Use plugins above to run them.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted) }
            if on, !down.isEmpty {
                SettingLines {
                    SettingLine(id: "plugins.again", title: tr("Refresh all"), desc: tr("Runs every plugin Harbor stood down. One that answers comes back; the others stay paused.")) {
                        Button(busy.contains("all") ? tr("Checking…") : tr("Refresh all")) { refreshAll(down) }.buttonStyle(.setting).disabled(busy.contains("all"))
                    }
                }
            }
            if desk.plugins.isEmpty {
                SettingLines {
                    SettingLine(id: "plugins.none", title: tr("Nothing installed yet"), desc: tr("Add a repository, then install the providers you want. They show up here.")) {
                        Image(systemName: "puzzlepiece.extension").font(.system(size: 17)).foregroundStyle(Theme.inkSubtle).frame(width: 38)
                    } control: {
                        Button(tr("Add a repository")) { model.center.show(tab: "repositories") }.buttonStyle(.setting)
                    }
                }
            }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(group: g.name)
                    SettingLines { ForEach(g.plugins) { row($0, on: on) } }
                }
            }
            Text(tr("Plugins share the addon wait time, {n} seconds unless you changed it under Streaming sources.", ["n": Int(model.pluginWait)]))
                .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
        }
        .animation(Motion.quick, value: desk.plugins)
        .animation(Motion.quick, value: open)
        .animation(Motion.quick, value: reading)
        .animation(Motion.quick, value: checks)
    }

    @ViewBuilder private func row(_ p: InstalledPlugin, on: Bool) -> some View {
        let state = PluginWords.state(p, health: desk.health[p.id], adult: model.adultPlugins)
        let again = p.enabled && p.paused && on && state.lock == nil
        let note = errors[p.id] ?? (again ? checks[p.id].map(PluginWords.check) : nil) ?? state.note
        let about = [state.lock ?? line(p), note].compactMap { $0 }.joined(separator: "\n")
        SettingLine(id: "plugin.\(p.id)", title: p.entry.name, desc: about, press: { open = open == p.id ? nil : p.id }) {
            PluginMark(url: p.entry.icon, desk: desk)
        } control: {
            HStack(spacing: 8) {
                PluginTags(entry: p.entry, verified: p.entry.isVerified)
                if again { Button(busy.contains(p.id) ? tr("Checking…") : tr("Try again")) { check(p) }.buttonStyle(.setting).disabled(busy.contains(p.id)) }
                if p.entry.settings { SettingIcon(symbol: "slider.horizontal.3", label: tr("Settings")) { model.center.push(.plugin(p.id)) } }
                SettingIcon(symbol: "trash", label: tr("Remove"), danger: true) { remove(p) }
                WhiteSwitch(on: p.enabled && state.lock == nil) { desk.enable(p.id, !p.enabled) }.disabled(state.lock != nil).accessibilityLabel(p.entry.name)
            }
        }
        .opacity(state.lock == nil ? 1 : 0.6)
        if open == p.id { details(p).padding(.leading, 52).transition(.opacity.combined(with: .offset(y: -8))) }
    }

    private func line(_ p: InstalledPlugin) -> String {
        ["v\(p.entry.version)", p.entry.types.count >= 2 ? tr("Movies and series") : nil, PluginWords.languages(p.entry.lang, model.language), p.entry.author]
            .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    @ViewBuilder private func details(_ p: InstalledPlugin) -> some View {
        let health = desk.health[p.id], seen = health?.hosts ?? []
        VStack(alignment: .leading, spacing: 0) {
            SettingLine(id: "plugin.\(p.id).files", title: tr("Plugin files"),
                        desc: tr("v{version} from {repo}, installed {when}.", ["version": p.entry.version, "repo": p.repoName, "when": PluginWords.ago(p.installedAt, model.language)])) {
                HStack(spacing: 8) {
                    if let v = p.updateVersion {
                        Button(busy.contains(p.id) ? tr("Checking…") : tr("Update to v{version}", ["version": v])) { work(p.id) { try await desk.update(p) } }.buttonStyle(.settingMain).disabled(busy.contains(p.id))
                    }
                    if let was = p.previous { Button(tr("Revert to v{version}", ["version": was.version])) { desk.revert(p) }.buttonStyle(.setting).disabled(busy.contains(p.id)) }
                }
            }
            SettingLine(id: "plugin.\(p.id).reach", title: tr("Reaches"),
                        desc: (p.entry.hosts.isEmpty ? tr("Any public website. This plugin did not say which sites it uses.") : p.entry.hosts.joined(separator: ", "))
                            + (seen.isEmpty ? "" : "\n" + tr("Seen so far: {hosts}", ["hosts": seen.joined(separator: ", ")]))) { EmptyView() }
            SettingLine(id: "plugin.\(p.id).log", title: tr("Recent activity"), desc: PluginWords.activity(health), press: { reading = reading == p.id ? nil : p.id }) {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle).rotationEffect(.degrees(reading == p.id ? 180 : 0))
            }
            if reading == p.id { PluginLog(lines: desk.logs[p.id] ?? []).transition(.opacity.combined(with: .offset(y: -8))) }
            SettingLine(id: "plugin.\(p.id).check", title: tr("Check it works"), desc: checks[p.id].map(PluginWords.check) ?? tr("Runs this plugin on a real title and shows what came back.")) {
                Button(busy.contains(p.id) ? tr("Checking…") : tr("Check it works")) { check(p) }.buttonStyle(.setting).disabled(busy.contains(p.id))
            }
        }
    }

    private func work(_ id: String, _ job: @escaping () async throws -> Void) {
        guard busy.insert(id).inserted else { return }
        errors[id] = nil
        Task {
            do { try await job() } catch { errors[id] = PluginWords.why(error) }
            busy.remove(id)
        }
    }

    private func check(_ p: InstalledPlugin) { work(p.id) { checks[p.id] = await desk.check(p.id, wait: model.pluginWait) } }

    private func refreshAll(_ down: [InstalledPlugin]) {
        work("all") {
            let runs = down.map { p in Task { (p.id, await desk.check(p.id, wait: model.pluginWait)) } }
            for r in runs { let (id, c) = await r.value; checks[id] = c }
        }
    }

    private func remove(_ p: InstalledPlugin) {
        model.center.confirm(tr("Remove {name}?", ["name": p.entry.name]), p.repoName, tr("Remove")) { desk.uninstall(p.id) }
    }
}

/// Settings › Plugins › Repositories (repositories-tab.tsx, repo-group.tsx).
struct PluginReposPart: View {
    let model: AppModel
    private let desk = PluginDesk.shared
    @State private var link = ""
    @State private var adding = false
    @State private var said: String?
    @State private var bad = false
    @State private var open: String?
    @State private var busy: [String: String] = [:]
    @State private var errors: [String: String] = [:]
    @State private var progress: [String: (done: Int, all: Int)] = [:]
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: tr("Add a repository"), subtitle: tr("Paste the manifest link of a repository you trust. Harbor installs nothing until you choose to."))
                SettingLines {
                    SettingLine(id: "plugins.link", title: tr("Repository link"),
                                desc: said ?? tr("Any GitHub link works, raw or not. Harbor adds /manifest.json when it is missing. Paste several to add them all."), danger: bad, press: { typing = true }) {
                        HStack(spacing: 8) {
                            SettingField(placeholder: "https://github.com/user/repo", text: $link, width: 300, focus: $typing, submit: add)
                            Button(adding ? tr("Checking…") : tr("Add"), action: add).buttonStyle(.settingMain).disabled(adding || PluginRepo.links(link).isEmpty)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: tr("Your repositories"))
                SettingLines {
                    if desk.repos.isEmpty {
                        SettingLine(id: "plugins.norepos", title: tr("No repositories yet"), desc: tr("Add one above. Nothing installs until you pick a plugin.")) {
                            Image(systemName: "shippingbox").font(.system(size: 17)).foregroundStyle(Theme.inkSubtle).frame(width: 38)
                        } control: { EmptyView() }
                    }
                    ForEach(desk.repos) { row($0) }
                }
            }
        }
        .animation(Motion.quick, value: desk.repos)
        .animation(Motion.quick, value: desk.plugins)
        .animation(Motion.quick, value: open)
        .animation(Motion.quick, value: said)
    }

    @ViewBuilder private func row(_ r: PluginRepo) -> some View {
        let here = r.entries.filter { desk.installed(r, $0) != nil }, new = r.entries.filter { desk.installed(r, $0)?.updateVersion != nil }
        let fresh = r.entries.filter { desk.installed(r, $0) == nil && $0.enabled }, idle = busy[r.url] == nil
        let counts = [tr("{count} plugins", ["count": r.entries.count]), here.isEmpty ? nil : tr("{count} installed", ["count": here.count])].compactMap { $0 }.joined(separator: " · ")
        let about = progress[r.url].map { tr("Installing {done} of {total}", ["done": $0.done, "total": $0.all]) }
            ?? (new.isEmpty ? "\(r.host) · " + tr("checked {when}", ["when": PluginWords.ago(r.checkedAt, model.language)]) : tr("{count} updates available", ["count": new.count]))
        let warn = r.failed ? tr("Could not reach this repository. Installed plugins keep working.") : errors[r.url]
        SettingLine(id: "repo.\(r.url)", title: r.name, desc: [counts, about, warn].compactMap { $0 }.joined(separator: "\n"), press: { open = open == r.url ? nil : r.url }) {
            Image(systemName: "shippingbox").font(.system(size: 17)).foregroundStyle(Theme.inkSubtle).frame(width: 38)
        } control: {
            HStack(spacing: 8) {
                if r.script { Tag(text: tr("Script")) }
                if !new.isEmpty { Button(tr("Update all")) { each(r, new) }.buttonStyle(.settingMain).disabled(!idle) }
                if !fresh.isEmpty { Button(busy[r.url] == "all" ? tr("Checking…") : tr("Install all")) { each(r, fresh) }.buttonStyle(.settingMain).disabled(!idle) }
                if !here.isEmpty {
                    Button(tr("Remove all")) {
                        model.center.confirm(tr("Remove and uninstall {count}?", ["count": here.count]), r.name, tr("Remove all")) {
                            for e in here { if let p = desk.installed(r, e) { desk.uninstall(p.id) } }
                        }
                    }.buttonStyle(.setting).disabled(!idle)
                }
                SettingIcon(symbol: "arrow.clockwise", label: r.failed ? tr("Retry") : tr("Refresh")) { work(r.url, "refresh") { await desk.refresh(r.url) } }.disabled(!idle)
                SettingIcon(symbol: "trash", label: tr("Remove"), danger: true) {
                    model.center.confirm(here.isEmpty ? tr("Remove {name}?", ["name": r.name]) : tr("Remove and uninstall {count}?", ["count": here.count]), here.isEmpty ? "" : r.name, tr("Remove")) { desk.remove(r) }
                }.disabled(!idle)
            }
        }
        if open == r.url {
            VStack(alignment: .leading, spacing: 0) {
                if r.entries.isEmpty, !r.failed { SettingLine(id: "repo.\(r.url).none", title: tr("This repository lists no plugins.")) { EmptyView() } }
                ForEach(r.entries) { entry($0, r, idle: idle) }
            }
            .padding(.leading, 52)
            .transition(.opacity.combined(with: .offset(y: -8)))
        }
    }

    private func entry(_ e: PluginEntry, _ r: PluginRepo, idle: Bool) -> some View {
        let p = desk.installed(r, e), id = PluginRepo.pluginId(r.url, e.id), mine = busy[r.url] == id
        let about = ["v\(e.version)", e.description, e.note, PluginWords.languages(e.lang, model.language)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
        return SettingLine(id: "entry.\(id)", title: e.name, desc: [about, e.enabled ? nil : tr("Turned off by its repository."), errors[id]].compactMap { $0 }.joined(separator: "\n")) {
            PluginMark(url: e.icon, desk: desk)
        } control: {
            HStack(spacing: 8) {
                PluginTags(entry: e, verified: false)
                if let p {
                    if p.updateVersion != nil { Button(mine ? tr("Checking…") : tr("Update")) { work(r.url, id) { try await desk.install(r, e) } }.buttonStyle(.settingMain).disabled(!idle) }
                    Tag(text: tr("Installed"))
                    SettingIcon(symbol: "trash", label: tr("Remove"), danger: true) {
                        model.center.confirm(tr("Remove {name}?", ["name": e.name]), r.name, tr("Remove")) { desk.uninstall(p.id) }
                    }.disabled(!idle)
                } else {
                    Button(mine ? tr("Checking…") : tr("Install")) { work(r.url, id) { try await desk.install(r, e) } }.buttonStyle(.setting).disabled(!idle || !e.enabled)
                }
            }
        }
    }

    private func add() {
        let links = PluginRepo.links(link)
        guard !links.isEmpty, !adding else { return }
        adding = true
        said = nil
        bad = false
        typing = false
        leave()
        Task {
            var last: PluginRepo?, why: String?
            for l in links { do { last = try await desk.add(l) } catch { why = PluginWords.why(error) } }
            adding = false
            if let last {
                link = ""
                open = last.url
                said = tr("Added {repo} with {count} providers.", ["repo": last.name, "count": last.entries.count])
            }
            if let why { said = why; bad = true; return }
            try? await Task.sleep(for: .seconds(5))
            if !bad { said = nil }
        }
    }

    private func work(_ repo: String, _ what: String, _ job: @escaping () async throws -> Void) {
        guard busy[repo] == nil else { return }
        busy[repo] = what
        errors[what] = nil
        Task {
            do { try await job() } catch { errors[what] = PluginWords.why(error) }
            busy[repo] = nil
        }
    }

    /// One after another; what failed says so on its own row.
    private func each(_ r: PluginRepo, _ entries: [PluginEntry]) {
        work(r.url, "all") {
            defer { progress[r.url] = nil }
            for (i, e) in entries.enumerated() {
                progress[r.url] = (i, entries.count)
                let id = PluginRepo.pluginId(r.url, e.id)
                errors[id] = nil
                do { try await desk.install(r, e) } catch { errors[id] = PluginWords.why(error) }
            }
        }
    }
}

/// The settings a plugin asked for, on a page of their own (plugin-settings-modal.tsx).
struct PluginSettingsPart: View {
    let model: AppModel
    let id: String
    private let desk = PluginDesk.shared
    @State private var fields: [PluginField]?
    @State private var values = JSON.Object()
    @State private var why: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(tr("Settings this plugin asked for. Stored on this computer only.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
            if let why { Text(why).font(.system(size: 13.5)).foregroundStyle(Theme.danger) }
            if let fields {
                SettingLines { ForEach(Array(fields.enumerated()), id: \.offset) { i, f in line(i, f) } }
                if !fields.isEmpty {
                    Button(tr("Save")) { desk.keep(id, values, fields); model.center.pop() }.buttonStyle(.settingMain)
                }
            } else {
                Text(tr("Loading plugins...")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle)
            }
        }
        .animation(Motion.quick, value: fields)
        .task(id: id) {
            guard let p = desk.plugin(id) else { return }
            do {
                let read = try await desk.fields(p)
                values = PluginField.filled(read, desk.values(p))
                fields = read
            } catch {
                fields = []
                why = tr("This plugin's settings form failed to load: {error}", ["error": PluginWords.why(error)])
            }
        }
    }

    @ViewBuilder private func line(_ i: Int, _ f: PluginField) -> some View {
        switch f.kind {
        case .header: SettingHeading(group: f.label).padding(.horizontal, 14).padding(.top, i == 0 ? 0 : 18).padding(.bottom, 6)
        case .info: SettingLine(id: "field.\(i)", title: f.label) { EmptyView() }
        case .toggle:
            let on = values[f.key] == true, flip = { values[f.key] = .bool(!on) }
            SettingLine(id: "field.\(i)", title: f.label, desc: f.about, press: flip) { WhiteSwitch(on: on, flip: flip) }
        case .select(let options, _):
            let now = values[f.key]?.text
            SettingLine(id: "field.\(i)", title: f.label, desc: f.about) {
                PluginMenu(label: options.first { $0.value == now }?.label ?? now ?? "", items: options.map { o in .init(title: o.label, on: o.value == now) { values[f.key] = .string(o.value) } })
            }
        case .text(let placeholder, let secret, _):
            PluginTextLine(id: "field.\(i)", field: f, placeholder: placeholder, secret: secret, text: Binding { values[f.key]?.text ?? "" } set: { values[f.key] = .string($0) })
        }
    }
}

private struct PluginMenu: View {
    let label: String, items: [MenuButton.MenuItem]
    @State private var opener = MenuOpener()
    var body: some View { MenuButton(label: label, items: items, opener: opener) }
}

private struct PluginTextLine: View {
    let id: String, field: PluginField, placeholder: String, secret: Bool
    @Binding var text: String
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        SettingLine(id: id, title: field.label, desc: field.about, press: { typing = true }) {
            SettingField(placeholder: placeholder, text: $text, secure: secret, width: 300, focus: $typing, submit: { typing = false; leave() })
        }
    }
}

// MARK: Pieces

/// A plugin's picture, fetched like everything else of a plugin's.
private struct PluginMark: View {
    let url: String?
    let desk: PluginDesk
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Theme.elevated
            Image(systemName: "puzzlepiece.extension").font(.system(size: 15)).foregroundStyle(Theme.inkSubtle).opacity(image == nil ? 1 : 0)
            if let image { Image(nsImage: image).resizable().scaledToFill().transition(.opacity) }
        }
        .frame(width: 38, height: 38)
        .clipShape(.rect(cornerRadius: 9, style: .continuous))
        .animation(Motion.quick, value: image)
        .accessibilityHidden(true)
        .task(id: url) { if let url { image = await desk.icon(url) } }
    }
}

private struct PluginTags: View {
    let entry: PluginEntry
    let verified: Bool
    var body: some View {
        if entry.nsfw { Tag(text: "18+") }
        if entry.script { Tag(text: tr("Script")) }
        if verified { Tag(text: tr("Verified")) }
    }
}

private struct PluginLog: View {
    let lines: [PluginDesk.Line]
    var body: some View {
        ScrollView {
            Text(lines.isEmpty ? tr("Nothing yet. Kept on this computer only.") : lines.map { "\($0.at.formatted(date: .omitted, time: .standard)) \($0.level) \($0.text)" }.joined(separator: "\n"))
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.inkMuted).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
        .defaultScrollAnchor(.bottom)
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: min(220, CGFloat(max(1, lines.count)) * 18 + 30))
        .background(Theme.fillWell, in: .rect(cornerRadius: 10))
        .padding(.horizontal, 14).padding(.bottom, 10)
    }
}

/// What the page says of a plugin (copy.ts).
@MainActor
enum PluginWords {
    static func why(_ e: Error) -> String {
        guard let p = e as? PluginError else { return tr("Failed: {error}", ["error": PluginDesk.short(String(describing: e))]) }
        return switch p.code {
        case .onlyHttps: tr("Only https links are accepted.")
        case .noAnswer, .fetchFailed: tr("That link did not answer.")
        case .notARepo: tr("This does not look like a plugin repository.")
        case .stremioAddon: tr("This is a Stremio addon manifest. Add it from the Addons page instead.")
        case .androidExtensions: tr("This version of Harbor does not run Android extensions.")
        case .tachiyomi: tr("This is a Tachiyomi or Mihon repository. Those are Android extensions for manga, which this app does not run.")
        case .paperback: tr("This is a Paperback repository. Those are iOS extensions for manga, which this app does not run.")
        case .alreadyAdded: tr("Already added.")
        case .notStreamPlugin: tr("Not a stream plugin: it exports no getStreams or streams function.")
        case .tooLarge: tr("File is larger than 2 MB.")
        case .checksum: tr("Checksum did not match the manifest.")
        case .startFailed: tr("Could not start: {error}", ["error": p.detail])
        }
    }

    /// `lock`: it can't be switched on. `note`: what is wrong, or new.
    static func state(_ p: InstalledPlugin, health: PluginDesk.Health?, adult: Bool) -> (lock: String?, note: String?) {
        if p.repoDisabled { return (tr("Turned off by its repository."), nil) }
        if !p.listed { return (nil, tr("No longer listed by its repository.")) }
        if p.filesChanged { return (nil, tr("Plugin files changed on disk. Reinstall it from its repository.")) }
        if p.entry.nsfw, !adult { return (tr("Hidden by parental controls"), nil) }
        if !p.enabled { return (nil, nil) }
        if p.paused { return (nil, tr("Stopped after {n} failures.", ["n": 3])) }
        if let e = health?.error { return (nil, failure(e)) }
        return (nil, p.updateVersion.map { tr("v{version} available", ["version": $0]) })
    }

    private static func failure(_ e: String) -> String {
        if e.contains("timed out"), let n = e.firstMatch(of: /(\d+) s/).flatMap({ Int($0.1) }) { return tr("Timed out after {n} seconds.", ["n": n]) }
        if ["did not start", "not-stream-plugin", "SyntaxError"].contains(where: e.contains) { return tr("Could not start: {error}", ["error": e]) }
        return tr("Stopped with: {error}", ["error": e])
    }

    static func activity(_ h: PluginDesk.Health?) -> String {
        if let e = h?.error { return failure(e) }
        if let s = h?.skip { return tr("Skipped: {reason}", ["reason": s]) }
        guard let h, let n = h.count, let title = h.title else { return tr("Nothing yet. Kept on this computer only.") }
        return n > 0 ? tr("Found {count} streams for {title} in {seconds}s", ["count": n, "title": title, "seconds": seconds(h.ms)]) : tr("No streams for {title}", ["title": title])
    }

    static func check(_ c: PluginDesk.Check) -> String {
        if let e = c.error { return tr("Failed: {error}", ["error": e]) }
        if c.count == 0 { return tr("No streams came back.") }
        return tr("Found {count} streams in {seconds}s.", ["count": c.count, "seconds": seconds(c.ms)]) + " " + tr("{requests} requests", ["requests": c.requests])
    }

    private static func seconds(_ ms: Int) -> String { String(format: "%.1f", Double(ms) / 1000) }

    static func languages(_ codes: [String], _ mine: String) -> String {
        if codes.contains(where: { ["all", "multi", "*", "any"].contains($0.lowercased()) }) { return tr("All languages") }
        return codes.prefix(3).map { Locale(identifier: mine).localizedString(forIdentifier: $0) ?? $0 }.joined(separator: ", ")
    }

    static func ago(_ d: Date, _ language: String) -> String { d.formatted(.relative(presentation: .named).locale(Locale(identifier: language))) }
}
