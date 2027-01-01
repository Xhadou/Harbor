import HarborKit
import SwiftUI

/// Everyone on this Loaf.
struct ProfilesPage: View {
    @Environment(AppModel.self) private var app
    @State private var adds = false

    var body: some View {
        let _ = app.center.pinsChanged
        List {
            Section {
                ForEach(app.profiles, id: \.syncId) { p in
                    if app.isMain || p.syncId == app.active?.syncId { NavigationLink(value: Stop.profile(p.syncId)) { who(p) } } else { who(p) }
                }
            } footer: { if !app.isMain { Foot(tr("Only the primary profile can edit other profiles.")) } }
            if app.allows(.addProfiles) {
                Section { Button { adds = true } label: { Label { Text(tr("Add profile")) } icon: { NavigationMark("addProfile", size: 21, fallback: "plus") }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) } }
            }
            if app.allows(.permissions), app.profiles.count > 1 {
                Section {
                    grant("canAddProfiles", tr("Allow adding new profiles"))
                    grant("canViewHarborAccount", tr("Allow managing Loaf account"))
                    grant("canViewProviderAccount", tr("Allow managing Stremio account"))
                } header: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Privileges for secondary profiles"))
                        Text(tr("By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below.")).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                    .padding(.bottom, 4)
                }
            }
        }
        .settingsList().navigationTitle(tr("Profiles"))
        .sheet(isPresented: $adds) { NewProfileSheet { _ in }.environment(app) }
    }

    private func who(_ p: Profile) -> some View {
        let about = [p.isPrimary ? tr("profile.primary") : nil, p.kid ? tr("Kids profile") : nil, p.syncId == app.active?.syncId ? tr("Active") : nil].compactMap { $0 }
        return HStack(spacing: 14) {
            Face(profile: p, size: 44)
            Line(p.name, about.joined(separator: " · "))
            if app.hasAnyPin(p) { NavigationMark(symbol: "lock.fill", size: 15).font(.footnote).foregroundStyle(Theme.inkMuted).accessibilityLabel(tr("PIN")) }
        }
        .padding(.vertical, 2)
    }

    private func grant(_ field: String, _ label: String) -> some View {
        Toggle(label, isOn: Binding { app.center.privileges[field] } set: { on in
            let app = app
            app.center.privileges = app.center.privileges.with(field, on)
            Task { if !(await app.edits.setPrivilege(field, on, active: app.active, profiles: app.profiles)) { app.center.say(tr("Couldn't save the change. Try again."), bad: true) } }
        })
    }
}

/// One profile: its own things for whoever is in it, and what only the primary decides about the others.
struct ProfilePage: View {
    let id: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var ask: Ask?
    @State private var pin: PinAsk?
    @State private var door = FaceDoor.shared

    var body: some View {
        let _ = app.center.pinsChanged
        ZStack {
            // Gone at once when it is deleted, before the page itself is.
            if let p = app.profiles.first(where: { $0.syncId == id }) {
                List {
                    look(p)
                    if app.isMain, !p.isPrimary { kid(p); login(p) }
                    security(p)
                    if !p.kid { locks(p) }
                    if app.isMain { ending(p) }
                }
                .settingsList().navigationTitle(p.name).animation(Motion.quick, value: p.kid).animation(Motion.quick, value: Face.showsColour(p)).animation(Motion.quick, value: app.hasAnyPin(p))
                .sheet(item: $pin) { a in PinSheet(ask: a, profile: p).environment(app) }
            }
        }
        .asks(for: $ask)
    }

    // MARK: Its look

    private func look(_ p: Profile) -> some View {
        Group {
            Section {
                NavigationLink(value: Stop.picture(id)) { HStack(spacing: 14) { Face(profile: p, size: 64); Line(tr("Avatar")) }.padding(.vertical, 4) }
                Button {
                    let app = app, id = id
                    ask = Ask(title: tr("Display name"), hint: tr("Display name"), start: p.name) { typed in
                        await app.edit { renameProfile($0, syncId: id, name: typed, now: $1) } ? nil : tr("Couldn't save the change. Try again.")
                    }
                } label: { Standing(tr("Display name"), p.name) }
                if Face.showsColour(p) { ColourRow(picked: p.color) { colour($0, p) }.padding(.vertical, 4) }
                if p.syncId == app.active?.syncId {
                    ForEach(Tracker.pictured.filter { app.connected($0) && !app.flag($0.wears) }, id: \.self) { t in WorkRow(title: t.useAvatar) { await app.wear(t, true, p) } }
                }
            }
            if !p.isPrimary {
                Section {
                    Picker(tr("Settings for this profile"), selection: Binding { p.settingsLinked } set: { on in if on != p.settingsLinked { Task { await app.linkSettings(id, on) } } }) {
                        Text(tr("Shared")).tag(true)
                        Text(tr("Independent")).tag(false)
                    }
                    .beside(tr("Settings for this profile"))
                } footer: { Foot(p.settingsLinked ? tr("One set of preferences everyone on this Loaf uses.") : tr("This profile keeps its own preferences, separate from everyone else.")) }
            }
        }
    }

