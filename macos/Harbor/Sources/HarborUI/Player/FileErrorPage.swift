import HarborKit
import SwiftUI

/// A file on this Mac that can't be opened: which one, why, and the ways on (local-file-error.tsx).
struct FileErrorPage: View {
    let path: String
    /// The player's own word for it.
    let said: String?
    let back: () -> Void
    let retry: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).background(.ultraThinMaterial).contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 20) {
                Image(systemName: "doc.badge.ellipsis").font(.system(size: 26)).foregroundStyle(Color(hex: 0xFECDD3))
                    .frame(width: 56, height: 56).background(Color(hex: 0xFB7185).opacity(0.15), in: .circle)
                VStack(spacing: 8) {
                    Text(tr("Couldn't open this file")).font(.system(size: 24, weight: .semibold))
                    Text(URL(filePath: path).lastPathComponent).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.7)).textSelection(.enabled)
                }
                if !FileManager.default.fileExists(atPath: path) {
                    note(tr("This local file is no longer available."))
                } else if path.range(of: "onedrive", options: .caseInsensitive) != nil {
                    // One sentence in three parts, as the released app has it translated.
                    note("\(tr("This file is in OneDrive. If \"Files On-Demand\" is on, the file is a cloud placeholder until it's downloaded. Control-click it in Finder and pick")) \(tr("Always keep on this device"))\(tr(", then try again."))")
                } else {
                    note(tr("Playback failed."))
                    if let said, !said.isEmpty { note(said, plain: false) }
                }
                ViewThatFits(in: .horizontal) { HStack(spacing: 10) { buttons }; VStack(spacing: 10) { buttons } }.padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .padding(.horizontal, 32)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var buttons: some View {
        FilmPill(tr("Back to library"), symbol: "arrow.backward", prominent: true, action: back)
        FilmPill(tr("Try again"), prominent: false, action: retry)
    }

    private func note(_ words: String, plain: Bool = true) -> some View {
        Text(words).font(plain ? .system(size: 12.5) : .system(size: 11.5, design: .monospaced)).foregroundStyle(.white.opacity(0.7)).lineSpacing(3)
            .padding(.horizontal, 16).padding(.vertical, 12).background(.white.opacity(0.06), in: .rect(cornerRadius: 12)).fixedSize(horizontal: false, vertical: true)
    }
}
