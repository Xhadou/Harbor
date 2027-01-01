import AppKit
import HarborKit
import SwiftUI

/// How a service is connected, folded away under its fields (webhook-field.tsx `SetupHelp`).
struct AlertGuide: View {
    enum Way { case discord, telegram }
    let way: Way
    @State private var open = false

    private var label: String { way == .discord ? tr("How to connect Discord") : tr("How to connect Telegram") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Motion.open) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    NavigationMark(symbol: "chevron.right", size: 10).rotationEffect(.degrees(open ? 90 : 0)).flipsForRightToLeftLayoutDirection(true)
                    Text(label).font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(Theme.inkMuted).frame(height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
            if open { steps.padding(.leading, 18).padding(.bottom, 16).transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading).clipped()
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch way {
            case .discord:
                words(tr("Discord posts a message to a channel whenever Loaf pings it. Takes about a minute to set up."))
                list([
                    tr("Open the Discord server where you want notifications to land."),
                    tr("Right-click a text channel and pick {edit}.", ["edit": tr("Edit Channel")]),
                    tr("Click {integrations} on the left, then {webhooks}.", ["integrations": tr("Integrations"), "webhooks": tr("Webhooks")]),
                    tr("Click {new}, name it Loaf and press {copy}.", ["new": tr("New Webhook"), "copy": tr("Copy Webhook URL")]),
                    tr("Paste the URL into the box above and send a test."),
                ])
                words(tr("No Integrations option? You need the Manage Webhooks permission. Ask whoever owns the server."))
                page(tr("Open Discord's webhook help"), "https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks")
            case .telegram:
                words(tr("Telegram sends through a bot you create. You need its token and your chat ID, both for the boxes above."))
                list([
                    tr("Press {button} below and send him {text} in Telegram. Pick any name, and a username ending in bot.", ["button": tr("Open BotFather"), "text": "/newbot"]),
                    tr("BotFather replies with a token like {token}, a long string with a colon in it. Paste it into {box} above.", ["token": "1234567890:AAExample...", "box": tr("Bot token")]),
                    tr("Open the bot BotFather just made (he sends you a link). Send it any message so it's allowed to message you back."),
                    tr("Press {button} below and send it {text}. It replies with your number: paste that into {box} above.", ["button": tr("Open userinfobot"), "text": "/start", "box": tr("Chat ID")]),
                    tr("Press {button}. You should get a message from your new bot.", ["button": tr("Send test")]),
                ])
                Flow(spacing: 10) {
                    page(tr("Open BotFather"), "https://t.me/botfather")
                    page(tr("Open userinfobot"), "https://t.me/userinfobot")
                }
            }
        }
    }

    private func words(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2).textSelection(.enabled).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ all: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(all.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "\(i + 1).").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 18, alignment: .trailing)
                    words(s)
                }
            }
        }
    }

    private func page(_ label: String, _ address: String) -> some View {
        Button { if let u = URL(string: address) { NSWorkspace.shared.open(u) } } label: { Label { Text(label) } icon: { NavigationMark("external", size: 16, fallback: "arrow.up.right") } }.buttonStyle(.setting)
    }
}
