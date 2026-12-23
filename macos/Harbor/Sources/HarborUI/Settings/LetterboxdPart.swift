import AppKit
import HarborKit
import SwiftUI

/// Settings › Trackers › Letterboxd: a public name or a sign-in, and which of its lists show (letterboxd-panel.tsx).
struct LetterboxdPart: View {
    let model: AppModel
    @State private var name = ""
    @State private var busy = false
    /// What the last check said, and whether it went well.
    @State private var said: (text: String, good: Bool)?
    @FocusState private var naming: Bool
    @Environment(\.settingsLeaveField) private var leave

    private var desk: SiteDesk { model.extras.sites }

    var body: some View {
        let c = desk.choice
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: "Letterboxd", subtitle: tr("Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge."))
                SettingLines {
                    switchLine("letterboxd.on", tr("Enable Letterboxd integration"), tr("Turning this on adds your Letterboxd catalogs to the home page and a Letterboxd panel to every film page."), c.enabled) { $0.enabled = $1 }
                }
            }
            if c.enabled {
                Group {
                    connection(c)
                    catalogues(c)
                    lists(c)
                    screen(c)
                    if !c.hidden.isEmpty { hidden(c) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: c)
        .task(id: model.active?.syncId) { name = desk.choice.username; await model.readConnections() }
    }

    private func switchLine(_ id: String, _ title: String, _ desc: String?, _ on: Bool, locked: Bool = false, _ set: @escaping (inout LetterboxdChoice, Bool) -> Void) -> some View {
        let put: (Bool) -> Void = { v in if !locked { desk.change { set(&$0, v) } } }
        return SettingLine(id: id, title: title, desc: locked ? tr("Sign in with Full mode to use this catalog.") : desc, press: { put(!on) }, step: { put($0 > 0) }) {
            WhiteSwitch(on: on && !locked) { put(!on) }.disabled(locked)
        }
        .opacity(locked ? 0.45 : 1)
    }

    // MARK: Connection

    private func connection(_ c: LetterboxdChoice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: tr("Connection"))
            SettingLines {
                SettingLine(id: "letterboxd.mode", title: tr("Mode"), desc: Self.about(full: c.full), step: { mode($0 > 0) }) {
                    Segments(options: [(false, tr("Public")), (true, tr("Full"))], picked: c.full, pick: mode)
                }
                if c.full { account } else { publicName }
                SettingLine(id: "letterboxd.about", title: tr("About Stremboxd"), desc: tr("Opens stremboxd.com, the community bridge that reads Letterboxd on Harbor's behalf."), press: about) {
                    SettingIcon(symbol: "arrow.up.forward", label: tr("About Stremboxd"), action: about)
                }
            }
            .animation(Motion.quick, value: desk.letterboxdState)
        }
    }

    private static func about(full: Bool) -> String {
        full ? tr("Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.")
            : tr("Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed.")
    }

    @ViewBuilder private var account: some View {
        let state = desk.letterboxdState
        if !model.isMain, let other = model.primary {
            SettingLine(id: "letterboxd.whose", title: tr("Letterboxd account"), step: { use($0 > 0) }) {
                Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use)
            }
        }
        if state.connected {
            let works = tr("Full mode is active, so diary, friends activity and your ratings all work.")
            SettingLine(id: "letterboxd.signin", title: tr("Signed in"), desc: state.name.map { $0 + " · " + works } ?? works, press: state.own ? { leaveAccount() } : nil) {
                if state.own { Button(tr("Disconnect"), action: leaveAccount).buttonStyle(.setting) }
            }
        } else {
            SettingLine(id: "letterboxd.signin", title: tr("Connect"), desc: state.own ? tr("Signs in to Letterboxd and unlocks your diary, friends activity and ratings.") : tr("Not connected"), press: state.own ? { signIn() } : nil) {
                if state.own { Button(tr("Connect"), action: signIn).buttonStyle(.setting) }
            }
        }
    }

    private var publicName: some View {
        SettingLine(id: "letterboxd.name", title: tr("Letterboxd username"), desc: said?.text ?? tr("The handle in your profile address, letterboxd.com/your-name."), danger: said?.good == false, press: { naming = true }) {
            HStack(spacing: 8) {
                SettingField(placeholder: "your-name", text: $name, width: 200, focus: $naming, submit: check)
                Button(busy ? tr("Verifying...") : tr("Connect"), action: check).buttonStyle(.setting).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func about() { NSWorkspace.shared.open(URL(string: "https://stremboxd.com/configure")!) }
    private func mode(_ full: Bool) { if full != desk.choice.full { said = nil; desk.change { $0.full = full } } }

    private func use(_ own: Bool) {
        let model = model
        Task { await model.useOwn(Letterboxd.key, own) }
    }

    private func check() {
        let typed = name.trimmingCharacters(in: .whitespaces)
        guard !busy, !typed.isEmpty else { return }
        naming = false
        leave()
        busy = true
        Task {
            var c = desk.choice
            c.username = typed
            do {
                let n = try await desk.letterboxd.check(c)
                desk.change { $0.username = typed }
                withAnimation(Motion.quick) { said = (tr("Connected. {n} catalogs are available.", ["n": n]), true) }
            } catch { withAnimation(Motion.quick) { said = (tr((error as? LetterboxdFailure)?.words ?? "Something went wrong. Try again."), false) } }
            busy = false
        }
    }

    private func signIn() {
        let model = model
        model.center.ask { close in LetterboxdDialog(model: model, close: close) }
    }

    private func leaveAccount() {
        let model = model
        model.center.confirm(tr("Disconnect"), tr("Disconnect Letterboxd? Your diary, friends and ratings will stop showing until you reconnect."), tr("Disconnect")) {
            guard let p = model.active else { return }
            await model.extras.sites.letterboxd.disconnect(p.syncId)
            await model.readConnections()
            model.browseAgain()
        }
    }

    // MARK: What shows

    private func catalogues(_ c: LetterboxdChoice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: tr("Catalogs to show"))
            SettingLines {
                ForEach(LetterboxdChoice.catalogues, id: \.id) { k in
                    switchLine(k.id, tr(k.label), tr(k.about), c.picked.contains(k.id), locked: k.signedIn && !(c.full && desk.letterboxdState.connected)) { c, on in
                        c.picked = c.picked.filter { $0 != k.id } + (on ? [k.id] : [])
                    }
                }
            }
        }
    }

    private func lists(_ c: LetterboxdChoice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: tr("Custom lists"))
            SettingLines {
                SettingLine(id: "letterboxd.add", title: tr("Add a list"), desc: tr("Paste the address of any public Letterboxd list to add it as its own row."), press: add) { Button(tr("Add"), action: add).buttonStyle(.setting) }
                ForEach(c.lists) { l in
                    SettingLine(id: l.catalogue, title: l.name, desc: Self.about(l)) {
                        SettingIcon(symbol: "trash", label: tr("Remove"), danger: true) { desk.change { $0.remove(l) } }
                    }
                }
            }
        }
    }

    static func about(_ l: LetterboxdChoice.List) -> String {
        switch (l.owner, l.films) {
        case let (o?, n?): tr("A list by {owner}, {n} films.", ["owner": o, "n": n])
        case let (o?, nil): tr("A list by {owner}.", ["owner": o])
        case let (nil, n?): tr("{n} films.", ["n": n])
        default: tr("A Letterboxd list you added by address.")
        }
    }

    private func add() {
        let desk = desk
        model.center.ask { close in
            CodeDialog(title: tr("Add a list"), text: tr("Paste the address of any public Letterboxd list to add it as its own row."), placeholder: tr("letterboxd.com/username/list/slug"), secure: false, action: tr("Add"), go: { typed in
                guard let l = await desk.letterboxd.list(at: typed) else { return tr("Could not resolve that Letterboxd list URL.") }
                desk.change { $0.add(l) }
                return nil
            }, close: close)
        }
    }

    private func screen(_ c: LetterboxdChoice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(group: tr("On screen"))
            SettingLines {
                switchLine("letterboxd.ratings", tr("Show my rating on movie posters"), tr("Puts the score you gave a film in the corner of its poster, wherever Letterboxd has one for you."), c.ratingsOnPosters) { $0.ratingsOnPosters = $1 }
                CatalogRow(model: model, row: SettingsRow(id: "blurComments", label: trKey("Blur comments and reviews by default"),
                                                          desc: trKey("Comments and reviews on detail pages stay blurred until you reveal them, even when they are not tagged as spoilers. This one switch covers Trakt and Letterboxd.")))
            }
        }
    }

    private func hidden(_ c: LetterboxdChoice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(subtitle: tr("These rows are switched on but hidden from your home page. Choose Show to bring one back."), group: tr("Hidden catalogs"))
            SettingLines {
                ForEach(c.hidden, id: \.self) { id in
                    let name = LetterboxdChoice.catalogues.first { $0.id == id }.map { tr($0.label) } ?? c.lists.first { $0.catalogue == id }?.name ?? id
                    SettingLine(id: "hidden." + id, title: name, press: { show(id) }) { Button(tr("Show")) { show(id) }.buttonStyle(.setting) }
                }
            }
        }
    }

    private func show(_ id: String) { desk.change { $0.hidden.removeAll { $0 == id } } }
}

