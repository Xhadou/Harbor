import HarborKit
import SwiftUI

/// A small second choice in a panel (PANEL_CHIP).
struct ChipStyle: ButtonStyle {
    var tall = false
    var danger = false
    @State private var over = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12.5, weight: .medium)).lineLimit(1).foregroundStyle(over ? danger ? Theme.danger : Theme.ink : Theme.inkMuted)
            .padding(.horizontal, 10).frame(height: tall ? 32 : 28)
            .background(Theme.ink.opacity(over ? configuration.isPressed ? 0.15 : 0.11 : 0.06), in: .rect(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.6).contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

/// One picture and its name; comes forward under the pointer.
struct AvatarTile: View {
    let name: String
    let image: NSImage?
    let ground: String?
    let on: Bool
    let key: String
    let press: () -> Void
    let remove: (() -> Void)?
    @State private var over = false

    var body: some View {
        Button(action: press) { Color.clear.aspectRatio(1, contentMode: .fit).padding(.bottom, 21).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            .spot(key, press: press) { button, lit in
                let up = lit || over
                button.background(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) { picture(up); words(up) }
                }
            }
            .overlay(alignment: .topTrailing) {
                if let remove {
                    Button(action: remove) {
                        Image(systemName: "trash").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 26, height: 26)
                            .background(Theme.canvas.opacity(0.85), in: .circle)
                    }
                    .buttonStyle(.plain).padding(6).opacity(over ? 1 : 0).accessibilityLabel(tr("Delete {name}", ["name": name]))
                }
            }
            .onHover { over = $0 }
            .animation(over ? Motion.liftIn : Motion.liftOut, value: over)
    }

    private func picture(_ up: Bool) -> some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .background(ground.map { Color(css: $0) } ?? Theme.elevated)
            .overlay {
                if let image {
                    if image.moves { MovingPicture(image: image) } else { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() }
                }
            }
            .clipShape(.rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink, lineWidth: 2).padding(-4).opacity(on ? 1 : 0))
            .scaleEffect(up ? 1.05 : 1)
            .shadow(color: .black.opacity(up ? 0.5 : 0), radius: 12, y: 7)
            .animation(up ? Motion.liftIn : Motion.liftOut, value: up)
            .allowsHitTesting(false)
    }

    private func words(_ up: Bool) -> some View {
        Text(name).font(.system(size: 11.5, weight: on ? .semibold : .regular)).foregroundStyle(on || up ? Theme.ink : Theme.inkSubtle).lineLimit(1).frame(height: 13)
            .accessibilityHidden(true)
    }
}

/// The sets, and the ways to bring more in (avatar-rail.tsx).
struct AvatarRail: View {
    struct Line: Identifiable { let id: String, label: String; let count: Int; let pack: String? }

    let sections: [Line]
    let section: String
    let total: Int
    let bringing: AvatarImport
    let pick: (String) -> Void
    let images, folder, packFile: () -> Void
    let export, remove: (String) -> Void
    let help: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            line(Line(id: "all", label: tr("All"), count: total, pack: nil))
            GateRule()
            ScrollView { VStack(spacing: 2) { ForEach(sections) { line($0) } } }.scrollIndicators(.never)
            GateRule()
            VStack(spacing: 2) {
                act("photo.on.rectangle", tr("Import images"), "bring.images", images)
                act("folder.badge.plus", tr("Import folder"), "bring.folder", folder)
                act("doc.badge.plus", tr("Import pack (.json)"), "bring.pack", packFile)
                act("questionmark.circle", tr("How packs work"), "bring.help", help, quiet: true)
            }
        }
        .padding(10)
    }

    private func line(_ l: Line) -> some View {
        RailLine(line: l, on: section == l.id, badge: l.id == AvatarShelf.uploads ? bringing.badge : 0, flash: bringing.flash.contains(l.id),
                 pick: { pick(l.id) }, export: l.pack.map { p in { export(p) } }, remove: l.pack.map { p in { remove(p) } })
            .spot("rail." + l.id, radius: 9) { pick(l.id) }
    }

    private func act(_ symbol: String, _ title: String, _ id: String, _ go: @escaping () -> Void, quiet: Bool = false) -> some View {
        Button(action: go) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: quiet ? 12 : 13)).frame(width: 18)
                Text(title).font(.system(size: quiet ? 11.5 : 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(GateQuietStyle(wide: true)).spot(id, radius: 9, press: go)
    }
}

private struct RailLine: View {
    let line: AvatarRail.Line
    let on: Bool
    let badge: Int
    let flash: Bool
    let pick: () -> Void
    let export, remove: (() -> Void)?
    @State private var over = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Text(line.label).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on || over ? Theme.ink : Theme.inkMuted).lineLimit(1)
                Spacer(minLength: 0)
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)").font(.system(size: 10.5, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas)
                        .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18).background(Theme.ink, in: .capsule).transition(.opacity)
                } else {
                    Text("\(line.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.inkSubtle).opacity(over && remove != nil ? 0 : 1)
                }
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Theme.ink.opacity(flash ? 0.2 : on ? 0.1 : over ? 0.05 : 0), in: .rect(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .overlay(alignment: .trailing) {
            if let export, let remove, badge == 0 {
                HStack(spacing: 2) {
                    small("square.and.arrow.up", tr("Export pack"), Theme.ink, export)
                    small("trash", tr("Remove pack"), Theme.danger, remove)
                }
                .padding(.trailing, 5).opacity(over ? 1 : 0)
            }
        }
        .onHover { over = $0 }
        .animation(Motion.quick, value: over).animation(Motion.quick, value: on)
    }

    private func small(_ symbol: String, _ label: String, _ colour: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(colour.opacity(0.8)).help(label).accessibilityLabel(label)
    }
}

