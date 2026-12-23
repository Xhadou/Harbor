import HarborKit
import SwiftUI

// Settings › Account: the profile that is on, everyone on this Harbor, and one profile's page.

/// The active profile's own card.
struct YouPart: View {
    let model: AppModel

    var body: some View {
        if let p = model.active { ProfileFields(model: model, profile: p) }
    }
}

struct ProfilesPart: View {
    let model: AppModel

    var body: some View {
        let _ = model.center.pinsChanged
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingLines {
                    ForEach(model.profiles, id: \.syncId) { p in
                        let mine = p.syncId == model.active?.syncId, may = model.isMain || mine
                        let edit: (() -> Void)? = may ? { model.center.push(.profile(p.syncId)) } : nil
                        SettingLine(id: "profile.\(p.syncId)", title: p.name, desc: about(p), press: edit) {
                            Avatar(profile: p, size: 38)
                        } control: {
                            HStack(spacing: 12) {
                                if p.isPrimary { Tag(text: tr("Primary")) }
                                if model.hasAnyPin(p) {
                                    Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(Theme.inkMuted).accessibilityLabel(tr("PIN"))
                                }
                                if may { Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle) }
                            }
                        }
                    }
                    if model.allows(.addProfiles) {
                        SettingLine(id: "profile.add", title: tr("Add profile"), press: add) {
                            Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                                .frame(width: 38, height: 38).background(Theme.elevated, in: .circle)
                        } control: { EmptyView() }
                    }
                }
                if !model.isMain {
                    Text(tr("Only the primary profile can edit other profiles.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
                }
            }
            if model.allows(.permissions), model.profiles.count > 1 { privileges }
        }
    }

    private func about(_ p: Profile) -> String? {
        var parts: [String] = []
        if p.kid { parts.append(tr("Kids profile")) }
        if !p.isPrimary { parts.append(p.settingsLinked ? tr("Shared") : tr("Independent")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func add() {
        let model = model
        model.center.ask { close in
            NameDialog(title: tr("Add profile"), placeholder: tr("Display name"), action: tr("Create profile"), go: { name in
                if let id = await model.addProfile(name) { model.center.push(.profile(id)) }
            }, close: close)
        }
    }

    private static let grants: [(field: String, label: String, desc: String)] = [
        ("canAddProfiles", trKey("Allow adding new profiles"), trKey("Displays the '+ Add profile' button in Settings and 'Who's watching' for secondary profiles.")),
        ("canManageStartup", trKey("Allow configuring the profile prompt"), trKey("Allows secondary profiles to change when Harbor asks who is watching and whether the profile sound plays.")),
        ("canViewHarborAccount", trKey("Allow managing Harbor account"),
         trKey("Allows secondary profiles to access the Harbor account tab to view sync status and manage cloud credentials.")),
        ("canViewProviderAccount", trKey("Allow managing Stremio & Nuvio account"),
         trKey("Allows secondary profiles to access the Stremio or Nuvio account tab to view credentials, profile mapping, install links, and synced addons.")),
        ("canSignOutRoot", trKey("Allow signing out of Stremio & Nuvio from menu"),
         trKey("Allows secondary profiles to disconnect or log out of the root Stremio or Nuvio account from the top-right profile dropdown.")),
    ]

    private var privileges: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tr("Privileges for secondary profiles"), subtitle: tr(
                "By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below."))
            SettingLines {
                ForEach(Self.grants, id: \.field) { g in
                    let on = model.center.privileges[g.field]
                    SettingLine(id: "privilege.\(g.field)", title: tr(g.label), desc: tr(g.desc), press: { set(g.field, !on) }, step: { set(g.field, $0 > 0) }) {
                        WhiteSwitch(on: on) { set(g.field, !on) }
                    }
                }
            }
        }
    }

    private func set(_ field: String, _ on: Bool) {
        guard model.center.privileges[field] != on else { return }
        model.center.privileges = model.center.privileges.with(field, on)
        Task {
            if !(await model.edits.setPrivilege(field, on, active: model.active, profiles: model.profiles)) {
                model.center.say(tr("Couldn't save the change. Try again."), bad: true)
            }
        }
    }
}

