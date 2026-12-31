import HarborKit
import SwiftUI
import UniformTypeIdentifiers

// Badges (stream-badges-panel) and Award Icons (award-icons-panel.tsx).

extension SettingsCatalog {
    static let badges = SettingsPage(id: "badges", label: trKey("Badges"), symbol: "checkmark.seal", under: .look,
                                                    about: trKey("The marks for resolution, HDR and sound on streams."), tabs: [
        SettingsTab(id: "badges", label: trKey("Badges"), sections: [
            SettingsSection(title: trKey("Stream format chips"),
                            rows: [toggle("showQualityBadge", trKey("Show format chips on stream rows"), trKey("The picker tags each stream with resolution, HDR flavor, codec, and audio format. Off hides them all."))]),
            SettingsSection(title: trKey("Badge art"),
                            subtitle: trKey("Every format badge Harbor can show on streams. Pick one to swap its art, hide it, or put it back. Changes apply everywhere badges appear."),
                            rows: [toggle("badges.art", trKey("Badge art"))], view: .made { AnyView(BadgeArtPart(model: $0, desk: $0.streamBadges)) }),
            SettingsSection(title: trKey("Custom rules"),
                            subtitle: trKey("Your own badges, matched against the stream's name with a pattern. Great for release groups, providers, or anything the built-in badges don't cover. Imported packs land here too."),
                            rows: [toggle("badges.rules", trKey("Add a rule"))], view: .made { AnyView(BadgeRulesPart(model: $0, desk: $0.streamBadges)) }),
            SettingsSection(title: trKey("Packs & import"),
                            subtitle: trKey("Rulesets bring a full badge set with their own matching. Art remaps only swap the pictures on Harbor's built-in badges. Anything shared as a badges.json link imports here too."),
                            rows: [toggle("badges.packs", trKey("Curated packs and link import")), toggle("badges.link", trKey("Import from a link")), toggle("badges.export", trKey("Export my setup"))],
                            view: .made { AnyView(BadgePacksPart(model: $0, desk: $0.streamBadges)) }),
        ]),
    ])

    static let awardIconPage = SettingsPage(id: "awardIcons", label: trKey("Award Icons"), symbol: "trophy", under: .look,
                                                    about: trKey("Change the pictures shown for awards."), tabs: [
        SettingsTab(id: "awardIcons", label: trKey("Award Icons"), sections: [
            SettingsSection(rows: [toggle("awards.install", trKey("Install a pack"))], view: .made { AnyView(AwardPacksPart(model: $0, icons: $0.awardIcons)) }),
            SettingsSection(title: trKey("Customize each award"), rows: [toggle("awards.each", trKey("Customize each award"))], view: .made { AnyView(EachAwardPart(icons: $0.awardIcons)) }),
        ]),
    ])
}

/// Every badge Harbor knows, with the picture it has now (badges-tab.tsx).
private struct BadgeArtPart: View {
    let model: AppModel
    let desk: StreamBadgeDesk

    var body: some View {
        let b = desk.badges, changed = b.changed.count
        VStack(alignment: .leading, spacing: 22) {
            if changed > 0 {
                HStack(spacing: 14) {
                    Text(tr("{n} badges use art you picked instead of Harbor's default.", ["n": changed])).font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Button(tr("Reset")) {
                        model.center.confirm(tr("Badge art back to default"), tr("There is no undo for this."), tr("Reset")) { desk.change { b in for k in b.changed { b.putBack(k) } } }
                    }
                    .buttonStyle(.setting)
                }
                .transition(.opacity)
            }
            ForEach(StreamBadges.groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr(g.title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                        ForEach(g.kinds, id: \.self) { k in
                            BadgeTile(desk: desk, kind: k) { model.center.ask { close in BadgeArtForm(model: model, desk: desk, kind: k, close: close) } }
                        }
                    }
                }
            }
        }
    }
}

private struct BadgeTile: View {
    let desk: StreamBadgeDesk
    let kind: String
    let press: () -> Void
    @State private var over = false

