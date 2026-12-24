import HarborKit
import SwiftUI

// "New profile" (profile-picker/editor-view.tsx): one form for all of it, out of the "+" on Who's watching or
// over the app. Nothing is saved before "Create profile".

@MainActor @Observable
final class ProfileForm {
    enum Page: Hashable { case main, security, pin, tabs, parentPin(change: Bool), parentPinOff }

    var draft: ProfileDraft
    /// A picture of its own; it stays on this Mac.
    var picture: Data? { didSet { shown = picture.flatMap(NSImage.init(data:)) } }
    private(set) var shown: NSImage?
    var pin: String?
    /// A child's PIN is asked for on the way in too.
    var opens = true
    var bring = ProfileBring()
    var source: ProfileSource?
    private(set) var page = Page.main
    var busy = false
    /// The name's field has the keyboard.
    var typing = false

    init(_ model: AppModel) {
        draft = ProfileDraft(colour: freeColour(taken: model.profiles.map(\.color)))
    }

    func go(_ next: Page) {
        withAnimation(Motion.open) { page = next }
    }

    func wear(_ p: PictureRequest.Pick?) {
        withAnimation(Motion.quick) {
            switch p {
            case .bundled(let address): picture = nil; draft.avatar = address
            case .own(let data): picture = data; draft.avatar = nil
            case nil: picture = nil; draft.avatar = nil
            }
        }
    }

    var pictured: Bool { picture != nil || draft.avatar != nil }

    /// Everything but the name.
    struct Choices: Equatable { let draft: ProfileDraft; let bring: ProfileBring }
    var choices: Choices {
        var d = draft
        d.name = ""
        return Choices(draft: d, bring: bring)
    }
}

struct NewProfilePanel: View {
    let model: AppModel
    let cancel: () -> Void
    let made: (Profile, CGRect?) -> Void
    @State private var form: ProfileForm
    @State private var keys = SpotKeys()
    @State private var face = CGRect.zero
    @State private var tall: CGFloat = 0
    @FocusState private var focused: Bool

    init(model: AppModel, cancel: @escaping () -> Void, made: @escaping (Profile, CGRect?) -> Void) {
        self.model = model; self.cancel = cancel; self.made = made
        _form = State(initialValue: ProfileForm(model))
    }

    var body: some View {
        ZStack {
            switch form.page {
            case .main: main
            case .security: ProfileSecurity(form: form)
            case .tabs: ProfileTabs(form: form)
            case .pin: typing(set: tr("Set a PIN"), tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."), back: .security) { form.pin = $0; form.go(.security) }
            case .parentPin(let change):
                if change { proving(tr("Confirm your current PIN, then pick a new one.")) { form.go(.parentPin(change: false)) } } else {
                    typing(set: tr("Set a parent PIN"), tr("Pick a 4-digit PIN only you know."), back: .main) { p in
                        if form.pin == nil { form.opens = true }
                        form.pin = p
                        form.go(.main)
                    }
                }
            case .parentPinOff: proving(tr("Confirm your current PIN to remove protection.")) { form.pin = nil; form.go(.main) }
            }
        }
        .frame(maxWidth: 560)
        .background(Theme.elevated)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius).strokeBorder(PanelLook.edge, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 34, y: 22)
        .padding(20)
        .focusable(form.page == .main || form.page == .security || form.page == .tabs).focusEffectDisabled().focused($focused)
        .spotKeys(keys, start: start, typing: { form.typing }, back: back)
        .disabled(model.picturing != nil)
        .onChange(of: form.page) { keys.set(nil) }
        .task(id: Keyboard(page: form.page, free: !form.typing && model.picturing == nil && !PanelKeys.shared.taken)) {
            // Coming from a page that had them it may still say it has them.
            if !form.typing, model.picturing == nil { focused = false; await claimKeys($focused, unless: { form.typing || model.picturing != nil || PanelKeys.shared.taken }) }
        }
        .task {
            guard let main = model.primary else { return }
            let found = await model.source(of: main)
            withAnimation(Motion.quick) { form.source = found }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("profile.new"))
        .accessibilityAddTraits(.isModal)
    }

    private struct Keyboard: Equatable { let page: ProfileForm.Page; let free: Bool }

