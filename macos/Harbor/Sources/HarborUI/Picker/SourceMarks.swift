import HarborKit
import SwiftUI

// How a source stands in every list of them: what it is, how soon it plays and how large it is, on two lines.

/// What a source is: its marks, and in words what has none. All in words where `drawn` is off.
struct SourceMarks: View {
    let source: ParsedStream
    var drawn = true
    var height: CGFloat = 15

    var body: some View {
        let marks = drawn ? QualityMark.of(source) : []
        HStack(spacing: 10) {
            if marks.isEmpty {
                let facts = SourceDescription.facts(source), size = SourceDescription.formatSize(source.size)
                Text(([tr(facts.quality)] + facts.facts.filter { $0 != size }).joined(separator: " · ")).font(.system(size: height * 0.88, weight: .semibold)).lineLimit(1)
            } else {
                QualityMarks(marks: marks, height: height)
                Text(SourceDescription.unmarked(source).joined(separator: " · ")).font(.system(size: height * 0.77, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
        .frame(height: height + 1)
    }
}

/// "Instant  18.4 GB  124 seeders · Cached on TorBox · Torrentio": what is looked for first is never cut off.
struct SourceNumbers: View {
    let source: ParsedStream
    let center: DebridCenter
    let addon: String?
    var font: CGFloat = 12

    var body: some View {
        let start = SourceStart(source, center)
        HStack(spacing: 10) {
            StartMark(start: start)
            if let size = SourceDescription.formatSize(source.size) { Text(size).fontWeight(.semibold).monospacedDigit().foregroundStyle(.white.opacity(0.95)).fixedSize() }
            if let n = start.seeders { Text(n).monospacedDigit().foregroundStyle(.white.opacity(0.8)).fixedSize() }
            Text([start.held, addon].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .font(.system(size: font, weight: .medium))
    }
}
