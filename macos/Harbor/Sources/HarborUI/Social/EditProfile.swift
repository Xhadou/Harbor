import HarborKit
import SwiftUI

/// What the account's page says and shows (views/profile/profile-settings.tsx). The words are kept
/// with Save; switches take effect as they are turned.
struct EditProfileScreen: View {
    let model: AppModel
    let active: Bool
    @State private var page: SocialProfile?
    @State private var failed = false
    @State private var alias = ""
    @State private var slogan = ""
    @State private var about = ""
    @State private var pronouns = ""
    @State private var location = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var nav = CardNav()
    @FocusState private var focused: Bool
    @FocusState private var field: Field?
    enum Field { case alias, slogan, pronouns, about }

    private var desk: SocialDesk { model.extras.social }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active && field == nil, focused: $focused, lines: { [] }) { sizes in
            VStack(alignment: .leading, spacing: 34) {
                PageHeading(title: tr("Edit profile"), under: true) {
                    if changed { Button(busy ? tr("Saving") : tr("Save"), systemImage: "checkmark", action: save).buttonStyle(PillButton(on: true, large: true)).disabled(busy).keyboardShortcut("s").transition(.opacity) }
                }
                if let p = page {
                    let width = min(sizes.available - Theme.pageInset, 860)
                    Group {
                        if let problem { Text(problem).font(.system(size: 13.5)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
                        general(width)
                        showcase(p)
                        privacy(p)
                    }
                    .frame(width: width, alignment: .leading)
                    .padding(.horizontal, Theme.pageInset)
                    .transition(.opacity)
                } else if failed {
                    PageNote(symbol: "wifi.exclamationmark", title: tr("Could not load this profile"), text: tr("Something went wrong reaching Harbor. Check your connection and try again."), action: (tr("Retry"), { Task { await load() } })).transition(.opacity)
                } else { ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 120).transition(.opacity) }
            }
            .animation(Motion.quick, value: changed)
            .animation(Motion.quick, value: problem)
        }
        .task { await load() }
    }

    private func load() async {
        guard let handle = desk.handle else { failed = true; return }
        do { let p = try await desk.service.profile(handle); withAnimation(Motion.quick) { page = p; failed = false }; fill(p) } catch { withAnimation(Motion.quick) { failed = true } }
    }

    private func fill(_ p: SocialProfile) {
        alias = p.alias; slogan = p.slogan ?? ""; about = p.about ?? ""; pronouns = p.pronouns ?? ""; location = p.location ?? ""
    }

    private var changed: Bool {
        guard let p = page else { return false }
        return alias != p.alias || slogan != p.slogan ?? "" || about != p.about ?? "" || pronouns != p.pronouns ?? "" || location != p.location ?? ""
    }

    // MARK: General

    private func general(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingHeading(title: tr("General"), subtitle: tr("Your name and the details shown at the top of your profile."))
            line(tr("Alias"), "\(alias.count)/32", tr("Display name"), $alias, .alias, 32)
            line(tr("Status"), tr("Shows as a bubble on your profile"), tr("Here for the late-night sci-fi"), $slogan, .slogan, 100)
            HStack(alignment: .top, spacing: 16) {
                line(tr("Pronouns"), tr("optional"), tr("they/them"), $pronouns, .pronouns, 24)
                titled(tr("Country"), nil) {
                    Menu {
                        Button(tr("Not set")) { location = "" }
                        Divider()
                        ForEach(Countries.all.map { ($0, Countries.name($0)) }.sorted { $0.1.localizedCompare($1.1) == .orderedAscending }, id: \.0) { c, n in
                            Button([Countries.flag(c), n].compactMap { $0 }.joined(separator: "  ")) { location = c }
                        }
                    } label: { MenuPill(text: location.isEmpty ? tr("Not set") : [Countries.flag(location), Countries.name(location)].compactMap { $0 }.joined(separator: "  "), on: false) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                }
            }
            titled(tr("About"), "\(about.count)/500") {
                TextEditor(text: $about).font(.system(size: 14)).foregroundStyle(Theme.ink).scrollContentBackground(.hidden).focused($field, equals: .about)
                    .padding(.horizontal, 7).padding(.vertical, 8).frame(height: 130).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                    .onChange(of: about) { _, s in if s.count > 500 { about = String(s.prefix(500)) } }
                    .onExitCommand { field = nil; focused = true }
                    .accessibilityLabel(tr("About"))
            }
        }
    }

    private func titled(_ title: String, _ hint: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink); Spacer(); if let hint { Text(hint).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle).lineLimit(1) } }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ title: String, _ hint: String, _ placeholder: String, _ text: Binding<String>, _ id: Field, _ most: Int) -> some View {
        titled(title, hint) {
            TextField(placeholder, text: text).textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(.system(size: 14)).focused($field, equals: id).accessibilityLabel(title)
                .onSubmit { if changed { save() } }
                .onExitCommand { field = nil; focused = true }
                .padding(.horizontal, 12).frame(height: 36).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                .onChange(of: text.wrappedValue) { _, s in if s.count > most { text.wrappedValue = String(s.prefix(most)) } }
                .accessibilityLabel(title)
        }
    }

    private func save() {
        guard !busy, let p = page else { return }
        let name = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { problem = tr("Add a display name first. It is the name shown on your profile."); field = .alias; return }
        var e = Social.Edit()
        if name != p.alias { e.alias(name) }
        if slogan != p.slogan ?? "" { e.slogan(slogan) }
        if about != p.about ?? "" { e.about(about) }
        if pronouns != p.pronouns ?? "" { e.pronouns(pronouns) }
        if location != p.location ?? "" { e.location(location) }
        busy = true
        problem = nil
        Task {
            do {
                if let next = try await desk.service.edit(e) { page = next; fill(next) }
                desk.edited += 1
                // The page's name is the primary profile's as well.
                if let me = model.active, me.isPrimary, me.name != name { let id = me.syncId; await model.edit { renameProfile($0, syncId: id, name: name, now: $1) } }
                model.say(tr("Saved"), "checkmark")
            } catch { problem = desk.why(error, trKey("Could not save. Try again.")) }
            busy = false
        }
    }

    // MARK: What shows

    private func showcase(_ p: SocialProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingHeading(title: tr("Showcase"), subtitle: tr("Pick what appears on your profile, and the order it shows in."))
            part(tr("Hero stats"), tr("Pick the stats that show in the row at the top of your public profile. At least one has to stay visible."))
            SettingLines {
                ForEach(ProfileStats.Stat.allCases, id: \.self) { s in
                    let on = p.stats.shows(s), last = on && p.stats.shown.count == 1
                    row("stat.\(s.rawValue)", tr(s.label), nil, on, locked: last) { v in put { $0.stats.set(s, v) } edit: { $0.stats($1.stats) } }
                }
            }
            part(tr("Profile cards"), tr("These cards run down your public profile. Set the order they appear in, and hide any you would rather keep to yourself.")).padding(.top, 8)
            SettingLines {
                let all = p.cards.all
                ForEach(Array(all.enumerated()), id: \.element) { i, c in
                    let on = p.cards.shows(c), turn = { put { $0.cards.set(c, !on) } edit: { $0.cards($1.cards) } }
                    SettingLine(id: "card.\(c.rawValue)", title: tr(c.label), press: turn) {
                        HStack(spacing: 6) {
                            SettingIcon(symbol: "chevron.up", label: tr("Move {name} up", ["name": tr(c.label)])) { put { $0.cards.move(c, by: -1) } edit: { $0.cards($1.cards) } }.disabled(i == 0)
                            SettingIcon(symbol: "chevron.down", label: tr("Move {name} down", ["name": tr(c.label)])) { put { $0.cards.move(c, by: 1) } edit: { $0.cards($1.cards) } }.disabled(i == all.count - 1)
                            WhiteSwitch(on: on, flip: turn).padding(.leading, 6)
                        }
                    }
                }
            }
        }
    }

    private func part(_ name: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { SettingHeading(group: name); SettingHeading(subtitle: text) }
    }

    private func privacy(_ p: SocialProfile) -> some View {
        let watching = model.flag("shareWatchPresence")
        return VStack(alignment: .leading, spacing: 14) {
            SettingHeading(title: tr("Privacy"), subtitle: tr("Control who can see your friends, activity, and stats."))
            SettingLines {
                row("private", tr("Private profile"), tr("Only you can see your friends and activity. Your name and picture stay visible."), p.isPrivate) { v in put { $0.isPrivate = v } edit: { $0.isPrivate($1.isPrivate) } }
                SettingLine(id: "friends", title: tr("Friends list"), desc: tr("Choose who can see the friends on your profile"), step: { by in
                    let all = SocialProfile.FriendsShown.allCases, i = (all.firstIndex(of: p.showsFriends) ?? 0) + by
                    if all.indices.contains(i) { show(all[i]) }
                }) {
                    Segments(options: [(SocialProfile.FriendsShown.everyone, tr("Everyone")), (.friends, tr("Friends")), (.onlyMe, tr("Only me"))], picked: p.showsFriends, pick: show)
                }
                row("activity", tr("Share watch activity"), tr("Let visitors see what you have been watching"), p.sharesActivity) { v in put { $0.sharesActivity = v } edit: { $0.sharesActivity($1.sharesActivity) } }
                row("watching", tr("Share live watching status"), tr("Off by default. Show what you are watching right now, or your watch party, on your profile. Applies instantly"), watching) { v in
                    model.change("shareWatchPresence", .bool(v))
                    if !v { desk.stopped() }
                }
            }
        }
    }

    private func show(_ f: SocialProfile.FriendsShown) { put { $0.showsFriends = f } edit: { $0.showsFriends($1.showsFriends) } }

    private func row(_ id: String, _ title: String, _ desc: String?, _ on: Bool, locked: Bool = false, _ set: @escaping (Bool) -> Void) -> some View {
        let turn: (Bool) -> Void = { v in if !locked, v != on { set(v) } }
        return SettingLine(id: id, title: title, desc: desc, press: { turn(!on) }, step: { turn($0 > 0) }) { WhiteSwitch(on: on) { turn(!on) }.disabled(locked) }
    }

    /// Shows a change at once and tells the service; what it doesn't take is put back.
    private func put(_ change: (inout SocialProfile) -> Void, edit: (inout Social.Edit, SocialProfile) -> Void) {
        guard var next = page else { return }
        let before = next
        change(&next)
        guard next != before else { return }
        var e = Social.Edit()
        edit(&e, next)
        withAnimation(Motion.quick) { page = next; problem = nil }
        let mine = next
        Task {
            do { try await desk.service.edit(e); desk.edited += 1 } catch {
                withAnimation(Motion.quick) {
                    if page == mine { page = before }
                    problem = desk.why(error, trKey("Could not save. Try again."))
                }
            }
        }
    }
}
