import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Adding a playlist or changing one: by its address, by the provider's sign-in, from a file on
/// this Mac, or only a guide.
struct PlaylistFormView: View {
    let live: LiveModel
    @State var draft: PlaylistDraft
    /// On the empty page, where there is nothing to go back to.
    var inPage = false
    let close: () -> Void
    @State private var kind = Kind.m3u
    @State private var file: URL?
    @State private var problem: LiveFailure?
    @State private var busy = false
    @FocusState private var focus: Field?

    enum Kind: Hashable { case m3u, xtream, file, epg }
    private enum Field { case name, url, epg, server, user, password }

    private static let kinds: [(Kind, String, String)] = [
        (.m3u, trKey("M3U playlist"), trKey("Direct .m3u or get.php URL with credentials baked in.")),
        (.xtream, trKey("Xtream codes"), trKey("Server URL plus username and password.")),
        (.file, trKey("From a file"), trKey("An .m3u file on this Mac. It stays on this Mac.")),
        (.epg, trKey("EPG / XMLTV only"), trKey("Standalone guide source to attach to existing playlists.")),
    ]

    private var name: String { draft.form.name.trimmingCharacters(in: .whitespaces) }
    private var valid: Bool {
        func web(_ s: String) -> Bool { LiveAddress.isWeb(s.trimmingCharacters(in: .whitespaces)) }
        let f = draft.form
        return switch kind {
        case .m3u: web(f.url) && (f.epgUrl.isEmpty || web(f.epgUrl))
        case .xtream: web(f.server) && !f.username.trimmingCharacters(in: .whitespaces).isEmpty && !f.password.isEmpty && (f.epgUrl.isEmpty || web(f.epgUrl))
        case .epg: web(f.epgUrl)
        case .file: file != nil || draft.of?.isLocal == true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !inPage { Text(draft.of == nil ? tr("Add a playlist") : tr("Edit playlist")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink) }
            if draft.of?.isLocal != true {
                VStack(alignment: .leading, spacing: 10) {
                    PillPicker(Self.kinds.filter { draft.of == nil || $0.0 != .file }.map { ($0.0, tr($0.1)) }, value: $kind)
                    Text(tr(Self.kinds.first { $0.0 == kind }!.2)).font(Typeface.small).foregroundStyle(Theme.inkMuted).id(kind).transition(.opacity)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                field(tr("Display name"), $draft.form.name, .name, hint: placeholder)
                switch kind {
                case .m3u:
                    field(tr("Playlist URL"), $draft.form.url, .url, hint: "https://example.com/playlist.m3u")
                    field(tr("EPG URL (optional)"), $draft.form.epgUrl, .epg, hint: "https://example.com/epg.xml")
                case .xtream:
                    field(tr("Server URL"), $draft.form.server, .server, hint: "https://example-iptv.com:8080")
                    HStack(spacing: 12) {
                        field(tr("Username"), $draft.form.username, .user)
                        field(tr("Password"), $draft.form.password, .password, secure: true)
                    }
                    field(tr("EPG URL (optional)"), $draft.form.epgUrl, .epg, hint: "https://example.com/epg.xml")
                case .epg:
                    field(tr("EPG / XMLTV URL"), $draft.form.epgUrl, .epg, hint: "https://example.com/epg.xml")
                case .file:
                    if draft.of == nil {
                        HStack(spacing: 12) {
                            Button(tr("Choose a file"), action: choose).buttonStyle(PillButton(large: true))
                            if let file { Text(verbatim: file.lastPathComponent).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1).truncationMode(.middle).transition(.opacity) }
                        }
                    }
                }
            }
            if kind != .file { Text(tr("Your sign-in is kept sealed in your Harbor account and is only ever sent to your provider.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true) }
            if let problem { Text(tr(LiveTrouble(problem).hint)).font(Typeface.body).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack {
                Spacer()
                if !inPage { Button(tr("Cancel"), action: close).buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction) }
                Button(draft.of == nil ? inPage ? tr("Save and continue") : tr("Add") : tr("Save"), action: save)
                    .buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction).disabled(!valid || busy).opacity(valid && !busy ? 1 : 0.45)
            }
        }
        .animation(Motion.quick, value: kind)
        .animation(Motion.quick, value: problem)
        .animation(Motion.quick, value: file)
        .animation(Motion.quick, value: valid)
        .onAppear {
            if let s = draft.of { kind = s.isLocal ? .file : s.kind == .xtream ? .xtream : s.kind == .epg ? .epg : .m3u }
            focus = draft.of == nil ? .url : .name
        }
        .onChange(of: kind) { problem = nil; focus = kind == .m3u ? .url : kind == .xtream ? .server : kind == .epg ? .epg : .name }
        .dropDestination(for: URL.self) { urls, _ in
            guard draft.of == nil, let u = urls.first(where: \.isFileURL) else { return false }
            kind = .file; file = u
            return true
        }
    }

    private var placeholder: String {
        switch kind {
        case .xtream: tr("Xtream provider")
        case .epg: tr("EPG source")
        case .file: file?.deletingPathExtension().lastPathComponent ?? tr("My playlist")
        case .m3u: tr("My playlist")
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ f: Field, hint: String = "", secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Typeface.small).foregroundStyle(Theme.inkMuted)
            Group {
                if secure { SecureField("", text: text, prompt: Text(verbatim: hint)) } else { TextField("", text: text, prompt: Text(verbatim: hint).foregroundStyle(Theme.inkSubtle)) }
            }
            .textFieldStyle(.plain).fieldSide()
            .tint(Theme.ink)
            .font(.system(size: 14))
            .lineLimit(1)
            .focused($focus, equals: f)
            .onSubmit(save)
            .padding(.horizontal, 14).frame(height: 38)
            .background(focus == f ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
            .animation(Motion.quick, value: focus)
            .accessibilityLabel(label)
        }
    }

    private func choose() {
        if let test = HarborEnvironment.current["HARBOR_DEV_PLAYLIST_FILE"] { file = URL(filePath: test); return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["m3u", "m3u8"].compactMap { UTType(filenameExtension: $0) } + [.plainText]
        panel.allowsMultipleSelection = false
        panel.begin { if $0 == .OK { file = panel.url } }
    }

    private func save() {
        guard valid, !busy else { return }
        var f = draft.form
        f.name = name.isEmpty ? placeholder : name
        f.url = f.url.trimmingCharacters(in: .whitespacesAndNewlines); f.epgUrl = f.epgUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        f.server = f.server.trimmingCharacters(in: .whitespacesAndNewlines); f.username = f.username.trimmingCharacters(in: .whitespacesAndNewlines)
        f.kind = kind == .xtream ? .xtream : kind == .epg ? .epg : .m3u
        if let old = draft.of { live.save(f, over: old); return close() }
        guard kind == .file, let file else { live.add(f); return close() }
        busy = true
        Task {
            problem = await live.add(file: file, name: f.name)
            busy = false
            if problem == nil { close() }
        }
    }
}

/// Live TV before there is a playlist (playlist-empty.tsx).
struct PlaylistWelcome: View {
    let live: LiveModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Connect your provider.")).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(tr("Live TV shows the channels of a playlist you bring: from your provider, your own server, or a file.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                if live.app.active?.isPrimary == false { SharedChoice(model: live.app, live: live) }
                PlaylistFormView(live: live, draft: PlaylistDraft(), inPage: true) {}
                    .padding(26)
                    .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, Theme.pageInset)
            .frame(maxWidth: .infinity)
            .padding(.top, 96).padding(.bottom, 72)
        }
        .transition(.opacity)
    }
}