/// A quiet word beside a name.
struct Tag: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Theme.raised, in: .capsule)
            .fixedSize()
    }
}

/// One profile's page, opened from the list.
struct ProfileEditorPart: View {
    let model: AppModel
    let id: String

    var body: some View {
        if let p = model.profiles.first(where: { $0.syncId == id }) {
            ProfileFields(model: model, profile: p, whole: true)
        }
    }
}

/// What can be changed about a profile. `whole`: with what only the household's primary decides.
struct ProfileFields: View {
    let model: AppModel
    let profile: Profile
    var whole = false
    @State private var limitOpener = MenuOpener()

    private var id: String { profile.syncId }

    var body: some View {
        let _ = model.center.pinsChanged
        VStack(alignment: .leading, spacing: 34) {
            SettingLines {
                SettingLine(id: "avatar", title: tr("Avatar"), press: pickPicture) {
                    Avatar(profile: profile, size: 64)
                } control: {
                    Button(tr("Choose an avatar"), action: pickPicture).buttonStyle(.setting)
                }
                let identity = model.extras.identity, words = profile.isPrimary ? identity.words : nil
                SettingLine(id: "name", title: tr("Display name"), desc: [profile.name, words].compactMap { $0 }.joined(separator: "\n"), press: rename) {
                    HStack(spacing: 10) {
                        if profile.isPrimary, identity.phase == .failed { Button(tr("Try again")) { identity.retry() }.buttonStyle(.setting) }
                        Button(tr("Rename"), action: rename).buttonStyle(.setting)
                    }
                }
                SettingLine(id: "colour", title: tr("Your color"),
                            desc: tr("Colors your name, your cursor in Watch Together, and the ring around your avatar."), step: stepColour) {
                    ColourDots(picked: profile.color, pick: setColour)
                }
                if !profile.isPrimary {
                    SettingLine(id: "scope", title: tr("Settings for this profile"),
                                desc: profile.settingsLinked ? tr("One set of preferences everyone on this Harbor uses.")
                                    : tr("This profile keeps its own preferences, separate from everyone else."), step: { link($0 < 0) }) {
                        Segments(options: [(true, tr("Shared")), (false, tr("Independent"))], picked: profile.settingsLinked, pick: link)
                    }
                }
            }
            if whole, model.isMain, !profile.isPrimary {
                SettingLines {
                    SettingLine(id: "kid", title: tr("Kids profile"),
                                desc: tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit."), press: { setKids(!profile.kid) }) {
                        WhiteSwitch(on: profile.kid) { setKids(!profile.kid) }
                    }
                    if profile.kid {
                        let age = profile.age ?? kidAge
                        SettingLine(id: "age", title: tr("Age level"), desc: tr("Sets the age level for the kids space."), step: stepAge) {
                            Segments(options: kidAges.map { ($0, "\($0)") }, picked: age, pick: setAge)
                        }
                        SettingLine(id: "limit", title: tr("Daily watch time"),
                                    desc: tr("Stops playback when the daily limit is reached. A parent PIN lets you allow more time."), step: stepLimit) {
                            MenuButton(label: limits.first { $0.minutes == profile.curfewMinutes }?.label ?? tr("No limit"), items: limits.map { l in
                                .init(title: l.label, on: l.minutes == profile.curfewMinutes) { setLimit(l.minutes) }
                            }, opener: limitOpener)
                        }
                    }
                }
                .animation(Motion.quick, value: profile.kid)
            }
            if whole, model.isMain, !profile.isPrimary, let main = model.primary {
                SettingLines {
                    SettingLine(id: "login", title: tr("Stremio account"),
                                desc: profile.shareWith == nil ? tr("Sign in from Settings on this profile. Library and addons stay separate.")
                                    : tr("Use the primary profile's Stremio library, watchlist, and addons."), step: { share($0 < 0 ? main : nil) }) {
                        Segments(options: [(true, tr("Use {name}'s", ["name": main.name])), (false, tr("Use my own"))], picked: profile.shareWith != nil) { share($0 ? main : nil) }
                    }
                }
            }
            security
            if whole { ending }
        }
    }

