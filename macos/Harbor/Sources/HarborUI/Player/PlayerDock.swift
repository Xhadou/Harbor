import AppKit
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// Where the player is when it doesn't fill the window: small, over the page that is browsed
/// (sports/dock-controls.tsx, use-dock-drag.ts). The film itself is the same one, playing on.
@MainActor
@Observable
final class PlayerDock {
    /// Kept after the player closed, so that what fades away stays where it is.
    fileprivate(set) var on = false
    /// Only the sound: the picture is folded away.
    var small = false
    /// How far it was carried from its corner.
    var moved = CGSize.zero
    /// The pointer is on the volume, which takes the wheel.
    @ObservationIgnored var overSound = false
}

/// The measures of the small player.
enum DockFit {
    static let head: CGFloat = 54, foot: CGFloat = 50, width: CGFloat = 440, inset: CGFloat = 20, edge: CGFloat = 8, radius: CGFloat = 14

    static func film(in room: CGSize) -> CGFloat { (min(width, room.width - inset * 2) * 9 / 16).rounded() }
    static func size(in room: CGSize, small: Bool) -> CGSize {
        CGSize(width: min(width, room.width - inset * 2), height: head + foot + (small ? 0 : film(in: room)))
    }
    /// Its top left corner: the bottom right of the window, or where it was carried to, never past an edge.
    static func origin(in room: CGSize, _ size: CGSize, moved: CGSize) -> CGPoint {
        CGPoint(x: min(max(room.width - size.width - inset + moved.width, edge), max(edge, room.width - size.width - edge)),
                y: min(max(room.height - size.height - inset + moved.height, edge), max(edge, room.height - size.height - edge)))
    }
    /// What it was carried by, as far as it could go: a pointer past the edge doesn't have to come all the way back.
    static func held(in room: CGSize, _ size: CGSize, moved: CGSize) -> CGSize {
        let o = origin(in: room, size, moved: moved)
        return CGSize(width: o.x - (room.width - size.width - inset), height: o.y - (room.height - size.height - inset))
    }
}

extension AppModel {
    /// The player is small and the page behind it is there to browse.
    var docked: Bool { sideDock.on && playback != nil }

    /// Called as the player opens.
    func place(docked: Bool) {
        sideDock.on = docked; sideDock.small = false; sideDock.overSound = false
        playingAside = docked
    }

    /// The small player fills the window.
    func expandPlayer(fullScreen: Bool = false) {
        guard docked else { return }
        withAnimation(Motion.pick(.easeInOut(duration: 0.42), reduce: reduceMotion)) { sideDock.on = false; sideDock.small = false; playingAside = false }
        guard fullScreen, !PlayerModel.isFullScreen else { return }
        // A window that goes full screen while its content still grows would tear.
        Task { try? await Task.sleep(for: .milliseconds(460)); PlayerModel.window?.toggleFullScreen(nil) }
    }
}

/// Puts the player where it belongs: over the whole window, or small in its corner.
struct PlayerPlace<Content: View>: View {
    let app: AppModel
    /// Given the height of the small picture; nil where it fills the window.
    @ViewBuilder let content: (CGFloat?) -> Content
    @State private var room = CGSize.zero
    @Environment(\.layoutDirection) private var words