    /// Where the arrows begin on each page.
    private var start: String {
        switch form.page {
        case .security: form.pin == nil ? "pin.set" : "pin.change"
        case .tabs: "lock.\(lockableTabs[0].key)"
        default: "name"
        }
    }

    private func back() {
        switch form.page {
        case .main: cancel()
        case .pin, .tabs: form.go(.security)
        default: form.go(.main)
        }
    }

    private func create() {
        guard form.draft.ready, !form.busy else { return }
        form.busy = true
        Task {
            let p = await model.create(form.draft, picture: form.picture, pin: form.pin, opens: form.opens, bring: form.bring)
            form.busy = false
            if let p { made(p, face) }
        }
    }

    // MARK: The form

    private var main: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("profile.new")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: cancel) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 28) }
                    .buttonStyle(GateQuietStyle(corner: true)).accessibilityLabel(tr("common.close"))
            }
            .padding(.horizontal, 20).frame(height: 56)
            FormLine()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ProfileLook(model: model, form: form, face: $face, submit: create)
                        FormLine().padding(.horizontal, -20)
                        Card(on: false, id: "kid", press: turnKid) {
                            HStack(spacing: 16) {
                                CardWords(title: tr("Kids profile"), text: tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit."))
                                WhiteSwitch(on: form.draft.kid != nil, flip: turnKid)
                            }
                        }
                        if form.draft.kid != nil {
                            KidSetup(form: form).transition(.opacity.combined(with: .offset(y: 8)))
                        } else {
                            Group {
                                securityRow
                                if model.primary != nil { ShareChoice(model: model, form: form) }
                            }
                            .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                    }
                    .padding(20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                        // The panel grows with what a choice opens, not at once.
                        withAnimation(tall == 0 ? nil : Motion.open) { tall = h }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: tall == 0 ? 560 : tall)
                .onAppear { keys.moved = { id in withAnimation(Motion.quick) { proxy.scrollTo(id, anchor: .center) } } }
            }
            FormLine()
            HStack {
                Button(tr("common.cancel"), action: cancel).buttonStyle(GateQuietStyle()).spot("cancel", radius: 8, press: cancel)
                Spacer()
                Button(action: create) {
                    HStack(spacing: 7) { if form.busy { ProgressView().controlSize(.mini) }; Text(tr("Create profile")) }
                }
                .buttonStyle(PanelMainStyle()).disabled(!form.draft.ready || form.busy).spot("create", radius: 8, press: create)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .allowsHitTesting(!form.busy)
        .transition(.offset(x: -40).combined(with: .opacity))
    }

    private func turnKid() {
        withAnimation(Motion.open) {
            form.draft.kid = form.draft.kid == nil ? .init() : nil
            // The one PIN means another thing for each.
            form.pin = nil
        }
    }

    private var securityRow: some View {
        let locked = form.pin != nil, n = form.draft.lockedTabs.count
        return Card(on: false, id: "security", press: { form.go(.security) }) {
            HStack(spacing: 12) {
                CardMark(symbol: locked ? "lock.fill" : "lock.open", lit: locked)
                CardWords(title: tr("Security"), text: [locked ? tr("PIN on") : tr("PIN off"), n == 0 ? tr("no tab locks") : locked ? tr("{n} tabs locked", ["n": n])
                    : tr("Locks only activate once a PIN is set.")].joined(separator: " · "))
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
            }
        }
    }

    // MARK: PINs

    private func typing(set title: String, _ note: String, back: ProfileForm.Page, _ done: @escaping (String) -> Void) -> some View {
        DraftPin(title: title, note: note, done: done, back: { form.go(back) }).transition(.offset(x: 40).combined(with: .opacity))
    }

    private func proving(_ note: String, _ done: @escaping () -> Void) -> some View {
        PinPage(title: tr("Enter current PIN"), note: note, back: { form.go(.main) }) {
            PinEntry(check: { typed in
                guard typed == form.pin else { return .wrong }
                done()
                return .right
            })
        }
        .transition(.offset(x: 40).combined(with: .opacity))
    }
}