    var body: some View {
        let name = tr(StreamBadges.label(kind)), changed = desk.badges.changed.contains(kind)
        Button(action: press) {
            VStack(spacing: 7) {
                BadgeFace(desk: desk, kind: kind)
                if changed { Text(name).font(Typeface.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).transition(.opacity) }
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 66)
            .background(over ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 12)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .accessibilityLabel(name).accessibilityValue(desk.badges.hides(kind) ? tr("Hidden") : changed ? tr("Custom art") : tr("Default art"))
    }
}

/// How a badge looks now: its own picture, else what the app says in words.
struct BadgeFace: View {
    let desk: StreamBadgeDesk
    let kind: String
    var height: CGFloat = 20

    var body: some View {
        if desk.badges.hides(kind) {
            Image(systemName: "eye.slash").font(.system(size: height * 0.8)).foregroundStyle(Theme.inkSubtle)
        } else if let from = desk.badges.art(kind) {
            BadgePicture(pictures: desk.pictures, from: from, label: tr(StreamBadges.label(kind)), height: height)
        } else {
            Text(tr(StreamBadges.label(kind))).font(.system(size: height * 0.65, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
        }
    }
}

private struct BadgeArtForm: View {
    let model: AppModel
    let desk: StreamBadgeDesk
    let kind: String
    let close: () -> Void
    @State private var link = ""
    @State private var wrong: String?
    @FocusState private var typing: Bool

    var body: some View {
        let b = desk.badges, hidden = b.hides(kind), own = b.art(kind) != nil
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr(StreamBadges.label(kind))).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(own ? tr("Custom art") : hidden ? tr("Hidden") : tr("Default art")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).contentTransition(.opacity)
            }
            BadgeFace(desk: desk, kind: kind, height: 34).frame(maxWidth: .infinity).frame(height: 104).background(Theme.elevated, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 7) {
                Text(tr("Image address")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                HStack(spacing: 8) {
                    SettingField(placeholder: "https://example.com/badge.png", text: $link, width: 340, focus: $typing, submit: apply)
                    Button(tr("Apply"), action: apply).buttonStyle(.setting).disabled(link.trimmingCharacters(in: .whitespaces).isEmpty).fixedSize()
                }
                Text(wrong ?? tr("Paste a link to a png, webp, or svg. Harbor will use it for this badge everywhere streams show format chips."))
                    .font(.system(size: 12)).foregroundStyle(wrong == nil ? Theme.inkMuted : Theme.danger).fixedSize(horizontal: false, vertical: true)
            }
            Flow(spacing: 10) {
                Button(tr("Upload image"), systemImage: "square.and.arrow.up") { pickFiles([.png, .jpeg, .webP, .svg]) { take($0.first) } }.buttonStyle(.setting)
                Button(hidden ? tr("Show badge") : tr("Hide badge")) { desk.change { hidden ? $0.putBack(kind) : $0.hide(kind) } }.buttonStyle(.setting)
                if own || hidden { Button(tr("Reset to default")) { desk.change { $0.putBack(kind) }; link = "" }.buttonStyle(.setting).transition(.opacity) }
            }
            HStack {
                Text(tr("Uploads stay on this computer. Keep the file under 250 KB.")).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button(tr("Done"), action: close).buttonStyle(.settingMain).keyboardShortcut(.cancelAction)
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: b).animation(Motion.quick, value: wrong)
        .onAppear { if let now = b.art(kind), !now.hasPrefix("data:") { link = now } }
    }

    private func apply() {
        let v = link.trimmingCharacters(in: .whitespaces)
        guard v.hasPrefix("https://") || v.hasPrefix("http://") || v.hasPrefix("data:image/") else { wrong = tr("That doesn't look like an image URL"); return }
        wrong = nil
        desk.change { $0.apply(art: [kind: v]) }
    }

    private func take(_ file: URL?) {
        guard let file, let data = try? Data(contentsOf: file) else { return }
        guard data.count <= 260_000 else { wrong = tr("Image too large. Keep badge files under 250 KB."); return }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "image/png"
        wrong = nil; link = ""
        desk.change { $0.apply(art: [kind: "data:\(mime);base64,\(data.base64EncodedString())"]) }
    }
}

private struct BadgeRulesPart: View {
    let model: AppModel
    let desk: StreamBadgeDesk
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        let b = desk.badges, q = query.trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? b.rules : b.rules.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.pattern.localizedCaseInsensitiveContains(q) }
        VStack(alignment: .leading, spacing: 16) {
            if !b.rules.isEmpty {
                SettingLines {
                    SettingLine(id: "badges.search", title: tr("Search rules"), desc: tr("Narrow the list below by rule name or by the pattern text."), press: { searching = true }) {
                        SettingField(placeholder: tr("Name or pattern"), text: $query, focus: $searching)
                    }
                    SettingLine(id: "badges.all", title: tr("All listed rules"), desc: tr("{m} of {n} on", ["m": b.rules.count(where: \.on), "n": b.rules.count]) + "\n"
                                + tr("Switch every rule the list currently shows. With a search active this only touches the matches.")) {
                        HStack(spacing: 8) {
                            Button(tr("Enable all")) { turn(shown, on: true) }.buttonStyle(.setting)
                            Button(tr("Disable all")) { turn(shown, on: false) }.buttonStyle(.setting)
                        }
                    }
                }
            }
            if b.rules.isEmpty {
                note(tr("No custom rules yet. Add one below, or install a pack to bring some in."))
            } else if shown.isEmpty {
                note(tr("No rules match your search."))
            } else {
                SettingLines {
                    ForEach(shown) { r in
                        SettingLine(id: "badge.\(r.id)", title: r.name, desc: r.pattern.count > 90 ? r.pattern.prefix(90) + "…" : r.pattern, press: { flip(r) }) {
                            HStack(spacing: 10) {
                                RuleChip(pictures: desk.pictures, rule: r)
                                SettingIcon(symbol: "trash", label: tr("Delete"), danger: true) { desk.change { $0.rules.removeAll { $0.id == r.id } } }
                                WhiteSwitch(on: r.on) { flip(r) }
                            }
                        }
                        .opacity(r.on ? 1 : 0.55)
                    }
                }
            }
            if !b.changed.isEmpty { remaps(b.changed).transition(.opacity) }
            BadgeSample(desk: desk)
            Flow(spacing: 10) {
                Button(tr("Add a rule"), systemImage: "plus") { model.center.ask { close in BadgeRuleForm(desk: desk, close: close) } }.buttonStyle(.setting)
                if !b.rules.isEmpty {
                    Button(tr("Delete every rule")) {
                        model.center.confirm(tr("Delete every rule"), tr("There is no undo for this."), tr("Delete")) {
                            desk.change { $0.rules = [] }
                            model.center.say(tr("All custom rules removed"))
                        }
                    }
                    .buttonStyle(.settingDanger)
                }
                if !b.rules.isEmpty || !b.changed.isEmpty {
                    Button(tr("Reset to defaults")) {
                        model.center.confirm(tr("Reset to defaults"), tr("Every badge goes back to Harbor's art and every custom rule is removed. There is no undo."), tr("Reset")) {
                            desk.change { $0 = StreamBadges() }
                            model.center.say(tr("All badges back to default"))
                        }
                    }
                    .buttonStyle(.setting)
                }
            }
        }
    }

