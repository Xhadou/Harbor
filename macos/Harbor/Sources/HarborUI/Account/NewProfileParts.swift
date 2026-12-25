import HarborKit
import SwiftUI

// The new-profile form's other pages and cards.

/// A page of the form: the way back, what it is, and what stands on it.
private struct FormPage<Content: View>: View {
    var kicker: String?
    let title: String
    let note: String
    let back: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                Button(action: back) { LineIcon.back.image.flipsForRightToLeftLayoutDirection(true).frame(width: 28) }
                    .buttonStyle(GateQuietStyle(corner: true)).accessibilityLabel(tr("common.back")).spot("back", press: back)
                VStack(alignment: .leading, spacing: 4) {
                    if let kicker { GateLabel(text: kicker) }
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
            FormLine().padding(.horizontal, -20)
            content
        }
        .padding(20)
        .transition(.offset(x: 40).combined(with: .opacity))
    }
}

/// "PIN & sidebar locks".
struct ProfileSecurity: View {
    let form: ProfileForm
    @State private var finger: (name: String, symbol: String)?

    var body: some View {
        let locked = form.pin != nil, n = form.draft.lockedTabs.count
        FormPage(title: tr("PIN & sidebar locks"), note: tr("Pick a PIN and which sidebar tabs require it."), back: { form.go(.main) }) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    CardMark(symbol: locked ? "lock.fill" : "lock.open", lit: locked)
                    CardWords(title: tr("PIN"), text: locked ? tr("4-digit PIN is set.") : tr("No PIN set."))
                    if locked {
                        Button(tr("Change")) { form.go(.pin) }.buttonStyle(ChipStyle(tall: true)).spot("pin.change", radius: 10) { form.go(.pin) }
                        Button(tr("Clear"), action: clear).buttonStyle(ChipStyle(tall: true, danger: true)).spot("pin.clear", radius: 10, press: clear)
                    } else {
                        Button(tr("Set PIN")) { form.go(.pin) }.buttonStyle(PanelMainStyle()).spot("pin.set", radius: 10) { form.go(.pin) }
                    }
                }
                .padding(14).background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
                if locked, let finger {
                    HStack(spacing: 12) {
                        CardMark(symbol: finger.symbol, lit: form.finger)
                        CardWords(title: tr("Use {face}", ["face": finger.name]), text: tr("Everyone whose face or finger opens this device could open the profile too."))
                        WhiteSwitch(on: form.finger) { form.finger.toggle() }
                    }
                    .padding(14).background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
                    .contentShape(Rectangle()).onTapGesture { form.finger.toggle() }.spot("pin.finger", radius: 12) { form.finger.toggle() }
                    .transition(.opacity)
                }
                Card(on: false, id: "tabs", inset: 14, press: { form.go(.tabs) }) {
                    HStack(spacing: 12) {
                        CardMark(symbol: "checkmark.shield", lit: locked && n > 0)
                        CardWords(title: tr("Sidebar access"), text: n == 0 ? tr("No locks. All sidebar tabs open without a PIN.")
                            : locked ? tr("{n} tabs require this profile's PIN.", ["n": n]) : tr("Locks only activate once a PIN is set."))
                        Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                    }
                }
            }
        }
        .onAppear { finger = FaceDoor.kind }
    }

    private func clear() { withAnimation(Motion.quick) { form.pin = nil } }
}

/// "Lock sidebar tabs": kept with Save.
struct ProfileTabs: View {
    let form: ProfileForm
    @State private var picked: Set<String> = []

    var body: some View {
        FormPage(kicker: tr("Sidebar access"), title: tr("Lock sidebar tabs"), note: tr("Locks only activate once a PIN is set."), back: { form.go(.security) }) {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(lockableTabs, id: \.key) { tab in
                        let on = picked.contains(tab.key)
                        Card(on: on, id: "lock.\(tab.key)", inset: 9, press: { if picked.remove(tab.key) == nil { picked.insert(tab.key) } }) {
                            HStack(spacing: 12) {
                                TickBox(on: on, size: 18)
                                Text(tr(tab.name)).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                                if on { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.inkMuted).transition(.opacity) }
                            }
                            .frame(minHeight: 20)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize).frame(maxHeight: 9 * 44 + 8 * 6)
            FormLine().padding(.horizontal, -20)
            HStack {
                Text(picked.isEmpty ? tr("No tabs selected") : tr("{n} selected", ["n": picked.count])).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle)
                Spacer()
                Button(tr("common.save"), action: save).buttonStyle(PanelMainStyle()).spot("save", radius: 10, press: save)
            }
        }
        .onAppear { picked = form.draft.lockedTabs }
        .animation(Motion.quick, value: picked)
    }

    private func save() { form.draft.lockedTabs = picked; form.go(.security) }
}

