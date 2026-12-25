import HarborKit
import SwiftUI

struct PeerQuestionView: View {
    let model: AppModel
    let question: PeerQuestion
    @State private var always = false
    @State private var keys = CardKeys()

    var body: some View {
        let facts = SourceDescription.facts(question.source)
        ZStack {
            Color.black.opacity(0.65).contentShape(Rectangle()).onTapGesture { model.answerPeers(false) }
            VStack(spacing: 0) {
                Text(tr("Stream this via peer-to-peer?")).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
                Text(tr("Harbor would pull this source directly from peers. It can take a moment to start and may buffer when few people share it."))
                    .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                VStack(spacing: 6) {
                    Text(question.source.stream.behaviorHints?.filename ?? question.source.stream.title?.split(separator: "\n").first.map(String.init) ?? facts.quality)
                        .font(.system(size: 13, design: .monospaced)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                    Text(([facts.quality] + facts.facts + [question.source.seeders.map { tr("{n} seeders", ["n": Int($0)]) } ?? ""]).filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Typeface.small).foregroundStyle(Theme.inkMuted)
                }
                .padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity)
                .background(Theme.raised, in: .rect(cornerRadius: 14)).padding(.top, 20)
                Toggle(tr("Auto-play peer-to-peer sources from now on"), isOn: $always).toggleStyle(.checkbox).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.top, 18)
                HStack(spacing: 12) {
                    Button { model.answerPeers(false) } label: { Text(tr("Back to sources")).frame(maxWidth: .infinity).frame(height: 44).background(RoundedRectangle(cornerRadius: 11).fill(Theme.raised)).contentShape(Rectangle()) }
                    Button { model.answerPeers(true, always: always) } label: { Text(tr("Stream via P2P")).frame(maxWidth: .infinity).frame(height: 44).foregroundStyle(.black).background(RoundedRectangle(cornerRadius: 11).fill(Theme.ink)).contentShape(Rectangle()) }
                }
                .buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).padding(.top, 22)
            }
            .foregroundStyle(Theme.ink)
            .padding(28).frame(width: 460)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
        }
        .ignoresSafeArea()
        .onAppear { keys.start(yes: { model.answerPeers(true, always: always) }, no: { model.answerPeers(false) }) }
        .onDisappear { keys.stop() }
    }
}

/// Return and Escape for a card over the whole window. The page underneath keeps the focus, and would take
/// them before a button's shortcut does; its arrows wait as well.
@MainActor final class CardKeys {
    private var monitor: Any?

    /// `step`: the arrows go from one of the card's buttons to the next.
    func start(yes: @escaping @MainActor () -> Void, no: @escaping @MainActor () -> Void, step: (@MainActor (Int) -> Void)? = nil) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.contains(.command) { return event }
            switch event.keyCode {
            case 36, 76: if !event.isARepeat { Task { @MainActor in yes() } }
            case 53: if !event.isARepeat { Task { @MainActor in no() } }
            case 48, 49: return event
            case 123, 126: if let step { Task { @MainActor in step(-1) } }
            case 124, 125: if let step { Task { @MainActor in step(1) } }
            default: break
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
