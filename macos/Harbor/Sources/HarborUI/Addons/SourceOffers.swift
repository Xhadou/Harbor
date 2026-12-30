import HarborKit
import SwiftUI

/// The directory's best sources, two side by side, for who has none yet: "Set up" opens the options of one that
/// has them, one without any is added at once. Nothing stands here when the directory has nothing to say.
struct SourceOffers: View {
    let desk: AddonDesk
    /// The one the keys are on.
    var lit: Int?
    private static let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let offers = desk.offers
        ZStack(alignment: .top) {
            if !offers.isEmpty {
                LazyVGrid(columns: Self.columns, spacing: 8) { ForEach(Array(offers.enumerated()), id: \.element.id) { i, a in row(a, lit == i) } }.transition(.opacity)
            } else if desk.asksForOffers {
                LazyVGrid(columns: Self.columns, spacing: 8) { ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(Theme.elevated.opacity(0.5)).frame(height: 48) } }
                    .accessibilityHidden(true).transition(.opacity)
            }
        }
        .task { await desk.offerSources() }
    }

    static func press(_ a: DirectoryAddon, _ desk: AddonDesk) { desk.install(a) }

    private func row(_ a: DirectoryAddon, _ on: Bool) -> some View {
        let busy = desk.busy.contains(a.id)
        return HStack(spacing: 10) {
            AddonMark(addon: a.descriptor, size: 28)
            // "Comet | ElfHosted" doesn't fit beside its button: who runs it goes below.
            let parts = a.name.split(separator: " | ", maxSplits: 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(parts.first ?? "").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                if parts.count > 1 { Text(parts[1]).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(a.name).accessibilityElement(children: .ignore).accessibilityLabel(a.name)
            Button(busy ? tr("Adding…") : AddonManager.configurable(a.descriptor) ? tr("Set up") : tr("Add")) { Self.press(a, desk) }.buttonStyle(.setting).disabled(busy).fixedSize()
                .accessibilityLabel("\(AddonManager.configurable(a.descriptor) ? tr("Set up") : tr("Add")) \(a.name)")
        }
        .padding(.leading, 10).padding(.trailing, 8).frame(height: 48)
        .background(on ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 12))
        .animation(Motion.quick, value: on)
    }
}