/// What a child's profile is set up with (kids-setup-panel.tsx).
struct KidSetup: View {
    let form: ProfileForm
    private static let limits: [(label: String, minutes: Int?)] = [
        (trKey("No limit"), nil), (trKey("30 min"), 30), (trKey("1 hour"), 60), (trKey("1½ hr"), 90), (trKey("2 hr"), 120), (trKey("3 hr"), 180),
    ]

    var body: some View {
        let kid = form.draft.kid ?? .init()
        VStack(alignment: .leading, spacing: 20) {
            part(tr("Pick an avatar")) {
                Flow(spacing: 12) {
                    ForEach(Array(BundledAvatars.offered(kid: true).enumerated()), id: \.element) { i, a in
                        let on = form.picture == nil && form.draft.avatar == a
                        Button { form.wear(.bundled(a)) } label: {
                            AvatarFace(own: nil, address: a, colour: form.draft.colour, name: "", size: 56)
                                .padding(4).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2).opacity(on ? 1 : 0)).opacity(on ? 1 : 0.75)
                        }
                        .buttonStyle(.plain).accessibilityLabel(tr("Kids avatar {number}", ["number": i + 1])).accessibilityAddTraits(on ? .isSelected : [])
                        .spot("kids.\(i)", radius: 36) { form.wear(.bundled(a)) }
                    }
                }
            }
            part(tr("Age level"), tr("Sets the age level for the kids space.")) {
                Choices(id: "age", options: kidAges.map { ($0, "\($0)") }, picked: kid.age) { form.draft.kid?.age = $0 }
            }
            part(tr("Daily watch time"), tr("Stops playback when the daily limit is reached. A parent PIN lets you allow more time.")) {
                Choices(id: "limit", options: Self.limits.map { ($0.minutes, tr($0.label)) }, picked: kid.minutes) { form.draft.kid?.minutes = $0 }
            }
            part(tr("Parent PIN")) {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        CardWords(title: form.pin != nil ? tr("4-digit PIN is set.") : tr("No PIN set."), text: tr("Asked for to leave this profile, to allow more watch time and to delete it."))
                        if form.pin != nil {
                            Button(tr("Change PIN")) { form.go(.parentPin(change: true)) }.buttonStyle(ChipStyle(tall: true)).spot("pin.change", radius: 10) { form.go(.parentPin(change: true)) }
                            Button(tr("common.remove")) { form.go(.parentPinOff) }.buttonStyle(ChipStyle(tall: true, danger: true)).spot("pin.clear", radius: 10) { form.go(.parentPinOff) }
                        } else {
                            Button(tr("Set PIN")) { form.go(.parentPin(change: false)) }.buttonStyle(PanelMainStyle()).spot("pin.set", radius: 10) { form.go(.parentPin(change: false)) }
                        }
                    }
                    .padding(14)
                    if form.pin != nil {
                        FormLine()
                        HStack(spacing: 12) {
                            CardWords(title: tr("Also ask before opening"), text: form.opens ? tr("This profile opens only with the PIN.") : tr("Anyone can open this profile without a PIN."))
                            WhiteSwitch(on: form.opens) { form.opens.toggle() }
                        }
                        .padding(14).contentShape(Rectangle()).onTapGesture { form.opens.toggle() }.spot("pin.opens", radius: 12) { form.opens.toggle() }
                    }
                }
                .background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
            }
        }
        .animation(Motion.quick, value: form.draft)
    }

    private func part<C: View>(_ label: String, _ note: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GateLabel(text: label)
            content()
            if let note { Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of a few, side by side in one card.
private struct Choices<Value: Hashable>: View {
    let id: String
    let options: [(Value, String)]
    let picked: Value
    let pick: (Value) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                let on = o.0 == picked
                Button { pick(o.0) } label: {
                    Text(o.1).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity).frame(height: 32).background(Theme.ink.opacity(on ? 0.14 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).spot("\(id).\(i)", radius: 10) { pick(o.0) }
            }
        }
        .padding(4).background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
    }
}

