import HarborKit
import SwiftUI

/// Whether the TV with this code is to be signed in, and how that went.
struct TvSheet: View {
    @Environment(AppModel.self) private var app
    @State private var desk = TvDesk.shared
    /// What was last said, so that the sheet isn't empty while it goes down.
    @State private var last = TvDesk.Step.looking
    /// As high as what was highest on it: it grows, and what is said last doesn't pull it down again.
    @State private var height: CGFloat = 340

    var body: some View {
        let now = desk.step ?? last
        ScrollView {
            ZStack { step(now).transition(.opacity) }
                .multilineTextAlignment(.center).frame(maxWidth: 420).padding(.horizontal, 28).padding(.top, 36).padding(.bottom, 8).frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = max(height, $0) }
        }
        .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
        .presentationDetents([.height(height)]).presentationDragIndicator(.visible).presentationBackground(Theme.surface)
        .interactiveDismissDisabled(now == .sending)
        .sensoryFeedback(.success, trigger: now == .done) { $1 }
        .sensoryFeedback(.selection, trigger: now) { if case .asks = $1 { true } else { false } }
        .onChange(of: desk.step, initial: true) { _, s in if let s { last = s } }
    }

    @ViewBuilder private func step(_ now: TvDesk.Step) -> some View {
        switch now {
        case .looking: waits(tr("Checking…"))
        case .sending: waits(tr("Setting up your TV…"))
        case .asks(let ask, let name, let brings): asks(ask, name, brings)
        case .done:
            VStack(spacing: 28) {
                GateHead(symbol: "checkmark.circle.fill", title: tr("Your TV is ready"), text: tr("You can sign it out from your list of devices."))
                MainButton(tr("Done"), go: desk.close)
            }
        case .failed(let why):
            VStack(spacing: 28) {
                Label { Text(TvDesk.words(why)).font(.headline) } icon: { Image(systemName: why == .unreachable ? "wifi.slash" : "tv.slash").font(.largeTitle).foregroundStyle(Theme.inkMuted) }
                    .labelStyle(Stacked())
                VStack(spacing: 4) {
                    switch why {
                    case .foreign, .ended: MainButton(tr("Scan another code"), go: desk.scanAnother)
                    case .unreachable: MainButton(tr("Try again")) { desk.again(app) }
                    case .unavailable: MainButton(tr("OK"), go: desk.close)
                    }
                    if why != .unavailable { Button(tr("common.cancel"), action: desk.close).buttonStyle(QuietWords()) }
                }
            }
        }
    }

    private func waits(_ words: String) -> some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text(words).font(.headline)
        }
        .accessibilityElement(children: .combine)
    }

    private func asks(_ ask: TvAsk, _ name: String, _ brings: Bool) -> some View {
        VStack(spacing: 22) {
            Text(tr("Set up this TV?")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            VStack(spacing: 10) {
                Label(ask.device, systemImage: "tv").font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted).lineLimit(2)
                Text(ask.code.shown).font(.largeTitle.bold().monospaced()).speechSpellsOutCharacters().lineLimit(1).minimumScaleFactor(0.4).environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 16).padding(.vertical, 20).frame(maxWidth: .infinity).background(Theme.elevated, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            VStack(spacing: 10) {
                Text(tr("Only go on if your TV shows this code.")).font(.headline)
                Group {
                    if brings {
                        Text(tr("It signs in to Harbor as {username} and gets your profiles and saved sign-ins. Your password stays on this phone.", ["username": name]))
                    } else {
                        Text(tr("It signs in to Harbor as {username} and gets your profiles. Your password stays on this phone.", ["username": name]))
                        Text(tr("Your saved sign-ins aren't unlocked on this phone, so your TV will ask for them."))
                    }
                }
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            VStack(spacing: 4) {
                MainButton(tr("Set up"), go: desk.agree)
                Button(tr("common.cancel"), action: desk.close).buttonStyle(QuietWords())
            }
        }
    }

    private struct Stacked: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { VStack(spacing: 16) { configuration.icon.accessibilityHidden(true); configuration.title } }
    }
}