    // MARK: PIN and tab locks

    private var security: some View {
        let has = model.hasAnyPin(profile), kid = profile.kid, opens = model.hasPin(profile)
        return VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: kid ? tr("Parent PIN") : tr("PIN & sidebar locks"))
            SettingLines {
                SettingLine(id: "pin", title: kid ? has ? tr("4-digit PIN is set.") : tr("No PIN set.") : tr("Profile PIN"),
                            desc: kid ? tr("Asked for to leave this profile, to allow more watch time and to delete it.")
                                : has ? tr("4-digit PIN is set.") : tr("Pick a 4-digit PIN to lock this profile."), press: newPin) {
                    HStack(spacing: 10) {
                        if has { Button(tr("common.remove"), action: removePin).buttonStyle(.setting) }
                        Button(has ? tr("Change") : tr("Set PIN"), action: newPin).buttonStyle(.setting)
                    }
                }
                if kid, has {
                    SettingLine(id: "pin.opens", title: tr("Also ask before opening"),
                                desc: opens ? tr("This profile opens only with the PIN.") : tr("Anyone can open this profile without a PIN."),
                                press: { setOpens(!opens) }, step: { setOpens($0 > 0) }) {
                        WhiteSwitch(on: opens) { setOpens(!opens) }
                    }
                }
            }
            .animation(Motion.quick, value: has)
            if !profile.kid { SettingHeading(group: tr("Lock sidebar tabs")).padding(.top, 14) }
            SettingLines {
                if !profile.kid {
                    ForEach(lockableTabs, id: \.key) { tab in
                        let on = profile.lockedTabs.contains(tab.key)
                        SettingLine(id: "lock.\(tab.key)", title: tr(tab.name), press: { lock(tab.key, !on) }, step: { lock(tab.key, $0 > 0) }) {
                            WhiteSwitch(on: on) { lock(tab.key, !on) }
                        }
                    }
                }
            }
            if !profile.kid {
                let n = profile.lockedTabs.count
                Text(!has && n > 0 ? tr("Locks only activate once a PIN is set.") : n == 0 ? tr("No locks. All sidebar tabs open without a PIN.")
                    : tr("{n} tabs require this profile's PIN.", ["n": n]))
                    .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
        }
    }

    private func setOpens(_ on: Bool) {
        let model = model, p = profile
        Task { await model.setPinOpens(p, on) }
    }

    private func newPin() {
        let model = model, p = profile
        model.center.ask { close in NewPin(model: model, profile: p, close: close) }
    }

    private func removePin() {
        let model = model, p = profile
        model.center.ask { close in
            PinPad(model: model, profile: p, title: tr("Remove profile PIN"), note: tr("Confirm your current PIN to remove protection."), done: {
                close()
                Task { if model.hasAnyPin(p) { await model.clearPin(p) } }
            }, cancel: close)
        }
    }

    private func lock(_ tab: String, _ on: Bool) {
        let id = id
        var tabs = profile.lockedTabs
        if on { tabs.insert(tab) } else { tabs.remove(tab) }
        guard tabs != profile.lockedTabs else { return }
        let next = tabs
        Task { await model.edit { setLockedTabs($0, syncId: id, tabs: next, now: $1) } }
    }

    // MARK: Ending

    @ViewBuilder private var ending: some View {
        if profile.isPrimary {
            SettingLines {
                SettingLine(id: "primary", title: tr("This is the primary profile"),
                            desc: tr("It manages profiles and can't be deleted. Hand primary to another profile to delete this one.")) { EmptyView() }
            }
        } else if model.isMain, id != model.active?.syncId {
            SettingLines {
                SettingLine(id: "delete", title: tr("Delete profile"), danger: true, press: remove) {
                    Button(tr("Delete"), action: remove).buttonStyle(.settingDanger)
                }
            }
        }
    }

    private func remove() {
        let model = model, p = profile
        let ask = {
            model.center.confirm(tr("Delete this profile?"), p.name, tr("Delete")) {
                if await model.removeProfile(p) { model.center.pop() }
            }
        }
        guard model.hasAnyPin(p) else { return ask() }
        model.center.ask { close in
            PinPad(model: model, profile: p, title: tr("Enter PIN to delete"), note: p.name, done: ask, cancel: close)
        }
    }

    // MARK: Its look

    private func pickPicture() {
        let model = model, p = profile
        model.center.ask { close in
            PicturePicker(profile: p, own: { png in
                close()
                OwnPictures.shared.put(png, for: p.syncId)
                model.extras.identity.picture(png, of: p)
                if p.isPrimary { model.extras.social.pictureChanged(own: true) }
            }, pick: { picture in
                close()
                OwnPictures.shared.put(nil, for: p.syncId)
                let id = p.syncId, colour = p.color
                Task {
                    await model.edit { doc, now in
                        guard let picture else { return setProfileColour(doc, syncId: id, colour: colour, now: now) }
                        return setProfilePicture(doc, syncId: id, avatar: picture, now: now)
                    }
                    if p.isPrimary { model.extras.social.pictureChanged() }
                }
            }, close: close)
        }
    }

    private func rename() {
        let model = model, id = id, name = profile.name
        model.center.ask { close in
            NameDialog(title: tr("Display name"), placeholder: tr("Display name"), text: name, action: tr("common.save"), go: { typed in
                await model.edit { renameProfile($0, syncId: id, name: typed, now: $1) }
            }, close: close)
        }
    }

    private func setColour(_ hex: String) {
        guard hex != profile.color else { return }
        let id = id, picture = profile.avatar
        Task {
            await model.edit { doc, now in
                let next = setProfileColour(doc, syncId: id, colour: hex, now: now)
                // The colour alone changes here; the picture stays beside it.
                return next.flatMap { d in picture.map { keepPicture(d, syncId: id, picture: $0) } ?? d }
            }
        }
    }

    private func stepColour(_ by: Int) {
        guard let i = profileColours.firstIndex(where: { $0.hex.lowercased() == profile.color.lowercased() }) else { return setColour(profileColours[0].hex) }
        setColour(profileColours[min(max(i + by, 0), profileColours.count - 1)].hex)
    }

    private func link(_ on: Bool) {
        guard on != profile.settingsLinked else { return }
        let model = model, id = id
        Task { await model.linkSettings(id, on) }
    }

    private func share(_ main: Profile?) {
        guard (main != nil) != (profile.shareWith != nil) else { return }
        let model = model, p = profile
        Task { await model.shareStremio(p, with: main) }
    }

    private func setKids(_ on: Bool) {
        let id = id
        Task { await model.edit { setKid($0, syncId: id, on: on, now: $1) } }
    }

    private func setAge(_ age: Int) {
        let id = id
        Task { await model.edit { setKidAge($0, syncId: id, age: age, now: $1) } }
    }

    private static let limits: [(label: String, minutes: Int?)] = [
        (trKey("No limit"), nil), (trKey("30 min"), 30), (trKey("1 hour"), 60), (trKey("1½ hr"), 90), (trKey("2 hr"), 120), (trKey("3 hr"), 180),
    ]

    /// With the one that is set, which another device may have let be any number of minutes.
    private var limits: [(label: String, minutes: Int?)] {
        var all = Self.limits.map { (label: tr($0.label), minutes: $0.minutes) }
        if let now = profile.curfewMinutes, !all.contains(where: { $0.minutes == now }) {
            all.insert((tr("{n} min", ["n": now]), now), at: all.firstIndex { ($0.minutes ?? 0) > now } ?? all.count)
        }
        return all
    }

    private func setLimit(_ minutes: Int?) {
        guard minutes != profile.curfewMinutes else { return }
        let id = id
        Task { await model.edit { setDailyLimit($0, syncId: id, minutes: minutes, now: $1) } }
    }

    private func stepLimit(_ by: Int) {
        let all = limits, i = all.firstIndex { $0.minutes == profile.curfewMinutes } ?? 0
        if all.indices.contains(i + by) { setLimit(all[i + by].minutes) }
    }

    private func stepAge(_ by: Int) {
        guard let i = kidAges.firstIndex(of: profile.age ?? kidAge), kidAges.indices.contains(i + by) else { return }
        setAge(kidAges[i + by])
    }
}