/// The name and password, and the second step where Letterboxd asks for one.
private struct LetterboxdDialog: View {
    let model: AppModel
    let close: () -> Void
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @State private var asksCode = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Step?
    enum Step { case name, password, code }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Connect {service}", ["service": "Letterboxd"]), text: tr("Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it."))
            field(tr("Letterboxd username"), "your-name", $name, .name) { focus = .password }
            field(tr("Letterboxd password"), tr("Your Letterboxd password"), $password, .password, secure: true, send)
            if asksCode {
                VStack(alignment: .leading, spacing: 7) {
                    field(tr("Two-factor authentication code"), "123456", $code, .code, send)
                    Text(tr("Letterboxd asked for a second step. Enter the six digit code, then connect again.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity)
            }
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : asksCode ? tr("Verify & connect") : tr("Connect"), action: send).buttonStyle(.settingMain).disabled(busy || name.isEmpty || password.isEmpty)
            }
        }
        .frame(width: 420)
        .animation(Motion.quick, value: error)
        .animation(Motion.quick, value: asksCode)
        .task { name = model.extras.sites.choice.username; focus = .name; try? await Task.sleep(for: .milliseconds(120)); focus = name.isEmpty ? .name : .password }
    }

    private func field(_ label: String, _ hint: String, _ text: Binding<String>, _ step: Step, secure: Bool = false, _ submit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
            Group { if secure { SecureField(hint, text: text) } else { TextField(hint, text: text) } }
                .textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(.system(size: 14)).focused($focus, equals: step).onSubmit(submit).accessibilityLabel(label)
                .padding(.horizontal, 12).frame(width: 420, height: 34)
                .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.5))
        }
    }

    private func send() {
        guard !busy, !name.isEmpty, !password.isEmpty, let p = model.active else { return }
        busy = true
        error = nil
        Task {
            let desk = model.extras.sites
            switch await desk.letterboxd.signIn(p.syncId, username: name, password: password, code: asksCode ? code : nil, desk.choice) {
            case .done(let known):
                desk.change { $0.enabled = true; $0.full = true; $0.username = known }
                await model.readConnections()
                close()
            case .needsCode: asksCode = true; focus = .code
            case .failed(let why): error = tr(why)
            }
            busy = false
        }
    }
}
