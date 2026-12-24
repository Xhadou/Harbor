import Foundation

/// How much of a film is kept in memory. iOS ends an app that takes more than its share, whatever the file, the
/// profile or a Mac's settings ask for.
struct ReadAhead {
    /// iOS said that memory runs out: less, until the next file.
    var scarce = false
    /// What was asked for, for when there is room again.
    private(set) var asked: [String: String] = [:]

    /// In MiB; nil where a property is none of these.
    private func most(_ property: String) -> Int? {
        switch property {
        case "demuxer-max-bytes": scarce ? 32 : 128
        case "demuxer-max-back-bytes": scarce ? 8 : 32
        // Beside those two, a piece of its own for every file.
        case "stream-buffer-size": scarce ? 4 : 16
        default: nil
        }
    }

    mutating func fits(_ property: String, _ value: String) -> String {
        guard let most = most(property) else { return value }
        asked[property] = value
        return Self.mib(value).map { $0 <= Double(most) } == true ? value : "\(most)MiB"
    }

    /// mpv's own way to write a size: bytes, or with KiB, MiB, GiB or TiB behind.
    static func mib(_ value: String) -> Double? {
        let v = value.trimmingCharacters(in: .whitespaces), unit = v.drop { $0.isNumber || $0 == "." }
        guard let n = Double(v.prefix(v.count - unit.count)), let i = ["", "k", "m", "g", "t"].firstIndex(of: unit.lowercased().replacing("ib", with: "")) else { return nil }
        return n * pow(1024, Double(i - 2))
    }
}
