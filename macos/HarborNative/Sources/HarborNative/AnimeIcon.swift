import AppKit

/// Anime's mark in the sidebar, which no SF Symbol draws.
///
/// Artwork: "designed by Three musketeers from Flaticon"
/// (https://www.flaticon.com/free-icons/anime), credited in Settings > Licences and the README.
/// It is Flaticon's, not covered by Harbor's MIT licence. Carried as data because the package is
/// linked statically, where a resource bundle has nowhere dependable to live.
enum AnimeIcon {
    /// The name the web app sends in place of an SF Symbol.
    static let symbolName = "harbor.anime"

    /// A template, so it takes the sidebar's colour; 18 points is the height of its neighbours.
    nonisolated(unsafe) static let image: NSImage? = {
        guard let data = Data(base64Encoded: png, options: .ignoreUnknownCharacters),
            let image = NSImage(data: data)
        else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    private static let png = """
    iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAHhlWElmTU0AKgAAAAgABAEaAA
    UAAAABAAAAPgEbAAUAAAABAAAARgEoAAMAAAABAAIAAIdpAAQAAAABAAAATgAAAAAAAAGAAAAAAQAAAYAAAAABAAOg
    AQADAAAAAQABAACgAgAEAAAAAQAAAECgAwAEAAAAAQAAAEAAAAAA2HWXzAAAAAlwSFlzAAA7DgAAOw4BzLahgwAAAW
    RpVFh0WE1MOmNvbS5hZG9iZS54bXAAAAAAADx4OnhtcG1ldGEgeG1sbnM6eD0iYWRvYmU6bnM6bWV0YS8iIHg6eG1w
    dGs9IlhNUCBDb3JlIDYuMC4wIj4KICAgPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5Lz
    AyLzIyLXJkZi1zeW50YXgtbnMjIj4KICAgICAgPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIKICAgICAgICAg
    ICAgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIj4KICAgICAgICAgPHhtcDpDcmVhdG9yVG
    9vbD53d3cuaW5rc2NhcGUub3JnPC94bXA6Q3JlYXRvclRvb2w+CiAgICAgIDwvcmRmOkRlc2NyaXB0aW9uPgogICA8
    L3JkZjpSREY+CjwveDp4bXBtZXRhPgqyyWIhAAAJZElEQVR4AdWZC8yXVR3HQQIVL2kIKQa8GOWti83KGwhrSwMnZW
    pNNJqQrqwVjLKitCZLik274FziEkazJYmVF0woBpWWNyZumc7AGOEtoXlN8VKfDz6/7fDw3N7Ln/f//24fznnO73fO
    +Z3zP+c853kZMKB/9AW6/UhF19OwLYc9K3w61nQ+kf8PtsH7C0bh5LwE+pxTYO/ooiOJfis4OFkPw0C9BRZA2Ez/BI
    Og4zSRiH8Nc+CoLHoHuBbSAZq/AQ6FZQW21yk7GTpOK4k4Bvpf8qvBPR1l+XRLhe2X2PLalwIntNca2OsWdm3gXRQ9
    AEN3NfWo5EVqXQRvhaPhcBgLd4OHpaukrXQx0eR/4abPN1N3PPyhQRvP43MI9Kv2ove9E/Ynfz80HXDq5zYYAWoJpL
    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
    zE6T8H/pjOLKmuN3UgAAAABJRU5ErkJggg==
    """
}