/// On the primary's Stremio account, or on one of its own, with a copy of the primary's things to start from.
struct ShareChoice: View {
    let model: AppModel
    let form: ProfileForm

    var body: some View {
        let name = model.primary?.name ?? ""
        VStack(alignment: .leading, spacing: 8) {
            GateLabel(text: tr("Stremio account"))
            option(true, "link", tr("Share with {name}", ["name": name]), tr("Use the primary profile's Stremio library, watchlist, and addons."))
            option(false, "person", tr("Use a separate Stremio account"), tr("Sign in from the sidebar after saving. Library and addons stay separate."))
            if !form.draft.shares {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("Start with data from {name}", ["name": name])).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    BringRows(bring: Binding(get: { form.bring }, set: { form.bring = $0 }), source: form.source)
                    Text(tr("Copied once — afterwards this profile keeps its own copy. Nothing stays linked to Primary."))
                        .font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PanelLook.edgeSoft, lineWidth: 1).allowsHitTesting(false))
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
    }

    private func option(_ shares: Bool, _ symbol: String, _ title: String, _ text: String) -> some View {
        let on = form.draft.shares == shares
        return Card(on: on, id: shares ? "share.on" : "share.off", press: {
            guard !on else { return }
            withAnimation(Motion.open) { form.draft.shares = shares; form.bring = ProfileBring() }
        }) {
            HStack(alignment: .top, spacing: 12) {
                Circle().strokeBorder(on ? Theme.ink : Theme.edge, lineWidth: 2).frame(width: 20, height: 20).overlay { Circle().fill(Theme.ink).frame(width: 10, height: 10).scaleEffect(on ? 1 : 0) }
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).frame(width: 16, height: 20)
                CardWords(title: title, text: text)
            }
        }
    }
}

/// What can be brought over, each with a tick; the addons one by one.
struct BringRows: View {
    @Binding var bring: ProfileBring
    let source: ProfileSource?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            row(.settings, tr("Settings"))
            row(.addons, tr("Addons ({n})", ["n": source?.addons.count ?? 0]))
            if bring.parts.contains(.addons), let all = source?.addons {
                VStack(spacing: 5) {
                    ForEach(Array(all.enumerated()), id: \.offset) { _, a in
                        if let url = AddonManager.urlOf(a) { tick(bring.addons.contains(url), AddonManager.nameOf(a), "bring.\(url)", small: true) { bring.turn(addon: url) } }
                    }
                }
                .padding(.leading, 24).transition(.opacity)
            }
            row(.watchlist, tr("Watchlist ({n})", ["n": source?.saved.count ?? 0]))
            row(.watched, tr("Watched history"))
            row(.places, tr("Continue watching"))
        }
    }

    private func row(_ part: ProfileCopy.Part, _ label: String) -> some View {
        tick(bring.parts.contains(part), label, "bring.\(part.rawValue)") { withAnimation(Motion.quick) { bring.turn(part, source) } }
    }

    private func tick(_ on: Bool, _ label: String, _ id: String, small: Bool = false, _ press: @escaping () -> Void) -> some View {
        Card(on: on, id: id, inset: small ? 6 : 8, press: press) {
            HStack(spacing: 10) {
                TickBox(on: on)
                Text(label).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: PINs

/// A PIN typed in the form's place.
struct PinPage<Content: View>: View {
    let title: String
    let note: String
    let back: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(note).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
            .multilineTextAlignment(.center)
            content
            Button(tr("common.back"), action: back).buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 32).padding(.vertical, 44).frame(maxWidth: .infinity)
    }
}

/// Four digits, and the same four again.
struct DraftPin: View {
    let title: String
    let note: String
    let done: (String) -> Void
    let back: () -> Void
    @State private var first: String?
    @State private var missed = false

    var body: some View {
        PinPage(title: first == nil ? title : tr("Confirm your PIN"), note: first == nil ? note : tr("Type the same 4-digit PIN again."), back: back) {
            VStack(spacing: 6) {
                PinEntry(check: take).id(first == nil)
                Text(tr("PINs didn't match. Start over.")).font(Typeface.body).foregroundStyle(Theme.danger).opacity(missed ? 1 : 0).accessibilityHidden(!missed)
            }
        }
        .animation(Motion.quick, value: first)
    }

    private func take(_ typed: String) -> AppModel.PinAnswer {
        if first == typed { done(typed) } else { missed = first != nil; first = first == nil ? typed : nil }
        return .right
    }
}
