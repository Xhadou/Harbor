import Foundation

// The pictures a profile can have (lib/avatars): those that come with the apps, by group and name, and the
// packs someone brought in, with the file format they are passed on in.

public struct AvatarGroup: Sendable, Identifiable {
    /// Its heading, in English.
    public let id: String
    /// Cut out: they stand on a colour of the viewer's.
    public let cutOut: Bool
    public let items: [(id: String, name: String)]
}

public enum AvatarCatalogue {
    public static func address(_ id: String) -> String { "/avatars/\(id).webp" }

    public static let groups: [AvatarGroup] = [
        AvatarGroup(id: trKey("People"), cutOut: true, items: (1...17).map { (String(format: "harbor_person_%02d", $0), "Person \($0)") }),
        AvatarGroup(id: trKey("Misc"), cutOut: false, items: [
            ("harbor_misc_01", "Dreamer"), ("harbor_misc_03", "Techie"), ("harbor_misc_04", "Zen Master"), ("harbor_misc_05", "Ninja"),
            ("harbor_misc_06", "Robot"), ("harbor_misc_08", "Wizard"),
        ]),
        AvatarGroup(id: trKey("Animals"), cutOut: false, items: [
            ("harbor_animal_01", "Brave Lion"), ("harbor_animal_02", "Cheerful Koala"), ("harbor_animal_04", "Curious Raccoon"), ("harbor_animal_05", "Friendly Bear"),
            ("harbor_animal_06", "Happy Panda"), ("harbor_animal_07", "Magic Unicorn"), ("harbor_animal_08", "Mysterious Owl"),
        ]),
        AvatarGroup(id: trKey("Outer space"), cutOut: false, items: [
            ("harbor_space_01", "Nova"), ("harbor_space_02", "Satellite"), ("harbor_space_03", "Visitor"),
        ]),
        AvatarGroup(id: trKey("Elements"), cutOut: false, items: [
            ("harbor_element_01", "Earth"), ("harbor_element_02", "Fire"), ("harbor_element_03", "Electric"), ("harbor_element_04", "Water"),
        ]),
        AvatarGroup(id: trKey("Manga"), cutOut: false, items: [
            ("eboy_manga_eyes_bw_zoomed", "Manga Boy"), ("egirl_manga_eyes_bw_zoomed_distinct", "Manga Girl"),
        ]),
        AvatarGroup(id: trKey("Kawaii"), cutOut: false, items: [
            ("harbor_kawaii_01", "Grumpy"), ("harbor_kawaii_02", "Shocked"), ("harbor_kawaii_03", "Thinking"), ("harbor_kawaii_04", "Kiss"),
            ("harbor_kawaii_05", "Crying"), ("harbor_kawaii_06", "Sly"), ("harbor_kawaii_07", "Grin"), ("harbor_kawaii_08", "Smile"),
            ("harbor_kawaii_10", "Wink"),
        ]),
        AvatarGroup(id: trKey("Cats"), cutOut: false, items: [
            ("harbor_cat_01", "Flash Tabby"), ("harbor_cat_02", "Midnight Blep"), ("harbor_cat_03", "Cloud Grump"), ("harbor_cat_04", "Tiny Headset"),
        ]),
    ]

    /// What a random pick is made from: not the cut-out ones, which need a colour first.
    public static let whole: [String] = groups.filter { !$0.cutOut }.flatMap { $0.items.map { address($0.id) } }

    public static let cutOutColour = "#e4e7ec"
    public static let cutOutColours = ["#e4e7ec", "#94a3b8", "#6b8cc4", "#4fa8a0", "#7fb069", "#e6b15a", "#e0876b", "#d98aa6", "#9a8ac4"]
}

