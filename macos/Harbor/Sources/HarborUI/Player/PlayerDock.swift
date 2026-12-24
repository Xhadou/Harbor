import AppKit
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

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
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .pages)
            .onChanged { v in
                let start = from ?? app.sideDock.moved
                from = start
                app.sideDock.moved = CGSize(width: start.width + v.translation.width, height: start.height + v.translation.height)
            }
            .onEnded { _ in
                from = nil
                guard let room = PlayerModel.window?.pageSize else { return }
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
