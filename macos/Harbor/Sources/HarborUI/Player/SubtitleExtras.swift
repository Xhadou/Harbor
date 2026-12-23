import AppKit
import HarborKit
import HarborPlayer
import Observation
import SwiftUI
import UniformTypeIdentifiers

// What else can be done with the subtitle on screen: another frame rate, a file of it, and beside
// the small window, a window of its own.

/// The frame rate the subtitle is read at. It holds for one track of one film.
@MainActor
@Observable
final class RateDesk {
    @ObservationIgnored private unowned let model: PlayerModel
    private(set) var value: Double?
    private(set) var matches = false
    private(set) var film: Double?
    private(set) var failed = false
    var typing = false
    var draft = "25"

    init(model: PlayerModel) { self.model = model }

    var refusal: String? {
        let t = model.state.subtitleTracks.first(where: \.selected), sync = model.sync
        return SubtitleRate.refusal(hasTrack: t != nil, pictures: SubtitleRate.isPictures(t?.codec), second: model.state.subtitleTracks.contains(where: \.second),
                                    synced: sync.isBusy || sync.isApplied || sync.status == .offer, film: film)
    }

    func read() async {
        var found: Double?
        for name in ["estimated-vf-fps", "container-fps"] where found == nil { found = await model.player.property(name).flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil } }
        film = found
        if value == nil { draft = SubtitleRate.text(found ?? 25) }
    }

    func apply(_ to: Double?, matching: Bool = false) {
        guard refusal == nil else { return }
        Task {
            let refused = await model.player.write("sub-fps", to.map { String($0) } ?? "0")
            withAnimation(Motion.quick) {
                failed = refused != nil
                guard !failed else { return }
                value = to
                matches = matching
                typing = to != nil && !matching && SubtitleRate.preset(to!) == nil
                if let to { draft = SubtitleRate.text(to) }
            }
            if !failed { model.tracks.set(rate: to) }
        }
    }

    /// The rate this subtitle was read at the last time.
    func bringBack(_ to: Double) async -> Bool {
        guard refusal == nil, await model.player.write("sub-fps", String(to)) == nil else { return false }
        value = to
        matches = film.map { SubtitleRate.same($0, to) } ?? false
        draft = SubtitleRate.text(to)
        return true
    }

    /// Another subtitle or film, or one that was timed by its sound: back to its own times.
    func reset() {
        failed = false; typing = false; matches = false
        guard value != nil else { return }
        value = nil
        model.player.set("sub-fps", "0")
    }
}

/// Puts the frame rate back when what it was set for goes.
struct RateKeeper: ViewModifier {
    let model: PlayerModel

    func body(content: Content) -> some View {
        let s = model.state.subtitleTracks
        content
            .onChange(of: "\(model.request.id)|\(s.first(where: \.selected)?.number ?? 0)|\(s.contains(where: \.second))") { model.rate.reset() }
            .onChange(of: model.sync.isBusy || model.sync.isApplied) { _, on in if on { model.rate.reset() } }
            .onChange(of: "\(model.request.id)|\(Int(model.state.duration ?? 0))", initial: true) { model.askSeekr() }
    }
}

struct RateMenu: View {
    let model: PlayerModel
    @State private var over = false
    private var desk: RateDesk { model.rate }

    var body: some View {
        let on = desk.value != nil
        PanelMenu {
            if let why = desk.refusal { PanelWords(tr(why)) } else {
                Section(tr("Choose the frame rate the subtitle was authored for.")) {
                    option(tr("No correction (default)"), !on) { desk.apply(nil) }
                    option(tr("Auto (match video)") + " · " + SubtitleRate.text(desk.film), desk.matches) { desk.apply(desk.film, matching: true) }
                }
                ForEach(SubtitleRate.presets, id: \.label) { p in
                    option(p.label, !desk.matches && desk.value.map { SubtitleRate.same($0, p.value) } == true) { desk.apply(p.value) }
                }
                option(tr("Custom..."), desk.typing) { withAnimation(Motion.quick) { desk.typing = true } }
            }
        } label: {
            Image(systemName: "gauge.with.needle").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28)
                .foregroundStyle(on ? .black : .white)
                .background(Circle().fill(.white.opacity(on ? 0.95 : over ? 0.2 : 0.11)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).fixedSize()
        .help(tr("Subtitle FPS")).accessibilityLabel(tr("Subtitle FPS"))
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
        .task(id: model.request.id) { await desk.read() }
    }

    private func option(_ name: String, _ on: Bool, _ pick: @escaping () -> Void) -> some View { Toggle(name, isOn: Binding(get: { on }, set: { _ in pick() })) }
}

/// Under the panel's head: a rate of one's own, or that it didn't take.
struct RateField: View {
    let model: PlayerModel
    @FocusState private var focused: Bool
    @State private var wrong = false

