import HarborKit
import SwiftUI

/// A source as every list of them has it: its marks, how soon it plays with its size and how many share it, whose it is, and
/// the whole name of its file.
struct SourceLines: View {
    let source: ParsedStream
    /// "Best match", at the end of the first line.
    var note: String?
    var failed = false
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .subheadline) private var tall: CGFloat = 15

    var body: some View {
        let start = SourceStart(source, app.extras.debrids)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                marks
                if let note { Spacer(minLength: 0); Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize() }
            }
            ViewThatFits(in: .horizontal) { HStack(spacing: 12) { numbers(start) }; VStack(alignment: .leading, spacing: 4) { numbers(start) } }
                .font(.subheadline.weight(.medium))
            let more = ([start.held, source.stream.addonName].compactMap(\.self) + SourceDescription.unmarked(source)).filter { !$0.isEmpty }
            if !more.isEmpty { Text(TitleLine.joined(more)).font(.footnote).foregroundStyle(Theme.inkMuted) }
            if let name = source.fileLines { Text(name).font(.caption).foregroundStyle(Theme.inkMuted.opacity(0.8)).lineLimit(3) }
            if failed { Text(tr("Unavailable, try another.")).font(.footnote).foregroundStyle(Theme.danger) }
        }
        .multilineTextAlignment(.leading).opacity(failed ? 0.7 : 1)
    }

    /// Smaller before one of them is lost.
    @ViewBuilder private var marks: some View {
        let all = app.flag("showQualityBadge") ? QualityMark.of(source) : []
        if all.isEmpty {
            let facts = SourceDescription.facts(source), size = SourceDescription.formatSize(source.size)
            Text(TitleLine.joined([tr(facts.quality)] + (app.flag("showQualityBadge") ? [] : facts.facts.filter { $0 != size }))).font(.subheadline.weight(.semibold))
        } else {
            ViewThatFits(in: .horizontal) { ForEach([1, 0.88, 0.76, 0.64], id: \.self) { by in QualityMarks(marks: all, height: tall * by) } }
        }
    }

    @ViewBuilder private func numbers(_ start: SourceStart) -> some View {
        StartMark(start: start)
        if let size = SourceDescription.formatSize(source.size) { Text(size).fontWeight(.semibold).monospacedDigit().fixedSize() }
        if let n = start.seeders { Text(n).monospacedDigit().foregroundStyle(.white.opacity(0.8)).fixedSize() }
    }
}

enum SourceOrder {
    /// The best match on top, the rest as it was; only where nobody asked for another order.
    static func bestFirst(_ rows: [TableSource], best: ScoredStream?, sort: SourceSort) -> (rows: [TableSource], best: String?) {
        guard sort == .default, let best, let i = rows.firstIndex(where: { $0.source == best }) else { return (rows, nil) }
        var out = rows
        out.insert(out.remove(at: i), at: 0)
        return (out, out[0].id)
    }
}
