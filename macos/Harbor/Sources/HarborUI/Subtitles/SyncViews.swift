import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// What syncing shows over the film: the word at the top, and Live sync at the side. A player puts one
/// over its picture. `manual` opens the player's own offset bar, where it has one.
struct SyncLayer: View {
    let sync: SyncSession
    /// A bar of the player's stands where the word would: it waits, and leaves the keys alone.
    var aside = false
    var manual: (() -> Void)?
    @State private var keys: Any?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if !aside { SyncNotice(sync: sync, manual: manual).padding(.top, 68).transition(.opacity) }
            if sync.byLines.isOpen {
                LinesPanel(lines: sync.byLines)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: sync.byLines.isOpen)
        .animation(Motion.quick, value: aside)
        .onChange(of: aside, initial: true) { sync.isAside = aside }
        .onAppear {
            guard keys == nil else { return }
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                MainActor.assumeIsolated { !PanelDesk.hasKeys && sync.take(e) } ? nil : e
            }
        }
        .onDisappear { if let keys { NSEvent.removeMonitor(keys) }; keys = nil }
    }
}

extension SyncSession {
    /// Whether a key is meant for what stands over the film, so the player leaves it alone.
    func wants(_ e: NSEvent) -> Bool {
        guard !e.modifierFlags.contains(.command) else { return false }
        if byLines.isOpen { return true }
        return !isAside && hasMore && !isDismissed && isUnfolded && (e.keyCode == 53 || [36, 76].contains(e.keyCode) && status == .offer)
    }

    /// True when the key was used up; letters go on to the search field.
    fileprivate func take(_ e: NSEvent) -> Bool {
        guard wants(e) else { return false }
        guard byLines.isOpen else {
            if e.keyCode == 53 { isDismissed = true } else { acceptOffer() }
            return true
        }
        let typing = NSApp.keyWindow?.firstResponder is NSTextView
        switch e.keyCode {
        case 53: byLines.discard()
        case 125: byLines.move(1)
        case 126: byLines.move(-1)
        case 36, 76: byLines.enter()
        case 49 where !typing || byLines.query.isEmpty: if !e.isARepeat { byLines.playPause() }
        default: return false
        }
        return true
    }
}

/// The entries of the subtitle menu that time them (sync-control.tsx). `find` leads to subtitles from
/// outside the film: only those are synced by themselves.
struct SyncMenuItems: View {
    let sync: SyncSession
    var delay = 0.0
    var find: (() -> Void)?
    var manual: (() -> Void)?
    /// What the menu came out of goes away: the rest happens over the film.
    var begun: () -> Void = {}

    static func label(_ s: SyncSession) -> String {
        s.status == .matchedEmbedded ? tr("Matched embedded subtitles") : s.isApplied ? tr("Synced: on") : tr("Auto sync")
    }

    var body: some View {
        Button { begun(); sync.byLines.open() } label: { Label(tr("Live sync"), systemImage: "text.line.first.and.arrowtriangle.forward"); Text(tr("Guided")) }
            .disabled(!sync.hasSubtitle)
        if sync.isBusy || sync.isApplied {
            Button { sync.stop() } label: { Label(tr("Turn off auto-sync"), systemImage: "xmark.circle") }
        } else if sync.hasExternal {
            Button { begun(); sync.run() } label: { Label(tr("Auto sync"), systemImage: "wand.and.sparkles") }
        } else {
            Button { find?() } label: {
                Label(sync.anyExternal ? tr("Choose external subtitle for Auto sync") : tr("Find external subtitles for Auto sync"), systemImage: "wand.and.sparkles")
            }
            .disabled(find == nil)
        }
        Button { begun(); sync.listen() } label: { Label(tr("Sync from playback"), systemImage: "waveform") }.disabled(!sync.canListen || sync.isBusy)
        if let manual {
            Button(action: manual) {
                Label(tr("Manual offset"), systemImage: "slider.horizontal.below.rectangle")
                if abs(delay) > 0.004 { Text((delay > 0 ? "+" : "") + String(format: "%.1f", delay)) }
            }
        }
    }
}

// MARK: The word at the top

/// How syncing is going, and what can be done about it (autosync-popover.tsx).
struct SyncNotice: View {
    let sync: SyncSession
    var manual: (() -> Void)?
    @State private var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Bool { sync.status != .idle && !sync.isDismissed }
    private var wrong: Bool { sync.status == .offer && sync.offer?.swap != nil }

    /// How long it stays by itself; what asks or failed stays until it is answered.
    private var dwell: Double? {
        switch sync.status {
        case .aligned: 2
        case .synced, .matchedEmbedded, .bestEffort: sync.liked == nil ? 6 : sync.liked == true ? 1.6 : nil
        default: nil
        }
    }

    private struct Stay: Equatable { var status: SyncSession.Status, liked: Bool?, held: Bool }

