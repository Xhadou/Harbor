import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

// Appearance › Icon: the Dock's icon, and the pictures Harbor starts and waits with
// (theme-panel/logo-picker.tsx, startup-artwork.tsx).

/// The icons that come with the app, by the file each is kept in.
enum AppIconPresets {
    static let all: [(id: String, label: String)] = [
        ("liquid-glass", trKey("Liquid Glass")), ("dark-lumina", "Dark Lumina"), ("fluent-blue", "Fluent Blue"), ("flat-teal", "Flat Teal"),
        ("chrome-obsidian", "Chrome"), ("watercolor", "Watercolor"), ("mahogany", "Mahogany"), ("origami-mint", "Origami"),
        ("clay-peach", "Clay"), ("monochrome", trKey("Monochrome")), ("boat", trKey("White")), ("blueprint", "Blueprint"),
        ("terminal", "Terminal"), ("pixel-arcade", "Pixel"), ("anime-ink", "Anime Ink"), ("anime-ink-bw", "Ink B&W"),
    ]

    static func data(_ id: String) -> Data? { Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "app-icons").flatMap { try? Data(contentsOf: $0) } }

    /// As the released app keeps it: the picture itself, in the setting.
    static func setting(_ png: Data) -> String { "data:image/png;base64," + png.base64EncodedString() }

    static func image(_ setting: String?) -> NSImage? {
        guard let s = setting, let comma = s.firstIndex(of: ","), s.hasPrefix("data:image/") else { return nil }
        return Data(base64Encoded: String(s[s.index(after: comma)...])).flatMap(NSImage.init(data:))
    }
}

extension AppModel {
    /// The Dock's icon for as long as Harbor runs; the app's own without a choice.
    func wearIcon() {
        let icon = AppIconPresets.image(setting("customAppIcon")?.string)
        guard icon != nil || wearsIcon else { return }
        wearsIcon = icon != nil
        NSApp.applicationIconImage = icon
    }
}

struct AppIconPart: View {
    let model: AppModel
    @State private var applied: Bool?
    @State private var chosen: String?

    var body: some View {
        let now = model.setting("customAppIcon")?.string ?? ""
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 120), spacing: 14)], alignment: .leading, spacing: 18) {
                tile(tr("Default"), Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)), on: now.isEmpty) { put(nil) }
                ForEach(AppIconPresets.all, id: \.id) { p in
                    tile(tr(p.label), Bundle.main.url(forResource: p.id, withExtension: "png", subdirectory: "app-icons").flatMap(NSImage.init(contentsOf:)), on: chosen == p.id) { put(AppIconPresets.data(p.id), p.id) }
                }
                if !now.isEmpty, chosen == nil { tile(tr("Your picture"), AppIconPresets.image(now), on: true) {} }
            }
            HStack(spacing: 8) {
                Button(now.isEmpty ? tr("Upload") : tr("Replace"), systemImage: "square.and.arrow.up") {
                    pickFiles([.png, .svg, .webP, .ico, .jpeg]) { urls in
                        guard let data = urls.first.flatMap({ try? Data(contentsOf: $0) }), let png = Pictures.png(data, most: 256) else { return model.center.say(tr("Could not upload image."), bad: true) }
                        put(png)
                    }
                }
                if !now.isEmpty {
                    Button(applied == nil ? tr("Apply now") : applied == true ? tr("Applied") : tr("Could not apply"), systemImage: applied == nil ? "arrow.clockwise" : applied == true ? "checkmark" : "exclamationmark.triangle", action: applyAgain)
                        .help(tr("Re-apply to the Dock now")).transition(.opacity)
                    Button(tr("Reset")) { put(nil) }.transition(.opacity)
                }
            }
            .buttonStyle(.setting)
        }
        .animation(Motion.quick, value: now)
        .task(id: now) {
            let presets = AppIconPresets.all.map(\.id)
            chosen = now.isEmpty ? nil : await Task.detached { presets.first { AppIconPresets.data($0).map(AppIconPresets.setting) == now } }.value
        }
    }

    /// The Dock can keep an old picture; put on once more, it takes this one.
    private func applyAgain() {
        let there = AppIconPresets.image(model.setting("customAppIcon")?.string) != nil
        if there { NSApp.applicationIconImage = nil; model.wearIcon(); NSApp.dockTile.display() }
        withAnimation(Motion.quick) { applied = there }
        Task { try? await Task.sleep(for: .seconds(1.8)); withAnimation(Motion.quick) { applied = nil } }
    }

    private func put(_ png: Data?, _ id: String? = nil) {
        chosen = id
        model.change("customAppIcon", .string(png.map(AppIconPresets.setting) ?? ""))
        model.wearIcon()
    }

    private func tile(_ name: String, _ image: NSImage?, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 8) {
                Image(nsImage: image ?? NSImage()).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 62, height: 62)
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(on ? Theme.raised : .clear, in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A file picker over the window.
@MainActor
func pickFiles(_ types: [UTType], many: Bool = false, _ done: @escaping @MainActor ([URL]) -> Void) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = types
    panel.allowsMultipleSelection = many
    let answer: @Sendable (NSApplication.ModalResponse) -> Void = { a in MainActor.assumeIsolated { if a == .OK { done(panel.urls) } } }
    if let window = NSApp.keyWindow ?? NSApp.mainWindow { panel.beginSheetModal(for: window, completionHandler: answer) } else { panel.begin(completionHandler: answer) }
}