/// Its picture, its name and its colour.
private struct ProfileLook: View {
    let model: AppModel
    @Bindable var form: ProfileForm
    @Binding var face: CGRect
    let submit: () -> Void
    @State private var asking: Tracker?
    @State private var trouble: String?
    @FocusState private var typing: Bool
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                Button(action: upload) {
                    AvatarFace(own: form.shown, address: form.draft.avatar, colour: form.draft.colour, name: form.draft.name.trimmingCharacters(in: .whitespaces), size: 64)
                        .background { Circle().fill(Color(css: form.draft.colour)).padding(-3) }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { face = $0 }
                }
                .buttonStyle(.plain).padding(3).padding(.top, 18).accessibilityLabel(tr("Upload photo")).spot("picture", radius: 38, press: upload)
                VStack(alignment: .leading, spacing: 11) {
                    VStack(alignment: .leading, spacing: 6) {
                        GateLabel(text: tr("Display name"))
                        TextField(tr("Display name"), text: $form.draft.name).textFieldStyle(.plain).font(.system(size: 13.5, weight: .medium)).tint(Theme.ink)
                            .focused($typing).onSubmit(submit).modifier(GateWell(lit: typing))
                            .onExitCommand { typing = false }
                            .onChange(of: typing) { _, on in form.typing = on }
                            // A click elsewhere leaves the field, or Return would create it half chosen.
                            .onChange(of: form.choices) { typing = false }
                            .onChange(of: form.draft.name) { _, n in if n.count > 32 { form.draft.name = String(n.prefix(32)) } }
                            .spot("name", radius: 11) { typing = true }
                    }
                    Flow(spacing: 8) {
                        Button(tr("Upload photo"), action: upload).buttonStyle(ChipStyle()).spot("upload", radius: 10, press: upload)
                        ForEach(Tracker.pictured.filter { model.center.connections[$0]?.connected == true }, id: \.self) { t in
                            Button { wear(t) } label: {
                                HStack(spacing: 6) {
                                    if asking == t { ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 12, height: 12) } else { TrackerLogo(file: t.logo, size: 12) }
                                    Text(t.useAvatar)
                                }
                            }
                            .buttonStyle(ChipStyle()).disabled(asking != nil).spot("tracker.\(t.name)", radius: 10) { wear(t) }
                        }
                        if form.pictured {
                            Button(tr("common.remove")) { form.wear(nil) }.buttonStyle(ChipStyle(danger: true)).spot("unpicture", radius: 10) { form.wear(nil) }.transition(.opacity)
                        }
                    }
                    AvatarFan(kid: form.draft.kid != nil, open: choose, random: { form.wear(.bundled($0)) })
                    if let trouble { Text(trouble).font(.system(size: 12.5)).foregroundStyle(Color(hex: 0xFDE68A, alpha: 0.85)).transition(.opacity) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ColourPicker(picked: form.draft.colour) { form.draft.colour = $0 }
        }
        .task { if model.center.connections.isEmpty { await model.readConnections() } }
    }

    private func upload() {
        pickFiles(AvatarImport.types) { urls in
            guard let data = urls.first.flatMap({ try? Data(contentsOf: $0) }), let small = Pictures.avatar(data) else { return say(tr("Could not upload image.")) }
            form.wear(.own(small))
        }
    }

    private func choose() {
        model.choosePicture(worn: form.draft.avatar, kid: form.draft.kid != nil, colour: form.draft.colour) { form.wear($0) }
    }

    private func wear(_ t: Tracker) {
        guard asking == nil else { return }
        asking = t
        Task {
            let got = await model.trackerPicture(t)
            asking = nil
            switch got {
            case .picture(let data): form.wear(.own(data))
            case .none: say(t.hasNoPicture)
            case .failed: say(t.isAway)
            }
        }
    }

    private func say(_ words: String) {
        withAnimation(Motion.quick) { trouble = words }
        Task {
            try? await Task.sleep(for: .seconds(4))
            if trouble == words { withAnimation(Motion.quick) { trouble = nil } }
        }
    }
}

/// Five of the pictures and how many there are; beside them, one picked at random (avatar-fan.tsx).
struct AvatarFan: View {
    let kid: Bool
    let open: () -> Void
    let random: (String) -> Void
    @State private var five: [String] = []
    @State private var over = false

