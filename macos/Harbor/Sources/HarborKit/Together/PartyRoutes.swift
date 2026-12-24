/// The pages someone in a watch party can call the others to (context-menu.tsx), by the names the room knows them under.
public enum PartyRoutes {
    /// "queue" is what the room calls My Library.
    public static let named: [(kind: String, place: String, label: String)] = [
        ("home", "home", trKey("Home")), ("discover", "discover", trKey("Discover")), ("anime", "anime", trKey("Anime")),
        ("queue", "library", trKey("My Library")), ("addons", "addons", trKey("Addons")),
    ]

    public static func place(_ kind: String) -> String? { named.first { $0.kind == kind }?.place }
    public static func kind(_ place: String) -> String? { named.first { $0.place == place }?.kind }
    public static func label(_ kind: String) -> String? { named.first { $0.kind == kind }?.label }
}
