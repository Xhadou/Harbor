import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// A collection being made or changed. Nothing is written until it is saved.
public struct CollectionDraft: Identifiable, Hashable, Sendable {
    public let id = UUID()
    var of: String?
    /// The title it was begun with, from that title's menu.
    var adding: TitleRef?
    var held = Held()

    /// What Save writes; anything else in it isn't a change.
    struct Held: Hashable, Sendable {
        var name = ""
        var about = ""
        var tags: [String] = []
        var numbered = false
        var cover: String?
        var background: String?
        var pages: Set<CollectionRows.Page> = []
        var items: [TitleCollection.Item] = []
    }

    init(adding: TitleRef? = nil) { self.adding = adding; held.items = adding.map { [.init(ref: $0)] } ?? [] }

    init(_ c: TitleCollection, pages: Set<CollectionRows.Page>) {
        of = c.id
        held = Held(name: c.name, about: c.description ?? "", tags: c.tags, numbered: c.numbered, cover: c.coverImage, background: c.bgImage, pages: pages, items: c.items)
    }
}
