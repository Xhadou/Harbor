import HarborKit
import SwiftUI

/// The badges of one's own on this Mac, for every profile.
@MainActor
@Observable
final class StreamBadgeDesk {
    private(set) var badges: StreamBadges
    @ObservationIgnored let pictures: LinkedPictures
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let http: HTTPClient
    @ObservationIgnored private var compiled: [String: NSRegularExpression?] = [:]
    /// What matched, by the text it was matched against.
    @ObservationIgnored private var matched: [String: [StreamBadges.Rule]] = [:]

    enum Failure: Error { case refused(Int) }

    init(file: URL = AppPaths.support.appending(path: "stream-badges.json"), http: HTTPClient) {
        self.file = file
        self.http = http
        pictures = LinkedPictures(http: http)
        badges = StreamBadges(try? String(contentsOf: file, encoding: .utf8))
    }

    func change(_ edit: (inout StreamBadges) -> Void) {
        var next = badges
        edit(&next)
        guard next != badges else { return }
        matched = [:]
        withAnimation(Motion.quick) { badges = next }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(next.text.utf8).write(to: file, options: .atomic)
    }

    func rules(for text: String) -> [StreamBadges.Rule] {
        guard !badges.rules.isEmpty else { return [] }
        if let m = matched[text] { return m }
        let m = badges.matching(text) { p in
            if let c = compiled[p] { return c }
            let c = StreamBadges.expression(p)
            compiled[p] = .some(c)
            return c
        }
        matched[text] = m
        return m
    }

    func take(_ text: String) throws -> StreamBadges.Imported {
        var out = StreamBadges.Imported(), next = badges
        out = try next.take(text)
        change { $0 = next }
        return out
    }

    func take(from address: String) async throws -> StreamBadges.Imported {
        let r = try await http.send(HTTPRequest("GET", address))
        guard r.ok else { throw Failure.refused(r.status) }
        return try take(String(decoding: r.body, as: UTF8.self))
    }
}

/// On a source's line: the pictures someone chose for what the app itself knows of it, then the
/// rules that match. The app's own words for those facts stand in the columns beside it.
struct StreamBadgeChips: View {
    let desk: StreamBadgeDesk
    let source: ScoredStream
    let art: Bool

    var body: some View {
        let b = desk.badges
        if !b.rules.isEmpty || !b.changed.isEmpty {
            let kinds = art && !b.changed.isEmpty ? StreamBadges.kinds(of: source).filter { !b.hides($0) } : []
            ForEach(kinds, id: \.self) { k in
                if let from = b.art(k) { BadgePicture(pictures: desk.pictures, from: from, label: StreamBadges.label(k)) }
            }
            ForEach(desk.rules(for: StreamBadges.text(source.parsed.stream)).filter { r in !(StreamBadges.alias(r.name).map { kinds.contains($0) && b.art($0) != nil } ?? false) }) {
                RuleChip(pictures: desk.pictures, rule: $0)
            }
        }
    }
}

struct RuleChip: View {
    let pictures: LinkedPictures
    let rule: StreamBadges.Rule

    var body: some View {
        if let i = rule.image { BadgePicture(pictures: pictures, from: i, label: rule.name) } else {
            Text(rule.name.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(web: rule.ink) ?? Theme.ink)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(web: rule.fill) ?? (rule.fill == nil && rule.line == nil ? Theme.raised : .clear), in: .rect(cornerRadius: 5))
                .overlay { if let line = Color(web: rule.line) { RoundedRectangle(cornerRadius: 5).strokeBorder(line, lineWidth: 1) } }
                .fixedSize()
        }
    }
}

struct BadgePicture: View {
    let pictures: LinkedPictures
    let from: String
    let label: String
    var height: CGFloat = 20

    var body: some View {
        ZStack {
            if let i = pictures[from] {
                Image(nsImage: i).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(maxWidth: height * 3.6).frame(height: height).fixedSize().transition(.opacity)
            }
        }
        .animation(Motion.quick, value: pictures[from] == nil)
        .accessibilityElement().accessibilityLabel(label)
    }
}

/// One line of as many as fit in a width; the rest is put out of sight, for the view to clip.
struct FirstOnes: Layout {
    let most: CGFloat
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = fitting(subviews)
        return CGSize(width: sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0)), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = fitting(subviews)
        var x = bounds.minX
        for (i, v) in subviews.enumerated() {
            guard i < sizes.count else { v.place(at: CGPoint(x: bounds.minX, y: bounds.maxY + 1000), proposal: .unspecified); continue }
            v.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            x += sizes[i].width + spacing
        }
    }

    private func fitting(_ subviews: Subviews) -> [CGSize] {
        var out: [CGSize] = [], used: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            used += s.width + (out.isEmpty ? 0 : spacing)
            if used > most { break }
            out.append(s)
        }
        return out
    }
}