/// A `.harbor-avatars.json` file (pack-json.ts).
public struct AvatarPackFile: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public var name: String?, data: String?, file: String?, url: String?

        /// The name it gives itself, else its file's.
        public func label(_ index: Int) -> String {
            if let own = name?.trimmed, !own.isEmpty { return own.take(40) }
            return AvatarPackFile.label(file ?? url ?? "", index)
        }
    }
    public struct Group: Sendable, Equatable { public var name: String?; public var items: [Item] }

    public struct Wrong: Error, Equatable { public let words: String }

    public static let format = 1, most = 500

    public var name: String
    public var groups: [Group]

    public init(parsing text: String) throws(Wrong) {
        guard let json = try? JSON(parsing: text) else { throw Wrong(words: trKey("That file is not valid JSON.")) }
        guard json.object != nil || json.array != nil else { throw Wrong(words: trKey("That file is not an avatar pack.")) }
        guard case .number = json["harborAvatarPack"], let version = json["harborAvatarPack"]?.double else { throw Wrong(words: trKey("Missing \"harborAvatarPack\": 1 at the top level.")) }
        guard version <= Double(Self.format) else { throw Wrong(words: trKey("This pack needs a newer version of Harbor.")) }
        var groups: [Group] = []
        let loose = Self.items(json["items"])
        if !loose.isEmpty { groups.append(Group(name: nil, items: loose)) }
        for set in json["sets"]?.array ?? [] {
            let items = Self.items(set["items"]), name = set["name"]?.string?.trimmed ?? ""
            if !items.isEmpty { groups.append(Group(name: name.isEmpty ? nil : name, items: items)) }
        }
        guard !groups.isEmpty else { throw Wrong(words: trKey("This pack has no images in it.")) }
        let own = json["name"]?.string?.trimmed ?? ""
        self.name = own.isEmpty ? "Imported pack" : own
        self.groups = groups
    }

    private static func items(_ list: JSON?) -> [Item] {
        (list?.array ?? []).compactMap { raw in
            if let text = raw.string?.trimmed {
                if text.isEmpty { return nil }
                return text.contains(/^(https?:|data:)/.ignoresCase()) ? Item(url: text) : Item(file: text)
            }
            guard let o = raw.object else { return nil }
            func word(_ k: String) -> String? { o[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
            let item = Item(name: o["name"]?.string, data: word("data"), file: word("file"), url: word("url"))
            return item.data == nil && item.file == nil && item.url == nil ? nil : item
        }
    }

    /// Where a file named in the pack lies, beside it: never outside its folder.
    public static func place(_ file: String, beside folder: URL) -> URL? {
        let parts = file.split(whereSeparator: { "/\\".contains($0) }).map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { return nil }
        let at = parts.reduce(folder) { $0.appending(path: $1) }
        return at.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") ? at : nil
    }

    /// A picture written into the pack itself.
    public static func inline(_ text: String) -> Data? {
        guard let m = text.firstMatch(of: /^data:([^,]*),/.ignoresCase()) else { return nil }
        let rest = String(text[m.range.upperBound...])
        return m.1.lowercased().hasSuffix(";base64") ? Data(base64Encoded: rest, options: .ignoreUnknownCharacters) : rest.removingPercentEncoding.map { Data($0.utf8) }
    }

    // MARK: Names

    public static func label(_ source: String, _ index: Int) -> String {
        let base = source.replacing(/[?#].*$/.dotMatchesNewlines(), with: "").replacing(/^.*[\\\/]/, with: "")
        let words = (base.removingPercentEncoding ?? base).replacing(/\.[^.]+$/, with: "").replacing(/[_-]+/, with: " ").trimmed.take(40)
        return words.isEmpty ? "Avatar \(index + 1)" : words
    }

    private static func slug(_ name: String, or none: String) -> String {
        let s = name.lowercased().replacing(/[^a-z0-9]+/, with: "-").replacing(/^-+|-+$/, with: "").take(40)
        return s.isEmpty ? none : s
    }

    /// The set a folder or a pack's group goes into.
    public static func setId(_ name: String) -> String { "set_" + slug(name, or: "set") }
    public static func fileName(_ name: String) -> String { slug(name, or: "avatar-pack") + ".harbor-avatars.json" }

    /// A set as a file others can bring in.
    public static func text(_ name: String, _ items: [(name: String, type: String, data: Data)]) -> String {
        let o: JSON.Object = [
            "harborAvatarPack": JSON(format), "name": .string(name),
            "items": .array(items.map { ["name": .string($0.name), "data": .string("data:\($0.type);base64,\($0.data.base64EncodedString())")] }),
        ]
        return JSON.object(o).serialized
    }
}
