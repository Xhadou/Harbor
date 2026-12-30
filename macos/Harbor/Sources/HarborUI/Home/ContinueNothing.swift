import HarborKit
import SwiftUI

/// Continue Watching with nothing in it (cw-section.tsx).
struct ContinueNothing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Continue Watching"))
            Text(tr("Nothing in progress yet. Press Play on something."))
            .font(.system(size: 15.5)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.vertical, 52)
            .frame(maxWidth: .infinity)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            .padding(.horizontal, Theme.pageInset)
        }
    }
}
