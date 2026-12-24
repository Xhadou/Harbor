import HarborKit
import Observation
import SwiftUI

/// A picked source being opened while the film goes on (episode-panel/index.tsx `resolvingFor`, use-stream-switcher.ts):
/// the film gives way once it is ready, and till then the wait can be called off.
@MainActor
@Observable
final class ConnectDesk {
    struct Step: Equatable {
        /// The row that was pressed.
        var key: String?
        var video: Video?
        /// For a download, which nothing gives way to.
        var saving = false
    }

    private(set) var now: Step?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var ready: (id: UUID, source: OpenedSource)?

    /// No answer after this long is none (resolve-stream.ts).
    static let most = Duration.seconds(150)

    /// `what` runs to its end or is called off; `now` says so meanwhile.
    func run(_ step: Step, _ what: @escaping @MainActor () async -> Void) {
        cancel()
        turn += 1
        let mine = turn
        withAnimation(Motion.quick) { now = step }
        work = Task { [weak self] in
            await what()
            guard let self, mine == turn else { return }
            work = nil
            withAnimation(Motion.quick) { self.now = nil }
        }
    }

    func cancel() {
        turn += 1
        work?.cancel()
        work = nil
        if now != nil { withAnimation(Motion.quick) { now = nil } }
    }

    func keep(_ source: OpenedSource, for r: PlaybackRequest) { ready = (r.id, source) }

    /// What was opened ahead for this very request.
    func take(_ r: PlaybackRequest) -> OpenedSource? {
        defer { ready = nil }
        return ready?.id == r.id ? ready?.source : nil
    }
}

extension PlayerModel {
    /// Goes on with `next` once its source is open; `then` loads it.
    func connect(_ next: PlaybackRequest, key: String?, video: Video?, then: @escaping @MainActor () -> Void) {
        guard let opener = app?.extras.opener else { return }
        let playing = opened?.torrent?.infoHash.lowercased()
        let same = playing != nil && next.source.flatMap { TorrentSource($0.stream)?.infoHash.lowercased() } == playing
        // An ordinary link has nothing to wait for, and a torrent that is open must not be let go of in between.
        if same || opener.immediate(next, attempt: .first) != nil { connecting.cancel(); return then() }
        connecting.run(.init(key: key, video: video)) { [weak self] in
            let work = Task { try await opener.open(next, attempt: .first) }
            let limit = Task { try? await Task.sleep(for: ConnectDesk.most); work.cancel() }
            defer { limit.cancel() }
            do {
                let source = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard let self, !Task.isCancelled, !closed else { return opener.release(source) }
                connecting.keep(source, for: next)
                then()
            } catch {
                guard let self, !Task.isCancelled, !closed else { return }
                let code = (error as? DebridDesk.Refused)?.code ?? (error as? OpenFailure)?.code ?? "timeout"
                log.warning("the picked source didn't open: \(code, privacy: .public)")
                // A service's own word alone would tell nothing.
                let words = PickTrouble.key(code)
                tools.tell(words == code ? tr("Your debrid hit an error on this torrent. Pick a different source.") + " (\(code))" : tr(words), for: 5)
            }
        }
    }

    /// What is being connected or looked for, for the panel to say.
    var waitsFor: ConnectDesk.Step? { connecting.now ?? (starting == nil ? nil : .init(video: startingVideo)) }

    func cancelWaiting() {
        connecting.cancel()
        cancelStart()
    }
}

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
