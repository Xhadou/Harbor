import AppKit
import HarborKit
import ImageIO
import SwiftUI

// Rows of folders the profile brought to Home, and the page a folder opens
// (custom-sources-row.tsx, source-folder-card.tsx, folder-hub.tsx, add-source-modal.tsx).

extension ShelfRow {
    /// The type of a row whose cards are folders.
    static let folders = "folders"
    var isFolders: Bool { type == Self.folders }
    var isTitles: Bool { !isGroups && !isFolders }
}

extension AppModel {
    func sourceShelves() -> [ShelfRow] {
        guard browse?.isKid == false else { return [] }
        return homeArrangement.sources.map { s in
            ShelfRow(id: s.key, title: s.title, addon: nil, type: ShelfRow.folders, items: s.folders.map { TitleRef(id: $0.id, type: ShelfRow.folders, name: $0.title) }, key: s.key)
        }
    }

    func folder(_ source: String, _ id: String) -> SourceFolder? { homeArrangement.sources.first { $0.id == source }?.folders.first { $0.id == id } }

    /// What a folder's list is called: the addon's own name for its catalogue, where that is known.
    func name(_ s: SourceFolder.Source, in f: SourceFolder) -> String {
        if case .catalogue(let addon, let type, let id) = s.list, let c = AddonCatalogue.of(browse?.descriptors ?? []).first(where: { $0.addonId == addon && $0.type == type && $0.catalogId == id }) { return c.name }
        return s.title ?? f.title
    }

    fileprivate func grid(_ s: SourceFolder.Source) -> GridModel? {
        guard let b = browse, let p = active, let g = b.browsing.grid(of: s, addons: b.descriptors, trackers: trackers, profile: p.syncId) else { return nil }
        return GridModel(g)
    }

    /// Several lists have a page with all of them; one opens at once, or it is said what it needs.
    func open(_ f: SourceFolder, of source: String, from rect: CGRect?) {
        let all = f.sources, origin = rect.map { PageOrigin(rect: $0, art: f.cover, aspect: f.isPoster ? 1.5 : 9 / 16) }
        if browse?.hasKey == false, all.allSatisfy(\.list.needsKey) {
            return tell(tr("Missing TMDB Key"), tr("This section relies on TMDB discovery features.") + "\n\n" + tr("Please add your TMDB API key in the Library & Metadata settings to view this folder."))
        }
        guard all.count == 1 else { return open(.folder(source, f.id), from: origin) }
        if case .catalogue(let addon, _, _) = all[0].list, browse?.descriptors.contains(where: { $0["manifest"]?["id"]?.string == addon }) == false {
            return tell(tr("Addon not installed"), tr("This section depends on the addon") + " " + addon + ".\n\n" + tr("You must install this addon in your Stremio account first so Harbor can fetch its works."))
        }
        open(.folderList(source, f.id, all[0].id), from: origin)
    }

    private func tell(_ title: String, _ text: String) { desk.ask { close in ToldDialog(title: title, text: text, close: close) } }

    func askForSource() { desk.ask { [self] close in AddSourceDialog(model: self, close: close) } }
    func dress(_ f: SourceFolder, of source: String) { desk.ask { [self] close in FolderLookDialog(model: self, source: source, folder: f, close: close) } }
}

/// Something said, with nothing to choose.
private struct ToldDialog: View {
    let title: String
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DialogText(title: title, text: text)
            HStack { Spacer(); Button(tr("OK"), action: close).buttonStyle(.settingMain).keyboardShortcut(.defaultAction) }
        }
        .frame(width: 400)
    }
}

// MARK: The row

struct FoldersRow: View {
    let model: AppModel
    let nav: CardNav
    let row: ShelfRow
    let sizes: CardSizes

    var body: some View {
        if let source = model.homeArrangement.sources.first(where: { $0.key == row.id }) {
            let poster = source.folders.first?.isPoster == true, width = poster ? sizes.poster : sizes.wide, height = poster ? width * 1.5 : (width * 9 / 16).rounded()
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: row.title)
                Strip(row: row.id, items: source.folders, nav: nav, cell: width, height: height) { f, rect in model.open(f, of: source.id, from: rect) } card: { f, _, lit in
                    FolderCard(folder: f, width: width, height: height, lit: lit, dress: model.arranging ? { model.dress(f, of: source.id) } : nil)
                        .contextMenu {
                            Button(tr("Open"), systemImage: "folder") { model.open(f, of: source.id, from: nil) }
                            Button(tr("Edit Folder Images"), systemImage: "pencil") { model.dress(f, of: source.id) }
                        }
                }
            }
            .id(row.id)
            .transition(.opacity)
        }
    }
}

