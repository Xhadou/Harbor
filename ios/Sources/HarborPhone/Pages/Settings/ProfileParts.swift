import HarborKit
import PhotosUI
import SwiftUI

// What a new profile's form and a profile's page have in common.

/// The apps' own pictures, or one from the phone's photos.
struct PicturePage: View {
    let kid: Bool
    let colour: String
    /// The address of the one that is worn.
    let worn: String?
    var taken: Bool
    let pick: (PictureRequest.Pick?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var photo: PhotosPickerItem?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 0) {
                    PhotosPicker(selection: $photo, matching: .images) { Label { Text(tr("Upload photo")) } icon: { NavigationMark("photo", size: 21, fallback: "photo") }.frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(.rect) }
                    if taken || worn != nil {
                        Divider()
                        Button { choose(nil) } label: { Label { Text(tr("common.remove")) } icon: { NavigationMark("close", size: 21, fallback: "xmark") }.frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(.rect) }
                    }
                }
                .padding(.horizontal, 18).background(Theme.elevated, in: .rect(cornerRadius: 24))
                ForEach(groups, id: \.name) { g in
                    VStack(alignment: .leading, spacing: 12) {
                        if !kid { Text(tr(g.name)).font(.headline).accessibilityAddTraits(.isHeader) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 14)], spacing: 14) {
                            ForEach(g.items, id: \.address) { i in face(i.address, i.name) }
                        }
                    }
                }
            }
            .padding(Theme.inset)
        }
        .navigationTitle(tr("Choose an avatar")).navigationBarTitleDisplayMode(.inline)
        .onChange(of: photo) { _, new in
            guard let new else { return }
            Task {
                photo = nil
                guard let data = try? await new.loadTransferable(type: Data.self), let small = Pictures.avatar(data) else { return app.center.say(tr("Could not upload image."), bad: true) }
                choose(.own(small))
            }
        }
    }

    private var groups: [(name: String, items: [(address: String, name: String)])] {
        if kid { return [("Kids", BundledAvatars.offered(kid: true).enumerated().map { ($1, tr("Kids avatar {number}", ["number": $0 + 1])) })] }
        return AvatarCatalogue.groups.map { g in (g.id, g.items.map { (AvatarCatalogue.address($0.id), $0.name) }) }
    }

    private func face(_ address: String, _ name: String) -> some View {
        let on = !taken && worn == address
        return Button { choose(.bundled(address)) } label: {
            ZStack { Color(css: colour); if let i = BundledAvatars.image(address) { Image(uiImage: i).resizable().scaledToFill() } }
                .frame(width: 72, height: 72).clipShape(.circle).padding(4).overlay { Circle().stroke(Theme.ink, lineWidth: 2.5).opacity(on ? 1 : 0) }
        }
        .buttonStyle(.sinks).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ p: PictureRequest.Pick?) { pick(p); dismiss() }
}

/// A profile's ten colours.
struct ColourRow: View {
    let picked: String
    let pick: (String) -> Void
    /// What VoiceOver calls them, in their order.
    private static let names = [trKey("Sky"), trKey("Blue"), trKey("Violet"), trKey("Pink"), trKey("Rose"), trKey("Orange"), trKey("Amber"), trKey("Lime"), trKey("Green"), trKey("Cyan")]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 44), spacing: 6), count: 5), spacing: 6) {
            ForEach(Array(zip(profileColours, Self.names)), id: \.0.hex) { c, name in
                let on = c.hex.lowercased() == picked.lowercased()
                Button { pick(c.hex) } label: {
                    Circle().fill(Color(css: c.hex)).frame(width: 34, height: 34).padding(4).overlay { Circle().stroke(Theme.ink, lineWidth: 2.5).opacity(on ? 1 : 0) }.frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.sinks).accessibilityLabel(tr(name)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(Motion.quick, value: picked).accessibilityElement(children: .contain).accessibilityLabel(tr("Your color"))
    }
}

/// What a child's profile is held to.
struct KidRows: View {
    let age: Int
    let minutes: Int?
    let setAge: (Int) -> Void
    let setMinutes: (Int?) -> Void
    private static let words: [Int?: String] = [nil: trKey("No limit"), 30: trKey("30 min"), 60: trKey("1 hour"), 90: trKey("1½ hr"), 120: trKey("2 hr"), 180: trKey("3 hr")]

    var body: some View {
        Picker(tr("Age level"), selection: Binding { age } set: { setAge($0) }) {
            ForEach(kidAges.contains(age) ? kidAges : (kidAges + [age]).sorted(), id: \.self) { Text(verbatim: "\($0)").tag($0) }
        }
        Picker(tr("Daily watch time"), selection: Binding { minutes } set: { setMinutes($0) }) {
            ForEach(dailyLimits.contains(minutes) ? dailyLimits : dailyLimits + [minutes], id: \.self) { m in Text(Self.words[m].map { tr($0) } ?? tr("{n} min", ["n": m ?? 0])).tag(m) }
        }
    }
}

/// What can be brought over from the primary, each switched on by itself.
struct BringRows: View {
    @Binding var bring: ProfileBring
    let source: ProfileSource?

    var body: some View {
        row(.settings, tr("Settings"))
        row(.addons, tr("Addons ({n})", ["n": source?.addons.count ?? 0]))
        row(.watchlist, tr("Watchlist ({n})", ["n": source?.saved.count ?? 0]))
        row(.watched, tr("Watched history"))
        row(.places, tr("Continue watching"))
    }

    private func row(_ part: ProfileCopy.Part, _ label: String) -> some View {
        Toggle(label, isOn: Binding { bring.parts.contains(part) } set: { if $0 != bring.parts.contains(part) { bring.turn(part, source) } }).disabled(source == nil)
    }
}