    /// The built-in badges that look different now, each with a way back.
    private func remaps(_ kinds: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SettingHeading(group: tr("Badge remaps"))
                Spacer()
                Button(tr("Reset every remap")) {
                    model.center.confirm(tr("Badge art back to default"), tr("There is no undo for this."), tr("Reset")) { desk.change { b in for k in b.changed { b.putBack(k) } } }
                }
                .buttonStyle(.setting)
            }
            SettingLines {
                ForEach(kinds, id: \.self) { k in
                    SettingLine(id: "remap.\(k)", title: tr(StreamBadges.label(k)), desc: desk.badges.hides(k) ? tr("Hidden") : tr("Custom art"), press: { edit(k) }) {
                        HStack(spacing: 10) {
                            BadgeFace(desk: desk, kind: k)
                            SettingIcon(symbol: "arrow.counterclockwise", label: tr("Reset")) { desk.change { $0.putBack(k) } }
                        }
                    }
                }
            }
        }
    }

    private func edit(_ k: String) { model.center.ask { close in BadgeArtForm(model: model, desk: desk, kind: k, close: close) } }

    private func note(_ t: String) -> some View { Text(t).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
    private func flip(_ r: StreamBadges.Rule) { desk.change { b in if let i = b.rules.firstIndex(where: { $0.id == r.id }) { b.rules[i].on.toggle() } } }
    private func turn(_ list: [StreamBadges.Rule], on: Bool) {
        let ids = Set(list.map(\.id))
        desk.change { b in for i in b.rules.indices where ids.contains(b.rules[i].id) { b.rules[i].on = on } }
    }
}

