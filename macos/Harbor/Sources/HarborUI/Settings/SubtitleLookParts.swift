import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// The viewer's own subtitle fonts, in one folder of the app's for every profile.
    var subtitleFonts: SubtitleFonts { SubtitleFonts(folder: AppPaths.support.appending(path: "fonts", directoryHint: .isDirectory)) }

    /// The faces to choose from, with the viewer's own after the app's.
    var fontChoices: [SettingsOption] {
        SubtitleLook.fonts.map { SettingsOption(value: .string($0.id), label: $0.label) }
            + SubtitleFonts.listed(settings).map { SettingsOption(value: .string($0.value), label: $0.name, plain: true) }
    }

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
                SavedLooksRow(looks: looks, settings: model.settings, naming: $naming) { model.change($0.mapValues { $0 }) }.id(turns).frame(maxWidth: 560)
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

/// Fonts of the viewer's own (subtitle-section.tsx `FontPicker`).
struct SubtitleFontsPart: View {
    let model: AppModel
    @State private var usable: Set<String>?
    @State private var problem: String?

    var body: some View {
        let own = SubtitleFonts.listed(model.settings), now = model.setting("subFontFamily")?.string
        VStack(alignment: .leading, spacing: 0) {
            SettingLines {
                ForEach(own) { f in
                    let broken = usable.map { !$0.contains(f.id) } ?? false
                    SettingLine(id: "subtitles.font.\(f.id)", title: f.name, desc: broken ? tr("This font did not load. Remove it and upload it again.") : nil, danger: broken,
                                press: { if !broken { model.change("subFontFamily", .string(f.value)) } }) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 18).opacity(f.value == now ? 1 : 0)
                    } control: {
                        HStack(spacing: 16) {
                            if !broken {
                                Text("Aa Bb 123").font(.custom(SubtitleLook.family(of: f.value, model.settings), fixedSize: 19)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                            }
                            SettingIcon(symbol: "trash", label: tr("Remove {name}", ["name": f.name]), danger: true) { ask(f) }
                        }
                    }
                    .transition(.opacity)
                }
                SettingLine(id: "subtitles.font.add", title: tr("Upload font"), desc: tr("The typeface subtitles are drawn in. Add your own TTF, OTF or WOFF file if none of these suit."), press: choose) {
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
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["ttf", "otf", "woff", "woff2"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { add(url) }
        }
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