    var body: some View {
        @Bindable var desk = model.rate
        if desk.typing || desk.failed {
            HStack(spacing: 10) {
                Text(desk.failed ? tr("Couldn't apply subtitle FPS. Try again.") : wrong ? tr("Enter an FPS from 1 to 240.") : tr("Custom subtitle FPS"))
                    .font(Typeface.small).foregroundStyle(desk.failed || wrong ? Theme.danger : .white.opacity(0.75))
                Spacer(minLength: 0)
                if desk.typing {
                    Text(tr("Video FPS") + "  " + SubtitleRate.text(desk.film)).font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                    TextField("", text: $desk.draft).textFieldStyle(.plain).multilineTextAlignment(.trailing).font(.system(size: 13).monospacedDigit())
                        .padding(.horizontal, 10).frame(width: 84, height: 28).background(Capsule().fill(.white.opacity(0.11)))
                        .focused($focused).onSubmit(apply).accessibilityLabel(tr("Custom subtitle FPS"))
                    IconChip(icon: "checkmark", label: tr("Apply custom subtitle FPS"), on: true, action: apply)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
            .onAppear { focused = desk.typing }
            .transition(.opacity)
        }
    }

    private func apply() {
        guard let v = SubtitleRate.parse(model.rate.draft) else { return withAnimation(Motion.quick) { wrong = true } }
        wrong = false
        model.rate.apply(v)
    }
}

extension PlayerModel {
    /// Preview pictures from Seekr, once the film's length is known.
    func askSeekr() {
        guard let app, extras.seekPictures, !request.isLive, let duration = state.duration, duration > 0 else { return }
        let ids = [request.meta?.imdbId, app.browse?.ids.imdb(request.title.id), request.title.id].compactMap { $0 }, n = request.numbers
        seekPictures.ask(seekr: SeekrTrack.query(ids: ids, isSeries: !request.title.isMovie, season: n?.season, episode: n?.episode, duration: duration),
                         key: app.key("seekrApiKey"), http: app.outside)
    }
}

// MARK: To a file

extension PlayerModel {
    /// Saves a track that is a file of its own; nil for those inside the film.
    func saving(_ t: Track?) -> (() -> Void)? {
        guard let t, t.external, let file = t.externalFilename, file.hasPrefix("/") else { return nil }
        return { [self] in save(subtitle: file, name: t.title.flatMap { $0.isEmpty ? nil : $0 } ?? t.lang ?? "") }
    }

    func save(_ s: OnlineSubtitle) {
        Task {
            switch await subtitles.fetch(s, duration: state.duration) {
            case .file(let file): save(subtitle: file, name: s.releaseName ?? s.lang)
            case .limited: tools.tell(tr("Limit reached"), for: 3)
            case .translating, .failed: tools.tell(tr("Couldn't download, try again"), for: 3)
            }
        }
    }

    func save(subtitle file: String, name: String) {
        guard let window = Self.window else { return }
        let from = URL(filePath: file), panel = NSSavePanel()
        panel.nameFieldStringValue = SubtitleFile.saveName(name, ext: from.pathExtension)
        panel.allowedContentTypes = [UTType(filenameExtension: from.pathExtension)].compactMap(\.self)
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let to = panel.url else { return }
            MainActor.assumeIsolated {
                do {
                    try Data(contentsOf: from).write(to: to, options: .atomic)
                    self?.tools.tell(tr("Saved to disk"), for: 2.5)
                } catch { self?.tools.tell(tr("Couldn't download, try again"), for: 3) }
            }
        }
    }
}

// MARK: A window of their own

/// The lines beside the small window, large enough to read (captions-app.tsx). They leave the
/// picture while it is there.
@MainActor
@Observable
final class SubtitleWindow {
    private(set) var on = false
    private(set) var line = ""
    /// What was said last, faint until the next.
    private(set) var last = ""
    private(set) var large = false
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private weak var model: PlayerModel?