    private func colour(_ hex: String, _ p: Profile) {
        guard hex != p.color else { return }
        let app = app, id = id, picture = p.avatar
        Task {
            await app.edit { doc, now in
                let next = setProfileColour(doc, syncId: id, colour: hex, now: now)
                // The colour alone changes here; the picture stays beside it.
                return next.flatMap { d in picture.map { keepPicture(d, syncId: id, picture: $0) } ?? d }
            }
        }
    }

    // MARK: What the primary decides

    private func kid(_ p: Profile) -> some View {
        Section {
            Toggle(tr("Kids profile"), isOn: Binding { p.kid } set: { on in Task { await app.edit { [id] in setKid($0, syncId: id, on: on, now: $1) } } })
            if p.kid {
                KidRows(age: p.age ?? kidAge, minutes: p.curfewMinutes, setAge: { age in Task { await app.edit { [id] in setKidAge($0, syncId: id, age: age, now: $1) } } },
                        setMinutes: { m in Task { await app.edit { [id] in setDailyLimit($0, syncId: id, minutes: m, now: $1) } } })
            }
        } footer: { Foot(tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit.")) }
    }

    @ViewBuilder private func login(_ p: Profile) -> some View {
        if let main = app.primary {
            Section {
                Picker(tr("Addons"), selection: Binding { p.shareWith != nil } set: { app.share(p, with: $0 ? main : nil) }) {
                    Text(tr("Share with {name}", ["name": main.name])).tag(true)
                    Text(tr("Use its own addons")).tag(false)
                }
                if !p.kid, p.shareWith == nil { NavigationLink(value: Stop.bring(id)) { Text(tr("Import data from {name}", ["name": main.name])) } }
            } footer: { Foot(p.shareWith == nil ? tr("This profile's addons are set up by themselves.") : tr("The same addons as the primary profile, and its Stremio account if it has one.")) }
        }
    }

    // MARK: PIN

    private func security(_ p: Profile) -> some View {
        let has = app.hasAnyPin(p), kid = p.kid
        return Section {
            Button { pin = PinAsk(what: .set) } label: { Line(has ? tr("Change PIN") : tr("Set PIN")) }
            if has {
                if kid { Toggle(tr("Also ask before opening"), isOn: Binding { app.hasPin(p) } set: { on in Task { await app.setPinOpens(p, on) } }) }
                if !kid, let face = FaceDoor.kind {
                    Toggle(tr("Use {face}", ["face": face.name]), isOn: Binding { door.isOn(app, p) } set: { on in if on { pin = PinAsk(what: .face) } else { door.forbid(p) } })
                }
                Button { pin = PinAsk(what: .remove) } label: { Line(tr("Remove profile PIN"), danger: true) }
            }
        } header: { Text(kid ? tr("Parent PIN") : tr("Profile PIN")) } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Foot(kid ? tr("Asked for to leave this profile, to allow more watch time and to delete it.") : has ? tr("4-digit PIN is set.") : tr("Pick a 4-digit PIN to lock this profile."))
                if has, let face = FaceDoor.kind, door.isOn(app, p) { Foot(face.name + ": " + tr("Everyone whose face or finger opens this device could open the profile too.")) }
            }
        }
    }

    /// The places a phone has.
    private static let places = lockableTabs.filter { ["discover", "movies", "shows", "anime", "calendar", "library"].contains($0.key) }

    private func locks(_ p: Profile) -> some View {
        Section {
            ForEach(Self.places, id: \.key) { t in
                Toggle(tr(t.name), isOn: Binding { p.lockedTabs.contains(t.key) } set: { on in
                    let tabs = on ? p.lockedTabs.union([t.key]) : p.lockedTabs.subtracting([t.key])
                    Task { await app.edit { [id] in setLockedTabs($0, syncId: id, tabs: tabs, now: $1) } }
                })
            }
        } header: { Text(tr("Locked tabs")) } footer: { Foot(app.hasAnyPin(p) ? tr("Typing the PIN for Settings opens them until the profile is switched.") : tr("Locks only activate once a PIN is set.")) }
    }

    // MARK: Ending

