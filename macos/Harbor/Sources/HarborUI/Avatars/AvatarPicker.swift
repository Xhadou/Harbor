import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Someone wants a picture for a profile. `worn` is marked in the grid.
struct PictureRequest: Identifiable {
    enum Pick { case bundled(String), own(Data) }

    let id = UUID()
    var worn: String?
    var kid = false
    /// The profile's colour, offered as a ground for the cut-out ones.
    var colour: String?
    let picked: (Pick) -> Void
}

extension AppModel {
    /// The one place a picture is chosen from: the apps' own, and the packs brought in on this Mac.
    func choosePicture(worn: String? = nil, kid: Bool = false, colour: String? = nil, _ picked: @escaping (PictureRequest.Pick) -> Void) {
        picturing = PictureRequest(worn: worn, kid: kid, colour: colour, picked: picked)
    }
}

private struct AvatarSection: Identifiable {
    struct Tile: Identifiable {
        enum Source { case bundled(String), pack(AvatarShelf.Item, String) }
        let id: String
        let name: String
        let source: Source
    }

    let id: String
    let label: String
    var cutOut = false
    var pack: String?
    var tiles: [Tile]
}

/// "Choose an avatar" (avatar-catalog-modal.tsx).
struct AvatarPicker: View {
    let model: AppModel
    let request: PictureRequest
    let close: () -> Void
    @State private var section = "all"
    @State private var typed = ""
    @State private var bringing = AvatarImport()
    @State private var keys = SpotKeys()
    @State private var help = false
    @State private var dropping = false
    @State private var ground: String
    @FocusState private var typing: Bool
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth
    private let shelf = AvatarShelf.shared
    private static let groundKey = "avatarGround"

    init(model: AppModel, request: PictureRequest, close: @escaping () -> Void) {
        self.model = model; self.request = request; self.close = close
        _ground = State(initialValue: model.store.string(Self.groundKey) ?? AvatarCatalogue.cutOutColour)
    }

    private var sections: [AvatarSection] {
        var all = AvatarCatalogue.groups.map { g in
            AvatarSection(id: g.id, label: tr(g.id), cutOut: g.cutOut, tiles: g.items.map { .init(id: $0.id, name: $0.name, source: .bundled(AvatarCatalogue.address($0.id))) })
        }
        if request.kid {
            all.insert(AvatarSection(id: "Kids", label: tr("Kids profile"), tiles: BundledAvatars.offered(kid: true).enumerated().map { i, a in
                .init(id: a, name: tr("Kids avatar {number}", ["number": i + 1]), source: .bundled(a))
            }), at: 0)
        }
        return all + shelf.packs.map { p in
            AvatarSection(id: p.id, label: p.id == AvatarShelf.uploads ? tr("Uploads") : p.name, pack: p.id,
                          tiles: p.items.map { .init(id: $0.id, name: $0.name, source: .pack($0, p.id)) })
        }
    }