/// The colours a profile can have, side by side; the picked one has a ring of itself around it.
private struct ColourDots: View {
    let picked: String
    let pick: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(profileColours, id: \.hex) { c in
                let on = c.hex.lowercased() == picked.lowercased()
                Button { pick(c.hex) } label: {
                    Circle().fill(Color(css: c.hex)).frame(width: 20, height: 20)
                        .scaleEffect(on ? 0.7 : 1)
                        .background(Circle().strokeBorder(Color(css: c.hex), lineWidth: 2).opacity(on ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(Motion.quick, value: picked)
    }
}

/// The bundled pictures in a grid; arrow keys move, Return picks.
private struct PicturePicker: View {
    let profile: Profile
    let own: (Data) -> Void
    let pick: (String?) -> Void
    let close: () -> Void
    @State private var at: Int?
    @State private var bad = false
    @FocusState private var focused: Bool
    private static let columns = 7

    var body: some View {
        let offered = BundledAvatars.offered(kid: profile.kid)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(tr("Pick an avatar")).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Button(tr("Upload photo"), action: upload).buttonStyle(.setting).keyboardShortcut("o")
                if profile.avatar != nil || OwnPictures.shared.image(profile.syncId) != nil { Button(tr("common.remove")) { pick(nil) }.buttonStyle(.setting) }
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
            }
            if bad { Text(tr("Could not upload image.")).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity) }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 10), count: Self.columns), spacing: 10) {
                        ForEach(Array(offered.enumerated()), id: \.offset) { i, address in
                            let lit = at == i || address == profile.avatar
                            Button { pick(address) } label: {
                                if let image = BundledAvatars.image(address) {
                                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill().frame(width: 64, height: 64).clipShape(Circle())
                                        .padding(4)
                                        .background(Circle().fill(Theme.ink.opacity(lit ? 0.22 : 0)))
                                        .scaleEffect(at == i ? 1.08 : 1)
                                }
                            }
                            .buttonStyle(.plain)
                            .onHover { if $0 { at = i } }
                            .id(i)
                        }
                    }
                    .padding(6)
                }
                .frame(width: CGFloat(Self.columns) * 82 + 12, height: min(420, CGFloat((offered.count + Self.columns - 1) / Self.columns) * 82 + 12))
                .onChange(of: at) { _, i in if let i { withAnimation(Motion.quick) { proxy.scrollTo(i) } } }
            }
        }
        .frame(width: CGFloat(Self.columns) * 82 + 12)
        .animation(Motion.quick, value: at)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .task { focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
        .onSideKeys { move($0, offered.count) }
        .onKeyPress(.upArrow) { move(-Self.columns, offered.count) }
        .onKeyPress(.downArrow) { move(Self.columns, offered.count) }
        .onKeyPress(.return) {
            if let at, offered.indices.contains(at) { pick(offered[at]) }
            return .handled
        }
    }

    private func upload() {
        pickFiles([.png, .jpeg, .webP, .gif, .heic]) { urls in
            guard let data = urls.first.flatMap({ try? Data(contentsOf: $0) }), let png = Pictures.png(data, most: 320) else { return withAnimation(Motion.quick) { bad = true } }
            own(png)
        }
    }

    private func move(_ by: Int, _ count: Int) -> KeyPress.Result {
        guard count > 0 else { return .handled }
        at = at.map { min(max($0 + by, 0), count - 1) } ?? 0
        return .handled
    }
}