    @ViewBuilder private func ending(_ p: Profile) -> some View {
        if p.isPrimary {
            Section {
                if app.profiles.contains(where: { !$0.kid && !$0.isPrimary }) { NavigationLink(value: Stop.heir) { Text(tr("Transfer to another profile")) } } else { Text(tr("This is the primary profile")).foregroundStyle(Theme.inkMuted) }
            } header: { Text(tr("profile.primary")) } footer: { Foot(tr("It manages profiles and can't be deleted. Hand primary to another profile to delete this one.")) }
        } else if id != app.active?.syncId {
            if !p.kid {
                Section { Button { app.crown(p) } label: { Line(tr("Make this the primary profile")) } } footer: { Foot(tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one.")) }
            }
            Section { Button { if app.hasAnyPin(p) { pin = PinAsk(what: .delete) } else { app.askToDelete(p, then: { dismiss() }) } } label: { Line(tr("Delete profile"), danger: true) } }
        }
    }
}

extension AppModel {
    func askToDelete(_ p: Profile, then done: @escaping () -> Void) {
        center.confirm(tr("Delete this profile?"), p.name, tr("Delete")) { [self] in if await removeProfile(p) { done() } }
    }

    /// The page is the new primary's to use from then on.
    func crown(_ p: Profile) {
        center.confirm(tr("Make this the primary profile"), tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one."), tr("Set as primary"), danger: false) { [self] in
            if await makePrimary(p) { SettingsWay.shared.path = [] }
        }
    }

    /// Whose addons a profile uses, and its Stremio library where it has one. Nothing is lost by it, so only the way into sharing is asked about.
    func share(_ p: Profile, with main: Profile?) {
        guard (main != nil) != (p.shareWith != nil) else { return }
        guard let main else { return _ = Task { await shareStremio(p, with: nil) } }
        center.confirm(tr("Share with {name}", ["name": main.name]),
                       tr("Switch to sharing? This profile will use {name}'s library, watchlist and addons. Its own data is kept but hidden until you switch back.", ["name": main.name]),
                       tr("common.confirm"), danger: false) { [self] in await shareStremio(p, with: main) }
    }
}

// MARK: The PIN's sheet

struct PinAsk: Identifiable {
    enum What { case set, remove, delete, face }
    let id = UUID()
    let what: What
}

/// The one PIN pad for what is done with a PIN: another one, none, a face for it, or the profile's end.
private struct PinSheet: View {
    let ask: PinAsk
    let profile: Profile
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var proved = false

    var body: some View {
        let p = profile, name = p.name
        ZStack {
            switch ask.what {
            case .set:
                if app.hasAnyPin(p), !proved {
                    PinPad(profile: p, title: tr("Enter current PIN"), text: tr("Confirm your current PIN, then pick a new one."), cancel: { dismiss() }) { _ in withAnimation(Motion.quick) { proved = true } }.transition(.opacity)
                } else {
                    NewPin(title: p.kid ? tr("Set a parent PIN") : tr("Set a PIN"), text: p.kid ? tr("Pick a 4-digit PIN only you know.") : tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."), cancel: { dismiss() }) { typed in
                        let app = app
                        Task { await app.setPin(p, typed) }
                        dismiss()
                    }
                    .transition(.opacity)
                }
            case .remove:
                PinPad(profile: p, title: tr("Remove profile PIN"), text: tr("Confirm your current PIN to remove protection."), cancel: { dismiss() }) { _ in
                    let app = app
                    Task { if app.hasAnyPin(p) { await app.clearPin(p) } }
                    dismiss()
                }
            case .delete:
                PinPad(profile: p, title: tr("Enter PIN to delete"), text: name, cancel: { dismiss() }) { _ in
                    let app = app
                    dismiss()
                    Task { try? await Task.sleep(for: .milliseconds(450)); app.askToDelete(p) { SettingsWay.shared.path = [.page("profiles")] } }
                }
            case .face:
                PinPad(profile: p, title: tr("Enter {name}'s PIN", ["name": name]), text: tr("Everyone whose face or finger opens this device could open the profile too."), cancel: { dismiss() }) { typed in
                    if typed { FaceDoor.shared.allow(app, p, typed: FaceDoor.shared.stamp(app, p)) }
                    dismiss()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

// MARK: Bringing over, handing over

/// What the primary has, brought into a profile that stands on its own.
struct BringPage: View {
    let from: Profile
    let to: Profile
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var bring = ProfileBring()
    @State private var source: ProfileSource?

    var body: some View {
        List {
            Section { BringRows(bring: $bring, source: source) } footer: { Foot(tr("Copied once. Afterwards this profile keeps its own copy.")) }
            Section {
                WorkRow(title: tr("Import")) {
                    if await app.bring(bring, from: from, to: to) { app.center.say(tr("Imported")); dismiss() } else { app.center.say(tr("Couldn't save the change. Try again."), bad: true) }
                }
                .disabled(bring.parts.isEmpty || source == nil)
            }
        }
        .settingsList().navigationTitle(tr("Import data from {name}", ["name": from.name]))
        .task { source = await app.source(of: from) }
    }
}

/// Who is to be the primary instead.
struct HeirPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        List {
            Section {
                ForEach(app.profiles.filter { !$0.kid && !$0.isPrimary }, id: \.syncId) { p in
                    Button { app.crown(p) } label: { HStack(spacing: 14) { Face(profile: p, size: 44); Line(p.name) } }
                }
            } footer: { Foot(tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one.")) }
        }
        .settingsList().navigationTitle(tr("Transfer to another profile"))
    }
}