private struct BadgeRuleForm: View {
    let desk: StreamBadgeDesk
    let close: () -> Void
    @State private var name = ""
    @State private var pattern = ""
    @State private var image = ""
    @State private var sample = "Movie.Name.2024.2160p.UHD.BluRay.REMUX.HDR.DV.TrueHD.Atmos.7.1.x265-GROUP"
    @FocusState private var naming: Bool
    @FocusState private var other: Bool

    var body: some View {
        let p = pattern.trimmingCharacters(in: .whitespaces), n = name.trimmingCharacters(in: .whitespaces), i = image.trimmingCharacters(in: .whitespaces)
        let compiled = p.isEmpty ? nil : StreamBadges.expression(p)
        let hit = compiled?.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Add a rule")).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            field(tr("Rule name"), tr("The text Harbor prints on the badge, for example REMUX.")) { SettingField(placeholder: tr("Name of the badge"), text: $name, width: 440, focus: $naming) }
            field(tr("Pattern to match"), !p.isEmpty && compiled == nil ? tr("Harbor can't read this pattern.") : tr("A regular expression Harbor tests against each stream title. Every stream that matches gets this badge.")) {
                SettingField(placeholder: #"\bremux\b"#, text: $pattern, width: 440, focus: $other)
            }
            field(tr("Image address"), tr("Optional. Point at a png, webp, or svg to show a picture instead of a text badge.")) {
                SettingField(placeholder: "https://example.com/remux.png", text: $image, width: 440, focus: $other)
            }
            field(tr("Sample title"), tr("Type any release name here to see what Harbor would badge it with.")) { SettingField(placeholder: "", text: $sample, width: 440, focus: $other) }
            HStack(spacing: 10) {
                if hit, !n.isEmpty { RuleChip(pictures: desk.pictures, rule: .init(id: "", name: n, pattern: p, image: i.isEmpty ? nil : i)).transition(.opacity) }
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("Add rule")) {
                    desk.change { $0.rules.insert(.init(id: "user-\(Int(nowMs()))", name: n, pattern: p, image: i.isEmpty ? nil : i), at: 0) }
                    close()
                }
                .buttonStyle(.setting).keyboardShortcut(.defaultAction).disabled(n.isEmpty || compiled == nil)
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: hit)
        .onAppear { naming = true }
    }

