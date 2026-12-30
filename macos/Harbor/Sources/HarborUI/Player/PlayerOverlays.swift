import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// What the player says for a moment, and the windows it opens over the film.
struct PlayerOverlays: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    private var tools: PlayerTools { model.tools }

    var body: some View {
        ZStack {
            AnimeBadge(model: model)
            cards
            if model.canPrepareNext { NextAheadWatch(model: model); NextAskWatch(model: model) }
            AdvisoryLayer(model: model)
            ClipChooser(model: model)
            GifPill(model: model).padding(.top, 96).frame(maxHeight: .infinity, alignment: .top)
            ZStack { if tools.delayShown, model.extras.delayCard { delay } }
                .padding(.horizontal, 32).padding(.top, delayUnderCard ? 110 : 96).padding(.bottom, model.controlsShown ? max(200, model.bars.left + 14) : 128)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: delayAlignment)
            if tools.stats { StatsView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 28).padding(.top, 72).transition(.opacity) }
            if tools.console { ConsoleView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(28).padding(.top, 70).transition(rise(.topTrailing)) }
            VStack {
                if tools.bar == .look { SubtitleLookBar(model: model).transition(rise(.top)) }
                if tools.bar == .sync { SubtitleSyncBar(model: model).transition(rise(.top)) }
                Spacer()
            }
            .padding(.top, 96)
            if model.showsEpisodeTab { UpNextTab(model: model).transition(.opacity) }
            episodes
            if tools.locked { LockedView(model: model).transition(.opacity) }
            if tools.shortcuts { ShortcutsView(model: model).transition(.opacity) }
            if let help = model.cast.help { CastHelpView(help: help) { model.closeCastHelp() }.transition(.opacity) }
            AboutLayer(model: model)
            if tools.askLeave { LeaveView(model: model).transition(.opacity) }
        }
        .modifier(RateKeeper(model: model))
        .modifier(SmoothKeeper(model: model))
    }

    /// At the side the viewer chose for it; the left is the left in every language.
    @ViewBuilder private var episodes: some View {
        let left = model.layout[.episodes].isLeft
        ZStack {
            if tools.episodes {
                EpisodePanel(model: model).environment(\.layoutDirection, direction)
                    .padding(.horizontal, 20).padding(.vertical, 20).padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
                    .transition(reduceMotion ? .opacity : .move(edge: left ? .leading : .trailing).combined(with: .opacity))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func rise(_ edge: UnitPoint) -> AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: edge)) }

    /// The volume's card sits at the same edge.
    private var delayUnderCard: Bool { model.extras.delayPlace.y < 0 && (tools.volumeShown || tools.flash != nil) }

    private var delayAlignment: Alignment {
        let p = model.extras.delayPlace
        return Alignment(horizontal: p.x < 0 ? .leading : p.x > 0 ? .trailing : .center, vertical: p.y < 0 ? .top : p.y > 0 ? .bottom : .center)
    }

    private var delay: some View {
        HStack(spacing: 10) {
            Image(systemName: "captions.bubble")
            Text(tr("Subtitle sync")).foregroundStyle(.white.opacity(0.75))
            Text(delayText(model.state.subtitleDelay)).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
        }
        .font(.system(size: model.extras.delayPlace.text + 2, weight: .medium)).foregroundStyle(.white)
        .shadow(color: .black.opacity(0.9), radius: 4, y: 2)
        .transition(rise(.center))
    }

    /// The confirmation of a key and the volume share one place, so one takes the other's.
    private var cards: some View {
        let place = model.extras.cardPlace
        return VStack(spacing: 8) {
            if let held = tools.held {
                HStack(spacing: 6) {
                    Text(speedText(held)).font(.system(size: 14, weight: .semibold).monospacedDigit())
                    Text(tr("speed")).font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                }
                .foregroundStyle(.white).padding(.horizontal, 16).frame(height: 36).darkGlass(in: .capsule).transition(rise(.center))
            } else if tools.volumeShown, model.extras.volumeCard { VolumeCard(model: model).transition(rise(.center)) }
            else if let f = tools.flash {
                HStack(spacing: 14) {
                    Image(systemName: f.icon).font(.system(size: 17, weight: .semibold)).frame(width: 24)
                    Text(f.title).font(.system(size: 12, weight: .semibold)).textCase(.uppercase).kerning(1.6).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    Spacer(minLength: 16)
                    Text(f.value).font(.system(size: 16, weight: .semibold).monospacedDigit()).lineLimit(1).contentTransition(.numericText())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).frame(minWidth: 250).frame(height: 46)
                .fixedSize()
                .darkGlass(in: .capsule)
                .transition(rise(.center))
            }
        }
        .padding(place == .center ? 0 : 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place == .center ? .center : place == .topLeft ? .topLeading : place == .topRight ? .topTrailing : .top)
    }
}

