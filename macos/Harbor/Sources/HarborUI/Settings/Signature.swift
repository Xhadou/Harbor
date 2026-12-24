import HarborKit
import SwiftUI

/// Settings › About, at its foot (signature.tsx).
struct Signature: View {
    @State private var open = false

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Text(tr("Made with"))
                Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(Theme.ink).accessibilityLabel(tr("love"))
                Text(tr("by Harbor contributors"))
            }
            .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).accessibilityElement(children: .combine)
            Button { withAnimation(Motion.open) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(tr("Know more"))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).frame(height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("We originally built this as our own personal client. We love {service} so much and wanted to put our own spin on a protocol we use almost daily. It started as a simple, clean player, and as our friends started using it too, it grew into something bigger: watch together, instant play, and a lot more.", ["service": "Stremio"]))
                    Text(tr("A special thank you to the team at {team}. Please consider supporting them.", ["team": "Stremio-Addons"]))
                    Text(tr("We intend to keep this little footnote area unprofessional, unlike the rest of the project. We hope you enjoy!"))
                }
                .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).lineSpacing(3).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity).clipped()
    }
}
