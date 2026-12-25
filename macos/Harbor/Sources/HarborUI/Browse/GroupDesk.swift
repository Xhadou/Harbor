import HarborKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The profile's groups as the pages read them, and the lists in them (my-groups-tab.tsx).
@MainActor
final class GroupDesk {
    private unowned let app: AppModel
    private var made: (from: JSON?, groups: [ListGroup])?
    private var reader: (for: String, lists: GroupLists)?

    init(app: AppModel) { self.app = app }

    /// Parsed once for each change: a group can carry half a megabyte of picture.
    var all: [ListGroup] {
        let from = app.settings?["libraryGroups"]
        if let made, made.from == from { return made.groups }
        let g = ListGroup.all(app.settings)
        made = (from, g)
        return g
    }

    var sections: [GroupSection] { GroupSection.all(app.settings) }
    /// A section goes by the name Home was given for it.
    func name(_ s: GroupSection) -> String { app.homeArrangement.renamed[s.key] ?? s.name }

    var lists: GroupLists? {
        guard let p = app.active, let b = app.browse else { return nil }
        let id = "\(p.syncId)|\(b.mdblistKey ?? "")"
        if let reader, reader.for == id { return reader.lists }
        let l = GroupLists(http: app.outside, trackers: app.trackers, profile: p.syncId, mdblistKey: b.mdblistKey)
        reader = (id, l)
        return l
    }

    func keep(_ groups: [ListGroup]) {
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { app.change("libraryGroups", .array(groups.map(\.stored))) }
        app.groupsOnHome()
    }

    func keep(_ g: ListGroup) {
        var l = all
        if let i = l.firstIndex(where: { $0.id == g.id }) { l[i] = g } else { l.append(g) }
        keep(l)
    }

    func move(_ id: String, to: Int) {
        var l = all
        guard let from = l.firstIndex(where: { $0.id == id }), from != to, l.indices.contains(to) else { return }
        l.insert(l.remove(at: from), at: to)
        keep(l)
    }

    func keep(_ s: GroupSection) {
        var l = sections
        if let i = l.firstIndex(where: { $0.id == s.id }) { l[i] = s } else { l.append(s) }
        withAnimation(Motion.quick) { app.change("libraryGroupSections", .array(l.map(\.stored))) }
        let key = s.key
        if app.homeArrangement.renamed[key] != nil {
            app.arrangeHome { doc in
                var names = doc["renamed"]?.object ?? JSON.Object()
                names[key] = nil
                doc["renamed"] = .object(names)
            }
        }
        app.groupsOnHome()
    }

    func remove(_ s: GroupSection) {
        let left = sections.filter { $0.id != s.id }.map(\.stored)
        let groups = all.map { g in var g = g; if g.section == s.id { g.section = nil }; return g }
        withAnimation(Motion.quick) { app.change(["libraryGroupSections": .array(left), "libraryGroups": .array(groups.map(\.stored))]) }
        app.groupsOnHome()
    }

    /// The groups on Home, as rows of cards that open them.
    var shelves: [ShelfRow] {
        guard app.browse?.isKid == false else { return [] }
        return groupRows(app.settings).map { r in
            ShelfRow(id: r.key, title: r.name ?? tr("My Groups"), addon: nil, type: ShelfRow.groups, items: r.groups.map { TitleRef(id: $0.id, type: ShelfRow.groups, name: $0.name) }, key: r.key)
        }
    }
}

extension ShelfRow {
    /// The type of a row whose cards are groups rather than titles.
    static let groups = "groups"
    var isGroups: Bool { type == Self.groups }
}

/// A list of a group as its pages come.
@MainActor
@Observable
final class GroupListModel {
    let address: GroupAddress
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var failure: String?
    @ObservationIgnored private var next: String?
    @ObservationIgnored private let lists: GroupLists
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ a: GroupAddress, _ lists: GroupLists) { address = a; self.lists = lists }

    func start(anew: Bool) { task?.cancel(); task = nil; next = nil; ask(nil, anew: anew) }
    func more() { if task == nil, let next, failure == nil { ask(next, anew: false) } }

    private func ask(_ from: String?, anew: Bool) {
        withAnimation(Motion.quick) { loading = true; failure = nil }
        task = Task { [weak self, lists, address] in
            do {
                let page = try await lists.page(address, from: from, anew: anew)
                guard let self, !Task.isCancelled else { return }
                var seen = Set(from == nil ? [] : items.map(\.id))
                let fresh = page.titles.map(TitleRef.init).filter { seen.insert($0.id).inserted }
                withAnimation(Motion.quick) { items = from == nil ? fresh : items + fresh; loading = false }
                // A site that hands out the same place again has no more to give.
                next = page.next == from ? nil : page.next
                task = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                withAnimation(Motion.quick) { loading = false; failure = (error as? GroupFailure)?.words ?? trKey("Could not load this list.") }
                task = nil
            }
        }
    }
}

struct GroupDraft: Identifiable {
    let id = UUID()
    var of: ListGroup?
    var name = ""
    var image: String?
    var hidesName = false
    var section: String?

    init() {}
    init(_ g: ListGroup) { of = g; name = g.name; image = g.image; hidesName = g.hidesName; section = g.section }
}

struct ListDraft: Identifiable {
    var id = UUID().uuidString.lowercased()
    var name = ""
    var url = ""
    init() {}
    init(_ l: GroupList) { id = l.id; name = l.name; url = l.address.url }
}

/// A picture from a file, made small enough to be kept in the settings.
enum GroupArt {
    struct Failure: Error { let words: String }

    @concurrent static func address(_ file: URL) async -> Result<String, Failure> {
        let held = file.startAccessingSecurityScopedResource()
        defer { if held { file.stopAccessingSecurityScopedResource() } }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= 10 << 20 else { return .failure(Failure(words: trKey("Choose a PNG, JPEG, or WebP image under 10 MB."))) }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return .failure(Failure(words: trKey("Could not read this image.")))
        }
        // Only a PNG keeps what is clear in the picture clear.
        let clear = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        for type in clear ? [UTType.png, .jpeg] : [.jpeg] {
            let out = NSMutableData()
            guard let d = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(d) else { continue }
            let made = "data:image/\(type == .png ? "png" : "jpeg");base64," + (out as Data).base64EncodedString()
            if ListGroup.fits(image: made) { return .success(made) }
        }
        return .failure(Failure(words: trKey("This image is too large. Choose a smaller image.")))
    }
}