/// The volume, in the size of the system's own pop-up.
private struct VolumeCard: View {
    let model: PlayerModel
    var body: some View {
        let s = model.state, v = s.muted ? 0 : s.volume, most = model.extras.volumeMax
        let boosted = v > 100.1
        HStack(spacing: 10) {
            Image(systemName: VolumeControl.icon(s)).font(.system(size: 14, weight: .semibold)).frame(width: 20)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(boosted ? VolumeControl.boost(v, most: most) : .white).frame(width: g.size.width * min(v / (boosted ? most : 100), 1))
                    if boosted { Rectangle().fill(.black.opacity(0.45)).frame(width: 1).offset(x: g.size.width * 100 / most) }
                }
            }
            .frame(height: 5)
            Text(s.muted ? tr("Muted") : "\(Int(v.rounded()))%").font(.system(size: 12, weight: .semibold).monospacedDigit()).frame(minWidth: 38, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).frame(width: 240, height: 40)
        .darkGlass(in: .capsule)
        .animation(.linear(duration: 0.12), value: v)
    }
}

private struct LockedView: View {
    let model: PlayerModel
    @State private var near = true
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001).onContinuousHover { _ in near = true }
            if near {
                Button { model.setLocked(false) } label: {
                    Label(tr("Unlock controls") + "  " + Keymap.display(model.hotkeys.binding(.lock)), systemImage: "lock.fill")
                        .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20).frame(height: 44).contentShape(Capsule())
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.bottom, 48)
                .transition(.opacity)
            }
        }
        .task(id: near) { if near { try? await Task.sleep(for: .seconds(3)); withAnimation(Motion.quick) { near = false } } }
        .animation(Motion.quick, value: near)
    }
}

private struct LeaveView: View {
    let model: PlayerModel
    var body: some View {
        LeaveQuestion(title: tr("Leave the show?"), text: tr("We'll save your spot so you can pick up right where you left off."), leave: tr("Leave"), stay: { _ = model.tools.closeTop() }) { model.leave(remember: $0) }
    }
}

/// Stay, or go; and whether to be asked again.
struct LeaveQuestion: View {
    let title: String
    let text: String
    let leave: String
    let stay: () -> Void
    let go: (_ never: Bool) -> Void
    @State private var never = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture(perform: stay)
            VStack(spacing: 0) {
                Text(title).font(.system(size: 22, weight: .bold))
                Text(text)
                    .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                Toggle(tr("Don't ask me again"), isOn: $never).toggleStyle(.checkbox).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.top, 18)
                HStack(spacing: 12) {
                    Button(action: stay) { Text(tr("Keep watching")).frame(maxWidth: .infinity).frame(height: 44).background(RoundedRectangle(cornerRadius: 11).fill(Theme.raised)).contentShape(Rectangle()) }
                    Button { go(never) } label: { Text(leave).frame(maxWidth: .infinity).frame(height: 44).foregroundStyle(.black).background(RoundedRectangle(cornerRadius: 11).fill(Theme.ink)).contentShape(Rectangle()) }
                }
                .buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).padding(.top, 22)
            }
            .foregroundStyle(Theme.ink)
            .padding(28).frame(width: 420)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
        }
    }
}

private struct ShortcutsView: View {
    let model: PlayerModel
    @State private var width: CGFloat = 1200
    var body: some View {
        let columns = width > 1080 ? 3 : 2
        let groups = model.hotkeys.groups(without: model.missingActions)
        ZStack {
            Color.black.opacity(0.72).contentShape(Rectangle()).onTapGesture { model.tools.set { model.tools.shortcuts = false } }
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Keyboard shortcuts")).font(.system(size: 22, weight: .bold))
                    Text(tr("Press {key} to close. Change these in Settings.", ["key": Keymap.display(model.hotkeys.binding(.shortcuts))])).font(Typeface.body).foregroundStyle(.white.opacity(0.6))
                }
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 40) {
                        ForEach(0..<columns, id: \.self) { column in
                            VStack(alignment: .leading, spacing: 18) {
                                ForEach(Array(split(groups, columns)[column].enumerated()), id: \.offset) { _, g in
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(tr(g.name)).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
                                        ForEach(g.rows) { r in
                                            HStack {
                                                Text(tr(r.label)).font(Typeface.body)
                                                Spacer(minLength: 12)
                                                Text(Keymap.display(r.binding)).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 8).frame(minWidth: 26, minHeight: 22)
                                                    .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.13)))
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(width: 310)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 640)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.white)
            .padding(.vertical, 60)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    /// Columns of about the same height, in the order of the list.
    private func split(_ all: [(name: String, rows: [PlayerShortcut])], _ columns: Int) -> [[(name: String, rows: [PlayerShortcut])]] {
        let total = all.reduce(0) { $0 + $1.rows.count + 2 }
        var out: [[(name: String, rows: [PlayerShortcut])]] = Array(repeating: [], count: columns), n = 0
        for g in all { out[min(columns - 1, (n + g.rows.count / 2) * columns / total)].append(g); n += g.rows.count + 2 }
        return out
    }
}