    var body: some View {
        let sections = sections, total = sections.reduce(0) { $0 + $1.tiles.count }, narrow = windowWidth < 760
        VStack(spacing: 0) {
            head(total, narrow: narrow)
            HStack(spacing: 0) {
                AvatarRail(sections: sections.map { .init(id: $0.id, label: $0.label, count: $0.tiles.count, pack: $0.pack) }, section: section, total: total, bringing: bringing,
                           pick: { id in typed = ""; if id == AvatarShelf.uploads { bringing.badge = 0 }; withAnimation(Motion.quick) { section = id } },
                           images: images, folder: folder, packFile: packFile, export: export, remove: { shelf.remove(pack: $0) }, help: { help = true })
                    .frame(width: narrow ? 168 : 192)
                Rectangle().fill(PanelLook.edgeSoft).frame(width: 1)
                grid(sections)
            }
            .overlay { if let w = bringing.working { AvatarProgress(done: w.done, total: w.total).transition(.opacity) } }
            .overlay(alignment: .bottom) { if let p = bringing.problem { problem(p).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .animation(Motion.quick, value: bringing.problem)
            .clipped()
        }
        .background(Theme.surface)
        .overlay { if dropping { DropNote().transition(.opacity) } }
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius).strokeBorder(PanelLook.edge, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 40, y: 24)
        .dropDestination(for: URL.self) { urls, _ in
            bring(urls)
            return true
        } isTargeted: { on in withAnimation(Motion.quick) { dropping = on } }
        .overlay { if help { PackHelp { help = false }.transition(.opacity) } }
        .animation(Motion.quick, value: help)
        .focusable().focusEffectDisabled().focused($focused)
        .spotKeys(keys, start: sections.first?.tiles.first.map { "tile." + $0.id }, typing: { typing }, back: { if help { help = false } else { close() } })
        .task { await shelf.read() }
        .task(id: !typing && !PanelKeys.shared.taken) { if !typing { await claimKeys($focused, unless: { typing || PanelKeys.shared.taken }) } }
        .onChange(of: shelf.packs.map(\.id)) { _, now in if section != "all", !self.sections.contains(where: { $0.id == section }) { section = "all" } }
        .onChange(of: ground) { _, c in model.store.set(c, for: Self.groundKey) }
    }

    private func head(_ total: Int, narrow: Bool) -> some View {
        HStack(spacing: 14) {
            Text(tr("Choose an avatar")).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                Text("\(total)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                Rights()
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.inkSubtle)
                TextField(tr("Search"), text: $typed).textFieldStyle(.plain).font(.system(size: 13)).tint(Theme.ink).autocorrectionDisabled().focused($typing)
                    .onExitCommand { if typed.isEmpty { typing = false } else { typed = "" } }
                    .onKeyPress(.downArrow) { typing = false; keys.set(nil); keys.move(dx: 0, dy: 1, start: shown.first.map { "tile." + $0.id }); return .handled }
            }
            .modifier(GateWell(lit: typing)).frame(width: narrow ? 150 : 208)
            .spot("search", radius: 10) { typing = true }
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 28) }
                .buttonStyle(GateQuietStyle(corner: true)).accessibilityLabel(tr("common.close")).spot("close", press: close)
        }
        .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 14)
    }

    private var query: String { typed.trimmingCharacters(in: .whitespaces).lowercased() }
    private var shown: [AvatarSection.Tile] {
        let all = sections
        if !query.isEmpty { return all.flatMap(\.tiles).filter { $0.name.lowercased().contains(query) } }
        return section == "all" ? all.flatMap(\.tiles) : all.first { $0.id == section }?.tiles ?? []
    }

    private func grid(_ sections: [AvatarSection]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if !query.isEmpty {
                        let hits = shown, cut = Set(sections.filter(\.cutOut).flatMap { $0.tiles.map(\.id) })
                        if hits.isEmpty {
                            Text(tr("No matches.")).font(.system(size: 13.5)).foregroundStyle(Theme.inkSubtle).frame(maxWidth: .infinity).padding(.vertical, 64)
                        } else { tiles(hits, cut: cut) }
                    } else {
                        ForEach(section == "all" ? sections : sections.filter { $0.id == section }) { s in
                            VStack(alignment: .leading, spacing: 14) {
                                let ground = s.cutOut ? GroundPicker(picked: ground, own: request.colour) { c in withAnimation(Motion.quick) { self.ground = c } } : nil
                                HStack(spacing: 8) {
                                    Text(s.label).font(.system(size: 11.5, weight: .semibold)).textCase(.uppercase).tracking(1).foregroundStyle(Theme.inkMuted)
                                    Text("\(s.tiles.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                                    if windowWidth >= 1000, let ground { Spacer(minLength: 12); ground.fixedSize() }
                                }
                                if windowWidth < 1000 { ground }
                                tiles(s.tiles, cut: s.cutOut ? Set(s.tiles.map(\.id)) : [])
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 20)
                .id(query.isEmpty ? section : "search")
                .transition(.opacity)
            }
            .onAppear { keys.moved = { id in withAnimation(Motion.quick) { proxy.scrollTo(id) } } }
        }
    }

    private func tiles(_ all: [AvatarSection.Tile], cut: Set<String>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 14)], alignment: .leading, spacing: 16) {
            ForEach(all) { t in
                AvatarTile(name: t.name, image: image(t), ground: cut.contains(t.id) ? ground : nil, on: worn(t), key: "tile." + t.id,
                           press: { choose(t, cutOut: cut.contains(t.id)) }, remove: remover(t))
            }
        }
    }

    private func image(_ t: AvatarSection.Tile) -> NSImage? {
        switch t.source {
        case .bundled(let a): BundledAvatars.image(a)
        case .pack(let item, let pack): shelf.image(item, of: pack)
        }
    }

    private func worn(_ t: AvatarSection.Tile) -> Bool { if case .bundled(let a) = t.source { a == request.worn } else { false } }

    private func remover(_ t: AvatarSection.Tile) -> (() -> Void)? {
        guard case .pack(let item, let pack) = t.source else { return nil }
        return { shelf.remove(item, of: pack) }
    }

    private func choose(_ t: AvatarSection.Tile, cutOut: Bool) {
        switch t.source {
        case .bundled(let a):
            if cutOut, let flat = BundledAvatars.image(a).flatMap({ Pictures.flat($0, on: ground) }) { request.picked(.own(flat)) } else { request.picked(.bundled(a)) }
        case .pack(let item, let pack):
            guard let data = try? Data(contentsOf: AvatarShelf.file(item, of: pack)) else { return }
            request.picked(.own(data))
        }
        close()
    }

    // MARK: Bringing in

    private func bring(_ urls: [URL]) {
        let into = section
        Task {
            if urls.count == 1, urls[0].pathExtension.lowercased() == "json" { await bringing.take(pack: urls[0], in: into) } else { await bringing.take(urls, in: into) }
        }
    }

    private func images() { pickFiles(AvatarImport.types, many: true, bring) }
    private func folder() { pickFiles([.folder], bring) }
    private func packFile() { pickFiles([.json], bring) }

    private func export(_ id: String) {
        guard let pack = shelf.packs.first(where: { $0.id == id }), let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = AvatarPackFile.fileName(pack.name)
        panel.allowedContentTypes = [.json]
        Task {
            guard await panel.beginSheetModal(for: window) == .OK, let to = panel.url, let text = await shelf.text(id) else { return }
            do { try text.write(to: to, atomically: true, encoding: .utf8) } catch { bringing.problem = error.localizedDescription }
        }
    }

    private func problem(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Button(tr("common.close")) { bringing.problem = nil }.buttonStyle(ChipStyle())
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(PanelLook.edgeSoft).frame(height: 1) }
    }
}
