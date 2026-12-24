import HarborKit
import SwiftUI

/// How the files of a folder become titles: by their names, or by the notes beside them (local-import-modal.tsx).
struct ImportDialog: View {
    let notes: Int
    let close: () -> Void
    let pick: (FileMatching.Mode) -> Void

    var body: some View {
        Chooser(title: tr("How should we import this folder?"),
                note: notes == 0 ? tr("No .nfo files detected. TMDB matching is recommended.") : notes == 1 ? tr("Found {n} .nfo file in this folder.", ["n": 1]) : tr("Found {n} .nfo files in this folder.", ["n": notes]),
                sections: [ChoiceSection(id: "how", choices: [
                    choice(.tmdb, "sparkles", tr("Match with TMDB"), tr("Identify every file by its name and pull fresh titles and artwork from TMDB.")),
                    choice(.nfo, "doc.text", tr("Import from .nfo files"), notes == 0 ? tr("No .nfo files here") : tr("Read titles, ids, and any poster/logo/backdrop already saved next to your files. Missing images are filled from TMDB.")),
                ])], first: notes > 0 ? "nfo" : "tmdb", width: 460, close: close) { EmptyView() }
    }

    private func choice(_ mode: FileMatching.Mode, _ symbol: String, _ title: String, _ text: String?) -> Choice {
        Choice(id: mode.rawValue, enabled: mode == .tmdb || notes > 0, press: { pick(mode) }) { lit in
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.elevated, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    if let text { Text(text).font(Typeface.small).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                PlayMark(lit: lit, symbol: "chevron.forward")
            }
        }
    }
}

/// The folders the files came from (folders-modal.tsx).
struct FoldersDialog: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        let folders = model.local.library.folders
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Your folders"), text: tr("Folders Harbor imported your movies and shows from. Rescan to pick up new files."))
            ScrollView(.vertical) {
                VStack(spacing: 4) { ForEach(folders) { row($0) } }
            }
            .frame(height: min(CGFloat(max(folders.count, 1)) * 62, 380))
            HStack(spacing: 10) {
                Button(tr("Add folder")) { close(); model.addFolder() }.buttonStyle(.setting)
                Spacer()
                Button(tr("Done"), action: close).buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 560)
        .onChange(of: folders.isEmpty) { _, none in if none { close() } }
    }

    private func row(_ f: LocalLibrary.Folder) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "folder").font(.system(size: 15)).foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.elevated, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(f.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(f.path).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle).help(f.path)
            }
            Spacer(minLength: 8)
            Text(f.count == 1 ? tr("1 file") : tr("{n} files", ["n": f.count])).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkMuted).fixedSize()
            HStack(spacing: 2) {
                SettingIcon(symbol: "arrow.clockwise", label: tr("Rescan")) { close(); model.readFolder(f.path, restoring: false) }.disabled(model.local.step != nil)
                SettingIcon(symbol: "trash", label: tr("Remove folder"), danger: true) { model.removeFolder(f) }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 58)
    }
}