    private func field(_ title: String, _ desc: String, @ViewBuilder _ f: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
            f()
            Text(desc).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BadgePacksPart: View {
    let model: AppModel
    let desk: StreamBadgeDesk
    @State private var open = false
    @State private var link = ""
    @State private var busy: String?
    @State private var done: Set<String> = []
    @FocusState private var typing: Bool

    var body: some View {
        SettingLines {
            SettingLine(id: "badges.packs", title: tr("Curated packs and link import"), desc: tr("A short hand-picked list, plus a box for pasting any badges.json link you were sent."), press: flip) {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).rotationEffect(.degrees(open ? 180 : 0))
            }
            if open {
                ForEach(StreamBadges.packs) { p in
                    SettingLine(id: "pack.\(p.id)", title: p.name, desc: "\(tr(p.about)) \(tr("by {name}", ["name": p.author])) · \(p.count)", press: { install(p) }) {
                        HStack(spacing: 10) {
                            ForEach(p.previews, id: \.self) { BadgePicture(pictures: desk.pictures, from: $0, label: "", height: 18) }.accessibilityHidden(true)
                            Button(busy == p.id ? tr("Installing…") : done.contains(p.id) ? tr("Reinstall") : tr("Install")) { install(p) }.buttonStyle(.setting).disabled(busy != nil).fixedSize()
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            SettingLine(id: "badges.link", title: tr("Import from a link"), desc: tr("Any badges.json address works: a raw gist, Pastebin, or a file in a repo. Broken JSON gets repaired automatically."), press: { typing = true }) {
                HStack(spacing: 8) {
                    SettingField(placeholder: "https://…/badges.json", text: $link, focus: $typing, submit: fetch)
                    Button(busy == "url" ? tr("Fetching…") : tr("Import"), action: fetch).buttonStyle(.setting).disabled(busy != nil || link.trimmingCharacters(in: .whitespaces).isEmpty).fixedSize()
                }
            }
            SettingLine(id: "badges.file", title: tr("Import from a file"), desc: tr("Pick a badges.json that is already saved on this computer.")) {
                Button(tr("Choose a file")) { pickFiles([.json]) { read($0) } }.buttonStyle(.setting)
            }
            SettingLine(id: "badges.export", title: tr("Export my setup"), desc: tr("Copies your badge art and rules to the clipboard as JSON, ready to paste into a gist and share.")) {
                Button(tr("Copy JSON")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(desk.badges.export, forType: .string)
                    model.center.say(tr("Setup copied to clipboard as JSON"))
                }
                .buttonStyle(.setting)
            }
            SettingLine(id: "badges.make", title: tr("Make your own"), desc: tr("Build a pack in one of these tools, export the JSON, host it as a gist, then paste the raw link below.")) {
                HStack(spacing: 8) { ForEach(StreamBadges.studios, id: \.0) { s in Button(s.0) { URL(string: s.1).map { _ = NSWorkspace.shared.open($0) } }.buttonStyle(.setting) } }.fixedSize()
            }
        }
    }

    private func flip() { withAnimation(Motion.open) { open.toggle() } }

    private func install(_ p: StreamBadges.Pack) {
        switch p.kind {
        case .art(let art):
            var n = 0
            desk.change { n = $0.apply(art: art) }
            say(.init(remapped: n))
            done.insert(p.id)
        case .rules(let url): fetch(url, p.id)
        }
    }

    private func fetch() { fetch(link.trimmingCharacters(in: .whitespaces), "url") }

    private func fetch(_ address: String, _ id: String) {
        guard busy == nil, !address.isEmpty else { return }
        busy = id
        Task {
            defer { busy = nil }
            do { say(try await desk.take(from: address)); done.insert(id); if id == "url" { link = "" } }
            catch StreamBadgeDesk.Failure.refused(let n) { model.center.say(tr("Couldn't reach that pack (HTTP {n})", ["n": n]), bad: true) }
            catch is StreamBadges.Failure { model.center.say(tr("That pack's file isn't valid JSON"), bad: true) }
            catch { model.center.say(tr("Couldn't reach that pack"), bad: true) }
        }
    }

    private func read(_ files: [URL]) {
        guard let f = files.first, let text = try? String(contentsOf: f, encoding: .utf8) else { return }
        do { say(try desk.take(text)) } catch { model.center.say(tr("That file isn't valid JSON"), bad: true) }
    }

    private func say(_ r: StreamBadges.Imported) {
        if r.nothing { model.center.say(tr("Nothing usable in that file"), bad: true) } else { model.center.say(tr("{a} badges remapped, {b} rules added", ["a": r.remapped, "b": r.rules])) }
    }
}

// MARK: Award icons

private struct AwardPacksPart: View {
    let model: AppModel
    let icons: AwardIcons
    @State private var link = ""
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        SettingLines {
            SettingLine(id: "awards.install", title: tr("Install a pack"), desc: tr("Packs stay hosted by their maker. Harbor keeps the link, not the artwork."), press: { typing = true }) {
                HStack(spacing: 8) {
                    SettingField(placeholder: "https://example.com/my-award-pack.json", text: $link, focus: $typing, submit: install)
                    Button(busy ? tr("Installing…") : tr("Install"), action: install).buttonStyle(.setting).disabled(busy || link.trimmingCharacters(in: .whitespaces).isEmpty).fixedSize()
                }
            }
            SettingLine(id: "awards.files", title: tr("From your own files"), desc: tr("Name each file after its award ID. Harbor resizes them and skips anything it cannot match.")) {
                HStack(spacing: 8) {
                    Button(tr("Upload multiple images")) { pickFiles([.png, .jpeg, .webP, .svg], many: true, take) }.buttonStyle(.setting)
                    Button(tr("Import a .zip pack")) { pickFiles([.zip], take) }.buttonStyle(.setting)
                }
                .fixedSize()
            }
            SettingLine(id: "awards.help", title: tr("How to make an award pack"), desc: tr("An award pack is a single JSON file plus the images it points to. Host both anywhere public (your own server, a GitHub repo, etc.) and share the JSON URL. Harbor only stores the URLs you install, never the images.")) {
                Button(tr("Show instructions")) { model.center.ask { AwardPackHelp(close: $0) } }.buttonStyle(.setting)
            }
            ForEach(icons.packs.packs) { p in
                SettingLine(id: "awards.pack.\(p.name)", title: p.name, desc: [p.author, "\(p.icons.count) \(tr("icons"))"].compactMap { $0 }.joined(separator: " · ")) {
                    SettingIcon(symbol: "trash", label: tr("Remove"), danger: true) { icons.remove(p.name) }
                }
            }
        }
    }

    private func install() {
        let from = link.trimmingCharacters(in: .whitespaces)
        guard !busy, !from.isEmpty else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await icons.install(from: from); link = "" } catch { model.center.say(tr("Install failed"), bad: true) }
        }
    }

    private func take(_ files: [URL]) {
        guard !files.isEmpty else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let r = try await icons.install(files: files)
                model.center.say("\(tr("Imported")) \(r.matched)" + (r.skipped > 0 ? " · \(tr("skipped")) \(r.skipped)" : ""))
            } catch { model.center.say(tr("Import failed"), bad: true) }
        }
    }
}

