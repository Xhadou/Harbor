import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// The viewer's own subtitle fonts, in one folder of the app's for every profile.
    var subtitleFonts: SubtitleFonts { SubtitleFonts(folder: AppPaths.support.appending(path: "fonts", directoryHint: .isDirectory)) }

    /// Puts the subtitles back as they came; the languages and sources stay.
    func resetSubtitleLook() {
        change(Dictionary(uniqueKeysWithValues: (SavedLooks.fields + ["subBold", "subAssNormalizeSize"]).map { ($0, macDefaultSettings[$0]) }))
    }
}

/// Settings › Subtitles › Look: the looks kept by name.
struct SavedLooksPart: View {
    let model: AppModel
    @State private var naming = false
    @State private var turns = 0

    var body: some View {
        let looks = SavedLooks(model.store)
        SettingLines {
            SettingLine(id: "subtitles.looks", title: tr("Saved looks"), press: { naming = true }, step: { step(looks, $0) }) {
                SavedLooksRow(looks: looks, settings: model.settings, naming: $naming, trailing: true) { model.change($0.mapValues { $0 }) }.id(turns).frame(maxWidth: 640).layoutPriority(1)
            }
            SettingLine(id: "subtitles.reset", title: tr("Reset subtitle style to defaults"), press: { model.resetSubtitleLook(); turns += 1 }) {
                Button(tr("Reset")) { model.resetSubtitleLook(); turns += 1 }.buttonStyle(.setting)
            }
        }
    }

    /// The arrow keys go from look to look.
    private func step(_ looks: SavedLooks, _ by: Int) {
        let all = looks.all
        guard !all.isEmpty else { return }
        let now = all.firstIndex { $0.matches(model.settings) }
        model.change(all[min(max((now ?? (by > 0 ? -1 : all.count)) + by, 0), all.count - 1)].values.mapValues { $0 })
        turns += 1
    }
}

/// The face of the letters, and fonts of the viewer's own (subtitle-section.tsx `FontPicker`).
struct SubtitleFontsPart: View {
    let model: AppModel
    @State private var usable: Set<String>?
    @State private var problem: String?
    @State private var menu = MenuOpener()

    var body: some View {
        let own = SubtitleFonts.listed(model.settings), now = model.setting("subFontFamily")?.string
        let faces = SubtitleLook.fonts.map { ($0.id, tr($0.label)) } + own.map { ($0.value, $0.name) }
        let items = faces.map { f in MenuButton.MenuItem(title: f.1, on: f.0 == now) { model.change("subFontFamily", .string(f.0)) } }
        VStack(alignment: .leading, spacing: 0) {
            SettingLines {
                SettingLine(id: "subFontFamily", title: tr("Font"), desc: tr("The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit."), press: { menu.open(items) }) {
                    MenuButton(label: faces.first { $0.0 == now }?.1 ?? tr("Inter"), items: items, opener: menu)
                }
                ForEach(own) { f in
                    let broken = usable.map { !$0.contains(f.id) } ?? false
                    SettingLine(id: "subtitles.font.\(f.id)", title: f.name, desc: broken ? tr("This font did not load. Remove it and upload it again.") : nil, danger: broken,
                                press: { if !broken { model.change("subFontFamily", .string(f.value)) } }) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 18).opacity(f.value == now ? 1 : 0)
                    } control: {
                        HStack(spacing: 16) {
                            if !broken {
                                Text("Aa Bb 123").font(.custom(SubtitleLook.family(of: f.value, model.settings), fixedSize: 19)).foregroundStyle(Theme.inkMuted).lineLimit(1).id(usable == nil)
                            }
                            SettingIcon(symbol: "trash", label: tr("Remove {name}", ["name": f.name]), danger: true) { ask(f) }
                        }
                    }
                    .transition(.opacity)
                }
                SettingLine(id: "subtitles.font.add", title: tr("Upload font"), desc: "TTF, OTF, WOFF, WOFF2", press: choose) {
                    Button(tr("Upload font"), action: choose).buttonStyle(.setting)
                }
            }
            if let problem {
                Text(problem).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8).transition(.opacity)
            }
        }
        .animation(Motion.quick, value: own)
        .animation(Motion.quick, value: problem)
        .task(id: own) {
            let fonts = model.subtitleFonts
            usable = await Task.detached { fonts.register(); return fonts.usable }.value
        }
        .task(id: problem) {
            guard problem != nil, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            problem = nil
        }
    }

    private func choose() {
        // For trying it without the panel, which only the pointer reaches.
        if let path = model.environment["HARBOR_DEV_FONT"] { return add(URL(filePath: path)) }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["ttf", "otf", "woff", "woff2"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        let done: @Sendable (NSApplication.ModalResponse) -> Void = { answer in
            MainActor.assumeIsolated { if answer == .OK, let url = panel.url { add(url) } }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    private func add(_ url: URL) {
        problem = nil
        let have = model.setting(SubtitleFonts.field)?.array ?? []
        do throws(SubtitleFonts.Refused) {
            let font = try model.subtitleFonts.add(url, count: have.count)
            model.change([SubtitleFonts.field: .array(have + [.object(font)]), "subFontFamily": .string("custom:\(font["id"]?.string ?? "")")])
        } catch {
            problem = switch error {
            case .tooLarge(let mb): tr("That font is {size} MB. Max is 4 MB.", ["size": mb])
            case .unsupported(let ext): tr("Unsupported font type \".{extension}\". Use TTF, OTF, WOFF, or WOFF2.", ["extension": ext])
            case .unreadable: tr("Couldn't save that font. It may be invalid, or storage is full.")
            }
        }
    }

    private func ask(_ f: SubtitleFonts.Font) {
        model.center.confirm(tr("Delete this font?"), "\(f.name) \(tr("will be removed from Harbor. Anything you've set to use it will fall back to Inter."))", tr("Delete")) {
            var changes: [String: JSON?] = [SubtitleFonts.field: .array((model.setting(SubtitleFonts.field)?.array ?? []).filter { $0["id"]?.string != f.id })]
            if model.setting("subFontFamily")?.string == f.value { changes["subFontFamily"] = "inter" }
            model.change(changes)
            model.subtitleFonts.remove(f.id)
        }
    }
}