/// The playlists: which one is shown, and what can be done with each (source-picker.tsx).
struct PlaylistMenu: View {
    let live: LiveModel
    @State private var over = false

    var body: some View {
        PanelMenu {
            ForEach(live.sources) { s in
                Toggle(s.name, isOn: Binding(get: { s.id == live.activeId }, set: { _ in live.select(s.id) }))
            }
            if let s = live.active, !live.borrowed || s.isLocal { PanelRule(); PlaylistEdits(live: live, source: s) }
            let others = live.sources.filter { $0.id != live.activeId && (!live.borrowed || $0.isLocal) }
            if !others.isEmpty { PanelMenu(tr("Manage")) { ForEach(others) { s in PanelMenu(s.name) { PlaylistEdits(live: live, source: s) } } } }
            if !live.borrowed {
                PanelRule()
                Button(tr("Add another playlist"), systemImage: "plus") { live.form = PlaylistDraft() }
            }
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: live.active?.name ?? tr("No playlist")).lineLimit(1).frame(maxWidth: 220)
                if let n = live.lineup?.channels.count { Text(verbatim: n.formatted()).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background(over ? Theme.fillHover : Theme.fill, in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .accessibilityLabel(tr("Playlist"))
    }

}

/// What can be done with one playlist, in the menus of both pages.
struct PlaylistEdits: View {
    let live: LiveModel
    let source: PlaylistSource

    var body: some View {
        let s = source
        let locked = live.borrowed && !s.isLocal
        if !locked {
            Button(tr("Edit"), systemImage: "pencil") { live.form = PlaylistDraft(form: PlaylistForm(s), of: s) }
            if live.sources.count > 1 {
                Button(tr("Move to top"), systemImage: "arrow.up.to.line") { live.move(s, by: nil) }.disabled(!live.canMove(s, by: -1))
                Button(tr("Move up"), systemImage: "arrow.up") { live.move(s, by: -1) }.disabled(!live.canMove(s, by: -1))
                Button(tr("Move down"), systemImage: "arrow.down") { live.move(s, by: 1) }.disabled(!live.canMove(s, by: 1))
            }
            if !s.isLocal {
                Button(tr("Copy URL"), systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(s.kind == .epg ? s.epgUrl ?? s.url : s.url, forType: .string)
                    live.app.say(tr("Copied to clipboard"), "doc.on.doc")
                }
            }
        }
        if s.id == live.activeId, live.playlist?.channels.isEmpty == false, !locked { Button(tr("Export as .m3u"), systemImage: "square.and.arrow.up") { live.export() } }
        if !locked { Button(tr("Delete"), systemImage: "trash", role: .destructive) { live.removing = s } }
    }
}

/// The form and the question before a playlist goes, over the page.
struct PlaylistSheets: ViewModifier {
    @Bindable var live: LiveModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $live.form) { d in
                PlaylistFormView(live: live, draft: d) { live.form = nil }.padding(28).frame(width: 560).background(Theme.surface).panelHost()
            }
            .asks($live.removing, on: live.app.desk, title: { tr("Remove playlist \"{name}\"?", ["name": $0.name]) }, text: { _ in tr("Its favorites and what you watched from it are removed too.") }, action: { _ in tr("Delete") }, go: { live.remove($0) })
    }
}