private struct FolderCard: View {
    let folder: SourceFolder
    let width: CGFloat
    let height: CGFloat
    let lit: Bool
    let dress: (() -> Void)?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.elevated
            if let art = folder.cover ?? folder.moving { CardPicture(art, width: width, height: height).frame(width: width, height: height) }
            if lit, let moving = folder.moving { MovingCover(address: moving).frame(width: width, height: height).transition(.opacity) }
            if !folder.hidesTitle {
                LinearGradient(colors: [.black.opacity(0.82), .black.opacity(0.28), .clear], startPoint: .bottom, endPoint: .top)
                Text(folder.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).lineLimit(2).padding(14)
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topTrailing) {
            if let dress {
                Button(action: dress) {
                    Image(systemName: "pencil").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(.black.opacity(0.6), in: .circle).contentShape(Circle())
                }
                .buttonStyle(.plain).help(tr("Edit Folder Images")).accessibilityLabel(tr("Edit Folder Images")).padding(10).transition(.opacity)
            }
        }
        .animation(Motion.quick, value: lit)
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(folder.title)
    }
}

/// A picture that moves, from an address, filling its frame. Its frames are read as they are shown.
private struct MovingCover: View {
    let address: String
    @State private var data: Data?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack { if let data { Reel(data: data).transition(.opacity) } }
            .task(id: address) {
                guard !still, let u = URL(string: address), u.scheme == "https" || u.scheme == "http", let got = await Self.kept.data(u), !Task.isCancelled else { return }
                withAnimation(Motion.quick) { data = got }
            }
            .allowsHitTesting(false)
    }

    private static let kept = Kept()
    private actor Kept {
        private let session: URLSession = {
            let c = URLSessionConfiguration.ephemeral
            c.urlCache = URLCache(memoryCapacity: 24 << 20, diskCapacity: 0)
            c.timeoutIntervalForRequest = 20
            return URLSession(configuration: c)
        }()
        func data(_ u: URL) async -> Data? {
            guard let (d, r) = try? await session.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200, d.count < 24 << 20 else { return nil }
            return d
        }
    }

    private struct Reel: NSViewRepresentable {
        let data: Data
        final class Turn { var over = false }
        func makeCoordinator() -> Turn { Turn() }
        func makeNSView(context: Context) -> NSView {
            let v = NSView(), layer = CALayer(), turn = context.coordinator
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            v.layer = layer
            v.wantsLayer = true
            CGAnimateImageDataWithBlock(data as CFData, nil) { _, image, stop in
                if turn.over { stop.pointee = true; return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contents = image
                CATransaction.commit()
            }
            return v
        }
        func updateNSView(_ v: NSView, context: Context) {}
        static func dismantleNSView(_ v: NSView, coordinator: Turn) { coordinator.over = true }
    }
}

// MARK: Bringing one

private struct AddSourceDialog: View {
    let model: AppModel
    let close: () -> Void
    @State private var pasted = false
    @State private var address = ""
    @State private var text = ""
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Add Custom Source"), text: tr("Provide a JSON link or paste it directly."))
            PillPicker([(false, tr("JSON URL")), (true, tr("Paste JSON"))], value: $pasted)
            ZStack(alignment: .top) {
                if pasted {
                    TextEditor(text: $text).font(.system(size: 12, design: .monospaced)).scrollContentBackground(.hidden).focused($focused)
                        .environment(\.layoutDirection, .leftToRight).padding(10).frame(height: 150)
                        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius)).transition(.opacity)
                } else {
                    SettingField(placeholder: "https://example.com/sources.json", text: $address, width: 420, focus: $focused, submit: send).environment(\.layoutDirection, .leftToRight).transition(.opacity)
                }
            }
            if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Loading...") : tr("Add Source"), action: send).buttonStyle(.settingMain).disabled(busy)
            }
        }
        .frame(width: 420)
        .animation(Motion.quick, value: pasted)
        .animation(Motion.quick, value: problem)
        .task(id: pasted) { problem = nil; focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func send() {
        guard !busy else { return }
        problem = nil
        let typed = (pasted ? text : address).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { problem = pasted ? tr("JSON cannot be empty") : tr("URL cannot be empty"); return }
        if pasted { return take(typed) }
        guard let u = URLComponents(string: typed), u.scheme?.lowercased() == "https" || u.scheme?.lowercased() == "http", u.host?.isEmpty == false else { problem = tr("Failed to fetch JSON"); return }
        busy = true
        Task {
            let r = try? await model.outside.send(HTTPRequest("GET", typed))
            busy = false
            if let r, r.ok { take(r.text) } else { problem = tr("Failed to fetch JSON") }
        }
    }

    private func take(_ file: String) {
        let rows = SourceRow.read(file)
        guard !rows.isEmpty else { problem = tr("Invalid SourceRow JSON format"); return }
        model.arrangeHome { $0 = HomeArrangement.add($0, rows) }
        close()
    }
}

