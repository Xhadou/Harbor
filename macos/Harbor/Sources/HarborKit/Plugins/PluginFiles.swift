import Foundation

/// What scripts/native-plugins.mjs takes from the released app: the code a plugin runs inside, what
/// is put around the plugin's own, and the trackers nothing asks.
public struct PluginFiles: Sendable {
    public private(set) var sandbox: String
    public let parse: String, version: Int
    public let fence: PluginFence
    private let harbor: String, provider: [String]

    public init?(folder: URL?) {
        guard let folder, let sandbox = try? String(contentsOf: folder.appendingPathComponent("sandbox.js"), encoding: .utf8),
              let parse = try? String(contentsOf: folder.appendingPathComponent("parse.js"), encoding: .utf8),
              let data = try? Data(contentsOf: folder.appendingPathComponent("wrap.json")), let wrap = try? JSON(parsing: data),
              let harbor = wrap["harbor"]?.string, let provider = wrap["provider"]?.array?.compactMap(\.string), provider.count == 3,
              let blocked = wrap["blocked"], blocked["hosts"]?.array?.isEmpty == false else { return nil }
        self.sandbox = sandbox; self.parse = parse; self.harbor = harbor; self.provider = provider
        version = wrap["version"]?.int ?? 0
        fence = PluginFence(blocked: blocked)
    }

    /// Tests put another inside.
    package func with(sandbox: String) -> PluginFiles { var f = self; f.sandbox = sandbox; return f }

    /// source.ts `composedSource`. A provider script gets the shims such scripts are written against.
    public func source(_ code: String, script: Bool, id: String, name: String, settings: JSON.Object) -> String {
        guard script else { return harbor + code }
        let meta: JSON = ["id": .string(id), "name": .string(name), "settings": .object(settings)]
        return provider[0] + Self.literal(meta) + provider[1] + Self.literal(.string(code)) + provider[2]
    }

    /// JSON as JavaScript source.
    public static func literal(_ j: JSON) -> String {
        j.serialized.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