/// What the cut-out ones stand on (avatar-bg-control.tsx).
struct GroundPicker: View {
    let picked: String
    let own: String?
    let pick: (String) -> Void

    var body: some View {
        let mine = own.map { $0.lowercased() == picked.lowercased() } ?? false
        Flow(spacing: 8) {
            GateLabel(text: tr("Background"))
            if let own {
                Button { pick(own) } label: {
                    Image(systemName: mine ? "star.fill" : "star").font(.system(size: 13)).foregroundStyle(mine ? Theme.ink : Theme.inkSubtle).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("Use your Harbor color")).accessibilityLabel(tr("Use your Harbor color")).spot("ground.own", radius: 8) { pick(own) }
            }
            ForEach(AvatarCatalogue.cutOutColours, id: \.self) { c in
                let on = c == picked.lowercased()
                Button { pick(c) } label: {
                    RoundedRectangle(cornerRadius: 5).fill(Color(css: c)).frame(width: 18, height: 18)
                        .padding(3).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ink, lineWidth: 1.5).opacity(on ? 1 : 0)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(c).accessibilityAddTraits(on ? .isSelected : []).spot("ground." + c, radius: 8) { pick(c) }
            }
            CustomColour(picked: picked, presets: AvatarCatalogue.cutOutColours + (mine ? [picked.lowercased()] : []), small: true, pick: pick)
        }
    }
}

/// Whose the pictures are.
struct Rights: View {
    @State private var shown = false
    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(shown ? Theme.inkMuted : Theme.inkSubtle).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(tr("Rights and usage"))
        .panelPopover(isPresented: $shown) {
            Text(tr("These avatars are Harbor originals. Imported packs are stored only on this device: you choose what goes in them, and you are responsible for that content."))
                .font(.system(size: 12)).lineSpacing(3).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true).frame(width: 272, alignment: .leading).padding(14)
        }
    }
}

struct AvatarProgress: View {
    let done, total: Int
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 24)).foregroundStyle(Theme.ink).frame(width: 56, height: 56).background(Theme.elevated, in: .rect(cornerRadius: 16))
            VStack(spacing: 5) {
                Text(tr("Preparing your images")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("{done} of {total}", ["done": done, "total": total])).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
            }
            Capsule().fill(Theme.elevated).frame(width: 240, height: 6)
                .overlay(alignment: .leading) { Capsule().fill(Theme.ink).frame(width: total > 0 ? 240 * CGFloat(done) / CGFloat(total) : 0) }
                .animation(Motion.quick, value: done)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface)
    }
}

struct DropNote: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 28))
            Text(tr("Drop images to add them")).font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(Theme.ink).padding(.horizontal, 48).padding(.vertical, 36)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [7, 6])))
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas.opacity(0.9)).allowsHitTesting(false)
    }
}

/// "About avatar packs" (avatar-pack-help.tsx).
struct PackHelp: View {
    let close: () -> Void

    private static let steps: [(String, String, String)] = [
        ("photo.on.rectangle", trKey("Import images"),
         trKey("Pick one or many images. They collect in an Uploads set in your library. PNG, JPG, WebP, and GIF all work.")),
        ("folder.badge.plus", trKey("Import a folder, keep your sets"),
         trKey("Label the subfolders inside the folder you pick, and each one becomes its own set (like Heroes or Cats). Loose images in the folder go to Uploads.")),
        ("doc.badge.plus", trKey("Import or export a .json pack"), trKey("A pack file lists your images with names and sets. Point items at files next to the JSON, at http links, or inline them as data URIs. Hover a set you imported and press Export to write one out.")),
        ("square", trKey("Square looks best"), trKey("Avatars display as squares, so square images fill the tile cleanly. Others are center-cropped.")),
        ("checkmark.shield", trKey("You own the content"),
         trKey("Nothing is uploaded and nothing ships with Harbor. Everything stays on this device and you are responsible for the images you add.")),
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture(perform: close)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("About avatar packs")).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text(tr("Bring your own avatars into the library.")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle)
                    }
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 28) }
                        .buttonStyle(GateQuietStyle(corner: true)).accessibilityLabel(tr("common.close"))
                }
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Self.steps, id: \.1) { symbol, title, text in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).frame(width: 32, height: 32).background(Theme.elevated, in: .rect(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tr(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                                    Text(tr(text)).font(.system(size: 12)).lineSpacing(2).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(12).background(Theme.ink.opacity(0.04), in: .rect(cornerRadius: 11))
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize).fixedSize(horizontal: false, vertical: true).frame(maxHeight: 480)
            }
            .padding(22).frame(maxWidth: 440)
            .background(Theme.surface, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(PanelLook.edge, lineWidth: 1))
            .padding(16)
        }
    }
}
