import HarborKit
import SwiftUI

/// A video that is on this Mac already.
struct SavedLine: View {
    let item: DownloadItem
    let lit: Bool

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Label(tr("Saved offline"), systemImage: "arrow.down.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text([item.label ?? "", DownloadText.size(item.bytes)].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                Text(item.file.lastPathComponent).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label(tr("Play"), systemImage: "play.fill").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                .foregroundStyle(lit ? .black : Theme.ink).background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
        }
    }
}