    var body: some View {
        VStack(spacing: 8) {
            if shown {
                pill.transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -12)))
                if sync.hasMore, sync.isUnfolded {
                    card.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
        }
        .foregroundStyle(.white)
        .onHover { held = $0 }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: shown)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sync.status)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sync.isUnfolded)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sync.liked)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sync.reason)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sync.ask)
        .task(id: Stay(status: sync.status, liked: sync.liked, held: held)) {
            guard let dwell, !held else { return }
            guard (try? await Task.sleep(for: .seconds(dwell))) != nil else { return }
            sync.isDismissed = true
        }
    }

    private var pill: some View {
        Button { if sync.isBusy { sync.stop() } else if sync.hasMore { sync.isUnfolded.toggle() } } label: {
            HStack(spacing: 9) {
                lead.frame(width: 16)
                Text(word).font(.system(size: 13, weight: .semibold)).lineLimit(1).contentTransition(.opacity)
                if sync.isBusy {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                } else if sync.hasMore {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                        .rotationEffect(.degrees(sync.isUnfolded ? 180 : 0))
                }
            }
            .padding(.leading, 13).padding(.trailing, 15).frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(Capsule().fill(.black.opacity(0.45))).glassEffect(.regular, in: .capsule)
        .help(sync.isBusy ? tr("Cancel sync") : "")
        .accessibilityHint(sync.isBusy ? tr("Cancel sync") : "")
    }

    @ViewBuilder private var lead: some View {
        switch sync.status {
        case .analyzing, .listening: ProgressView().controlSize(.small).tint(.white)
        case .synced, .matchedEmbedded, .bestEffort, .aligned: Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).transition(.scale.combined(with: .opacity))
        case .error: Image(systemName: "exclamationmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.danger)
        default: Circle().fill(wrong ? Theme.danger : .white.opacity(sync.status == .offer ? 1 : 0.5)).frame(width: 6, height: 6)
        }
    }

    private var word: String {
        switch sync.status {
        case .idle: ""
        case .analyzing: tr("Checking sources and audio")
        case .listening: sync.reason.map { tr($0) } ?? tr("Listening to playback")
        case .aligned: tr("Subtitles already aligned")
        case .synced: tr("Subtitles synced")
        case .matchedEmbedded: tr("Matched embedded subtitles")
        case .bestEffort: tr("Estimated timing applied")
        case .offer: wrong ? tr("Different subtitle version") : tr("Subtitles may be off")
        case .declined: tr("Couldn't auto-sync")
        case .error: tr("Sync unavailable")
        }
    }

    // MARK: What is under it

    private var card: some View {
        HStack(alignment: .top, spacing: 8) {
            content.frame(maxWidth: .infinity, alignment: .leading)
            Button { sync.isDismissed = true } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.55)).frame(width: 24, height: 24).contentShape(Circle())
            }
            .padding(.top, -4).padding(.trailing, -4)
            .buttonStyle(.plain).help(tr("Dismiss")).accessibilityLabel(tr("Dismiss"))
        }
        .padding(14)
        .frame(width: 372)
        .background(RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.5))).glassEffect(.regular, in: .rect(cornerRadius: 18))
        // A click here isn't one on the film.
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture {}
    }

    @ViewBuilder private var content: some View {
        if let ask = sync.ask, [.error, .declined].contains(sync.status) {
            model(ask)
        } else if sync.isApplied {
            done
        } else if wrong {
            block {
                say(tr("This subtitle looks like a different version of the video."))
                SyncFlow { SyncButton(tr("Use a better match"), icon: "wand.and.sparkles", main: true) { sync.acceptOffer() }
                    SyncButton(tr("Keep anyway")) { sync.isDismissed = true } }
            }
        } else if sync.status == .offer {
            offer
        } else {
            block {
                say(sync.status == .error ? tr("Sync is unavailable right now.") : tr("Couldn't line up these subtitles automatically."))
                if let r = sync.reason { small(tr(r)) }
                SyncFlow { SyncButton(tr("Try again"), icon: "arrow.clockwise", main: true) { sync.run() }
                    if sync.canListen { SyncButton(tr("Sync from playback")) { sync.listen() } }
                    byHand }
            }
        }
    }

    private var done: some View {
        block {
            if sync.liked == true {
                Label(tr("Thanks"), systemImage: "checkmark").font(.system(size: 13, weight: .medium))
            } else if sync.liked == false {
                Text(tr("Not right?")).font(.system(size: 13, weight: .semibold))
                SyncFlow { SyncButton(tr("Try again"), icon: "arrow.clockwise", main: true) { sync.run() }
                    byHand
                    SyncButton(tr("Undo"), icon: "arrow.uturn.backward") { sync.revert() } }
            } else {
                if let r = sync.reason { small(tr(r)) }
                HStack(spacing: 4) {
                    if amount.isEmpty { say(tr("Timing looks aligned")) } else { say("\(tr("Adjusted timing by")) **\(amount)**") }
                    Spacer(minLength: 8)
                    thumb("hand.thumbsup", tr("Looks right"), true)
                    thumb("hand.thumbsdown", tr("Still off"), false)
                }
                .padding(.vertical, -6)
            }
        }
    }

    private func thumb(_ icon: String, _ label: String, _ good: Bool) -> some View {
        Button { sync.feedback(good) } label: { Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32).contentShape(Circle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private var offer: some View {
        block {
            if let r = sync.reason { small(tr(r)) }
            switch sync.offer?.decision.rule {
            case "consensus-audio-unverified":
                small(tr("Reference subtitles suggest a shift, but video audio verification was unavailable. Confirm the timing before keeping it."))
            case "embedded-text-reference":
                small(tr("This estimate matches subtitles embedded in the video. They may also be mistimed against speech."))
            case "embedded-text-reference-local":
                small(tr("This offset was measured against embedded dialogue near your current scene. Applying it shifts the whole subtitle track; other scenes may still need different timing."))
            default: EmptyView()
            }
            say((amount.isEmpty ? "" : "\(tr("Best guess")) **\(amount)**. ") + tr("Apply it, then nudge if it's off."))
            SyncFlow { SyncButton(tr("Sync"), icon: "wand.and.sparkles", main: true) { sync.acceptOffer() }
                if sync.offer?.decision.rule == "consensus-audio-unverified" { SyncButton(tr("Sync from playback")) { sync.listen() } }
                byHand }
        }
    }

    private func model(_ ask: SyncSession.ModelAsk) -> some View {
        let language = langName(ask.lang, in: Locale(identifier: Words.current.language))
        return block {
            Text(tr("Download a Moonshine language model?")).font(.system(size: 13, weight: .semibold))
            small("\(ask.byTrack ? tr("The selected audio track is labeled") : tr("Moonshine's manual language override is set to")) **\(language)**. "
                + tr("Silero can still sync without it. This model downloads only if you approve. If the audio language is wrong, change Moonshine's override in Settings."))
            if let p = ask.problem { Text(tr(p)).font(Typeface.small).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true) }
            SyncFlow { SyncButton(tr("Download {language} model", ["language": language]), icon: "arrow.down.circle", main: true, busy: ask.fetching) { sync.fetchModel() }
                SyncButton(tr("Not now")) { sync.dismissModel() }
                byHand }
        }
    }

    @ViewBuilder private var byHand: some View {
        if let manual { SyncButton(tr("Sync manually")) { sync.isDismissed = true; manual() } }
    }

    private func block(@ViewBuilder _ parts: () -> some View) -> some View { VStack(alignment: .leading, spacing: 9, content: parts) }
    private func say(_ s: String) -> some View { Text(bold(s)).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
    private func small(_ s: String) -> some View { Text(bold(s)).font(Typeface.small).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true) }
    private func bold(_ s: String) -> AttributedString { (try? AttributedString(markdown: s)) ?? AttributedString(s) }

    /// "+2.7s", and how much faster or slower it runs where that changes too.
    private var amount: String {
        guard let t = sync.correction?.lead else { return "" }
        let tenth = (t.offset * 10).rounded() / 10, still = abs(tenth) < 0.05
        let shift = still ? "" : "\u{200E}" + (tenth > 0 ? "+" : "") + String(format: "%g", tenth) + "s"
        guard abs(t.ratio - 1) >= 0.0001 else { return shift }
        return (still ? "0s" : shift) + " · " + tr("{percent}% drift", ["percent": String(format: "%+.3f", (t.ratio - 1) * 100)])
    }
}