private struct FolderLookDialog: View {
    let model: AppModel
    let source: String
    let folder: SourceFolder
    let close: () -> Void
    @State private var cover = ""
    @State private var moving = ""
    @State private var grid = false
    @FocusState private var first: Bool
    @FocusState private var second: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Edit Folder Images"))
            part(tr("Cover Image URL")) { SettingField(placeholder: "https://example.com/image.png", text: $cover, width: 420, focus: $first, submit: save).environment(\.layoutDirection, .leftToRight) }
            part(tr("Focus GIF URL")) { SettingField(placeholder: "https://example.com/animation.gif", text: $moving, width: 420, focus: $second, submit: save).environment(\.layoutDirection, .leftToRight) }
            part(tr("Layout Style")) { PillPicker([(false, tr("Classic")), (true, tr("Grid"))], value: $grid) }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("common.save"), action: save).buttonStyle(.settingMain)
            }
        }
        .frame(width: 420)
        .onAppear { cover = folder.cover ?? ""; moving = folder.moving ?? ""; grid = folder.isGrid }
    }

    private func part(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
            control()
        }
    }

    private func save() {
        let source = source, id = folder.id, cover = cover, moving = moving, grid = grid
        model.arrangeHome { $0 = HomeArrangement.dress($0, source: source, folder: id, cover: cover, moving: moving, grid: grid) }
        close()
    }
}

// MARK: A folder's page

struct FolderScreen: View {
    let model: AppModel
    let session: BrowseSession
    let source: String
    let id: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @State private var grids: [String: GridModel] = [:]
    @State private var open: String?
    @FocusState private var focused: Bool

    private var folder: SourceFolder? { model.folder(source, id) }
    private var lists: [SourceFolder.Source] { folder?.sources.filter { $0.list != .unknown } ?? [] }
    private var picked: String { open ?? lists.first?.id ?? "" }

    var body: some View {
        // Read here: what only the page's inside read would go unseen as it fills.
        let grids = grids
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: lines) { sizes in
            let _ = (shape.columns = sizes.columns)
            if let f = folder {
                PageHeading(title: f.title, under: true) { layouts(f) }
                    .padding(.bottom, 30)
                    .background(alignment: .top) { backdrop(f) }
                Group {
                    if lists.isEmpty || lists.allSatisfy({ grids[$0.id].map { $0.items.isEmpty && ($0.done || $0.failure != nil) } ?? !grids.isEmpty }) {
                        if let why = grids.values.compactMap(\.failure).first { FailureNote(why: why, model: model) { grids.values.forEach { $0.more() } } } else { PageNote(symbol: "folder", title: tr("Nothing here yet!"), text: "") }
                    } else if f.isGrid { whole(f, grids, sizes) } else { rows(f, grids, sizes) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: folder?.isGrid)
        .onAppear {
            nav.onDwell = { c in if let t = self.grids[c.row == "grid" ? picked : c.row]?.items.first(where: { $0.id == c.item }) { session.rested(on: t) } }
            guard self.grids.isEmpty else { return }
            for s in lists { self.grids[s.id] = model.grid(s) }
            for g in self.grids.values { g.more() }
        }
    }

    private func lines() -> [CardNav.Line] {
        guard folder?.isGrid == true else { return lists.map { .init(row: $0.id, items: grids[$0.id]?.items.map(\.id) ?? []) } }
        return [.init(row: "grid", items: grids[picked]?.items.map(\.id) ?? [], columns: shape.columns)]
    }

    private func rows(_ f: SourceFolder, _ grids: [String: GridModel], _ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 44) {
            ForEach(Array(lists.enumerated()), id: \.element.id) { i, s in
                if let g = grids[s.id] {
                    if !g.items.isEmpty {
                        TitleRow(model: model, session: session, nav: nav, row: s.id, title: model.name(s, in: f), items: g.items, sizes: sizes, first: i < 2, all: { model.open(.folderList(source, id, s.id)) }, more: g.done ? nil : { g.more() })
                    } else if !g.done, g.failure == nil { RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5).transition(.opacity) }
                }
            }
        }
    }