private struct AwardPackHelp: View {
    let close: () -> Void
    private static let sample = """
    {
      "name": "My Award Pack",
      "author": "you",
      "version": "1.0",
      "icons": {
        "oscar": "https://your-host.com/oscar.png",
        "emmy": "https://your-host.com/emmy.png",
        "best_romance": "https://your-host.com/romance.png"
      }
    }
    """

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DialogText(title: tr("How to make an award pack"))
            Text(Self.sample).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Theme.elevated, in: .rect(cornerRadius: 10))
            words(tr("Each key above is an award ID. Any key you omit falls back to the default trophy (or a lower-priority pack). The full list of IDs is every award shown in the grid above."))
            Text(tr("Or just zip up images")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            words(tr("Name each image file after its award ID and put them in a .zip, then use \"Import a .zip pack\" above. No JSON, no hosting needed. Harbor matches each file to its award, stores it locally, resizes it, and skips anything it doesn't recognize."))
            HStack { Spacer(); Button(tr("common.close"), action: close).buttonStyle(.setting).keyboardShortcut(.defaultAction) }
        }
        .frame(width: 460)
    }

    private func words(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
}

private struct EachAwardPart: View {
    let icons: AwardIcons
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(tr("Upload an image per award, or name your zip files after the ID shown under each one (tap to copy). Natural names work too, so best_soundtrack, movie_of_the_year, etc. still match."))
                .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            ForEach(AwardIconPacks.groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr(g.title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 10)], spacing: 10) { ForEach(g.items, id: \.key) { award($0.key, $0.label) } }
                }
            }
        }
    }

    private func award(_ key: String, _ label: String) -> some View {
        HStack(spacing: 12) {
            AwardIcon(type: key, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(label)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Button(copied == key ? tr("copied!") : "\(key).png") { copy(key) }.buttonStyle(.plain).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.inkMuted).lineLimit(1).help(tr("Copy filename"))
            }
            Spacer(minLength: 0)
            if icons.packs.custom[key] != nil { SettingIcon(symbol: "arrow.counterclockwise", label: tr("Reset")) { icons.clear(key) } }
            SettingIcon(symbol: "square.and.arrow.up", label: tr("Upload")) { pickFiles([.png, .jpeg, .webP, .svg]) { if let f = $0.first { icons.set(key, file: f) } } }
        }
        .padding(10).background(Theme.elevated, in: .rect(cornerRadius: 10))
    }

    private func copy(_ key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(key).png", forType: .string)
        withAnimation(Motion.quick) { copied = key }
        Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation(Motion.quick) { if copied == key { copied = nil } } }
    }
}
