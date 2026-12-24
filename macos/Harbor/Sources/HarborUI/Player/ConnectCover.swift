import HarborKit
import SwiftUI

/// Over the panel while a source is on its way.
struct ConnectCover: View {
    let step: ConnectDesk.Step
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 14) {
                ProgressView().controlSize(.regular)
                Text(step.saving ? tr("Preparing download") : tr("Connecting")).font(.system(size: 15, weight: .semibold))
                if let v = step.video {
                    Text(tr("Loading {label}", ["label": tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)"]))
                        .font(Typeface.small).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).lineLimit(2)
                }
                Chip(title: tr("Cancel"), action: cancel).padding(.top, 4)
            }
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }
}
