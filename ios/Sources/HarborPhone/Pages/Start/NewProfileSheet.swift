import HarborKit
import SwiftUI

/// "New profile": one form for all of it. Nothing is saved before "Create profile".
struct NewProfileSheet: View {
    let made: (Profile) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var form: ProfileForm?

    var body: some View {
        NavigationStack {
            ZStack { if let form { NewProfileForm(form: form) } }
                .navigationTitle(tr("profile.new")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if form?.busy == true { ProgressView() } else { Button(tr("Create profile"), systemImage: "checkmark", role: .confirm, action: create).disabled(form?.draft.ready != true) }
                    }
                }
        }
        .tells(app).interactiveDismissDisabled(form.map { $0.busy || $0.draft.ready } ?? false)
        .onAppear { if form == nil { form = ProfileForm(app) } }
        .task {
            guard let main = app.primary else { return }
            let found = await app.source(of: main)
            form?.source = found
        }
    }

    private func create() {
        guard let form, form.draft.ready, !form.busy else { return }
        System.endTyping()
        form.busy = true
        Task {
            let p = await app.create(form.draft, picture: form.picture, pin: form.pin, opens: form.opens, bring: form.bring)
            form.busy = false
            if let p { dismiss(); made(p) }
        }
    }
}

private struct NewProfileForm: View {
    @Bindable var form: ProfileForm
    @Environment(AppModel.self) private var app
    @State private var pinning = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    NavigationLink {
                        PicturePage(kid: form.draft.kid != nil, colour: form.draft.colour, worn: form.draft.avatar, taken: form.picture != nil) { form.wear($0) }
                    } label: { face }
                        .buttonStyle(.sinks).navigationLinkIndicatorVisibility(.hidden).accessibilityLabel(tr("Choose an avatar"))
                    TextField(tr("Display name"), text: $form.draft.name).font(.title3.weight(.medium)).multilineTextAlignment(.center).textContentType(.nickname).submitLabel(.done)
                        .padding(.horizontal, 16).frame(minHeight: 50).background(Theme.elevated, in: .rect(cornerRadius: 16))
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            if showsColour { Section(tr("Your color")) { ColourRow(picked: form.draft.colour) { form.draft.colour = $0 } } }
            Section {
                Toggle(tr("Kids profile"), isOn: Binding { form.draft.kid != nil } set: { turnKid($0) })
                if let kid = form.draft.kid { KidRows(age: kid.age, minutes: kid.minutes, setAge: { form.draft.kid?.age = $0 }, setMinutes: { form.draft.kid?.minutes = $0 }) }
            } footer: { Foot(tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit.")) }
            pin
            if form.draft.kid == nil, app.primary != nil { login }
        }
        .settingsList().scrollDismissesKeyboard(.interactively).animation(Motion.quick, value: form.choices).animation(Motion.quick, value: form.pin).animation(Motion.quick, value: showsColour)
        .sheet(isPresented: $pinning) {
            let kid = form.draft.kid != nil
            NewPin(title: kid ? tr("Set a parent PIN") : tr("Set a PIN"), text: kid ? tr("Pick a 4-digit PIN only you know.") : tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."),
                   cancel: { pinning = false }) { form.pin = $0; pinning = false }
        }
    }

    private var picture: UIImage? { form.shown ?? form.draft.avatar.flatMap(BundledAvatars.image) }
    private var showsColour: Bool { picture.map(Face.letsThrough) ?? true }

    private var face: some View {
        ZStack {
            Color(css: form.draft.colour)
            if let i = picture { Image(uiImage: i).resizable().scaledToFill().transition(.opacity) } else if form.draft.ready {
                Text(form.draft.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()).font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
            } else { Image(systemName: "person.fill").font(.system(size: 44)).foregroundStyle(.white) }
        }
        .frame(width: 104, height: 104).clipShape(.circle)
        .overlay(alignment: .bottomTrailing) { Image(systemName: "pencil").font(.subheadline.weight(.semibold)).foregroundStyle(.black).frame(width: 32, height: 32).background(.white, in: .circle) }
    }

    private var pin: some View {
        let kid = form.draft.kid != nil
        return Section {
            if form.pin == nil { Button(tr("Set PIN")) { pinning = true } } else {
                Button(tr("Change PIN")) { pinning = true }
                if kid { Toggle(tr("Also ask before opening"), isOn: $form.opens) }
                Button(tr("Take the PIN off"), role: .destructive) { form.pin = nil }.foregroundStyle(Theme.danger)
            }
        } header: { Text(kid ? tr("Parent PIN") : tr("Profile PIN")) } footer: {
            Foot(kid ? tr("Asked for to leave this profile, to allow more watch time and to delete it.") : form.pin == nil ? tr("Pick a 4-digit PIN to lock this profile.") : tr("4-digit PIN is set."))
        }
    }

    @ViewBuilder private var login: some View {
        let name = app.primary?.name ?? ""
        Section {
            Picker(tr("Addons"), selection: $form.draft.shares) {
                Text(tr("Share with {name}", ["name": name])).tag(true)
                Text(tr("Use its own addons")).tag(false)
            }
        } footer: { Foot(form.draft.shares ? tr("The same addons as the primary profile, and its Stremio account if it has one.") : tr("This profile's addons are set up by themselves.")) }
        if !form.draft.shares {
            Section { BringRows(bring: $form.bring, source: form.source) } header: { Text(tr("Start with data from {name}", ["name": name])) } footer: { Foot(tr("Copied once. Afterwards this profile keeps its own copy.")) }
        }
    }

    private func turnKid(_ on: Bool) {
        form.draft.kid = on ? .init() : nil
        // A child wears one of the children's pictures; a PIN set for one kind isn't the other's.
        form.wear(on ? BundledAvatars.offered(kid: true).first.map { .bundled($0) } : nil)
        form.pin = nil
    }
}
