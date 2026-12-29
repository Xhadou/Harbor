import Foundation

/// Puts what others wrote into the viewer's language (lib/review-translation.ts): by the AI model whose key the
/// profile has, which reads best, else by Google's open translator. What was translated stays in memory.
public actor ReviewTranslation {
    /// Asks a model for the texts in a language; nil at a place it left out.
    public typealias Model = @Sendable (_ texts: [String], _ instructions: String) async -> [String?]

    /// Google takes the text in the address, so a piece is measured as it is written there.
    static let budget = 1800
    private static let splits = 3, retries = 2, batch = 8, keeps = 500

    private let http: HTTPClient
    private let gate = RequestGate(4)
    private var kept: [String: String] = [:]
    private var order: [String] = []
    private var asked: [String: Task<String?, Never>] = [:]

    public init(http: HTTPClient) { self.http = http }

    private static func key(_ text: String, _ to: String) -> String { "\(to)\u{0}\(text)" }

    /// The texts in `to`, in their order; nil where no translator could.
    public func translate(_ texts: [String], to: String, model: Model? = nil) async -> [String?] {
        let fresh = Array(Set(texts.filter { !$0.trimmed.isEmpty && kept[Self.key($0, to)] == nil && asked[Self.key($0, to)] == nil })).sorted { (texts.firstIndex(of: $0) ?? 0) < (texts.firstIndex(of: $1) ?? 0) }
        if !fresh.isEmpty {
            let all = Task { await self.fetch(fresh, to, model) }
            for (i, t) in fresh.enumerated() { asked[Self.key(t, to)] = Task { await all.value[i] } }
        }
        var out: [String?] = []
        for t in texts {
            let k = Self.key(t, to)
            if let had = kept[k] { out.append(had); continue }
            let got = await asked[k]?.value
            asked[k] = nil
            if let got, kept.updateValue(got, forKey: k) == nil {
                order.append(k)
                if order.count > Self.keeps { kept[order.removeFirst()] = nil }
            }
            out.append(got)
        }
        return out
    }

    private func fetch(_ texts: [String], _ to: String, _ model: Model?) async -> [String?] {
        var out = [String?](repeating: nil, count: texts.count)
        if let model {
            let language = Locale(identifier: "en").localizedString(forIdentifier: to) ?? to
            let how = "You translate film and TV reviews into \(language). Write natural, fluent \(language) the way a native critic would, keeping names, paragraph breaks, tone and meaning. Each review is wrapped in <rN>…</rN>; answer with every review translated inside the same tags and nothing else."
            for start in stride(from: 0, to: texts.count, by: Self.batch) {
                let some = Array(texts[start..<min(start + Self.batch, texts.count)])
                for (i, t) in (await model(some, how)).enumerated() where i < some.count { out[start + i] = t }
            }
        }
        let left = out.indices.filter { out[$0] == nil }
        await withTaskGroup(of: (Int, String?).self) { group in
            for i in left { group.addTask { (i, await self.google(texts[i], to)) } }
            for await (i, t) in group { out[i] = t }
        }
        return out
    }

    // MARK: Google

    private nonisolated func google(_ text: String, _ to: String) async -> String? {
        var out = ""
        for p in Self.pieces(text) {
            guard let t = await piece(p.text, to == "zh" ? "zh-CN" : to, Self.budget, 0) else { return nil }
            out += p.glue + t
        }
        return out
    }

    private nonisolated func piece(_ text: String, _ to: String, _ budget: Int, _ depth: Int) async -> String? {
        switch await ask(text, to) {
        case .text(let t): return t
        case .failed: return nil
        case .long:
            guard depth < Self.splits else { return nil }
            var out = ""
            for p in Self.pieces(text, budget: budget / 2) {
                guard let t = await piece(p.text, to, budget / 2, depth + 1) else { return nil }
                out += p.glue + t
            }
            return out
        }
    }

    private enum Answer { case text(String), long, failed }

    private nonisolated func ask(_ text: String, _ to: String) async -> Answer {
        let url = "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=\(to)&q=\(text.queryEncoded)"
        for turn in 0... {
            let r = try? await gate.run { try await self.http.send(HTTPRequest("GET", url)) }
            if let r, r.ok {
                guard let first = r.json?[0]?.array else { return .failed }
                if let t = first.first?.string { return .text(t) }
                return first.first?.array == nil ? .failed : .text(first.compactMap { $0[0]?.string }.joined())
            }
            let status = r?.status ?? 0
            if [400, 413, 414].contains(status) { return .long }
            guard turn < Self.retries, status == 0 || status == 429 || status >= 500, (try? await Task.sleep(for: .milliseconds(400 << turn))) != nil else { return .failed }
        }
        return .failed
    }

    struct Piece: Hashable { var text: String; var glue: String }

    /// The pieces a text is sent in; `glue + text` of all of them is the text again.
    static func pieces(_ text: String, budget: Int = budget) -> [Piece] {
        var out: [Piece] = [], current: Piece?
        var paragraphs: [(glue: String, text: String)] = [], glue = "", at = text.startIndex
        for m in text.matches(of: /\n{2,}/) {
            paragraphs.append((glue, String(text[at..<m.range.lowerBound])))
            glue = String(m.output); at = m.range.upperBound
        }
        paragraphs.append((glue, String(text[at...])))
        for p in paragraphs {
            if size(p.text) > budget {
                if let c = current { out.append(c); current = nil }
                var parts = split(p.text, budget)
                parts[0].glue = p.glue
                out += parts
            } else if let c = current, size(c.text + p.glue + p.text) <= budget {
                current = Piece(text: c.text + p.glue + p.text, glue: c.glue)
            } else {
                if let c = current { out.append(c) }
                current = Piece(text: p.text, glue: p.glue)
            }
        }
        if let current { out.append(current) }
        return out
    }

    private static func size(_ t: some StringProtocol) -> Int { t.utf8.reduce(0) { $0 + (isPlain($1) ? 1 : 3) } }
    /// Written as it is by `encodeURIComponent`.
    private static func isPlain(_ b: UInt8) -> Bool { (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) || Set("-_.!~*'()".utf8).contains(b) }

    /// One paragraph too long for a piece: cut after a sentence, else at a space, else between letters.
    private static func split(_ text: String, _ budget: Int) -> [Piece] {
        var out: [Piece] = [], rest = Array(text), glue = ""
        while size(String(rest)) > budget {
            var fit = 0, used = 0
            while fit < rest.count { let n = size(String(rest[fit])); if used + n > budget { break }; used += n; fit += 1 }
            fit = max(fit, 1)
            let back = stride(from: fit, to: fit / 2, by: -1)
            let cut = back.first { endsSentence(rest[..<$0]) } ?? back.first { $0 < rest.count && rest[$0].isWhitespace } ?? fit
            out.append(Piece(text: String(rest[..<cut]), glue: glue))
            let next = rest[cut...].firstIndex { !$0.isWhitespace } ?? rest.count
            glue = String(rest[cut..<next])
            rest = Array(rest[next...])
        }
        out.append(Piece(text: String(rest), glue: glue))
        return out
    }

    private static func endsSentence(_ t: ArraySlice<Character>) -> Bool {
        guard let last = t.last(where: { !"\"'”’)]」』".contains($0) }) else { return false }
        return ".!?…。！？؟".contains(last)
    }
}