/// A button on the dark glass over the film: filled when it is the thing to do.
struct SyncButton: View {
    let title: String
    var icon: String?
    var main = false
    var busy = false
    let action: () -> Void
    @State private var over = false

    init(_ title: String, icon: String? = nil, main: Bool = false, busy: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.main = main; self.busy = busy; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini) } else if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .padding(.horizontal, 13).frame(height: 31)
            .foregroundStyle(main ? .black : .white)
            .background(Capsule().fill(.white.opacity(main ? (over ? 1 : 0.92) : over ? 0.22 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

/// Buttons side by side, going on in the next line where a language needs more room.
struct SyncFlow: Layout {
    var gap: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = place(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, place(subviews, in: bounds.width)) { v.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: .init(r.size)) }
    }

    private func place(_ views: Subviews, in width: CGFloat) -> [CGRect] {
        var at = CGPoint.zero, line: CGFloat = 0
        return views.map { v in
            let s = v.sizeThatFits(.unspecified), w = min(s.width, width)
            if at.x > 0, at.x + w > width { at = CGPoint(x: 0, y: at.y + line + gap); line = 0 }
            defer { at.x += w + gap; line = max(line, s.height) }
            return CGRect(x: at.x, y: at.y, width: w, height: s.height)
        }
    }
}