/// What mpv is doing, read once a second (stats-overlay.tsx). No address is ever shown.
private struct StatsView: View {
    let model: PlayerModel
    @State private var rows: [(String, String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("Playback stats · press I to hide")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.55)).padding(.bottom, 4)
            ForEach(rows, id: \.0) { r in
                HStack(alignment: .top, spacing: 14) {
                    Text(r.0).foregroundStyle(.white.opacity(0.6)).frame(width: 120, alignment: .leading)
                    Text(r.1).frame(maxWidth: 230, alignment: .leading).monospacedDigit()
                }
                .font(Typeface.small)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.72)))
        .task { while !Task.isCancelled { rows = await read(); try? await Task.sleep(for: .seconds(1)) } }
        .allowsHitTesting(false)
    }

    private func read() async -> [(String, String)] {
        let p = model.player, s = model.state
        func get(_ n: String) async -> String { await p.property(n) ?? "" }
        func rate(_ n: String) async -> String { await p.property(n).flatMap(Double.init).map { $0 >= 1_000_000 ? String(format: "%.1f Mbps", $0 / 1_000_000) : String(format: "%.0f kbps", $0 / 1000) } ?? "" }
        let fps = await get("estimated-vf-fps").isEmpty ? get("container-fps") : get("estimated-vf-fps")
        let audio = s.audioTracks.first(where: \.selected), text = s.subtitleTracks.first(where: \.selected)
        var out: [(String, String)] = [
            (tr("Engine"), "mpv"),
            (tr("Resolution"), s.sourceWidth.map { "\($0)×\(s.sourceHeight ?? 0)" } ?? ""),
            (tr("Frame rate"), Double(fps).map { String(format: "%.3f", $0) } ?? ""),
            (tr("Video codec"), await get("video-codec")),
            (tr("Audio codec"), await get("audio-codec-name").uppercased()),
            (tr("HW decode"), s.hwdec ?? tr("Off")),
            (tr("Video bitrate"), await rate("video-bitrate")),
            (tr("Audio bitrate"), await rate("audio-bitrate")),
            (tr("Dropped"), await get("decoder-frame-drop-count") + " / " + get("frame-drop-count")),
            (tr("Cache"), String(format: "%.1f s", s.bufferedAhead) + (s.buffering ? " · " + tr("Buffering") : "")),
            (tr("Audio track"), audio.map { TrackWords.language($0) } ?? ""),
            (tr("Subtitle track"), text.map { TrackWords.language($0) } ?? tr("Off")),
        ]
        if s.isHDR { out.insert(("HDR", s.gamma == "hlg" ? "HLG" : "HDR10"), at: 2) }
        if let plan = model.picture.plan { out.append((tr("Smart picture"), plan.summary)); if let u = plan.upscaler { out.append((tr("Upscaler"), u)) } }
        if !model.picture.running.isEmpty { out.append((tr("Shaders"), model.picture.running.joined(separator: "\n"))) }
        out += [(tr("Speed"), speedText(s.speed)), (tr("Volume"), s.muted ? tr("Muted") : "\(Int(s.volume.rounded()))%")]
        return out.filter { !$0.1.isEmpty && $0.1 != " / " }
    }
}

/// A line that says what just happened, over the loader too: that another source is tried is said while it comes.
struct PlayerToast: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            Spacer()
            if let toast = model.tools.toast {
                HStack(spacing: 14) {
                    Text(toast).font(.system(size: 13, weight: .medium)).allowsHitTesting(false)
                    if let file = model.tools.toastFile {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                            Label(tr("Open folder"), systemImage: "folder").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).frame(height: 28)
                                .background(.white.opacity(0.16), in: .capsule).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).fixedSize()
                    }
                }
                    .foregroundStyle(.white)
                    .padding(.leading, 18).padding(.trailing, model.tools.toastFile == nil ? 18 : 6).padding(.vertical, model.tools.toastFile == nil ? 11 : 6)
                    .darkGlass(in: .capsule)
                    .padding(.bottom, model.controlsShown || model.awaitingFrame ? 160 : 56)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
            }
        }
        .allowsHitTesting(model.tools.toastFile != nil)
    }
}
