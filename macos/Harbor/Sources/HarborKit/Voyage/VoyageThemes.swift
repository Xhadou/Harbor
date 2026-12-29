import Foundation

/// A direction a voyage sails in (voyage/themes.ts): what its films are, and some that belong to it.
public struct VoyageTheme: Hashable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var tagline: String
    /// Cinemeta's name for it; none goes anywhere.
    public var genre: String?
    /// As the current app writes it down, `oklch()`.
    public var accent: String
    public var backdrop: String
    var seeds: [String]

    private init(_ id: String, _ label: String, _ tagline: String, _ genre: String?, _ accent: String, _ seeds: String) {
        self.id = id; self.label = label; self.tagline = tagline; self.genre = genre; self.accent = "oklch(\(accent))"
        self.seeds = seeds.split(separator: " ").map { "tt\($0)" }
        backdrop = "https://images.metahub.space/background/medium/\(self.seeds[0])/img"
    }

    public static func named(_ id: String) -> VoyageTheme? { all.first { $0.id == id } }

    public static let all: [VoyageTheme] = [
        VoyageTheme("heist", trKey("The Heist Line"), trKey("Crews, cons, and one last job."), "Crime", "0.72 0.13 45",
                    "0240772 0113277 0840361 0454848 0105236 0208092 0120735 3890160 5439796 0317740 0264464 0099685 0407887 0780504 1670345 0361748"),
        VoyageTheme("dark", trKey("Into the Dark"), trKey("Slow dread and sharp scares."), "Horror", "0.6 0.15 25",
                    "1457767 0084787 7784604 0081505 5052448 6644200 3235888 4263482 0078748 1922777 2321549 8772262 0289043 0070047 0077651 5700672"),
        VoyageTheme("laugh", trKey("Laugh It Off"), trKey("Nothing heavy. Just good company."), "Comedy", "0.82 0.14 90",
                    "0829482 0462538 0357413 0838283 0425112 0365748 2278388 0107048 0080339 0118715 1478338 1232829 0942385 0332379 0071853 0109686 0151804 0443453"),
        VoyageTheme("edge", trKey("Edge of the Seat"), trKey("Momentum that never lets up."), "Thriller", "0.7 0.14 260",
                    "3397884 1392214 2872718 2267998 0477348 0443706 0114369 0102926 5727208 6751668 0364569 0482571 1130884 0369339 5362988 0167404"),
        VoyageTheme("tears", trKey("Tears at Sea"), trKey("Stories that stay with you."), "Drama", "0.68 0.1 200",
                    "0111161 4034228 4975722 0095327 0108052 0120689 0109830 0268978 3170832 7653254 0118799 0097165 0180093 1120985 5726616 2582802"),
        VoyageTheme("uncharted", trKey("Uncharted Waters"), trKey("No map. Trust the current."), nil, "0.78 0.13 160",
                    "1392190 6710474 0245429 2543164 1856101 0816692 0133093 0457430 0211915 1136608 1706620 0206634 1160419 0119698 0338013 0169547"),
    ]
}