    var body: some View {
        let dock = app.sideDock, size = dock.on ? DockFit.size(in: room, small: dock.small) : room, at = dock.on ? DockFit.origin(in: room, size, moved: dock.moved) : .zero
        content(dock.on && room.width > 0 ? DockFit.film(in: room) : nil)
            .environment(\.layoutDirection, words)
            .clipShape(.rect(cornerRadius: dock.on ? DockFit.radius : 0))
            .frame(width: room.width > 0 ? size.width : nil, height: room.width > 0 ? size.height : nil)
            .background { if dock.on { RoundedRectangle(cornerRadius: DockFit.radius).fill(Theme.surface).shadow(color: .black.opacity(0.5), radius: 24, y: 12).transition(.opacity) } }
            .offset(x: at.x, y: at.y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
            .ignoresSafeArea()
            // The corner is the window's, whichever way the words run.
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// Above the small picture: what plays, and ways to fold it and to close it. It is carried by this part.
struct DockHead: View {
    let app: AppModel
    let model: PlayerModel
    @State private var from: CGSize?

    private var note: String {
        guard app.sideDock.small else { return model.request.isChannel ? model.request.title.releaseInfo ?? "" : model.request.title.description ?? "" }
        return model.failure != nil ? tr("This stream could not be played.") : model.awaitingFrame ? tr("Connecting to your stream…") : tr("Audio only")
    }

    var body: some View {
        HStack(spacing: 10) {
            let logo = [model.request.title.logo, model.request.title.poster].compactMap { $0 }.first { !$0.isEmpty }
            if let logo { RemoteImage(logo, width: 34, height: 34, contentMode: .fit).frame(width: 34, height: 34).clipShape(.rect(cornerRadius: 7)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: model.request.title.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: note).font(Typeface.small).foregroundStyle(Theme.inkMuted).contentTransition(.opacity)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            DockButton(symbol: app.sideDock.small ? "pip" : "minus", label: app.sideDock.small ? tr("Restore video") : tr("Minimize player")) {
                withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { app.sideDock.small.toggle() }
            }
            DockButton(symbol: "xmark", label: tr("Close player")) { model.close() }
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(height: DockFit.head)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { v in
                let start = from ?? app.sideDock.moved
                from = start
                app.sideDock.moved = CGSize(width: start.width + v.translation.width, height: start.height + v.translation.height)
            }
            .onEnded { _ in
                from = nil
                guard let room = PlayerModel.window?.contentView?.bounds.size else { return }
                app.sideDock.moved = DockFit.held(in: room, DockFit.size(in: room, small: app.sideDock.small), moved: app.sideDock.moved)
            })
        .onTapGesture(count: 2) { app.expandPlayer() }
    }
}

/// Under it: the least there is to do without opening it.
struct DockFoot: View {
    let app: AppModel
    let model: PlayerModel

    var body: some View {
        let s = model.state
        HStack(spacing: 4) {
            DockButton(symbol: s.paused ? "play.fill" : "pause.fill", label: s.paused ? tr("Play") : tr("Pause")) { model.togglePause() }.contentTransition(.symbolEffect(.replace))
            HStack(spacing: 6) {
                DockButton(symbol: VolumeControl.icon(s), label: s.muted ? tr("Unmute") : tr("Mute")) { model.setMuted(!s.muted) }
                DockSound(share: s.muted ? 0 : min(s.volume, 100) / 100) { model.setVolume($0 * 100) }
            }
            .contentShape(Rectangle())
            .onHover { app.sideDock.overSound = $0 }
            Spacer(minLength: 0)
            Text(model.request.isLive ? tr("Live") : tr("Video")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 6)
            DockButton(symbol: "arrow.up.left.and.arrow.down.right", label: tr("Expand player and controls")) { app.expandPlayer() }
            DockButton(symbol: "arrow.up.backward.and.arrow.down.forward.square", label: tr("Fullscreen")) { app.expandPlayer(fullScreen: true) }
        }
        .padding(.horizontal, 8)
        .frame(height: DockFit.foot)
        .contentShape(Rectangle())
    }
}

/// Over the picture while there is none, or none will come.
struct DockStatus: View {
    let model: PlayerModel

    var body: some View {
        ZStack {
            if model.failure != nil {
                VStack(spacing: 8) {
                    Text(tr("This stream could not be played.")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("Check your source or try another channel.")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                    Button(tr("Choose another source")) { model.close() }.buttonStyle(PillButton()).padding(.top, 4)
                }
                .multilineTextAlignment(.center).padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.85))
                .transition(.opacity)
            } else if model.awaitingFrame {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.regular).tint(.white)
                    Text(tr("Connecting to your stream…")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                .transition(.opacity)
            }
        }
    }
}

private struct DockButton: View {
    let symbol: String
    let label: String
    let press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(over ? Theme.ink : Theme.inkMuted)
                .frame(width: 34, height: 34).background(over ? Theme.fill : .clear, in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .help(label).accessibilityLabel(label)
    }
}

private struct DockSound: View {
    let share: Double
    let set: (Double) -> Void
    @State private var over = false
    private static let width: CGFloat = 84

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(.white.opacity(0.92)).frame(width: max(0, Self.width * share))
        }
        .frame(width: Self.width, height: over ? 7 : 5)
        .frame(height: 34).contentShape(Rectangle())
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max($0.location.x / Self.width, 0), 1)) })
        .accessibilityElement().accessibilityLabel(tr("Volume")).accessibilityValue("\(Int((share * 100).rounded()))%")
        .accessibilityAdjustableAction { d in set(min(max(share + (d == .increment ? 0.05 : -0.05), 0), 1)) }
    }
}
