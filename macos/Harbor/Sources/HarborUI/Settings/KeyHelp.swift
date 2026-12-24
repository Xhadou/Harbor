import AppKit
import HarborKit
import SwiftUI

/// One step at a time, with its picture; the arrow keys turn them.
struct KeyGuideView: View {
    let guide: KeyGuide
    let back: () -> Void
    @State private var at = 0
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let step = guide.steps[at], last = at == guide.steps.count - 1
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr(guide.title), text: tr(guide.about))
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(at + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(width: 24, height: 24).background(Circle().fill(Theme.canvas))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(step.title)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                            Text(tr(step.body)).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // The pictures are of pages in English, whatever the app's own direction.
                    ZStack {
                        Theme.canvas
                        if let i = BundledArt.image("guides/\(step.picture).png") { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true) }
                    }
                    .frame(height: 230).clipShape(.rect(cornerRadius: 10))
                    if let note = step.note {
                        Label { Text(tr(note)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                            .font(.system(size: 13)).foregroundStyle(Theme.ink)
                    }
                }
                .id(at)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: forward ? 36 : -36).combined(with: .opacity), removal: .offset(x: forward ? -36 : 36).combined(with: .opacity)))
            }
            .frame(height: 400, alignment: .top)
            HStack(spacing: 10) {
                Button(tr(guide.open)) { if let u = URL(string: guide.address) { NSWorkspace.shared.open(u) } }.buttonStyle(.setting)
                Spacer(minLength: 0)
                Text("\(at + 1) / \(guide.steps.count)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                Button(tr("Back")) { at == 0 ? back() : turn(-1) }.buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(last ? tr("Done") : tr("Next")) { last ? back() : turn(1) }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 560)
    }

    private func turn(_ by: Int) {
        forward = by > 0
        withAnimation(Motion.quick) { at += by }
    }
}

extension EnvironmentValues {
    /// How each key's subscription stands, where an addon tells.
    @Entry var keyHealth: [String: ServiceHealth.Service] = [:]
}

extension ServiceHealth.Service {
    @MainActor var colour: Color {
        switch status {
        case .expired: Theme.danger
        case .expiring: .orange
        case .active: .green
        case .unknown: Theme.inkSubtle
        }
    }
}

/// A coloured dot, and how long the subscription still runs.
struct HealthMark: View {
    let service: ServiceHealth.Service
    var quota = false
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(service.colour).frame(width: 7, height: 7)
            Text(([service.words] + (quota ? service.quotaUsedPercent.map { ["\($0)%"] } ?? [] : [])).joined(separator: " · ")).font(.system(size: 13, weight: .semibold)).foregroundStyle(service.colour)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