    @ViewBuilder private func whole(_ f: SourceFolder, _ grids: [String: GridModel], _ sizes: CardSizes) -> some View {
        if lists.count > 1 {
            ScrollView(.horizontal) {
                PillPicker(lists.map { ($0.id, model.name($0, in: f)) }, value: Binding { picked } set: { open = $0 }).padding(.horizontal, Theme.pageInset)
            }
            .scrollIndicators(.never).followsPick().padding(.bottom, 26)
        }
        if let g = grids[picked] {
            if g.done, g.items.isEmpty { PageNote(symbol: "folder", title: tr("Nothing here yet!"), text: "") } else if let why = g.failure, g.items.isEmpty { FailureNote(why: why, model: model, retry: g.more) } else {
                TitleGridView(model: model, session: session, nav: nav, row: "grid", items: g.items, sizes: sizes, loading: !g.done, more: g.more).id(picked).transition(.opacity)
            }
        } else { PageNote(symbol: "folder", title: tr("Nothing here yet!"), text: "") }
    }

    private func layouts(_ f: SourceFolder) -> some View {
        let source = source, id = id
        return HStack(spacing: 8) {
            ForEach([false, true], id: \.self) { grid in
                Button { model.arrangeHome { $0 = HomeArrangement.lay($0, source: source, folder: id, grid: grid) } } label: { Image(systemName: grid ? "square.grid.3x3" : "list.bullet") }
                    .buttonStyle(PillButton(on: f.isGrid == grid, large: true))
                    .help(grid ? tr("Grid layout") : tr("Classic layout")).accessibilityLabel(grid ? tr("Grid layout") : tr("Classic layout"))
                    .accessibilityAddTraits(f.isGrid == grid ? .isSelected : [])
            }
        }
    }

    /// The folder's picture, faint and out of focus behind the page's top.
    @ViewBuilder private func backdrop(_ f: SourceFolder) -> some View {
        if let art = f.cover ?? f.moving {
            CardPicture(art, width: 320, height: 180)
                .frame(minWidth: 0, maxWidth: .infinity).frame(height: 560)
                .clipped().saturation(1.5).blur(radius: 60).opacity(0.28)
                .mask(LinearGradient(colors: [.black, .black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        }
    }
}

/// One list of a folder in full.
struct FolderListScreen: View {
    let model: AppModel
    let session: BrowseSession
    let source: String
    let folder: String
    let list: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @State private var grid: GridModel?
    @FocusState private var focused: Bool

    var body: some View {
        let grid = grid, f = model.folder(source, folder), s = f?.sources.first { $0.id == list }
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "grid", items: grid?.items.map(\.id) ?? [], columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            if let f, let s { PageHeading(title: f.sources.count == 1 ? f.title : model.name(s, in: f), under: true).padding(.bottom, 28) }
            if let grid {
                if let why = grid.failure, grid.items.isEmpty { FailureNote(why: why, model: model, retry: grid.more) } else if grid.done, grid.items.isEmpty {
                    PageNote(symbol: "folder", title: tr("Nothing here yet!"), text: "")
                } else {
                    TitleGridView(model: model, session: session, nav: nav, row: "grid", items: grid.items, sizes: sizes, loading: !grid.done, more: grid.more)
                }
            }
        }
        .onAppear {
            nav.onDwell = { id in if let t = self.grid?.items.first(where: { $0.id == id.item }) { session.rested(on: t) } }
            guard self.grid == nil, let s else { return }
            self.grid = model.grid(s)
            self.grid?.more()
        }
    }
}