// MARK: Startup pictures

/// The picture shown while Harbor waits, and the one it starts with. Kept on this Mac.
@MainActor
@Observable
final class StartupArt {
    enum Role: String, CaseIterable { case loading, launch }
    static let shared = StartupArt()
    static let most = 8 * 1024 * 1024
    private(set) var names: [Role: String]
    private(set) var turn = 0

    private init() {
        names = Dictionary(uniqueKeysWithValues: Role.allCases.compactMap { r in UserDefaults.standard.string(forKey: "startupArt.\(r.rawValue)").map { (r, $0) } })
    }

    private static func file(_ r: Role) -> URL { AppPaths.support.appending(path: "startup-\(r.rawValue)") }
    func image(_ r: Role) -> NSImage? { names[r] == nil ? nil : NSImage(contentsOf: Self.file(r)) }

    /// Nil when it was taken in, else why not.
    func put(_ url: URL?, _ r: Role) -> String? {
        if let url {
            guard let data = try? Data(contentsOf: url), let image = NSImage(data: data), image.size.width > 0 else { return tr("Couldn’t read this file. Choose GIF, PNG, JPEG or WebP.") }
            guard data.count <= Self.most, image.representations.allSatisfy({ $0.pixelsWide <= 4096 && $0.pixelsHigh <= 4096 }) else { return tr("artwork.error.large") }
            guard (try? data.write(to: Self.file(r), options: .atomic)) != nil else { return tr("artwork.error.storage") }
        } else { try? FileManager.default.removeItem(at: Self.file(r)) }
        UserDefaults.standard.set(url?.lastPathComponent, forKey: "startupArt.\(r.rawValue)")
        withAnimation(Motion.quick) { names[r] = url?.lastPathComponent; turn += 1 }
        return nil
    }
}

/// A picture that plays if it moves; still with Reduce Motion.
struct MovingPicture: NSViewRepresentable {
    let image: NSImage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NSImageView {
        let v = NSImageView()
        v.imageScaling = .scaleProportionallyUpOrDown
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return v
    }

    func updateNSView(_ v: NSImageView, context: Context) {
        v.image = image
        v.animates = !reduceMotion
    }
}

/// Where Harbor waits: the picture chosen for it, or the system's spinner.
struct WaitingMark: View {
    var size: CGFloat = 96
    var spinner = ControlSize.large

    var body: some View {
        let art = StartupArt.shared
        if let image = art.image(.loading) { MovingPicture(image: image).frame(width: size, height: size).id(art.turn) } else { ProgressView().controlSize(spinner).tint(.white) }
    }
}

struct StartupArtPart: View {
    let model: AppModel
    @State private var wrong: [StartupArt.Role: String] = [:]

    var body: some View {
        SettingLines {
            line(.loading, tr("artwork.loading"), tr("artwork.loadingHint"))
            line(.launch, tr("artwork.launch"), tr("Shown when Harbor opens."))
        }
        Text(tr("artwork.local")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle)
    }

    private func line(_ role: StartupArt.Role, _ title: String, _ desc: String) -> some View {
        let art = StartupArt.shared, name = art.names[role]
        return SettingLine(id: "artwork.\(role.rawValue)", title: title, desc: wrong[role] ?? desc, press: { choose(role) }) {
            Group {
                if let image = art.image(role) { MovingPicture(image: image).id(art.turn) } else if role == .launch { HarborMark(size: 40) } else { ProgressView().controlSize(.small) }
            }
            .frame(width: 44, height: 44)
        } control: {
            HStack(spacing: 8) {
                Text(name ?? tr("artwork.original")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160)
                Button(tr("artwork.choose")) { choose(role) }.buttonStyle(.setting)
                if name != nil { SettingIcon(symbol: "arrow.counterclockwise", label: tr("artwork.reset")) { wrong[role] = art.put(nil, role) } }
            }
        }
    }

    private func choose(_ role: StartupArt.Role) {
        pickFiles([.gif, .png, .jpeg, .webP]) { urls in if let u = urls.first { withAnimation(Motion.quick) { wrong[role] = StartupArt.shared.put(u, role) } } }
    }
}

extension SettingsCatalog {
    static let iconTab = SettingsTab(id: "icon", label: trKey("Icon"), sections: [
        SettingsSection(title: trKey("App icon"), subtitle: trKey("The icon in the Dock updates right away."), rows: [toggle("customAppIcon", trKey("App icon"))], view: .made { AnyView(AppIconPart(model: $0)) }),
        SettingsSection(title: trKey("artwork.title"), subtitle: trKey("Use a GIF or an image. Up to 8 MB."), rows: [toggle("artwork.loading", trKey("artwork.loading")), toggle("artwork.launch", trKey("artwork.launch"))],
                        view: .made { AnyView(StartupArtPart(model: $0)) }),
    ])
}