    private var all: [String] { kid ? BundledAvatars.offered(kid: true) : AvatarCatalogue.whole }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 16) {
                    HStack(spacing: -12) {
                        ForEach(five, id: \.self) { a in
                            if let i = BundledAvatars.image(a) {
                                Image(nsImage: i).resizable().interpolation(.high).scaledToFill().frame(width: 34, height: 34).clipShape(Circle())
                                    .padding(2).background(Theme.elevated, in: .circle)
                            }
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text("\(AvatarCatalogue.groups.reduce(0) { $0 + $1.items.count } + AvatarShelf.shared.packs.reduce(0) { $0 + $1.items.count })")
                            .font(.system(size: 9.5, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Theme.ink, in: .capsule).offset(x: 6, y: 2)
                    }
                    Text(tr("Choose an avatar")).font(.system(size: 13, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.inkMuted).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 50).background(Theme.ink.opacity(over ? 0.04 : 0)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }.spot("fan", radius: 12, press: open)
            Rectangle().fill(PanelLook.edgeSoft).frame(width: 1, height: 50)
            Button(action: any) { Image(systemName: "shuffle").font(.system(size: 13, weight: .medium)).frame(width: 40) }
                .buttonStyle(GateQuietStyle(corner: true)).help(tr("Random avatar")).accessibilityLabel(tr("Random avatar")).spot("random", press: any)
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
        .animation(Motion.quick, value: over)
        .onChange(of: kid, initial: true) { five = Array(all.shuffled().prefix(5)) }
        .task { await AvatarShelf.shared.read() }
    }

    private func any() { if let a = all.randomElement() { random(a) } }
}

// MARK: Its parts

struct FormLine: View {
    var body: some View { Rectangle().fill(PanelLook.edgeSoft).frame(height: 1).accessibilityHidden(true) }
}

/// The one thing at a wide panel's foot (PANEL_PRIMARY).
struct PanelMainStyle: ButtonStyle {
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).padding(.horizontal, 16).frame(height: 36)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.2 : over && enabled ? 0.16 : 0.1), in: .rect(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.4).contentShape(Rectangle()).onHover { over = $0 }
            .animation(.easeOut(duration: 0.15), value: over).animation(.easeOut(duration: 0.15), value: enabled)
    }
}

/// A soft card one presses; the chosen one of several is brighter with a ring of ink.
struct Card<Content: View>: View {
    let on: Bool
    let id: String
    var inset: CGFloat = 12
    let press: () -> Void
    @ViewBuilder let content: Content
    @State private var over = false

    var body: some View {
        content
            .padding(.horizontal, 14).padding(.vertical, inset).frame(maxWidth: .infinity, alignment: .leading)
            .spot(id, press: press) { v, lit in
                v.background(Theme.ink.opacity(on ? 0.08 : over || lit ? 0.07 : 0.04), in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on || lit ? Theme.ink.opacity(0.3) : PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
                    .animation(Motion.quick, value: lit)
            }
            .contentShape(Rectangle()).onTapGesture(perform: press).onHover { over = $0 }
            .animation(Motion.quick, value: over).animation(Motion.quick, value: on)
            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction(.default, press)
    }
}

struct CardWords: View {
    let title: String
    var text: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            if let text { Text(text).font(.system(size: 12.5)).lineSpacing(1).foregroundStyle(Theme.inkSubtle) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CardMark: View {
    let symbol: String
    var lit = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted).contentTransition(.symbolEffect(.replace))
            .frame(width: 36, height: 36).background(lit ? Theme.ink.opacity(0.12) : Theme.canvas.opacity(0.5), in: .circle)
    }
}

/// A square that is ticked or not.
struct TickBox: View {
    let on: Bool
    var size: CGFloat = 16
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3).fill(Theme.ink.opacity(on ? 1 : 0)).overlay(RoundedRectangle(cornerRadius: size * 0.3).strokeBorder(on ? Theme.ink : Theme.edge, lineWidth: 1.5))
            .overlay { Image(systemName: "checkmark").font(.system(size: size * 0.56, weight: .heavy)).foregroundStyle(Theme.canvas).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.5) }
            .frame(width: size, height: size)
    }
}