    func toggle(_ model: PlayerModel, beside: NSWindow?) { if on { close() } else { open(model, beside: beside) } }

    private func open(_ model: PlayerModel, beside: NSWindow?) {
        self.model = model
        line = ""; last = ""; large = false
        let size = NSSize(width: 468, height: 168)
        let panel = CaptionPanel(contentRect: NSRect(origin: Self.place(size, beside: beside), size: size), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: CaptionView(window: self, model: model))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade(panel, to: 1) {}
        self.panel = panel
        on = true
        model.player.set("sub-visibility", "no")
        reading = Task { [weak self, weak model] in
            while !Task.isCancelled, let model {
                let now = await model.player.property("sub-text") ?? ""
                guard let self, !Task.isCancelled else { return }
                if now != line {
                    withAnimation(.easeOut(duration: 0.2)) { line = now; if !now.isEmpty { last = now } }
                }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    func close() {
        guard on, let panel else { return }
        on = false
        reading?.cancel()
        self.panel = nil
        if model?.pip.on == true, model?.appModel?.settings?["subShowInPip"]?.bool == false {} else { model?.player.set("sub-visibility", "yes") }
        fade(panel, to: 0) { panel.orderOut(nil) }
    }

    func resize() {
        guard let panel else { return }
        large.toggle()
        let size = large ? NSSize(width: 720, height: 260) : NSSize(width: 468, height: 168), f = panel.frame
        NSAnimationContext.runAnimationGroup { c in
            c.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.3
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            panel.animator().setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height), display: true)
        }
    }

    private func fade(_ w: NSWindow, to alpha: CGFloat, then: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.25
            w.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { then() } }
    }

    /// Under the small window, over it where there is no room, always on the screen.
    static func place(_ size: NSSize, beside: NSWindow?) -> NSPoint {
        let area = (beside?.screen ?? NSScreen.main)?.visibleFrame ?? .zero, at = beside?.frame ?? area
        var y = at.minY - 12 - size.height
        if y < area.minY { y = at.maxY + 12 + size.height <= area.maxY ? at.maxY + 12 : at.minY + 12 }
        return NSPoint(x: max(area.minX, min(at.midX - size.width / 2, area.maxX - size.width)), y: max(area.minY, min(y, area.maxY - size.height)))
    }
}

private final class CaptionPanel: NSPanel {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        minSize = NSSize(width: 280, height: 108)
        title = tr("Subtitles")
        animationBehavior = .none
    }
    override var canBecomeMain: Bool { false }
}

private struct CaptionView: View {
    let window: SubtitleWindow
    let model: PlayerModel
    @State private var over = false
    @State private var height: CGFloat = 0

    var body: some View {
        let text = window.line.isEmpty ? window.last : window.line
        ScrollView(.vertical) {
            Group {
                if text.isEmpty { Text(tr("Waiting for the next line")).font(.system(size: 14)).foregroundStyle(.white.opacity(0.55)) } else {
                    Text(text).font(.system(size: 18, weight: .medium)).lineSpacing(4).foregroundStyle(.white).opacity(window.line.isEmpty ? 0.4 : 1).shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28).padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(.black.opacity(0.7))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                if let t = model.state.subtitleTracks.first(where: \.selected) { note(TrackWords.language(t)) }
                if model.state.paused { note(tr("Paused")) }
                IconChip(icon: window.large ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", label: window.large ? tr("Shrink") : tr("Expand")) { window.resize() }
                IconChip(icon: "xmark", label: tr("Close")) { window.close() }
            }
            .foregroundStyle(.white)
            .padding(8)
            .opacity(over ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: over)
        }
        .clipShape(.rect(cornerRadius: 12))
        .onHover { over = $0 }
        .preferredColorScheme(.dark)
    }

    private func note(_ s: String) -> some View { Text(s).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.55)) }
}
